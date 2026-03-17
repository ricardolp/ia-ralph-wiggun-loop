# Ralph Wiggum: Initialize Ralph in a project (PowerShell)
# Usage: .\init-ralph.ps1  (run from project root)

$ErrorActionPreference = 'Stop'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

Write-Host "═══════════════════════════════════════════════════════════════════"
Write-Host "🐛 Ralph Wiggum Initialization"
Write-Host "═══════════════════════════════════════════════════════════════════`n"

$gitDir = git rev-parse --git-dir 2>$null
if (-not $gitDir) {
    Write-Host "⚠️  Warning: Not in a git repository."
    Write-Host "   Ralph works best with git for state persistence.`n"
    $r = Read-Host "Continue anyway? [y/N]"
    if ($r -notmatch '^[Yy]$') { exit 1 }
}

$cursorAgent = Get-Command cursor-agent -ErrorAction SilentlyContinue
if (-not $cursorAgent) {
    Write-Host "⚠️  Warning: cursor-agent CLI not found."
    Write-Host "   Install via: https://cursor.com/install`n"
}

New-Item -ItemType Directory -Force -Path .ralph | Out-Null
New-Item -ItemType Directory -Force -Path .cursor\ralph-scripts | Out-Null

# Create RALPH_TASK.md if not exists
if (-not (Test-Path "RALPH_TASK.md")) {
    Write-Host "📝 Creating RALPH_TASK.md template..."
    $template = @'
---
task: Your task description here
test_command: "pnpm test"
---

# Task

Describe what you want to accomplish.

## Success Criteria

1. [ ] First thing to complete
2. [ ] Second thing to complete
3. [ ] Third thing to complete

## Context

Any additional context the agent should know.
'@
    Set-Content -Path "RALPH_TASK.md" -Value $template -NoNewline
    Write-Host "   Edit RALPH_TASK.md to define your task."
} else {
    Write-Host "✓ RALPH_TASK.md already exists"
}

# Initialize .ralph state files
Write-Host "📁 Initializing .ralph/ directory..."

$guardrails = @'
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

(Signs added from observed failures will appear below)
'@

$progress = @'
# Progress Log

> Updated by the agent after significant work.

## Summary

- Iterations completed: 0
- Current status: Initialized

## Session History
'@

Set-Content -Path ".ralph\guardrails.md" -Value $guardrails -NoNewline
Set-Content -Path ".ralph\progress.md" -Value $progress -NoNewline
Set-Content -Path ".ralph\errors.log" -Value "# Error Log`n" -NoNewline
Set-Content -Path ".ralph\activity.log" -Value "# Activity Log`n" -NoNewline
Set-Content -Path ".ralph\.iteration" -Value "0" -NoNewline

# Copy .ps1 scripts to .cursor/ralph-scripts
Write-Host "📦 Installing scripts..."
$src = Join-Path $ScriptDir "*.ps1"
Copy-Item -Path $src -Destination ".cursor\ralph-scripts\" -Force -ErrorAction SilentlyContinue
Write-Host "✓ Scripts installed to .cursor\ralph-scripts\"

# Update .gitignore
if (Test-Path ".gitignore") {
    $gi = Get-Content ".gitignore" -Raw
    if ($gi -notmatch 'ralph-config\.json') {
        Add-Content -Path ".gitignore" -Value "`n# Ralph config (may contain API keys)`n.cursor/ralph-config.json"
    }
    Write-Host "✓ Updated .gitignore"
} else {
    Set-Content -Path ".gitignore" -Value "# Ralph config (may contain API keys)`n.cursor/ralph-config.json"
    Write-Host "✓ Created .gitignore"
}

Write-Host "`n═══════════════════════════════════════════════════════════════════"
Write-Host "✅ Ralph initialized!"
Write-Host "═══════════════════════════════════════════════════════════════════`n"
Write-Host "Files created:"
Write-Host "  • RALPH_TASK.md        - Define your task here"
Write-Host "  • .ralph\guardrails.md - Lessons learned (agent updates this)"
Write-Host "  • .ralph\progress.md   - Progress log (agent updates this)"
Write-Host "  • .ralph\activity.log  - Tool call log"
Write-Host "  • .ralph\errors.log   - Failure log`n"
Write-Host "Next steps:"
Write-Host "  1. Edit RALPH_TASK.md to define your task and criteria"
Write-Host "  2. Run: .\.cursor\ralph-scripts\ralph-loop.ps1"
Write-Host "     or:  .\.cursor\ralph-scripts\ralph-setup.ps1  (interactive)`n"
Write-Host "Monitor progress: Get-Content .ralph\activity.log -Wait -Tail 20"
Write-Host "Learn more: https://ghuntley.com/ralph/"
Write-Host "═══════════════════════════════════════════════════════════════════"
