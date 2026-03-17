# Ralph Wiggum: Single Iteration (PowerShell / Windows)
# Usage: .\ralph-once.ps1 [-Model "opus-4.5-thinking"] [workspace]

param(
    [string]$Model = 'opus-4.5-thinking',
    [string]$Workspace = ''
)

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $ScriptDir "ralph-common.ps1")

$script:Model = $Model
$workspacePath = if ($Workspace) {
    (Resolve-Path $Workspace -ErrorAction Stop).Path
} else {
    (Get-Location).Path
}

$taskFile = Join-Path $workspacePath "RALPH_TASK.md"
if (-not (Test-Path $taskFile)) {
    Write-Host "❌ No RALPH_TASK.md in $workspacePath"
    exit 1
}

Write-Host "═══════════════════════════════════════════════════════════════════"
Write-Host "🐛 Ralph Wiggum: Single Iteration (Human-in-the-Loop)"
Write-Host "═══════════════════════════════════════════════════════════════════`n"
Write-Host "  This runs ONE iteration, then stops for your review.`n"
Write-Host "═══════════════════════════════════════════════════════════════════`n"

if (-not (Test-Prerequisites $workspacePath)) { exit 1 }
Init-RalphDir $workspacePath

Write-Host "Workspace: $workspacePath"
Write-Host "Model:     $script:Model`n"
Write-Host "📋 Task Summary:"
Write-Host "─────────────────────────────────────────────────────────────────"
Get-Content $taskFile -TotalCount 30
Write-Host "─────────────────────────────────────────────────────────────────`n"

try {
    $total = Get-CountTotal $workspacePath
    $done = Get-CountCompleted $workspacePath
} catch {
    $total, $done = Get-CheckboxCounts $workspacePath
}
$remaining = $total - $done
$progressMsg = 'Progress: {0} / {1} criteria complete ({2} remaining)' -f $done, $total, $remaining
Write-Host $progressMsg
Write-Host ""

if ($remaining -eq 0 -and $total -gt 0) {
    Write-Host "🎉 Task already complete!"
    exit 0
}

$r = Read-Host "Run single iteration? [Y/n]"
if ($r -match '^[Nn]$') {
    Write-Host "Aborted."
    exit 0
}

Set-Location $workspacePath
$status = git status --porcelain 2>$null
if ($status) {
    Write-Host "📦 Committing uncommitted changes..."
    git add -A 2>$null
    git commit -m "ralph: checkpoint before single iteration" 2>$null
}

Write-Host "`n🚀 Running single iteration...`n"
$signal = Run-Iteration $workspacePath "1" '' $ScriptDir
$taskStatus = Test-TaskComplete $workspacePath

Write-Host "`n═══════════════════════════════════════════════════════════════════"
Write-Host "📋 Single Iteration Complete"
Write-Host "═══════════════════════════════════════════════════════════════════`n"

switch ($signal) {
    'COMPLETE' {
        if ($taskStatus -eq 'COMPLETE') { Write-Host "🎉 Task completed in single iteration!" }
        else { Write-Host "⚠️ Agent signaled complete but some criteria remain." }
    }
    'GUTTER' {
        Write-Host "🚨 Gutter detected. Review .ralph\errors.log and guardrails."
    }
    'ROTATE' {
        Write-Host "🔄 Context rotation was triggered. Review progress and run again or full loop."
    }
    default {
        if ($taskStatus -eq 'COMPLETE') { Write-Host "🎉 Task completed!" }
        else { Write-Host "Agent finished with criteria remaining." }
    }
}

Write-Host "`nReview: git log --oneline -5 ; Get-Content .ralph\progress.md"
Write-Host "Next: .\ralph-setup.ps1 for full loop, or .\ralph-once.ps1 again"
