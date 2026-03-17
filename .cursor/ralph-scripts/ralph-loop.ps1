# Ralph Wiggum: The Loop (PowerShell / Windows)
# Usage: .\ralph-loop.ps1 [options] [workspace]
#   -Iterations 20  -Model "opus-4.5-thinking"  -Branch "feature/foo"  -PR  -Yes

param(
    [int]$Iterations = 20,
    [string]$Model = 'opus-4.5-thinking',
    [string]$Branch = '',
    [switch]$PR,
    [switch]$Yes,
    [string]$Workspace = ''
)

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $ScriptDir "ralph-common.ps1")

$script:MaxIterations = $Iterations
$script:Model = $Model
$script:UseBranch = if ($Branch) { $Branch } else { $env:USE_BRANCH }
$script:OpenPR = $PR.IsPresent -or ($env:OPEN_PR -eq 'true')
$script:SkipConfirm = $Yes.IsPresent -or ($env:SKIP_CONFIRM -eq 'true')

$workspacePath = if ($Workspace) {
    (Resolve-Path $Workspace -ErrorAction Stop).Path
} else {
    (Get-Location).Path
}

$taskFile = Join-Path $workspacePath "RALPH_TASK.md"
if (-not (Test-Path $taskFile)) {
    Write-Host ('No RALPH_TASK.md in ' + $workspacePath)
    exit 1
}

Show-Banner

if (-not (Test-Prerequisites $workspacePath)) { exit 1 }
if ($script:OpenPR -and -not $script:UseBranch) {
    Write-Host '--PR requires --Branch (e.g. -Branch feature/foo -PR)'
    exit 1
}

Init-RalphDir $workspacePath

Write-Host ('Workspace: ' + $workspacePath)
Write-Host ('Task:     ' + $taskFile)
Write-Host ''
Write-Host 'Task Summary:'
Write-Host '---------------------------------------------------------------'
Get-Content $taskFile -TotalCount 30
Write-Host '---------------------------------------------------------------'
Write-Host ''

try {
    $total = Get-CountTotal $workspacePath
    $done = Get-CountCompleted $workspacePath
} catch {
    $total, $done = Get-CheckboxCounts $workspacePath
}
$remaining = $total - $done
$progressMsg = 'Progress: {0} / {1} criteria complete ({2} remaining)' -f $done, $total, $remaining
Write-Host $progressMsg
Write-Host ('Model:    ' + $script:Model)
Write-Host ('Max iter: ' + $script:MaxIterations)
if ($script:UseBranch) { Write-Host ('Branch:  ' + $script:UseBranch) }
if ($script:OpenPR) { Write-Host 'Open PR: Yes' }
Write-Host ''

if ($remaining -eq 0 -and $total -gt 0) {
    Write-Host 'Task already complete! All criteria are checked.'
    exit 0
}

if (-not $script:SkipConfirm) {
    Write-Host 'This will run cursor-agent locally to work on this task.'
    Write-Host 'The agent will be rotated when context fills up (about 80k tokens).'
    Write-Host ''
    Write-Host 'Tip: Use ralph-setup.ps1 for interactive options. Use -Yes to skip this prompt.'
    Write-Host ''
    $r = Read-Host 'Start Ralph loop? [y/N]'
    if ($r -notmatch '^[Yy]$') {
        Write-Host 'Aborted.'
        exit 0
    }
}

$exitCode = Run-RalphLoop $workspacePath $ScriptDir
exit $exitCode
