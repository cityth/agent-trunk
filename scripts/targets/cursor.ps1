#Requires -Version 7.0
<#
.SYNOPSIS
    Cursor target adapter for agent-trunk global setup (PowerShell 7).

.DESCRIPTION
    Synchronizes ~/.cursor/skills from templates/generic/skills via the shared entry-level
    overlay engine and ~/.cursor/.agent-trunk-manifest.json, merges beforeShellExecution
    into ~/.cursor/hooks.json, merges secret patterns into Cursor settings.json, and copies
    combined User Rules (templates/generic/rules/{principles.md,roots.md}, frontmatter
    stripped) to the clipboard.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$CursorMessages = @{
    Copied             = 'Copied combined principles.md + roots.md to clipboard.'
    Paste              = 'Paste into Cursor Settings > Rules > User Rules.'
    NoClip             = 'Failed to copy Cursor User Rules to clipboard; copy templates/generic/rules/{principles.md,roots.md} manually into Cursor Settings > Rules > User Rules.'
    IgnoreUnsafe       = 'Cursor settings.json has comments/trailing commas or invalid JSON; skipped auto-merge. Add these patterns manually to Cursor Settings > globalCursorIgnoreList.'
    IgnoreMerged       = 'Added secret patterns to Cursor global ignore: '
    IgnoreUpToDate     = 'Cursor global ignore is up-to-date.'
    Restart            = 'Restart Cursor if global ignore patterns do not take effect immediately.'
    CursorHookMerged   = 'Added Cursor hooks to ~/.cursor/hooks.json.'
    CursorHookUpdated  = 'Updated Cursor hooks in ~/.cursor/hooks.json.'
    CursorHookUpToDate = 'Cursor hooks are up-to-date.'
    CursorHookUnsafe   = '~/.cursor/hooks.json is not valid strict JSON; skipped auto-merge. Add hooks manually using templates/cursor/hooks/hooks.json as reference.'
    SkipShellGuard     = 'Skipped Cursor shell guard setup (configuring Stop hook only).'
    ErrMissingBase     = 'Error: shared rules directory not found: '
}

$CursorUserRulesFiles = @('principles.md', 'roots.md')
$CursorIgnoreSettingKey = 'cursor.general.globalCursorIgnoreList'
$CursorIgnorePatterns = @(
    '**/.env',
    '**/.env.*',
    '!**/.env.example',
    '**/*.pem',
    '**/*.key',
    '**/id_rsa*',
    '**/credentials*.json',
    '**/secrets*.json'
)

$script:CursorIgnoreStat = ''
$script:CursorHooksStat = ''

