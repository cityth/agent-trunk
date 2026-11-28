#Requires -Version 7.0
<#
.SYNOPSIS
    Antigravity target adapter for agent-trunk global setup (PowerShell 7).

.DESCRIPTION
    Synchronizes ~/.gemini/config/{rules,skills} via the shared overlay engine
    (including optional response-language.md plus any --extra-dir overlays; on-demand Model Map lives at ~/.agent-trunk/model-map.md),
    optional -AlsoLinkSkills directory), persists ~/.gemini/config/.agent-trunk-manifest.json,
    and merges the PreToolUse shell guard into ~/.gemini/config/hooks.json.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$AntigravityMessages = @{
    GuardMerged     = 'Added Antigravity shell guard to ~/.gemini/config/hooks.json.'
    GuardUpdated    = 'Updated Antigravity shell guard in ~/.gemini/config/hooks.json.'
    GuardUpToDate   = 'Antigravity shell guard is up-to-date.'
    GuardUnsafe     = '~/.gemini/config/hooks.json is not valid strict JSON; skipped auto-merge. Add agent-trunk-shell-guard manually using templates/generic/hooks/hooks.json as reference.'
    SkipShellGuard  = 'Skipped Antigravity shell guard setup (-SkipShellGuard).'
}

function Install-AntigravityShellGuard {
    param(
        [Parameter(Mandatory)][string]$GenericDir,
        [Parameter(Mandatory)][string]$HomeDir,
        [Parameter(Mandatory)][string]$Timestamp
    )
    $agyConfigDir = Join-Path (Join-Path $HomeDir '.gemini') 'config'
    $dest = Join-Path $agyConfigDir 'hooks.json'
    $guard = Join-Path (Join-Path $GenericDir 'hooks') 'guard-shell.ps1'
    # Antigravity invokes hook commands via `cmd /c` on Windows.
    $command = 'pwsh -NoProfile -ExecutionPolicy Bypass -File "' + $guard + '"'
    New-Item -ItemType Directory -Path $agyConfigDir -Force | Out-Null

    $desired = [pscustomobject]@{
        PreToolUse = [object[]]@(
            [pscustomobject]@{
                matcher = 'run_command'
                hooks   = [object[]]@(
                    [pscustomobject]@{
                        type    = 'command'
                        command = $command
                        timeout = 10
                    }
                )
            }
        )
    }
    $desiredJson = ($desired | ConvertTo-Json -Depth 8 -Compress)
    $key = 'agent-trunk-shell-guard'

    if (-not (Test-Path -LiteralPath $dest)) {
        $fresh = [pscustomobject]@{}
        $fresh | Add-Member -NotePropertyName $key -NotePropertyValue $desired -Force
        $json = $fresh | ConvertTo-Json -Depth 8
        Write-Utf8NoBomFile -Path $dest -Content ($json + "`n")
        $script:CurrentDeployStats.HookStatus = 'shell-guard: added'
        if ($script:DetailOutput) {
            Write-Host $AntigravityMessages.GuardMerged
            Write-Host "  command: $command"
        }
        return
    }

    $raw = [System.IO.File]::ReadAllText($dest)
    if (Test-JsoncSyntax $raw) {
        $script:CurrentDeployStats.HookStatus = 'shell-guard: manual'
        Write-Warning $AntigravityMessages.GuardUnsafe
        Write-Host "  command: $command"
        return
    }
    try {
        $obj = if ($raw.Trim()) { ConvertFrom-JsonPreserveStrings $raw } else { [pscustomobject]@{} }
    } catch {
        $script:CurrentDeployStats.HookStatus = 'shell-guard: manual'
        Write-Warning $AntigravityMessages.GuardUnsafe
        Write-Host "  command: $command"
        return
    }
    if (-not ($obj -is [System.Management.Automation.PSCustomObject])) {
        $script:CurrentDeployStats.HookStatus = 'shell-guard: manual'
        Write-Warning $AntigravityMessages.GuardUnsafe
        Write-Host "  command: $command"
        return
    }

    $existed = $null -ne $obj.PSObject.Properties[$key]
    if ($existed) {
        $currentJson = ($obj.$key | ConvertTo-Json -Depth 8 -Compress)
        if ($currentJson -eq $desiredJson) {
            $script:CurrentDeployStats.HookStatus = 'shell-guard: up-to-date'
            if ($script:DetailOutput) {
                Write-Host $AntigravityMessages.GuardUpToDate
            }
            return
        }
    }

    $obj | Add-Member -NotePropertyName $key -NotePropertyValue $desired -Force
    if ($raw.Trim().Length -gt 0) {
        $backup = New-BackupPath -BasePath $dest -Timestamp $Timestamp -Separator '.' -Extension '.bak'
        Copy-Item -LiteralPath $dest -Destination $backup -Force
        Write-Host "[backup] $backup"
    }
    $json = $obj | ConvertTo-Json -Depth 8
    Write-Utf8NoBomFile -Path $dest -Content ($json + "`n")
    if ($existed) {
        $script:CurrentDeployStats.HookStatus = 'shell-guard: updated'
        if ($script:DetailOutput) {
            Write-Host $AntigravityMessages.GuardUpdated
            Write-Host "  command: $command"
        }
    } else {
        $script:CurrentDeployStats.HookStatus = 'shell-guard: added'
        if ($script:DetailOutput) {
            Write-Host $AntigravityMessages.GuardMerged
            Write-Host "  command: $command"
        }
    }
}

function Invoke-TargetPostInstall-antigravity {
    param(
        [string]$RepoRoot = '',
        [Parameter(Mandatory)][string]$GenericDir,
        [string]$TemplateDir = '',
        [Parameter(Mandatory)][string]$HomeDir,
        [string]$ConfigDir = '',
        [Parameter(Mandatory)][string]$Timestamp,
        [switch]$SkipShellGuard
    )
    if ($SkipShellGuard.IsPresent) {
        $script:CurrentDeployStats.HookStatus = 'shell-guard: skipped'
        if ($script:DetailOutput) {
            Write-Host $AntigravityMessages.SkipShellGuard
        }
    } else {
        Install-AntigravityShellGuard -GenericDir $GenericDir -HomeDir $HomeDir -Timestamp $Timestamp
    }
}
