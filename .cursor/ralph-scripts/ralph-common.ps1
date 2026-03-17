# Ralph Wiggum: Common utilities and loop logic (PowerShell)
# Shared by ralph-loop.ps1 and ralph-setup.ps1

$script:ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
try {
    . (Join-Path $script:ScriptDir "task-parser.ps1")
} catch {
    # task-parser.ps1 failed to load; Get-CountTotal/Get-CountCompleted will be missing, callers use Get-CheckboxCounts in catch
}

$script:WarnThreshold = if ($env:WARN_THRESHOLD) { [int]$env:WARN_THRESHOLD } else { 70000 }
$script:RotateThreshold = if ($env:ROTATE_THRESHOLD) { [int]$env:ROTATE_THRESHOLD } else { 80000 }
$script:MaxIterations = if ($env:MAX_ITERATIONS) { [int]$env:MAX_ITERATIONS } else { 20 }
$script:DefaultModel = "opus-4.5-thinking"
$script:Model = if ($env:RALPH_MODEL) { $env:RALPH_MODEL } else { $script:DefaultModel }
$script:UseBranch = $env:USE_BRANCH
$script:OpenPR = $env:OPEN_PR -eq 'true'
$script:SkipConfirm = $env:SKIP_CONFIRM -eq 'true'

function Get-RalphDir { param([string]$Workspace = '.') ; Join-Path $Workspace '.ralph' }
function Get-Iteration {
    param([string]$Workspace = '.')
    $f = Join-Path (Get-RalphDir $Workspace) '.iteration'
    if (Test-Path $f) { (Get-Content $f -Raw).Trim() } else { '0' }
}
function Set-Iteration { param([string]$Workspace, [string]$Iteration)
    $d = Get-RalphDir $Workspace
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    Set-Content -Path (Join-Path $d '.iteration') -Value $Iteration -NoNewline
}
function Increment-Iteration {
    param([string]$Workspace)
    $cur = [int](Get-Iteration $Workspace)
    $next = $cur + 1
    Set-Iteration $Workspace ([string]$next)
    $next
}

function Write-ActivityLog { param([string]$Workspace, [string]$Message)
    $ralphDir = Get-RalphDir $Workspace
    New-Item -ItemType Directory -Force -Path $ralphDir | Out-Null
    $ts = Get-Date -Format 'HH:mm:ss'
    Add-Content -Path (Join-Path $ralphDir 'activity.log') -Value "[$ts] $Message"
}
function Write-ErrorLog { param([string]$Workspace, [string]$Message)
    $ralphDir = Get-RalphDir $Workspace
    New-Item -ItemType Directory -Force -Path $ralphDir | Out-Null
    $ts = Get-Date -Format 'HH:mm:ss'
    Add-Content -Path (Join-Path $ralphDir 'errors.log') -Value "[$ts] $Message"
}
function Write-ProgressLog { param([string]$Workspace, [string]$Message)
    $ts = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $f = Join-Path (Get-RalphDir $Workspace) 'progress.md'
    Add-Content -Path $f -Value "`n### $ts`n$Message"
}

function global:Init-RalphDir {
    param([string]$Workspace)
    $ralphDir = Get-RalphDir $Workspace
    New-Item -ItemType Directory -Force -Path $ralphDir | Out-Null

    $progressPath = Join-Path $ralphDir 'progress.md'
    if (-not (Test-Path $progressPath)) {
        @'
# Progress Log

> Updated by the agent after significant work.

---

## Session History

'@ | Set-Content -Path $progressPath -NoNewline
    }

    $guardPath = Join-Path $ralphDir 'guardrails.md'
    if (-not (Test-Path $guardPath)) {
        @'
# Ralph Guardrails (Signs)

> Lessons learned from past failures. READ THESE BEFORE ACTING.

## Core Signs

### Sign: Read Before Writing
- **Trigger**: Before modifying any file
- **Instruction**: Always read the existing file first

### Sign: Test After Changes
- **Trigger**: After any code change
- **Instruction**: Run tests to verify nothing broke

### Sign: Commit Checkpoints
- **Trigger**: Before risky changes
- **Instruction**: Commit current working state first

---

## Learned Signs

'@ | Set-Content -Path $guardPath -NoNewline
    }

    foreach ($name in 'errors.log', 'activity.log') {
        $p = Join-Path $ralphDir $name
        if (-not (Test-Path $p)) { Set-Content -Path $p -Value "# $name`n" -NoNewline }
    }
}

function global:Get-CheckboxCounts {
    param([string]$Workspace)
    $taskFile = Join-Path $Workspace 'RALPH_TASK.md'
    if (-not (Test-Path $taskFile)) { return 0, 0 }
    $content = Get-Content $taskFile -Raw
    $total = ([regex]::Matches($content, '(?m)^\s*([-*]|\d+\.)\s+\[[x ]\]')).Count
    $done = ([regex]::Matches($content, '(?m)^\s*([-*]|\d+\.)\s+\[x\]')).Count
    $total, $done
}

