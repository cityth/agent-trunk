#Requires -Version 7.0
<#
.SYNOPSIS
    Unified PowerShell 7 installer for agent-trunk global assets driven by scripts/targets/targets.tsv.

.DESCRIPTION
    Configures global agent-trunk assets via shared entry-level overlay linking and manifests,
    keeps always-on target rules 100% model-agnostic (principles.md, model-routing.md, roots.md,
    and optional response-language.md), persists optional cross-vendor Sealed Audit model ID
    (auditModel) in ~/.agent-trunk/config.json, installs per-target shell guards and zero-token
    backlog Stop hooks, and configures the shared Gitleaks global Git pre-commit hook (24 safe
    local hook forwarders).

    In an interactive terminal without -Target and -NoPrompt, launches an interactive 2-step wizard
    (target and response language).
    In non-interactive mode (or with -NoPrompt), defaults to -Target antigravity and -Lang auto.

    Use setup.ps1 to install AGENTS.md / AUDIT.md into individual project roots (then run the `till-repo` skill).

.PARAMETER Target
    Target editor(s)/CLI(s) declared in scripts/targets/targets.tsv (antigravity, cursor, claude,
    codex, opencode, copilot, gemini, qwen, kimi, kiro, or all; supports array or comma-separated string).
    Defaults to antigravity in non-interactive mode.

.PARAMETER Lang
    Response language override rule for managed-rules targets: auto (default; removes response-language.md),
    en, or ja (generates lightweight response-language.md rule).

.PARAMETER AuditModel
    Optional cross-vendor Sealed Audit model ID persisted in ~/.agent-trunk/config.json (auto / host-default
    resets to empty = host-auto cross-vendor preferred).
    Precedence: -AuditModel > AGENT_TRUNK_AUDIT_MODEL > config.json > empty (host-auto).

.PARAMETER BacklogThreshold
    Pending entry threshold (>= 1 integer) for the zero-token Stop hook monitoring evolution/backlog.md.
    Precedence: -BacklogThreshold > AGENT_TRUNK_BACKLOG_THRESHOLD > config.json > 3.

.PARAMETER BacklogAutoTrigger
    Stop hook action when backlog count >= threshold: notify (default, zero-token reminder) or evolve (opt-in post-process trigger).
    Precedence: -BacklogAutoTrigger > AGENT_TRUNK_BACKLOG_AUTO_TRIGGER > config.json > notify.

.PARAMETER ExtraDir
    One or more private overlay directories merged on top of templates in order (last wins).
    Falls back to AGENT_TRUNK_EXTRA_DIR when omitted.

.PARAMETER AlsoLinkSkills
    Additional real directory (e.g. ~/.agents/skills) where Antigravity skills are also linked entry-by-entry.

.PARAMETER ForceGitHook
    Replace an existing different global git core.hooksPath or custom pre-commit hook (backing up custom pre-commit).

.PARAMETER SkipShellGuard
    Skip merging shell guard hooks (PreToolUse / beforeShellExecution) into target hook config files.

.PARAMETER SkipGitHook
    Skip configuring the global Gitleaks pre-commit hook.

.PARAMETER Detail
    Print per-entry link/copy paths during deployment.

.PARAMETER NoPrompt
    Run non-interactively using defaults when -Target is omitted.

.PARAMETER Help
    Display usage information and exit.

.EXAMPLE
    pwsh -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
    pwsh -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Target codex,opencode,claude -NoPrompt
    pwsh -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Target claude -Lang ja -BacklogThreshold 5 -NoPrompt
    pwsh -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Target antigravity -ExtraDir C:\path\to\private -NoPrompt
