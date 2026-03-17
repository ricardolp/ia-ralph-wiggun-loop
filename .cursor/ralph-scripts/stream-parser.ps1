# Ralph Wiggum: Stream Parser (PowerShell)
# Parses cursor-agent stream-json output; tracks tokens, writes .ralph logs; outputs ROTATE|WARN|GUTTER|COMPLETE|DEFER to stdout or -SignalFile.
# Usage: cursor-agent ... 2>&1 | .\stream-parser.ps1 -Workspace C:\path [-SignalFile .ralph\.signal]

param(
    [string]$Workspace = (Get-Location).Path,
    [string]$SignalFile = ''
)

$WarnThreshold = 70000
$RotateThreshold = 80000

$ralphDir = Join-Path $Workspace ".ralph"
New-Item -ItemType Directory -Force -Path $ralphDir | Out-Null

$script:BytesRead = 0
$script:BytesWritten = 0
$script:AssistantChars = 0
$script:ShellOutputChars = 0
$script:PromptChars = 3000
$script:ToolCalls = 0
$script:WarnSent = 0
$script:Failures = @{}
$script:Writes = @{}

function Get-HealthEmoji {
    param([int]$tokens)
    $pct = [int](100 * $tokens / $RotateThreshold)
    if ($pct -lt 60) { '🟢' } elseif ($pct -lt 80) { '🟡' } else { '🔴' }
}

function Get-TokenCount {
    $total = $script:PromptChars + $script:BytesRead + $script:BytesWritten + $script:AssistantChars + $script:ShellOutputChars
    [int]($total / 4)
}

function Write-ActivityLog {
    param([string]$Message)
    $ts = Get-Date -Format 'HH:mm:ss'
    $tokens = Get-TokenCount
    $emoji = Get-HealthEmoji $tokens
    Add-Content -Path (Join-Path $ralphDir "activity.log") -Value "[$ts] $emoji $Message"
}

function Write-ErrorLog {
    param([string]$Message)
    $ts = Get-Date -Format 'HH:mm:ss'
    Add-Content -Path (Join-Path $ralphDir "errors.log") -Value "[$ts] $Message"
}

function Write-Signal {
    param([string]$Signal)
    if ($SignalFile) {
        Set-Content -Path $SignalFile -Value $Signal -NoNewline
    }
    Write-Output $Signal
}

function Test-RetryableError {
    param([string]$msg)
    $lower = $msg.ToLower()
    $patterns = @(
        'rate\s*limit', 'rate_limit', '429', 'quota', 'too many requests',
        'timeout', 'timed out', 'network error', 'connection timeout', 'econnreset', 'connection refused',
        '503', '502', '504', 'service unavailable', 'bad gateway', 'overloaded'
    )
    foreach ($p in $patterns) { if ($lower -match $p) { return $true } }
    return $false
}

function Test-Gutter {
    $tokens = Get-TokenCount
    if ($tokens -ge $RotateThreshold) {
        Write-ActivityLog "ROTATE: Token threshold reached ($tokens >= $RotateThreshold)"
        Write-Signal "ROTATE"
        return
    }
    if ($tokens -ge $WarnThreshold -and $script:WarnSent -eq 0) {
        Write-ActivityLog "WARN: Approaching token limit ($tokens >= $WarnThreshold)"
        $script:WarnSent = 1
        Write-Signal "WARN"
    }
}

function Track-ShellFailure {
    param([string]$cmd, [int]$exitCode)
    if ($exitCode -eq 0) { return }
    if (-not $script:Failures.ContainsKey($cmd)) { $script:Failures[$cmd] = 0 }
    $script:Failures[$cmd]++
    Write-ErrorLog "SHELL FAIL: $cmd → exit $exitCode (attempt $($script:Failures[$cmd]))"
    if ($script:Failures[$cmd] -ge 3) {
        Write-ErrorLog "⚠️ GUTTER: same command failed $($script:Failures[$cmd])x"
        Write-Signal "GUTTER"
    }
}

function Track-FileWrite {
    param([string]$path)
    $now = [int][double]::Parse((Get-Date -UFormat %s))
    if (-not $script:Writes.ContainsKey($path)) { $script:Writes[$path] = @() }
    $script:Writes[$path] += $now
    $cutoff = $now - 600
    $script:Writes[$path] = @($script:Writes[$path] | Where-Object { $_ -ge $cutoff })
    if ($script:Writes[$path].Count -ge 5) {
        Write-ErrorLog "⚠️ THRASHING: $path written $($script:Writes[$path].Count)x in 10 min"
        Write-Signal "GUTTER"
    }
}

