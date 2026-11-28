#Requires -Version 7.0
<#
.SYNOPSIS
    Claude Code target adapter for agent-trunk global setup (PowerShell 7).

.DESCRIPTION
    Synchronizes ~/.claude/CLAUDE.md via Sync-OverlayManagedRulesFile (preserving existing user
    content with .bak backup on first append), synchronizes ~/.claude/skills/* via the shared
    overlay engine with ~/.claude/.agent-trunk-manifest.json, and merges PreToolUse (Bash) +
    Stop (backlog threshold) hooks into ~/.claude/settings.json.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ClaudeMessages = @{
    HookMerged      = 'Added Claude Code hooks to ~/.claude/settings.json.'
    HookUpdated     = 'Updated Claude Code hooks in ~/.claude/settings.json.'
    HookUpToDate    = 'Claude Code hooks are up-to-date.'
    HookUnsafe      = '~/.claude/settings.json is not valid strict JSON; skipped auto-merge. Add hooks.PreToolUse / hooks.Stop manually using templates/claude/hooks/settings.json as reference.'
}

function ConvertTo-CanonicalJsonString($Value) {
    if ($null -eq $Value) { return 'null' }
    if ($Value -is [bool]) { return $(if ($Value) { 'true' } else { 'false' }) }
    if ($Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [decimal]) {
        return [System.Convert]::ToString($Value, [System.Globalization.CultureInfo]::InvariantCulture)
    }
    if ($Value -is [string]) { return ($Value | ConvertTo-Json -Compress) }
    if ($Value -is [System.Collections.IDictionary]) {
        $keys = @($Value.Keys | Sort-Object)
        $parts = foreach ($k in $keys) {
            (([string]$k | ConvertTo-Json -Compress) + ':' + (ConvertTo-CanonicalJsonString $Value[$k]))
        }
        return '{' + ($parts -join ',') + '}'
    }
    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $props = @($Value.PSObject.Properties | Sort-Object -Property Name)
        $parts = foreach ($p in $props) {
            (($p.Name | ConvertTo-Json -Compress) + ':' + (ConvertTo-CanonicalJsonString $p.Value))
        }
        return '{' + ($parts -join ',') + '}'
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        $items = foreach ($item in $Value) { ConvertTo-CanonicalJsonString $item }
        return '[' + ($items -join ',') + ']'
    }
    return ([string]$Value | ConvertTo-Json -Compress)
}

function Install-ClaudeHooks {
    param(
        [Parameter(Mandatory)][string]$ClaudeTemplateDir,
        [Parameter(Mandatory)][string]$HomeDir,
        [Parameter(Mandatory)][string]$Timestamp,
        [switch]$SkipShellGuard
    )
    $claudeConfigDir = Join-Path $HomeDir '.claude'
    $dest = Join-Path $claudeConfigDir 'settings.json'
    $guardScript = Join-Path (Join-Path $ClaudeTemplateDir 'hooks') 'guard-shell.ps1'
    $stopScript = Join-Path (Join-Path $ClaudeTemplateDir 'hooks') 'stop-backlog.ps1'
    $guardCmd = 'pwsh -NoProfile -ExecutionPolicy Bypass -File "' + $guardScript + '"'
    $stopCmd = 'pwsh -NoProfile -ExecutionPolicy Bypass -File "' + $stopScript + '"'
    $includeGuard = -not $SkipShellGuard.IsPresent
    $hookLabel = if ($includeGuard) { 'hooks' } else { 'stop-hook' }

    New-Item -ItemType Directory -Path $claudeConfigDir -Force | Out-Null

    $raw = ''
    $fileExists = Test-Path -LiteralPath $dest -PathType Leaf
    if ($fileExists) {
        $raw = [System.IO.File]::ReadAllText($dest, [System.Text.Encoding]::UTF8)
        if (Test-JsoncSyntax $raw) {
            $script:CurrentDeployStats.HookStatus = 'hooks: manual'
            Write-Warning $ClaudeMessages.HookUnsafe
            if ($includeGuard) { Write-Host "  PreToolUse (Bash): $guardCmd" }
            Write-Host "  Stop: $stopCmd"
            return
        }
        try {
            $obj = if ($raw.Trim()) { ConvertFrom-JsonPreserveStrings $raw } else { [pscustomobject]@{} }
        } catch {
            $script:CurrentDeployStats.HookStatus = 'hooks: manual'
            Write-Warning $ClaudeMessages.HookUnsafe
            if ($includeGuard) { Write-Host "  PreToolUse (Bash): $guardCmd" }
            Write-Host "  Stop: $stopCmd"
            return
        }
        if (-not ($obj -is [System.Management.Automation.PSCustomObject])) {
            $script:CurrentDeployStats.HookStatus = 'hooks: manual'
            Write-Warning $ClaudeMessages.HookUnsafe
            if ($includeGuard) { Write-Host "  PreToolUse (Bash): $guardCmd" }
            Write-Host "  Stop: $stopCmd"
            return
        }
    } else {
        $obj = [pscustomobject]@{}
    }

    $origSnapshot = ConvertTo-CanonicalJsonString $obj
    $hadAnyManaged = $false

    if (-not $obj.PSObject.Properties['hooks'] -or (-not ($obj.hooks -is [System.Management.Automation.PSCustomObject]))) {
        $obj | Add-Member -NotePropertyName hooks -NotePropertyValue ([pscustomobject]@{}) -Force
    }

    $guardPattern = '(?:^|[\\/\s''"])templates[\\/]claude[\\/]hooks[\\/]guard-shell\.ps1[''"]?\s*$'
    $stopPattern = '(?:^|[\\/\s''"])templates[\\/]claude[\\/]hooks[\\/]stop-backlog\.ps1[''"]?\s*$'

    $upsertGroup = {
        param([object[]]$Groups, [string]$DesiredMatcher, [string]$TargetCmd, [string]$ScriptPath, [string]$Pattern, [int]$TimeoutVal)
        $desiredHook = [pscustomobject]@{ type = 'command'; command = $TargetCmd; timeout = $TimeoutVal }
        $outGroups = New-Object System.Collections.Generic.List[object]
        $placed = $false
        if ($null -ne $Groups) {
            foreach ($grp in @($Groups)) {
                if ($null -eq $grp) {
                    continue
                }
                if (-not ($grp -is [System.Management.Automation.PSCustomObject]) -or
                    (-not $grp.PSObject.Properties['hooks']) -or
                    ($null -eq $grp.hooks)) {
                    $outGroups.Add($grp)
                    continue
                }
                $kept = New-Object System.Collections.Generic.List[object]
                $matched = $false
                foreach ($h in @($grp.hooks)) {
                    $isMatch = $false
                    if (($h -is [System.Management.Automation.PSCustomObject]) -and
                        $h.PSObject.Properties['command'] -and ($h.command -is [string])) {
                        if (($h.command -ieq $TargetCmd) -or ($h.command -ieq $ScriptPath) -or ($h.command -imatch $Pattern)) {
                            $isMatch = $true
                        }
                    }
                    if ($isMatch) {
                        $script:claudeManagedMatched = $true
                        $matched = $true
                    } else {
                        $kept.Add($h)
                    }
                }
                if ($matched) {
                    $matcherMatches = [string]::IsNullOrEmpty($DesiredMatcher) -or
                        ($grp.PSObject.Properties['matcher'] -and ($grp.matcher -ceq $DesiredMatcher))
                    if ((-not $placed) -and $matcherMatches) {
                        $kept.Add($desiredHook)
                        $grp | Add-Member -NotePropertyName hooks -NotePropertyValue ([object[]]$kept.ToArray()) -Force
                        $outGroups.Add($grp)
                        $placed = $true
                    } elseif ($kept.Count -gt 0) {
                        $grp | Add-Member -NotePropertyName hooks -NotePropertyValue ([object[]]$kept.ToArray()) -Force
                        $outGroups.Add($grp)
                    }
                } else {
                    $outGroups.Add($grp)
                }
            }
        }
        if (-not $placed) {
            if ([string]::IsNullOrEmpty($DesiredMatcher)) {
                $outGroups.Add([pscustomobject]@{ hooks = [object[]]@($desiredHook) })
            } else {
                $outGroups.Add([pscustomobject]@{ matcher = $DesiredMatcher; hooks = [object[]]@($desiredHook) })
            }
        }
        return ,([object[]]$outGroups.ToArray())
    }

    $script:claudeManagedMatched = $false
    if ($includeGuard) {
        $preList = @()
        if ($obj.hooks.PSObject.Properties['PreToolUse'] -and $obj.hooks.PreToolUse) {
            $preList = @($obj.hooks.PreToolUse)
        }
        $newPre = & $upsertGroup $preList 'Bash' $guardCmd $guardScript $guardPattern 10
        $obj.hooks | Add-Member -NotePropertyName PreToolUse -NotePropertyValue $newPre -Force
    }

    $stopList = @()
    if ($obj.hooks.PSObject.Properties['Stop'] -and $obj.hooks.Stop) {
        $stopList = @($obj.hooks.Stop)
    }
    $newStop = & $upsertGroup $stopList '' $stopCmd $stopScript $stopPattern 5
    $obj.hooks | Add-Member -NotePropertyName Stop -NotePropertyValue $newStop -Force
    $hadAnyManaged = $script:claudeManagedMatched

    $newSnapshot = ConvertTo-CanonicalJsonString $obj
    if ($fileExists -and ($newSnapshot -ceq $origSnapshot)) {
        $script:CurrentDeployStats.HookStatus = "${hookLabel}: up-to-date"
        if ($script:DetailOutput) {
            Write-Host $ClaudeMessages.HookUpToDate
        }
        return
    }

    if ($fileExists -and $raw.Trim().Length -gt 0) {
        $backup = New-BackupPath -BasePath $dest -Timestamp $Timestamp -Separator '.' -Extension '.bak'
        Copy-Item -LiteralPath $dest -Destination $backup -Force
        Write-Host "[backup] $backup"
    }

    $json = ($obj | ConvertTo-Json -Depth 10) -replace "`r`n", "`n"
    Write-Utf8NoBomFile -Path $dest -Content ($json + "`n")
    if ($hadAnyManaged) {
        $script:CurrentDeployStats.HookStatus = "${hookLabel}: updated"
        if ($script:DetailOutput) { Write-Host $ClaudeMessages.HookUpdated }
    } else {
        $script:CurrentDeployStats.HookStatus = "${hookLabel}: added"
        if ($script:DetailOutput) { Write-Host $ClaudeMessages.HookMerged }
    }
    if ($script:DetailOutput) {
        if ($includeGuard) {
            Write-Host "  PreToolUse (Bash): $guardCmd"
        } else {
            Write-Host '  PreToolUse (Bash): (skipped: -SkipShellGuard)'
        }
        Write-Host "  Stop (backlog):    $stopCmd"
    }
}

function Invoke-TargetPostInstall-claude {
    param(
        [string]$RepoRoot = '',
        [string]$GenericDir = '',
        [Parameter(Mandatory)][string]$TemplateDir,
        [Parameter(Mandatory)][string]$HomeDir,
        [string]$ConfigDir = '',
        [Parameter(Mandatory)][string]$Timestamp,
        [switch]$SkipShellGuard
    )
    Install-ClaudeHooks `
        -ClaudeTemplateDir $TemplateDir `
        -HomeDir $HomeDir `
        -Timestamp $Timestamp `
        -SkipShellGuard:$SkipShellGuard.IsPresent
}