#>
[CmdletBinding()]
param(
    [string[]]$Target = @(),
    [string]$Lang = '',
    [string]$AuditModel = '',
    [string]$BacklogThreshold = '',
    [string]$BacklogAutoTrigger = '',
    [string[]]$ExtraDir = @(),
    [string]$AlsoLinkSkills = '',
    [switch]$ForceGitHook,
    [switch]$SkipShellGuard,
    [switch]$SkipGitHook,
    [switch]$Detail,
    [switch]$NoPrompt,
    [switch]$Help
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = $PSScriptRoot
if (-not $RepoRoot) { $RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path }
$RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).ProviderPath

. (Join-Path (Join-Path (Join-Path $RepoRoot 'scripts') 'lib') 'common.ps1')

Initialize-Utf8Console
Initialize-UiStyle
$script:DetailOutput = $Detail.IsPresent

$TargetCatalogPath = Get-TargetCatalogPath -RepoRoot $RepoRoot
$CatalogTargetIds = Get-TargetIds -CatalogPath $TargetCatalogPath
$DefaultTargetId = Get-DefaultTargetId -CatalogPath $TargetCatalogPath
$TargetListSlash = ($CatalogTargetIds -join ' / ') + ' / all'
$TargetListComma = ($CatalogTargetIds -join ', ') + ', all'
$TargetListPipe = ($CatalogTargetIds -join '|') + '|all'

$InstallMessages = @{
    SkipGitHook   = 'Skipped global Gitleaks pre-commit hook (-SkipGitHook).'
    ErrInvalidTgt = "Error: invalid -Target value (expected: $TargetListSlash): "
}

function Show-Usage {
    Write-Host 'Usage:'
    Write-Host "  pwsh -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 [-Target $TargetListPipe] [-Lang auto|en|ja] [-AuditModel <model|auto>] [-BacklogThreshold <N>] [-BacklogAutoTrigger notify|evolve] [-ExtraDir `"<dir1>;<dir2>`"] [-AlsoLinkSkills `"<dir>`"] [-ForceGitHook] [-SkipShellGuard] [-SkipGitHook] [-Detail] [-NoPrompt]"
    Write-Host ''
    Write-Host 'Options:'
    Write-Host "  -Target              Target(s) to configure: $TargetListComma (comma-separated or array; default: $DefaultTargetId)"
    Write-Host '  -Lang                Response language override rule: auto (default; prunes response-language.md), en, ja'
    Write-Host '  -AuditModel          Optional cross-vendor Sealed Audit model ID (auto / host-default resets to host-auto)'
    Write-Host '  -BacklogThreshold    Pending entry threshold (>= 1 integer) for zero-token Stop hook (default: 3)'
    Write-Host '  -BacklogAutoTrigger  Stop hook trigger mode: notify (default, zero-token reminder) or evolve (opt-in post-process)'
    Write-Host '  -ExtraDir            Private overlay directory path(s) merged on top of templates (last wins)'
    Write-Host '  -AlsoLinkSkills      Additional real directory where skills are also linked entry-by-entry (for targets with supports_also_skills=1)'
    Write-Host '  -ForceGitHook        Overwrite an existing different global git core.hooksPath or custom pre-commit'
    Write-Host '  -SkipShellGuard      Skip shell guard hook (PreToolUse / beforeShellExecution) configuration'
    Write-Host '  -SkipGitHook         Skip global Gitleaks pre-commit hook configuration'
    Write-Host '  -Detail              Print per-entry link/copy paths during deployment'
    Write-Host '  -NoPrompt            Disable interactive prompts and use defaults'
    Write-Host '  -Help                Show this help message'
    Write-Host ''
    Write-Host 'Environment:'
    Write-Host '  AGENT_TRUNK_HOME                  Common home directory override (default: ~/.agent-trunk; absolute path required)'
    Write-Host '  AGENT_TRUNK_EXTRA_DIR             Fallback overlay path(s) when -ExtraDir is not passed'
    Write-Host '  AGENT_TRUNK_AUDIT_MODEL           Fallback cross-vendor Sealed Audit model ID when -AuditModel is not passed (auto = host-auto)'
    Write-Host '  AGENT_TRUNK_BACKLOG_THRESHOLD     Fallback Stop hook threshold when -BacklogThreshold is not passed (>= 1; default: 3)'
    Write-Host '  AGENT_TRUNK_BACKLOG_AUTO_TRIGGER  Fallback Stop hook mode when -BacklogAutoTrigger is not passed (notify | evolve)'
}