function Install-CursorShellGuard {
    param(
        [Parameter(Mandatory)][string]$CursorTemplateDir,
        [Parameter(Mandatory)][string]$HomeDir,
        [Parameter(Mandatory)][string]$Timestamp,
        [switch]$SkipShellGuard
    )
    $cursorConfigDir = Join-Path $HomeDir '.cursor'
    $dest = Join-Path $cursorConfigDir 'hooks.json'
    $guard = Join-Path (Join-Path $CursorTemplateDir 'hooks') 'guard-shell.ps1'
    $stopScript = Join-Path (Join-Path $CursorTemplateDir 'hooks') 'stop-backlog.ps1'
    # Explicit pwsh invocation ensures the PowerShell 7 hook scripts run directly.
    $command = 'pwsh -NoProfile -ExecutionPolicy Bypass -File "' + $guard + '"'
    $stopCommand = 'pwsh -NoProfile -ExecutionPolicy Bypass -File "' + $stopScript + '"'
    $includeGuard = -not $SkipShellGuard.IsPresent
    $hLbl = if ($includeGuard) { 'hooks' } else { 'stop-hook' }
    New-Item -ItemType Directory -Path $cursorConfigDir -Force | Out-Null

    $entry = [pscustomobject]@{ command = $command; failClosed = $true }
    $stopEntry = [pscustomobject]@{ command = $stopCommand }
    if (-not (Test-Path -LiteralPath $dest)) {
        $hooksObj = [ordered]@{}
        if ($includeGuard) {
            $hooksObj['beforeShellExecution'] = [object[]]@($entry)
        }
        $hooksObj['stop'] = [object[]]@($stopEntry)
        $fresh = [ordered]@{
            version = 1
            hooks   = $hooksObj
        }
        $json = ($fresh | ConvertTo-Json -Depth 6) -replace "`r`n", "`n"
        Write-Utf8NoBomFile -Path $dest -Content ($json + "`n")
        $script:CursorHooksStat = "${hLbl}: added"
        if ($script:DetailOutput) {
            Write-Host $CursorMessages.CursorHookMerged
            if ($includeGuard) { Write-Host "  command: $command" }
            Write-Host "  stop:    $stopCommand"
        }
        return
    }

    $raw = [System.IO.File]::ReadAllText($dest)
    if (Test-JsoncSyntax $raw) {
        $script:CursorHooksStat = 'hooks: manual'
        Write-Warning $CursorMessages.CursorHookUnsafe
        if ($includeGuard) {
            Write-Host "  command: $command"
            Write-Host '  failClosed: true'
        }
        Write-Host "  stop:    $stopCommand"
        return
    }
    try {
        $obj = if ($raw.Trim()) { ConvertFrom-JsonPreserveStrings $raw } else { [pscustomobject]@{} }
    } catch {
        $script:CursorHooksStat = 'hooks: manual'
        Write-Warning $CursorMessages.CursorHookUnsafe
        if ($includeGuard) {
            Write-Host "  command: $command"
            Write-Host '  failClosed: true'
        }
        Write-Host "  stop:    $stopCommand"
        return
    }
    if (-not ($obj -is [System.Management.Automation.PSCustomObject])) {
        $script:CursorHooksStat = 'hooks: manual'
        Write-Warning $CursorMessages.CursorHookUnsafe
        if ($includeGuard) {
            Write-Host "  command: $command"
            Write-Host '  failClosed: true'
        }
        Write-Host "  stop:    $stopCommand"
        return
    }

    if (-not $obj.PSObject.Properties['hooks'] -or (-not ($obj.hooks -is [System.Management.Automation.PSCustomObject]))) {
        $obj | Add-Member -NotePropertyName hooks -NotePropertyValue ([pscustomobject]@{}) -Force
    }

    $guardChanged = $false
    $stopChanged = $false
    $hadManaged = $false

    if ($includeGuard) {
        $list = @()
        if ($obj.hooks.PSObject.Properties['beforeShellExecution'] -and $obj.hooks.beforeShellExecution) {
            $list = @($obj.hooks.beforeShellExecution)
        }
        $legacyQuotedGuard = "& '" + ($guard -replace "'", "''") + "'"
        $guardPattern = '(?:^|[\\/\s''"])(?:(?:cursor-)?agent-trunk[\\/](?:templates[\\/]cursor[\\/])?hooks[\\/]guard-shell\.ps1)[''"]?\s*$'
        $isGuardEntry = {
            param($h)
            if (-not ($h -and $h.PSObject.Properties['command'] -and ($h.command -is [string]))) {
                return $false
            }
            return ($h.command -ieq $command) -or
                ($h.command -ieq $guard) -or
                ($h.command -ieq $legacyQuotedGuard) -or
                ($h.command -imatch $guardPattern)
        }
        $guards = @($list | Where-Object { & $isGuardEntry $_ })
        if ($guards.Count -gt 0) { $hadManaged = $true }
        if (($guards.Count -eq 1) -and ($guards[0].command -eq $command) -and
            $guards[0].PSObject.Properties['failClosed'] -and ($guards[0].failClosed -eq $true)) {
            $guardChanged = $false
        } else {
            $guardChanged = $true
            $replaced = $false
            $next = @()
            foreach ($hook in $list) {
                if (& $isGuardEntry $hook) {
                    if (-not $replaced) {
                        $hook | Add-Member -NotePropertyName command -NotePropertyValue $command -Force
                        $hook | Add-Member -NotePropertyName failClosed -NotePropertyValue $true -Force
                        $next += $hook
                        $replaced = $true
                    }
                } else {
                    $next += $hook
                }
            }
            if (-not $replaced) {
                $next += $entry
            }
            $obj.hooks | Add-Member -NotePropertyName beforeShellExecution -NotePropertyValue ([object[]]$next) -Force
        }
    }

    $stopList = @()
    if ($obj.hooks.PSObject.Properties['stop'] -and $obj.hooks.stop) {
        $stopList = @($obj.hooks.stop)
    }
    $stopPattern = '(?:^|[\\/\s''"])templates[\\/]cursor[\\/]hooks[\\/]stop-backlog\.ps1[''"]?\s*$'
    $isStopEntry = {
        param($h)
        if (-not ($h -and $h.PSObject.Properties['command'] -and ($h.command -is [string]))) {
            return $false
        }
        return ($h.command -ieq $stopCommand) -or ($h.command -ieq $stopScript) -or ($h.command -imatch $stopPattern)
    }
    $stops = @($stopList | Where-Object { & $isStopEntry $_ })
    if ($stops.Count -gt 0) { $hadManaged = $true }
    if (($stops.Count -eq 1) -and ($stops[0].command -eq $stopCommand)) {
        $stopChanged = $false
    } else {
        $stopChanged = $true
        $sReplaced = $false
        $sNext = @()
        foreach ($hook in $stopList) {
            if (& $isStopEntry $hook) {
                if (-not $sReplaced) {
                    $hook | Add-Member -NotePropertyName command -NotePropertyValue $stopCommand -Force
                    $sNext += $hook
                    $sReplaced = $true
                }
            } else {
                $sNext += $hook
            }
        }
        if (-not $sReplaced) {
            $sNext += $stopEntry
        }
        $obj.hooks | Add-Member -NotePropertyName stop -NotePropertyValue ([object[]]$sNext) -Force
    }

    $versionChanged = $false
    if (-not $obj.PSObject.Properties['version'] -or -not $obj.version) {
        $obj | Add-Member -NotePropertyName version -NotePropertyValue 1 -Force
        $versionChanged = $true
    }

    if ((-not $guardChanged) -and (-not $stopChanged) -and (-not $versionChanged)) {
        $script:CursorHooksStat = "${hLbl}: up-to-date"
        if ($script:DetailOutput) {
            Write-Host $CursorMessages.CursorHookUpToDate
        }
        return
    }

    if ($raw.Trim().Length -gt 0) {
        $backup = New-BackupPath -BasePath $dest -Timestamp $Timestamp -Separator '.' -Extension '.bak'
        Copy-Item -LiteralPath $dest -Destination $backup -Force
        Write-Host "[backup] $backup"
    }
    $json = ($obj | ConvertTo-Json -Depth 8) -replace "`r`n", "`n"
    Write-Utf8NoBomFile -Path $dest -Content ($json + "`n")
    if ($hadManaged) {
        $script:CursorHooksStat = "${hLbl}: updated"
        if ($script:DetailOutput) { Write-Host $CursorMessages.CursorHookUpdated }
    } else {
        $script:CursorHooksStat = "${hLbl}: added"
        if ($script:DetailOutput) { Write-Host $CursorMessages.CursorHookMerged }
    }
    if ($script:DetailOutput) {
        if ($includeGuard) { Write-Host "  command: $command" }
        Write-Host "  stop:    $stopCommand"
    }
}