function Process-Line {
    param([string]$line)
    if ([string]::IsNullOrWhiteSpace($line)) { return }
    try {
        $o = $line | ConvertFrom-Json
    } catch { return }
    $type = $o.type
    $subtype = $o.subtype

    switch ($type) {
        'system' {
            if ($subtype -eq 'init') {
                $model = if ($o.model) { $o.model } else { 'unknown' }
                Write-ActivityLog "SESSION START: model=$model"
            }
        }
        'error' {
            $errMsg = if ($o.error.data.message) { $o.error.data.message } elseif ($o.error.message) { $o.error.message } elseif ($o.message) { $o.message } else { 'Unknown error' }
            Write-ErrorLog "API ERROR: $errMsg"
            Write-ActivityLog "❌ API ERROR: $errMsg"
            if (Test-RetryableError $errMsg) {
                Write-ErrorLog "⚠️ RETRYABLE: Error may be transient"
                Write-Signal "DEFER"
            } else {
                Write-ErrorLog "🚨 NON-RETRYABLE"
                Write-Signal "GUTTER"
            }
        }
        'assistant' {
            $text = $null; if ($o.message.content -and $o.message.content.Count -gt 0) { $text = $o.message.content[0].text }
            if ($text) {
                $script:AssistantChars += $text.Length
                if ($text -match '<ralph>COMPLETE</ralph>') {
                    Write-ActivityLog "✅ Agent signaled COMPLETE"
                    Write-Signal "COMPLETE"
                }
                if ($text -match '<ralph>GUTTER</ralph>') {
                    Write-ActivityLog "🚨 Agent signaled GUTTER"
                    Write-Signal "GUTTER"
                }
            }
        }
        'tool_call' {
            if ($subtype -eq 'started') { $script:ToolCalls++ }
            elseif ($subtype -eq 'completed') {
                $tc = $o.tool_call
                if ($tc.readToolCall.result.success) {
                    $path = if ($tc.readToolCall.args.path) { $tc.readToolCall.args.path } else { 'unknown' }
                    $contentSize = if ($tc.readToolCall.result.success.contentSize) { $tc.readToolCall.result.success.contentSize } else { 0 }
                    $lines = if ($tc.readToolCall.result.success.totalLines) { $tc.readToolCall.result.success.totalLines } else { 0 }
                    $bytes = if ($contentSize -gt 0) { $contentSize } else { $lines * 100 }
                    $script:BytesRead += $bytes
                    $kb = [math]::Round($bytes / 1024, 1)
                    Write-ActivityLog "READ $path ($lines lines, ~${kb}KB)"
                }
                elseif ($tc.writeToolCall.result.success) {
                    $path = if ($tc.writeToolCall.args.path) { $tc.writeToolCall.args.path } else { 'unknown' }
                    $bytes = if ($tc.writeToolCall.result.success.fileSize) { $tc.writeToolCall.result.success.fileSize } else { 0 }
                    $lines = if ($tc.writeToolCall.result.success.linesCreated) { $tc.writeToolCall.result.success.linesCreated } else { 0 }
                    $script:BytesWritten += $bytes
                    $kb = [math]::Round($bytes / 1024, 1)
                    Write-ActivityLog "WRITE $path ($lines lines, ${kb}KB)"
                    Track-FileWrite $path
                }
                elseif ($null -ne $tc.shellToolCall.result) {
                    $cmd = if ($tc.shellToolCall.args.command) { $tc.shellToolCall.args.command } else { 'unknown' }
                    $exitCode = if ($null -ne $tc.shellToolCall.result.exitCode) { $tc.shellToolCall.result.exitCode } else { 0 }
                    $stdout = if ($tc.shellToolCall.result.stdout) { $tc.shellToolCall.result.stdout } else { '' }
                    $stderr = if ($tc.shellToolCall.result.stderr) { $tc.shellToolCall.result.stderr } else { '' }
                    $script:ShellOutputChars += $stdout.Length + $stderr.Length
                    if ($exitCode -eq 0) {
                        Write-ActivityLog "SHELL $cmd → exit 0"
                    } else {
                        Write-ActivityLog "SHELL $cmd → exit $exitCode"
                        Track-ShellFailure $cmd $exitCode
                    }
                }
                Test-Gutter
            }
        }
        'result' {
            $duration = if ($o.duration_ms) { $o.duration_ms } else { 0 }
            $tokens = Get-TokenCount
            Write-ActivityLog "SESSION END: ${duration}ms, ~$tokens tokens used"
        }
    }
}

# Session header
Add-Content -Path (Join-Path $ralphDir "activity.log") -Value "`n═══════════════════════════════════════════════════════════════"
Add-Content -Path (Join-Path $ralphDir "activity.log") -Value "Ralph Session Started: $(Get-Date)"
Add-Content -Path (Join-Path $ralphDir "activity.log") -Value "═══════════════════════════════════════════════════════════════"

$lastTokenLog = [int][double]::Parse((Get-Date -UFormat %s))
try {
    $input | ForEach-Object {
        Process-Line $_
        $now = [int][double]::Parse((Get-Date -UFormat %s))
        if (($now - $lastTokenLog) -ge 30) {
            $tokens = Get-TokenCount
            $pct = [int](100 * $tokens / $RotateThreshold)
            $emoji = Get-HealthEmoji $tokens
            $statusMsg = "TOKENS: $tokens / $RotateThreshold ($pct%)"
            if ($pct -ge 90) { $statusMsg += " - rotation imminent" }
            elseif ($pct -ge 72) { $statusMsg += " - approaching limit" }
            $breakdown = "[read:$([math]::Floor($script:BytesRead/1024))KB write:$([math]::Floor($script:BytesWritten/1024))KB assist:$([math]::Floor($script:AssistantChars/1024))KB shell:$([math]::Floor($script:ShellOutputChars/1024))KB]"
            Add-Content -Path (Join-Path $ralphDir "activity.log") -Value "[$(Get-Date -Format 'HH:mm:ss')] $emoji $statusMsg $breakdown"
            $lastTokenLog = $now
        }
    }
} finally {
    $tokens = Get-TokenCount
    $pct = [int](100 * $tokens / $RotateThreshold)
    $emoji = Get-HealthEmoji $tokens
    Add-Content -Path (Join-Path $ralphDir "activity.log") -Value "[$(Get-Date -Format 'HH:mm:ss')] $emoji TOKENS: $tokens / $RotateThreshold ($pct%) (final)"
}