if ($Help.IsPresent) {
    Show-Usage
    exit 0
}

function Format-WizardTargetCell {
    param(
        [int]$Num,
        [string]$DisplayName,
        [string]$Status,
        [bool]$IsDefault,
        [bool]$PadRight
    )
    $badgePlain = ''
    $badgeColored = ''
    if ($Status -ceq 'synced') {
        $badgePlain = '[synced]'
        $badgeColored = "$($script:Ui.Green)[synced]$($script:Ui.Reset)"
    } elseif ($Status -ceq 'detected') {
        $badgePlain = '[detected]'
        $badgeColored = "$($script:Ui.Yellow)[detected]$($script:Ui.Reset)"
    } elseif ($IsDefault) {
        $badgePlain = '[default]'
        $badgeColored = "$($script:Ui.Dim)[default]$($script:Ui.Reset)"
    }

    $numStr = ('{0,2})' -f $Num)
    if ($PadRight) {
        $padLen = [Math]::Max(0, 10 - $badgePlain.Length)
        $bpad = ' ' * $padLen
        $dispPad = $DisplayName.PadRight(18)
        if ($script:UiRich) {
            return "$($script:Ui.Bold)$numStr$($script:Ui.Reset) $dispPad $badgeColored$bpad"
        }
        return "$numStr $dispPad $badgePlain$bpad"
    }

    if ($badgePlain.Length -gt 0) {
        $dispPad = $DisplayName.PadRight(18)
        if ($script:UiRich) {
            return "$($script:Ui.Bold)$numStr$($script:Ui.Reset) $dispPad $badgeColored"
        }
        return "$numStr $dispPad $badgePlain"
    }
    if ($script:UiRich) {
        return "$($script:Ui.Bold)$numStr$($script:Ui.Reset) $DisplayName"
    }
    return "$numStr $DisplayName"
}