function Get-CursorSettingsPath([string]$HomeDir) {
    if ($env:OS -eq 'Windows_NT') {
        if ([string]::IsNullOrWhiteSpace($env:APPDATA)) { return '' }
        return Join-Path (Join-Path (Join-Path $env:APPDATA 'Cursor') 'User') 'settings.json'
    }
    if ($IsMacOS) {
        return Join-Path (Join-Path (Join-Path (Join-Path (Join-Path $HomeDir 'Library') 'Application Support') 'Cursor') 'User') 'settings.json'
    }
    $xdg = if (-not [string]::IsNullOrWhiteSpace($env:XDG_CONFIG_HOME)) { $env:XDG_CONFIG_HOME } else { Join-Path $HomeDir '.config' }
    return Join-Path (Join-Path (Join-Path $xdg 'Cursor') 'User') 'settings.json'
}

function Write-CursorIgnoreManualHint {
    $script:CursorIgnoreStat = 'ignore: manual'
    Write-Warning $CursorMessages.IgnoreUnsafe
    Write-Host "  `"$CursorIgnoreSettingKey`": ["
    Write-Host (($CursorIgnorePatterns | ForEach-Object { "    `"$_`"" }) -join ",`n")
    Write-Host '  ]'
}

function Merge-CursorGlobalIgnore {
    param(
        [Parameter(Mandatory)][string]$HomeDir,
        [Parameter(Mandatory)][string]$Timestamp
    )
    $settingsPath = Get-CursorSettingsPath -HomeDir $HomeDir
    if (-not $settingsPath) {
        $script:CursorIgnoreStat = 'ignore: skipped'
        return
    }
    $settingsDir = Split-Path -Parent $settingsPath
    if (-not (Test-Path -LiteralPath $settingsDir)) {
        New-Item -ItemType Directory -Path $settingsDir -Force | Out-Null
    }

    $settings = New-Object PSObject
    $exists = Test-Path -LiteralPath $settingsPath
    if ($exists) {
        $raw = [System.IO.File]::ReadAllText($settingsPath)
        if ($raw.Trim()) {
            if (Test-JsoncSyntax $raw) { Write-CursorIgnoreManualHint; return }
            try {
                $settings = ConvertFrom-JsonPreserveStrings $raw
            } catch {
                Write-CursorIgnoreManualHint
                return
            }
            if ($settings -isnot [System.Management.Automation.PSCustomObject]) {
                Write-CursorIgnoreManualHint
                return
            }
        }
    }

    $current = @()
    if ($settings.PSObject.Properties[$CursorIgnoreSettingKey]) {
        $current = @($settings.$CursorIgnoreSettingKey | Where-Object { $null -ne $_ })
    }
    $toAdd = @($CursorIgnorePatterns | Where-Object { $current -cnotcontains $_ })
    if ($toAdd.Count -eq 0) {
        $script:CursorIgnoreStat = 'ignore: up-to-date'
        if ($script:DetailOutput) {
            Write-Host $CursorMessages.IgnoreUpToDate
        }
        return
    }

    if ($exists) {
        $backup = New-BackupPath -BasePath $settingsPath -Timestamp $Timestamp -Separator '.' -Extension '.bak'
        Copy-Item -LiteralPath $settingsPath -Destination $backup -Force
        Write-Host "[backup] $backup"
    }

    $merged = [object[]]($current + $toAdd)
    if ($settings.PSObject.Properties[$CursorIgnoreSettingKey]) {
        $settings.$CursorIgnoreSettingKey = $merged
    } else {
        $settings | Add-Member -NotePropertyName $CursorIgnoreSettingKey -NotePropertyValue $merged
    }

    $json = ConvertTo-Json -InputObject $settings -Depth 100
    Write-Utf8NoBomFile -Path $settingsPath -Content ($json + "`n")
    $script:CursorIgnoreStat = 'ignore: added'
    $script:NextCursorIgnoreUpdated = $true
    if ($script:DetailOutput) {
        Write-Host ($CursorMessages.IgnoreMerged + ($toAdd -join ', '))
        Write-Host $CursorMessages.Restart
    }
}

