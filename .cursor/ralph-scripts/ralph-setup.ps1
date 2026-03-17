# Ralph Wiggum: Interactive Setup & Loop (PowerShell / Windows)
# Usage: .\ralph-setup.ps1 [workspace]

param([string]$Workspace = '')

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $ScriptDir "ralph-common.ps1")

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

Write-Host ''
Write-Host '==============================================================='
Write-Host 'Ralph Wiggum: Autonomous Development Loop'
Write-Host '==============================================================='
Write-Host ''
Write-Host '  Configure your Ralph session (prompts).'
Write-Host ''

if (-not (Test-Prerequisites $workspacePath)) { exit 1 }
Init-RalphDir $workspacePath

Write-Host ('Workspace: ' + $workspacePath)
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
$msg = 'Progress: {0} / {1} criteria complete ({2} remaining)' -f $done, $total, $remaining
Write-Host $msg
Write-Host ''

if ($remaining -eq 0 -and $total -gt 0) {
    Write-Host 'Task already complete! All criteria are checked.'
    exit 0
}

# Interactive config
Write-Host 'Configure your Ralph session:'
Write-Host ''
$models = @('opus-4.5-thinking', 'sonnet-4.5-thinking', 'gpt-5.2-high', 'composer-1', 'Custom')
Write-Host 'Select model:'
for ($i = 0; $i -lt $models.Length; $i++) {
    $label = if ($models[$i] -eq 'Custom') { "Custom (enter name)" } else { $models[$i] }
    $num = $i + 1
    Write-Host ("  " + $num + ") " + $label)
}
$modelChoice = Read-Host 'Choice [1]'
if ([string]::IsNullOrWhiteSpace($modelChoice)) { $modelChoice = '1' }
$modelIdx = [int]$modelChoice - 1
if ($modelIdx -lt 0 -or $modelIdx -ge $models.Length) { $modelIdx = 0 }
$script:Model = $models[$modelIdx]
if ($script:Model -eq 'Custom') { $script:Model = Read-Host 'Enter model name' }
Write-Host ('Model: ' + $script:Model)

$iterInput = Read-Host 'Max iterations [20]'
$script:MaxIterations = if ([string]::IsNullOrWhiteSpace($iterInput)) { 20 } else { [int]$iterInput }
Write-Host ('Max iterations: ' + $script:MaxIterations)

Write-Host ''
Write-Host 'Options: enter numbers separated by spaces, or Enter to skip.'
Write-Host '  1) Commit to current branch'
Write-Host '  2) Run single iteration first'
Write-Host '  3) Work on new branch'
Write-Host '  4) Open PR when complete'
$optInput = Read-Host 'Select options [none]'
$runSingleFirst = $false
if ($optInput -match '2') { $runSingleFirst = $true; Write-Host 'Will run single iteration first' }
if ($optInput -match '3') {
    $script:UseBranch = Read-Host 'Branch name'
    Write-Host ('Branch: ' + $script:UseBranch)
}
if ($optInput -match '4') { $script:OpenPR = $true; Write-Host 'Will open PR when complete' }
if ($optInput -match '1') { Write-Host 'Will commit to current branch' }

if ($script:OpenPR -and -not $script:UseBranch) {
    Write-Host ''
    Write-Host 'Opening PR requires a branch.'
    $script:UseBranch = Read-Host 'Branch name'
    Write-Host ('Branch: ' + $script:UseBranch)
}

Write-Host ''
Write-Host 'Summary:'
Write-Host ('  Model:      ' + $script:Model)
Write-Host ('  Iterations: ' + $script:MaxIterations + ' max')
if ($script:UseBranch) { Write-Host ('  Branch:     ' + $script:UseBranch) }
if ($script:OpenPR) { Write-Host '  Open PR:    Yes' }
if ($runSingleFirst) { Write-Host '  Test first: Yes (single iteration)' }
Write-Host '-----------------------------------------------'
Write-Host ''

$confirm = Read-Host 'Start Ralph loop? [y/N]'
if ($confirm -notmatch '^[Yy]$') {
    Write-Host 'Aborted.'
    exit 0
}

if ($runSingleFirst) {
    Write-Host ''
    Write-Host 'Running single iteration first...'
    Write-Host ''
    $onceScript = Join-Path $ScriptDir 'ralph-once.ps1'
    & $onceScript -Model $script:Model -Workspace $workspacePath
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Write-Host ''
    Write-Host 'Single iteration complete. Review the changes.'
    Write-Host ''
    $cont = Read-Host 'Continue with full loop? [y/N]'
    if ($cont -notmatch '^[Yy]$') {
        Write-Host 'Stopped after single iteration.'
        exit 0
    }
    Write-Host ''
    Write-Host 'Starting full loop...'
    Write-Host ''
}

# Invoke ralph-loop.ps1 with current settings (hashtable splat = correct parameter binding)
$env:MAX_ITERATIONS = [string]$script:MaxIterations
$env:RALPH_MODEL = $script:Model
$env:USE_BRANCH = if ($script:UseBranch) { $script:UseBranch } else { '' }
$env:OPEN_PR = if ($script:OpenPR) { 'true' } else { 'false' }
$loopScript = Join-Path $ScriptDir 'ralph-loop.ps1'
$loopParams = @{
    Iterations = [int]$script:MaxIterations
    Model      = $script:Model
    Yes        = $true
    Workspace  = $workspacePath
}
if ($script:UseBranch) { $loopParams['Branch'] = $script:UseBranch }
if ($script:OpenPR)    { $loopParams['PR'] = $true }
& $loopScript @loopParams
exit $LASTEXITCODE