function Resolve-TargetSelection {
    param(
        [string[]]$RawTargets = @(),
        [bool]$AllowNumbers = $false,
        [string[]]$DetectedIds = @(),
        [switch]$SoftError
    )
    $fail = {
        param([string]$Msg)
        Write-UiError $Msg
        if ($SoftError) { return $null }
        exit 1
    }

    $tokens = New-Object System.Collections.Generic.List[string]
    foreach ($entry in @($RawTargets)) {
        if ([string]::IsNullOrWhiteSpace($entry)) {
            return (& $fail ($InstallMessages.ErrInvalidTgt + '(empty)').Replace('Error: ', ''))
        }
        foreach ($part in ($entry -split '[,;]')) {
            $trimmed = $part.Trim().ToLowerInvariant()
            if ($trimmed) {
                $tokens.Add($trimmed)
            } else {
                return (& $fail "empty target entry in: $entry")
            }
        }
    }
    if ($tokens.Count -eq 0) {
        return (& $fail ($InstallMessages.ErrInvalidTgt + '(empty)').Replace('Error: ', ''))
    }

    $wanted = @{}
    $totalTargets = $CatalogTargetIds.Count
    $allNum = $totalTargets + 1
    foreach ($tok in $tokens) {
        if ($tok -ceq 'all') {
            foreach ($cid in $CatalogTargetIds) { $wanted[$cid] = $true }
            continue
        }
        if ($CatalogTargetIds -ccontains $tok) {
            $wanted[$tok] = $true
            continue
        }
        if ($AllowNumbers) {
            if ($tok -ceq 'a') {
                foreach ($cid in $CatalogTargetIds) { $wanted[$cid] = $true }
                continue
            }
            if (($tok -ceq 'd') -or ($tok -ceq 'detected')) {
                if (@($DetectedIds).Count -eq 0) {
                    return (& $fail "no local targets were detected; choose numbers (1-$totalTargets), target names, or 'a' for all.")
                }
                foreach ($did in @($DetectedIds)) { $wanted[$did] = $true }
                continue
            }
            if ($tok -cmatch '^([0-9]+)-([0-9]+)$') {
                $loStr = $Matches[1].TrimStart('0')
                $hiStr = $Matches[2].TrimStart('0')
                [int]$lo = 0
                [int]$hi = 0
                if (($loStr.Length -ge 1) -and ($loStr.Length -le 9) -and
                    ($hiStr.Length -ge 1) -and ($hiStr.Length -le 9) -and
                    [int]::TryParse($loStr, [ref]$lo) -and
                    [int]::TryParse($hiStr, [ref]$hi) -and
                    ($lo -ge 1) -and ($hi -le $totalTargets) -and ($lo -le $hi)) {
                    for ($ri = $lo; $ri -le $hi; $ri++) {
                        $wanted[$CatalogTargetIds[$ri - 1]] = $true
                    }
                    continue
                }
            } elseif ($tok -cmatch '^[0-9]+$') {
                $numStr = $tok.TrimStart('0')
                [int]$num = 0
                if (($numStr.Length -ge 1) -and ($numStr.Length -le 9) -and [int]::TryParse($numStr, [ref]$num)) {
                    if (($num -ge 1) -and ($num -le $totalTargets)) {
                        $wanted[$CatalogTargetIds[$num - 1]] = $true
                        continue
                    }
                    if ($num -eq $allNum) {
                        foreach ($cid in $CatalogTargetIds) { $wanted[$cid] = $true }
                        continue
                    }
                }
            }
            return (& $fail "unknown target selection: '$tok' (use 1-$totalTargets, ranges like 1-3, target names, 'd' for detected, or 'a' for all)")
        }
        return (& $fail "unknown target: '$tok' (expected: $TargetListSlash)")
    }

    $selected = New-Object System.Collections.Generic.List[string]
    foreach ($cid in $CatalogTargetIds) {
        if ($wanted.ContainsKey($cid)) { $selected.Add($cid) }
    }
    return ,([string[]]$selected.ToArray())
}

function Resolve-InteractiveLang {
    param(
        [string]$RawChoice,
        [string]$DefaultLang = 'auto',
        [switch]$SoftError
    )
    if ([string]::IsNullOrWhiteSpace($RawChoice)) { return $DefaultLang }
    $norm = $RawChoice.Trim().ToLowerInvariant()
    switch ($norm) {
        '1'    { return 'auto' }
        'auto' { return 'auto' }
        '2'    { return 'en' }
        'en'   { return 'en' }
        '3'    { return 'ja' }
        'ja'   { return 'ja' }
        default {
            [Console]::Error.WriteLine($CommonMessages.ErrInvalidLang + $RawChoice)
            if ($SoftError) { return $null }
            exit 1
        }
    }
}

$HomeDir = Get-HomeDirectory
$Timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$GenericDir = Join-Path (Join-Path $RepoRoot 'templates') 'generic'

$LangExplicit = $PSBoundParameters.ContainsKey('Lang')
$AuditModelExplicit = $PSBoundParameters.ContainsKey('AuditModel')
$BacklogThresholdExplicit = $PSBoundParameters.ContainsKey('BacklogThreshold')
$BacklogAutoTriggerExplicit = $PSBoundParameters.ContainsKey('BacklogAutoTrigger')
$ResponseLang = if ($LangExplicit) { Resolve-ResponseLang -RawLang $Lang } else { 'auto' }
$AgentTrunkHomeDir = Get-AgentTrunkHome -HomeDir $HomeDir -RepoRoot $RepoRoot
$SavedTrunkConfig = Get-TrunkConfig -AgentTrunkHome $AgentTrunkHomeDir
$ResolvedAuditModel = Resolve-AuditModel `
    -RawValue $AuditModel `
    -Explicit $AuditModelExplicit `
    -SavedAuditModel $SavedTrunkConfig.AuditModel
$ResolvedBacklogThreshold = Resolve-BacklogThreshold `
    -RawValue $BacklogThreshold `
    -Explicit $BacklogThresholdExplicit `
    -SavedBacklogThreshold $SavedTrunkConfig.BacklogThreshold
