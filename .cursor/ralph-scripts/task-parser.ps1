# Ralph Wiggum: Task Parser (PowerShell)
# Parses RALPH_TASK.md, checkbox criteria, optional YAML cache.
# Usage: dot-source and call Parse-Tasks, Get-NextTask, etc.

$script:TaskCacheFile = "tasks.yaml"
$script:TaskMtimeFile = "tasks.mtime"
$script:DefaultGroup = 999999

function Get-FileMtime {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return "0" }
    $f = Get-Item -LiteralPath $Path
    [int][double]::Parse((Get-Date $f.LastWriteTimeUtc -UFormat %s))
}

function Test-TaskCacheValid {
    param([string]$Workspace)
    $taskFile = Join-Path $Workspace "RALPH_TASK.md"
    $ralphDir = Join-Path $Workspace ".ralph"
    $cacheFile = Join-Path $ralphDir $script:TaskCacheFile
    $mtimeFile = Join-Path $ralphDir $script:TaskMtimeFile
    if (-not (Test-Path $cacheFile) -or -not (Test-Path $mtimeFile)) { return $false }
    $current = Get-FileMtime $taskFile
    $cached = Get-Content $mtimeFile -Raw -ErrorAction SilentlyContinue
    $current -eq $cached
}

function Get-CheckboxCriteria {
    param([string]$Workspace)
    $taskFile = Join-Path $Workspace "RALPH_TASK.md"
    if (-not (Test-Path $taskFile)) { return @() }
    $lines = Get-Content $taskFile -Raw
    $lineList = $lines -replace "`r", "" -split "`n"
    $result = @()
    $n = 0
    foreach ($line in $lineList) {
        $n++
        if ($line -match '^\s*([-*]|\d+\.)\s+\[(x|X| )\]\s+(.*)$') {
            $status = if ($Matches[2] -match 'x|X') { 'completed' } else { 'pending' }
            $desc = $Matches[3] -replace '\s*<!--\s*group:\s*\d+\s*-->\s*', ''
            $group = $script:DefaultGroup
            if ($line -match '<!--\s*group:\s*(\d+)\s*-->') { $group = [int]$Matches[1] }
            $result += [PSCustomObject]@{
                Id = "line_$n"
                LineNumber = $n
                Status = $status
                Group = $group
                Description = $desc
            }
        }
    }
    $result
}

function Parse-Tasks {
    param([string]$Workspace)
    $taskFile = Join-Path $Workspace "RALPH_TASK.md"
    if (-not (Test-Path $taskFile)) {
        Write-Error "No RALPH_TASK.md in $Workspace"
        return $false
    }
    if (Test-TaskCacheValid $Workspace) { return $true }
    $ralphDir = Join-Path $Workspace ".ralph"
    New-Item -ItemType Directory -Force -Path $ralphDir | Out-Null
    $tasks = Get-CheckboxCriteria $Workspace
    $mtime = Get-FileMtime $taskFile
    $mtimeFile = Join-Path $ralphDir $script:TaskMtimeFile
    Set-Content -Path $mtimeFile -Value $mtime -NoNewline
    return $true
}

function Get-AllTasks {
    param([string]$Workspace)
    Parse-Tasks $Workspace | Out-Null
    Get-CheckboxCriteria $Workspace
}

function Get-NextTask {
    param([string]$Workspace)
    $all = Get-AllTasks $Workspace
    $all | Where-Object { $_.Status -eq 'pending' } | Select-Object -First 1
}

function Get-CountRemaining {
    param([string]$Workspace)
    $all = Get-AllTasks $Workspace
    ($all | Where-Object { $_.Status -eq 'pending' }).Count
}

function Get-CountCompleted {
    param([string]$Workspace)
    $all = Get-AllTasks $Workspace
    ($all | Where-Object { $_.Status -eq 'completed' }).Count
}

function Get-CountTotal {
    param([string]$Workspace)
    (Get-AllTasks $Workspace).Count
}

function Get-TaskProgress {
    param([string]$Workspace)
    $done = Get-CountCompleted $Workspace
    $total = Get-CountTotal $Workspace
    "$done:$total"
}

function Set-TaskComplete {
    param([string]$Workspace, [string]$TaskId)
    if ($TaskId -notmatch '^line_(\d+)$') {
        Write-Error "Invalid task ID: $TaskId"
        return $false
    }
    $lineNum = [int]$Matches[1]
    $taskFile = Join-Path $Workspace "RALPH_TASK.md"
    if (-not (Test-Path $taskFile)) { return $false }
    $content = Get-Content $taskFile -Raw
    $lines = $content -replace "`r", "" -split "`n"
    if ($lineNum -lt 1 -or $lineNum -gt $lines.Count) { return $false }
    $lines[$lineNum - 1] = $lines[$lineNum - 1] -replace '\[ \]', '[x]'
    Set-Content -Path $taskFile -Value ($lines -join "`n") -NoNewline
    $mtimeFile = Join-Path $Workspace ".ralph\$($script:TaskMtimeFile)"
    if (Test-Path $mtimeFile) { Remove-Item $mtimeFile -Force }
    return $true
}

# Export for dot-sourcing
if ($MyInvocation.InvocationName -ne '.') {
    $cmd = $args[0]
    $ws = if ($args[1]) { $args[1] } else { (Get-Location).Path }
    switch ($cmd) {
        'parse' { Parse-Tasks $ws; Write-Host 'Cache updated.' }
        'list' { Get-AllTasks $ws | ForEach-Object { "$($_.Id)|$($_.Status)|$($_.Description)" } }
        'next' { $t = Get-NextTask $ws; if ($t) { "$($t.Id)|$($t.Status)|$($t.Description)" } else { 'No pending tasks.' } }
        'count' { Write-Host "Completed: $(Get-CountCompleted $ws)"; Write-Host "Remaining: $(Get-CountRemaining $ws)"; Write-Host "Total: $(Get-CountTotal $ws)" }
        default { Write-Host "Usage: task-parser.ps1 <parse|list|next|count> [workspace]" }
    }
}