function Get-CursorRulesBody([string]$Path) {
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    $raw = $raw -replace "`r`n", "`n"
    # Strip YAML front matter; User Rules only needs the rule body.
    $raw = [regex]::Replace($raw, '\A---\n.*?\n---\n+', '', [System.Text.RegularExpressions.RegexOptions]::Singleline)
    return $raw.Trim()
}

# User Rules = common principles + Engineering Roots, joined by a Markdown rule.
function Get-CursorUserRulesText([string]$GenericDir) {
    $parts = foreach ($name in $CursorUserRulesFiles) {
        Get-CursorRulesBody (Join-Path (Join-Path $GenericDir 'rules') $name)
    }
    return ($parts -join "`n`n---`n`n") + "`n"
}

function Copy-CursorUserRules([string]$GenericDir) {
    try {
        Set-Clipboard -Value (Get-CursorUserRulesText -GenericDir $GenericDir)
        $script:NextCursorClipboardOk = $true
        if ($script:DetailOutput) {
            Write-Host $CursorMessages.Copied
            Write-Host $CursorMessages.Paste
        }
        return 'clipboard: copied'
    } catch {
        $script:NextCursorClipboardOk = $false
        Write-Warning $CursorMessages.NoClip
        return 'clipboard: manual'
    }
}

function Invoke-TargetPostInstall-cursor {
    param(
        [string]$RepoRoot = '',
        [Parameter(Mandatory)][string]$GenericDir,
        [Parameter(Mandatory)][string]$TemplateDir,
        [Parameter(Mandatory)][string]$HomeDir,
        [string]$ConfigDir = '',
        [Parameter(Mandatory)][string]$Timestamp,
        [switch]$SkipShellGuard
    )
    $genericRules = Join-Path $GenericDir 'rules'
    if (-not (Test-Path -LiteralPath $genericRules -PathType Container)) {
        [Console]::Error.WriteLine($CursorMessages.ErrMissingBase + $genericRules)
        exit 1
    }

    $script:NextCursorSelected = $true
    $script:CursorIgnoreStat = ''
    $script:CursorHooksStat = ''
    Merge-CursorGlobalIgnore -HomeDir $HomeDir -Timestamp $Timestamp

    if ($SkipShellGuard.IsPresent -and $script:DetailOutput) {
        Write-Host $CursorMessages.SkipShellGuard
    }
    Install-CursorShellGuard `
        -CursorTemplateDir $TemplateDir `
        -HomeDir $HomeDir `
        -Timestamp $Timestamp `
        -SkipShellGuard:$SkipShellGuard.IsPresent

    $clipStat = Copy-CursorUserRules -GenericDir $GenericDir
    $script:CurrentDeployStats.HookStatus = "$($script:CursorHooksStat), $($script:CursorIgnoreStat), $clipStat"
}