$ResolvedBacklogAutoTrigger = Resolve-BacklogAutoTrigger `
    -RawValue $BacklogAutoTrigger `
    -Explicit $BacklogAutoTriggerExplicit `
    -SavedBacklogAutoTrigger $SavedTrunkConfig.BacklogAutoTrigger

$InteractiveWizardRan = $false
$SelectedTargets = @()

if ($PSBoundParameters.ContainsKey('Target')) {
    $SelectedTargets = Resolve-TargetSelection -RawTargets $Target -AllowNumbers $false
} elseif ((Test-IsInteractive) -and (-not $NoPrompt.IsPresent)) {
    $InteractiveWizardRan = $true
    $shortHome = Format-ShortPath -Path $AgentTrunkHomeDir -HomeDir $HomeDir
    Write-UiBanner `
        -CommonHome $shortHome `
        -BacklogThreshold $ResolvedBacklogThreshold `
        -BacklogAutoTrigger $ResolvedBacklogAutoTrigger
    Write-Host ''

    # Step 1: Targets (compact 2-column grid driven by targets.tsv)
    Write-UiStepHeader -Current 1 -Total 2 -Title 'Select Targets' -Hint '(comma/range e.g. 1,3 or 1-3; Enter=1)'
    $targetSpecs = Read-TargetCatalog -CatalogPath $TargetCatalogPath
    $wizStatuses = New-Object System.Collections.Generic.List[string]
    $detectedIds = New-Object System.Collections.Generic.List[string]
    foreach ($ts in $targetSpecs) {
        $st = Get-TargetInstallStatus -TargetId $ts.Id -HomeDir $HomeDir -CatalogPath $TargetCatalogPath
        $wizStatuses.Add($st)
        if (($st -ceq 'synced') -or ($st -ceq 'detected')) {
            $detectedIds.Add($ts.Id)
        }
    }

    $totalT = $targetSpecs.Count
    $half = [int][Math]::Ceiling($totalT / 2.0)
    for ($row = 0; $row -lt $half; $row++) {
        $rIdx = $row + $half
        if ($rIdx -lt $totalT) {
            $leftCell = Format-WizardTargetCell -Num ($row + 1) -DisplayName $targetSpecs[$row].DisplayName -Status $wizStatuses[$row] -IsDefault ($row -eq 0) -PadRight $true
            $rightCell = Format-WizardTargetCell -Num ($rIdx + 1) -DisplayName $targetSpecs[$rIdx].DisplayName -Status $wizStatuses[$rIdx] -IsDefault $false -PadRight $false
            Write-Host "  $leftCell  $rightCell"
        } else {
            $leftCell = Format-WizardTargetCell -Num ($row + 1) -DisplayName $targetSpecs[$row].DisplayName -Status $wizStatuses[$row] -IsDefault ($row -eq 0) -PadRight $false
            Write-Host "  $leftCell"
        }
    }

    $div = $script:Ui.HLine * 68
    if ($script:UiRich) {
        Write-Host "  $($script:Ui.Dim)$div$($script:Ui.Reset)"
    } else {
        Write-Host "  $div"
    }

    if ($detectedIds.Count -gt 0) {
        $detCsv = $detectedIds -join ', '
        if ($script:UiRich) {
            Write-Host "  $($script:Ui.Bold)d)$($script:Ui.Reset) detected $($script:Ui.Dim)($detCsv)$($script:Ui.Reset)"
        } else {
            Write-Host "  d) detected ($detCsv)"
        }
    }
    if ($script:UiRich) {
        Write-Host "  $($script:Ui.Bold)a)$($script:Ui.Reset) all $($script:Ui.Dim)($totalT targets)$($script:Ui.Reset)"
    } else {
        Write-Host "  a) all ($totalT targets)"
    }

    $targetHadInvalid = $false
    while ($true) {
        try {
            $rawChoice = Read-Host 'Select [1]'
        } catch {
            $rawChoice = $null
        }
        if ($null -eq $rawChoice) {
            if ($targetHadInvalid) { exit 1 }
            $SelectedTargets = @($DefaultTargetId)
            break
        }
        if ([string]::IsNullOrWhiteSpace($rawChoice)) {
            $SelectedTargets = @($DefaultTargetId)
            break
        }
        $parsedTargets = Resolve-TargetSelection `
            -RawTargets @($rawChoice) `
            -AllowNumbers $true `
            -DetectedIds ([string[]]$detectedIds.ToArray()) `
            -SoftError
        if ($null -ne $parsedTargets -and @($parsedTargets).Count -gt 0) {
            $SelectedTargets = [string[]]$parsedTargets
            break
        }
        $targetHadInvalid = $true
    }
    Write-UiConfirm ("Targets: " + ($SelectedTargets -join ', '))

    if (-not (Test-AnyTargetSupportsManagedRules -SelectedTargets $SelectedTargets -CatalogPath $TargetCatalogPath)) {
        if ($script:UiRich) {
            Write-Host "  $($script:Ui.Dim)(Managed rules skipped for manual-rules target; proceeding to deployment.)$($script:Ui.Reset)"
        } else {
            Write-Host '  (Managed rules skipped for manual-rules target; proceeding to deployment.)'
        }
    } else {
        # Step 2: Response Language
        if (-not $LangExplicit) {
            $savedLangNorm = if ([string]::IsNullOrWhiteSpace($SavedTrunkConfig.Lang)) { '' } else { $SavedTrunkConfig.Lang.Trim().ToLowerInvariant() }
            $defaultLangNum = '1'
            $defaultLang = 'auto'
            $langEntries = @(
                @{ Num = '1'; Key = 'auto'; Desc = 'Match user / project language'; Tag = '' },
                @{ Num = '2'; Key = 'en';   Desc = 'Always respond in English';     Tag = '' },
                @{ Num = '3'; Key = 'ja';   Desc = 'Always respond in Japanese';    Tag = '' }
            )
            if ($savedLangNorm -ceq 'en') {
                $defaultLangNum = '2'
                $defaultLang = 'en'
                $langEntries[1].Tag = 'current'
            } elseif ($savedLangNorm -ceq 'ja') {
                $defaultLangNum = '3'
                $defaultLang = 'ja'
                $langEntries[2].Tag = 'current'
            } else {
                $langEntries[0].Tag = 'default'
            }

            Write-Host ''
            Write-UiStepHeader -Current 2 -Total 2 -Title 'Response Language' -Hint '(generates response-language.md when en/ja)'
            foreach ($le in $langEntries) {
                $tagFmt = ''
                if ($le.Tag -ceq 'current') {
                    $tagFmt = if ($script:UiRich) { "  $($script:Ui.Green)[current]$($script:Ui.Reset)" } else { '  [current]' }
                } elseif ($le.Tag -ceq 'default') {
                    $tagFmt = if ($script:UiRich) { "  $($script:Ui.Dim)[default]$($script:Ui.Reset)" } else { '  [default]' }
                }
                $kPad = $le.Key.PadRight(6)
                if ($script:UiRich) {
                    Write-Host "  $($script:Ui.Bold)$($le.Num))$($script:Ui.Reset) $kPad $($script:Ui.Dim)$($le.Desc)$($script:Ui.Reset)$tagFmt"
                } else {
                    Write-Host "  $($le.Num)) $kPad $($le.Desc)$tagFmt"
                }
            }

            $langHadInvalid = $false
            while ($true) {
                try {
                    $rawLang = Read-Host "Select [$defaultLangNum]"
                } catch {
                    $rawLang = $null
                }
                if ($null -eq $rawLang) {
                    if ($langHadInvalid) { exit 1 }
                    $ResponseLang = $defaultLang
                    break
                }
                $candLang = Resolve-InteractiveLang -RawChoice $rawLang -DefaultLang $defaultLang -SoftError
                if (-not [string]::IsNullOrEmpty($candLang)) {
                    $ResponseLang = $candLang
                    break
                }
                $langHadInvalid = $true
            }
            $LangExplicit = $true
            Write-UiConfirm "Response language: $ResponseLang"
        }
    }
} else {
    $SelectedTargets = @($DefaultTargetId)
}