function global:Test-TaskComplete {
    param([string]$Workspace)
    try {
        $remaining = Get-CountRemaining $Workspace
        if ($remaining -eq 0) { return 'COMPLETE' }
        return "INCOMPLETE:$remaining"
    } catch {
        $total, $done = Get-CheckboxCounts $Workspace
        if ($total -gt 0 -and $done -ge $total) { return 'COMPLETE' }
        return "INCOMPLETE:$($total - $done)"
    }
}

function Get-BuildPrompt {
    param([string]$Workspace, [string]$Iteration)
    @"
# Ralph Iteration $Iteration

You are an autonomous development agent using the Ralph methodology.

## FIRST: Read State Files

Before doing anything:
1. Read ``RALPH_TASK.md`` - your task and completion criteria
2. Read ``.ralph/guardrails.md`` - lessons from past failures (FOLLOW THESE)
3. Read ``.ralph/progress.md`` - what's been accomplished
4. Read ``.ralph/errors.log`` - recent failures to avoid

## Working Directory (Critical)

You are already in a git repository. Work HERE, not in a subdirectory:

- Do NOT run ``git init`` - the repo already exists
- Do NOT run scaffolding commands that create nested directories
- All code should live at the repo root or in subdirectories you create manually

## Git Protocol (Critical)

Ralph's strength is state-in-git. Commit early and often:
1. After completing each criterion: ``git add -A && git commit -m 'ralph: description'``
2. After any significant code change: commit with descriptive message
3. Before risky refactor: commit current state as checkpoint
4. Push after every 2-3 commits: ``git push``

## Task Execution

1. Work on the next unchecked criterion in RALPH_TASK.md (look for ``[ ]``)
2. Run tests after changes (check RALPH_TASK.md for test_command)
3. **Mark completed criteria**: Edit RALPH_TASK.md and change ``[ ]`` to ``[x]``
4. Update ``.ralph/progress.md`` with what you accomplished
5. When ALL criteria show ``[x]``: output ``<ralph>COMPLETE</ralph>``
6. If stuck 3+ times on same issue: output ``<ralph>GUTTER</ralph>``

## Context Rotation Warning

When context is running low: finish current edit, commit and push, update .ralph/progress.md. You will be rotated to a fresh agent.

Begin by reading the state files.
"@
}

function global:Run-Iteration {
    param([string]$Workspace, [string]$Iteration, [string]$SessionId = '', [string]$ScriptDir = $script:ScriptDir)

    $prompt = Get-BuildPrompt $Workspace $Iteration
    $ralphDir = Get-RalphDir $Workspace
    $signalFile = Join-Path $ralphDir '.signal'
    $promptFile = Join-Path $ralphDir '.prompt.txt'

    New-Item -ItemType Directory -Force -Path $ralphDir | Out-Null
    Set-Content -Path $promptFile -Value $prompt -NoNewline
    '' | Set-Content -Path $signalFile -NoNewline

    Write-Host "`n═══════════════════════════════════════════════════════════════════"
    Write-Host "🐛 Ralph Iteration $Iteration"
    Write-Host "═══════════════════════════════════════════════════════════════════`n"
    Write-Host "Workspace: $Workspace"
    Write-Host "Model:     $script:Model"
    Write-Host "Monitor:   Get-Content $ralphDir\activity.log -Wait -Tail 20`n"

    Write-ProgressLog $Workspace "**Session $Iteration started** (model: $script:Model)"


    $streamParserPath = Join-Path $ScriptDir 'stream-parser.ps1'
    $job = Start-Job -ScriptBlock {
        param($model, $sessionId, $promptPath, $parserPath, $w, $sigFile)
        Set-Location $w
        $prompt = Get-Content -Path $promptPath -Raw
        $argsList = @('-p', '--force', '--output-format', 'stream-json', '--model', $model)
        if ($sessionId) { $argsList += '--resume'; $argsList += $sessionId }
        $argsList += $prompt
        & cursor-agent @argsList 2>&1 | & $parserPath -Workspace $w -SignalFile $sigFile
    } -ArgumentList $script:Model, $SessionId, $promptFile, $streamParserPath, $Workspace, $signalFile

    $signal = ''
    while ((Get-Job $job).State -eq 'Running') {
        Start-Sleep -Seconds 1
        $sig = Get-Content $signalFile -Raw -ErrorAction SilentlyContinue
        if ($sig) { $sig = $sig.Trim() }
        if ($sig -match '^(ROTATE|GUTTER|COMPLETE|DEFER|WARN)$') {
            $signal = $sig
            if ($signal -eq 'ROTATE') { Write-Host "🔄 Context rotation triggered - stopping agent..." }
            elseif ($signal -eq 'GUTTER') { Write-Host "🚨 Gutter detected..." }
            elseif ($signal -eq 'COMPLETE') { Write-Host "✅ Agent signaled completion!" }
            elseif ($signal -eq 'DEFER') { Write-Host "⏸️ Deferring for retry..." }
            Stop-Job $job -ErrorAction SilentlyContinue
            break
        }
    }
    Wait-Job $job -Timeout 1 -ErrorAction SilentlyContinue
    Receive-Job $job | Out-Null
    Remove-Job $job -Force -ErrorAction SilentlyContinue
    Remove-Item $promptFile -Force -ErrorAction SilentlyContinue
    Remove-Item $signalFile -Force -ErrorAction SilentlyContinue

    return $signal
}