$HasManagedRulesTarget = Test-AnyTargetSupportsManagedRules -SelectedTargets $SelectedTargets -CatalogPath $TargetCatalogPath

$ForbiddenPaths = @(
    $RepoRoot,
    $GenericDir,
    (Join-Path $GenericDir 'rules'),
    (Join-Path $GenericDir 'skills'),
    $AgentTrunkHomeDir
) + @(Get-TargetForbiddenPaths -HomeDir $HomeDir -RepoRoot $RepoRoot -CatalogPath $TargetCatalogPath)

$ExpectedSubdirs = New-Object System.Collections.Generic.List[string]
if ($HasManagedRulesTarget) {
    $ExpectedSubdirs.Add('rules')
    $ExpectedSubdirs.Add('skills')
} else {
    $ExpectedSubdirs.Add('skills')
}

$ResolvedExtraDirs = Resolve-ExtraDirs `
    -RawDirs $ExtraDir `
    -Explicit ($PSBoundParameters.ContainsKey('ExtraDir')) `
    -ForbiddenPaths $ForbiddenPaths `
    -ExpectedSubdirs ([string[]]$ExpectedSubdirs.ToArray()) `
    -HomeDir $HomeDir `
    -AgentTrunkHome $AgentTrunkHomeDir

$ResolvedAlsoSkillsDir = Resolve-AlsoLinkSkillsDir `
    -RawPath $AlsoLinkSkills `
    -Explicit ($PSBoundParameters.ContainsKey('AlsoLinkSkills')) `
    -RepoRoot $RepoRoot `
    -ForbiddenPaths $ForbiddenPaths `
    -ExtraDirs $ResolvedExtraDirs `
    -HomeDir $HomeDir `
    -AgentTrunkHome $AgentTrunkHomeDir

if ($HasManagedRulesTarget -and (-not $LangExplicit) -and (-not [string]::IsNullOrWhiteSpace($SavedTrunkConfig.Lang))) {
    $savedLangNorm = $SavedTrunkConfig.Lang.Trim().ToLowerInvariant()
    if ($savedLangNorm -in @('auto', 'en', 'ja')) {
        $ResponseLang = $savedLangNorm
    }
}

# Always remove legacy v0.2 model artifacts regardless of target rules_mode.
foreach ($legacyModelPath in @(
    (Join-Path $AgentTrunkHomeDir 'model-map.md'),
    ([System.IO.Path]::Combine($AgentTrunkHomeDir, 'generated', 'rules', 'model-preset.md'))
)) {
    if ($null -ne (Get-EntryAttributes $legacyModelPath)) {
        Remove-Item -LiteralPath $legacyModelPath -Force -ErrorAction SilentlyContinue
    }
}

$MaterializedLangRulePath = ''
if ($HasManagedRulesTarget) {
    $materialized = Invoke-MaterializeGeneratedRules `
        -AgentTrunkHome $AgentTrunkHomeDir `
        -ResponseLang $ResponseLang
    $MaterializedLangRulePath = $materialized.LangRulePath
}

if ($InteractiveWizardRan) {
    Write-Host ''
}
if ($script:UiRich) {
    Write-Host "$($script:Ui.Bold)$($script:Ui.Cyan)Deploying$($script:Ui.Reset) ($($SelectedTargets.Count) target(s))..."
} else {
    Write-Host "Deploying ($($SelectedTargets.Count) target(s))..."
}

for ($i = 0; $i -lt $SelectedTargets.Count; $i++) {
    if (($i -gt 0) -and $script:DetailOutput) { Write-Host '' }
    $tgt = $SelectedTargets[$i]
    Invoke-TargetSpecDeploy `
        -TargetId $tgt `
        -RepoRoot $RepoRoot `
        -HomeDir $HomeDir `
        -CatalogPath $TargetCatalogPath `
        -ExtraDirs $ResolvedExtraDirs `
        -AlsoLinkSkillsDir $ResolvedAlsoSkillsDir `
        -LangRulePath $MaterializedLangRulePath `
        -ResponseLang $ResponseLang `
        -Timestamp $Timestamp `
        -SkipShellGuard:$SkipShellGuard.IsPresent
}

$cfgLang = ''
if ($HasManagedRulesTarget) {
    $cfgLang = if (-not [string]::IsNullOrEmpty($ResponseLang)) { $ResponseLang } else { 'auto' }
} else {
    # Non-managed-rules targets do not materialize response-language; preserve saved lang to stay in sync.
    if (-not [string]::IsNullOrWhiteSpace($SavedTrunkConfig.Lang)) {
        $normSavedLang = $SavedTrunkConfig.Lang.Trim().ToLowerInvariant()
        $cfgLang = if ($normSavedLang -in @('auto', 'en', 'ja')) { $normSavedLang } else { 'auto' }
    } else {
        $cfgLang = 'auto'
    }
}

Save-TrunkConfig `
    -AgentTrunkHome $AgentTrunkHomeDir `
    -BaseRepo $RepoRoot `
    -BaseGenericDir $GenericDir `
    -ExtraDirs $ResolvedExtraDirs `
    -Lang $cfgLang `
    -AuditModel $ResolvedAuditModel `
    -BacklogThreshold $ResolvedBacklogThreshold `
    -BacklogAutoTrigger $ResolvedBacklogAutoTrigger

if ($SkipGitHook.IsPresent) {
    $script:GitHookStatus = 'skipped (-SkipGitHook)'
    if ($script:DetailOutput) {
        Write-Host $InstallMessages.SkipGitHook
    }
} else {
    Install-GitleaksHook `
        -GenericDir $GenericDir `
        -HomeDir $HomeDir `
        -Timestamp $Timestamp `
        -ForceGitHook:$ForceGitHook.IsPresent
}

Write-Host ''
Show-ConsoleDashboard `
    -SelectedTargets $SelectedTargets `
    -CommonHome $AgentTrunkHomeDir `
    -AuditModel $ResolvedAuditModel `
    -BacklogThreshold $ResolvedBacklogThreshold `
    -BacklogAutoTrigger $ResolvedBacklogAutoTrigger `
    -ResponseLang $ResponseLang `
    -ExtraDirs $ResolvedExtraDirs `
    -GitHookStatus $script:GitHookStatus `
    -DeploySummaryRows ([object[]]$script:DeploySummaryRows.ToArray())

Show-NextSteps -ExtraDirs $ResolvedExtraDirs

Write-Host ''
$targetsLine = $SelectedTargets -join ' '
if ($script:UiRich) {
    Write-Host "$($script:Ui.Green)$($script:Ui.Ok)$($script:Ui.Reset) $($script:Ui.Bold)Setup complete$($script:Ui.Reset) (targets: $targetsLine)"
} else {
    Write-Host "$($script:Ui.Ok) Setup complete (targets: $targetsLine)"
}