function global:Test-Prerequisites {
    param([string]$Workspace)
    $taskFile = Join-Path $Workspace 'RALPH_TASK.md'
    if (-not (Test-Path $taskFile)) {
        Write-Host "❌ No RALPH_TASK.md in $Workspace"
        return $false
    }
    $cursorAgent = Get-Command cursor-agent -ErrorAction SilentlyContinue
    if (-not $cursorAgent) {
        Write-Host "❌ cursor-agent CLI not found. Install: https://cursor.com/install"
        return $false
    }
    Push-Location $Workspace
    try {
        $gitDir = git rev-parse --git-dir 2>$null
        if (-not $gitDir) {
            Write-Host "❌ Not a git repository. Ralph requires git."
            return $false
        }
    } finally { Pop-Location }
    return $true
}

function global:Show-Banner {
    Write-Host "═══════════════════════════════════════════════════════════════════"
    Write-Host "🐛 Ralph Wiggum: Autonomous Development Loop"
    Write-Host "═══════════════════════════════════════════════════════════════════`n"
    Write-Host '  "That''s the beauty of Ralph - the technique is deterministically'
    Write-Host "   bad in an undeterministic world.`n"
    Write-Host "═══════════════════════════════════════════════════════════════════`n"
}

function global:Run-RalphLoop {
    param([string]$Workspace, [string]$ScriptDir = $script:ScriptDir)

    Set-Location $Workspace
    $status = git status --porcelain 2>$null
    if ($status) {
        Write-Host "📦 Committing uncommitted changes..."
        git add -A 2>$null
        git commit -m "ralph: initial commit before loop" 2>$null
    }
    if ($script:UseBranch) {
        Write-Host "🌿 Creating branch: $($script:UseBranch)"
        git checkout -b $script:UseBranch 2>$null
        if ($LASTEXITCODE -ne 0) { git checkout $script:UseBranch 2>$null }
    }

    Write-Host "`n🚀 Starting Ralph loop...`n"
    $iteration = 1
    $sessionId = ''

    while ($iteration -le $script:MaxIterations) {
        $signal = Run-Iteration $Workspace ([string]$iteration) $sessionId $ScriptDir
        $taskStatus = Test-TaskComplete $Workspace

        if ($taskStatus -eq 'COMPLETE') {
            Write-ProgressLog $Workspace "**Session $iteration ended** - ✅ TASK COMPLETE"
            Write-Host "`n═══════════════════════════════════════════════════════════════════"
            Write-Host "🎉 RALPH COMPLETE! All criteria satisfied."
            Write-Host "═══════════════════════════════════════════════════════════════════`n"
            Write-Host "Completed in $iteration iteration(s)."
            if ($script:OpenPR -and $script:UseBranch) {
                Write-Host "`n📝 Opening pull request..."
                git push -u origin $script:UseBranch 2>$null; if ($LASTEXITCODE -ne 0) { git push 2>$null }
                $gh = Get-Command gh -ErrorAction SilentlyContinue
                if ($gh) { gh pr create --fill } else { Write-Host "⚠️ gh CLI not found. Create PR manually." }
            }
            return 0
        }

        switch ($signal) {
            'COMPLETE' {
                if ($taskStatus -eq 'COMPLETE') {
                    Write-ProgressLog $Workspace "**Session $iteration ended** - ✅ TASK COMPLETE (agent signaled)"
                    Write-Host "`n🎉 RALPH COMPLETE!`n"
                    if ($script:OpenPR -and $script:UseBranch) { git push -u origin $script:UseBranch 2>$null; gh pr create --fill 2>$null }
                    return 0
                }
                Write-ProgressLog $Workspace "**Session $iteration ended** - Agent signaled complete but criteria remain"
                $iteration++
            }
            'ROTATE' {
                Write-ProgressLog $Workspace "**Session $iteration ended** - 🔄 Context rotation"
                Write-Host "`n🔄 Rotating to fresh context..."
                $iteration++; $sessionId = ''
            }
            'GUTTER' {
                Write-ProgressLog $Workspace "**Session $iteration ended** - 🚨 GUTTER"
                Write-Host "`n🚨 Gutter detected. Check .ralph\errors.log"
                return 1
            }
            'DEFER' {
                Write-ProgressLog $Workspace "**Session $iteration ended** - ⏸️ DEFERRED"
                Write-Host "⏸️ Rate limit/transient error. Waiting 30s..."
                Start-Sleep -Seconds 30
            }
            default {
                if ($taskStatus -match 'INCOMPLETE:(\d+)') {
                    Write-ProgressLog $Workspace "**Session $iteration ended** - $($Matches[1]) criteria remaining"
                    $iteration++
                }
            }
        }
        Start-Sleep -Seconds 2
    }

    Write-ProgressLog $Workspace "**Loop ended** - ⚠️ Max iterations ($($script:MaxIterations)) reached"
    Write-Host "`n⚠️ Max iterations reached."
    return 1
}
