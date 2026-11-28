#Requires -Version 7.0
<#
.SYNOPSIS
    Shared PowerShell 7 core helpers for agent-trunk global setup (install.ps1 and target adapters).

.DESCRIPTION
    Provides UTF-8 console setup, isolated-test-safe home resolution, path normalization,
    backup path collision numbering, JSONC detection, preset and response-language
    validation/resolution/rendering, overlay entry-level link/manifest synchronization,
    -AlsoLinkSkills parity, shared Gitleaks global Git hook installation (24 safe local
    hook forwarders + removal of 3 unsafe shims), and a pure-ASCII setup summary dashboard.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Initialize-Utf8Console {
    try {
        [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    } catch {
        # Some restricted hosts do not allow changing console encoding.
    }
}

$CommonMessages = @{
    HookDone                   = 'Enabled global Gitleaks pre-commit hook (core.hooksPath).'
    NoGit                      = 'git not found; skipped global pre-commit hook setup.'
    NoGitleaksWin              = 'gitleaks not found on PATH. Install via "winget install Gitleaks.Gitleaks" (or "scoop install gitleaks"). Commits will pass without secret scanning until installed.'
    NoGitleaksUnix             = 'gitleaks not found on PATH. Install via "brew install gitleaks" or a release binary. Commits will pass without secret scanning until installed.'
    ExistingHooksPath          = 'Existing global core.hooksPath detected; skipped overwrite to protect your hooks: '
    ExistingPreCommit          = 'Custom pre-commit already exists; skipped overwrite: '
    ForceGitHookHint           = '  Invoke templates/generic/hooks/pre-commit from your hook dir, or pass -ForceGitHook to replace.'
    ErrExtraDirMissing         = 'Error: -ExtraDir directory does not exist: '
    ErrExtraDirSelf            = 'Error: -ExtraDir cannot point to the repository or a managed target directory: '
    WarnExtraDirEmpty          = 'No overlay subdirectories found in -ExtraDir: '
    ErrAlsoEmpty               = 'Error: -AlsoLinkSkills requires a directory path.'
    ErrAlsoSymlink             = 'Error: -AlsoLinkSkills must not be a symbolic link: '
    ErrAlsoFile                = 'Error: -AlsoLinkSkills must not be a regular file: '
    ErrAlsoForbidden           = 'Error: -AlsoLinkSkills cannot point to the repository or a standard config directory: '
    ErrAlsoExtra               = 'Error: -AlsoLinkSkills cannot point inside -ExtraDir: '
    ErrInvalidPreset           = 'Error: invalid preset name (allowed pattern: ^[A-Za-z0-9][A-Za-z0-9_-]*$): '
    ErrPresetNotFound          = 'Error: preset not found: '
    ErrAvailablePresets        = '  Available presets: '
    ErrInvalidLang             = 'Error: invalid -Lang value (expected: auto / en / ja): '
    ErrInvalidBudgetProfile    = 'Error: invalid -BudgetProfile value (expected: economy / full): '
    ErrInvalidBacklogThreshold = 'Error: invalid -BacklogThreshold value (expected integer >= 1): '
    ErrInvalidBacklogTrigger   = 'Error: invalid -BacklogAutoTrigger value (expected: notify / evolve): '
    WarnSavedPresetFallback    = "Saved preset '{0}' in config.json not found; falling back to 'host-default'."
    WarnLegacyCustomOverride   = "Saved legacy custom override for '{0}' is no longer maintained by the wizard; regenerating base map (customize via --extra-dir/presets/<name>.md or edit ~/.agent-trunk/model-map.md)."
    WarnSavedBudgetFallback    = "Saved budgetProfile '{0}' in config.json is invalid; falling back to 'economy'."
    WarnSavedThresholdFallback = "Saved backlogThreshold '{0}' in config.json is invalid; falling back to '3'."
    WarnSavedTriggerFallback   = "Saved backlogAutoTrigger '{0}' in config.json is invalid; falling back to 'notify'."
    WarnInvalidTrunkConfig     = 'Ignoring saved settings in config.json (invalid or unreadable schemaVersion): '
    WarnManagedBlockCorrupt    = 'Corrupt managed-block markers (missing, duplicate, reversed, or inline); aborted update to protect user file: '
}

$script:UiRich = $false
$script:UiStderrRich = $false
$script:Ui = @{
    Reset   = ''
    Bold    = ''
    Dim     = ''
    Cyan    = ''
    Green   = ''
    Yellow  = ''
    Red     = ''
    Magenta = ''
    ErrReset  = ''
    ErrYellow = ''
    ErrRed    = ''
    Ok      = '[ok]'
    Arrow   = '>'
    Dash    = '-'
    HLine   = '-'
    VLine   = '|'
    TL      = '+'
    TR      = '+'
    BL      = '+'
    BR      = '+'
}

$script:DetailOutput = $false
$script:GitHookStatus = ''
$script:NextGitleaksMissing = $false
$script:NextCursorSelected = $false
$script:NextCursorClipboardOk = $false
$script:NextCursorIgnoreUpdated = $false
$script:DeploySummaryRows = New-Object System.Collections.Generic.List[object]
$script:CurrentDeployStats = @{
    RulesNew = 0; RulesUpd = 0; RulesOk = 0; RulesPrune = 0; RulesBak = 0
    SkillsNew = 0; SkillsUpd = 0; SkillsOk = 0; SkillsPrune = 0; SkillsBak = 0
    HookStatus = ''
}

$script:InitialPsStyleOutputRendering = $null
$script:InitialPsStyleCaptured = $false

function Initialize-UiStyle {
    $script:UiRich = $false
    $script:UiStderrRich = $false
    $noColor = (-not [string]::IsNullOrEmpty($env:NO_COLOR))
    $isDumb = ($env:TERM -ieq 'dumb')
    if ((-not $noColor) -and (-not $isDumb)) {
        try {
            if ([Environment]::UserInteractive -and (-not [Console]::IsOutputRedirected)) {
                $script:UiRich = $true
            }
            if ([Environment]::UserInteractive -and (-not [Console]::IsErrorRedirected)) {
                $script:UiStderrRich = $true
            }
        } catch {
            $script:UiRich = $false
            $script:UiStderrRich = $false
        }
    }

    try {
        if (Get-Variable -Name PSStyle -ErrorAction SilentlyContinue) {
            if (-not $script:InitialPsStyleCaptured) {
                $script:InitialPsStyleOutputRendering = $PSStyle.OutputRendering
                $script:InitialPsStyleCaptured = $true
            }
            if (-not $script:UiRich) {
                $PSStyle.OutputRendering = [System.Management.Automation.OutputRendering]::PlainText
            } elseif ($null -ne $script:InitialPsStyleOutputRendering) {
                $PSStyle.OutputRendering = $script:InitialPsStyleOutputRendering
            }
        }
    } catch {
        # Ignore on PowerShell hosts without PSStyle.OutputRendering (e.g. PS 7.0/7.1)
    }

    $esc = [string][char]0x1B
    if ($script:UiRich) {
        $script:Ui.Reset   = "$esc[0m"
        $script:Ui.Bold    = "$esc[1m"
        $script:Ui.Dim     = "$esc[2m"
        $script:Ui.Cyan    = "$esc[36m"
        $script:Ui.Green   = "$esc[32m"
        $script:Ui.Yellow  = "$esc[33m"
        $script:Ui.Red     = "$esc[31m"
        $script:Ui.Magenta = "$esc[35m"
        $script:Ui.Ok      = [string][char]0x2713
        $script:Ui.Arrow   = [string][char]0x25B8
        $script:Ui.Dash    = [string][char]0x2014
        $script:Ui.HLine   = [string][char]0x2500
        $script:Ui.VLine   = [string][char]0x2502
        $script:Ui.TL      = [string][char]0x256D
        $script:Ui.TR      = [string][char]0x256E
        $script:Ui.BL      = [string][char]0x2570
        $script:Ui.BR      = [string][char]0x256F
    } else {
        $script:Ui.Reset   = ''
        $script:Ui.Bold    = ''
        $script:Ui.Dim     = ''
        $script:Ui.Cyan    = ''
        $script:Ui.Green   = ''
        $script:Ui.Yellow  = ''
        $script:Ui.Red     = ''
        $script:Ui.Magenta = ''
        $script:Ui.Ok      = '[ok]'
        $script:Ui.Arrow   = '>'
        $script:Ui.Dash    = '-'
        $script:Ui.HLine   = '-'
        $script:Ui.VLine   = '|'
        $script:Ui.TL      = '+'
        $script:Ui.TR      = '+'
        $script:Ui.BL      = '+'
        $script:Ui.BR      = '+'
    }

    if ($script:UiStderrRich) {
        $script:Ui.ErrReset  = "$esc[0m"
        $script:Ui.ErrYellow = "$esc[33m"
        $script:Ui.ErrRed    = "$esc[31m"
    } else {
        $script:Ui.ErrReset  = ''
        $script:Ui.ErrYellow = ''
        $script:Ui.ErrRed    = ''
    }
}

function Format-ShortPath([string]$Path, [string]$HomeDir = '') {
    $resolvedHome = if (-not [string]::IsNullOrWhiteSpace($HomeDir)) { $HomeDir } else { Get-HomeDirectory }
    if (-not [string]::IsNullOrWhiteSpace($resolvedHome)) {
        $h = $resolvedHome.TrimEnd('\', '/')
        if ($Path -ieq $h) { return '~' }
        $sep = [System.IO.Path]::DirectorySeparatorChar
        if ($Path.StartsWith(($h + '\'), [System.StringComparison]::OrdinalIgnoreCase) -or
            $Path.StartsWith(($h + '/'), [System.StringComparison]::OrdinalIgnoreCase)) {
            $rest = $Path.Substring($h.Length + 1)
            return '~' + $sep + $rest
        }
    }
    return $Path
}

function Write-UiError([string]$Message) {
    [Console]::Error.WriteLine("$($script:Ui.ErrRed)Error:$($script:Ui.ErrReset) $Message")
}

function Write-UiStepHeader {
    param(
        [int]$Current,
        [int]$Total,
        [string]$Title,
        [string]$Hint = ''
    )
    if ($script:UiRich) {
        $stepPart = "$($script:Ui.Bold)$($script:Ui.Cyan)[Step $Current/$Total]$($script:Ui.Reset) $($script:Ui.Bold)$Title$($script:Ui.Reset)"
        if (-not [string]::IsNullOrEmpty($Hint)) {
            Write-Host "$stepPart  $($script:Ui.Dim)$Hint$($script:Ui.Reset)"
        } else {
            Write-Host $stepPart
        }
    } else {
        if (-not [string]::IsNullOrEmpty($Hint)) {
            Write-Host "[Step $Current/$Total] $Title  $Hint"
        } else {
            Write-Host "[Step $Current/$Total] $Title"
        }
    }
}

function Write-UiConfirm([string]$Text) {
    if ($script:UiRich) {
        Write-Host "  $($script:Ui.Green)$($script:Ui.Ok)$($script:Ui.Reset) $Text"
    } else {
        Write-Host "  $($script:Ui.Ok) $Text"
    }
}

function Write-UiBanner {
    param(
        [string]$CommonHome,
        [string]$BudgetProfile,
        [int]$BacklogThreshold,
        [string]$BacklogAutoTrigger
    )
    $subtitle = 'Model-agnostic rules, skills & guards across IDEs'
    $line1Plain = "agent-trunk  -  $subtitle"
    $line2 = "Home: $CommonHome  |  Budget: $BudgetProfile  |  Backlog: >=$BacklogThreshold ($BacklogAutoTrigger)"
    $innerW = 70
    if (($line1Plain.Length + 4) -gt $innerW) { $innerW = $line1Plain.Length + 4 }
    if (($line2.Length + 4) -gt $innerW) { $innerW = $line2.Length + 4 }
    $pad1 = ' ' * ($innerW - $line1Plain.Length - 2)
    $pad2 = ' ' * ($innerW - $line2.Length - 2)
    $hbar = $script:Ui.HLine * $innerW
    if ($script:UiRich) {
        Write-Host "$($script:Ui.Cyan)$($script:Ui.TL)$hbar$($script:Ui.TR)$($script:Ui.Reset)"
        Write-Host "$($script:Ui.Cyan)$($script:Ui.VLine)$($script:Ui.Reset)  $($script:Ui.Bold)$($script:Ui.Cyan)agent-trunk$($script:Ui.Reset)  $($script:Ui.Dash)  $subtitle$pad1$($script:Ui.Cyan)$($script:Ui.VLine)$($script:Ui.Reset)"
        Write-Host "$($script:Ui.Cyan)$($script:Ui.VLine)$($script:Ui.Reset)  $($script:Ui.Dim)$line2$($script:Ui.Reset)$pad2$($script:Ui.Cyan)$($script:Ui.VLine)$($script:Ui.Reset)"
        Write-Host "$($script:Ui.Cyan)$($script:Ui.BL)$hbar$($script:Ui.BR)$($script:Ui.Reset)"
    } else {
        Write-Host "$($script:Ui.TL)$hbar$($script:Ui.TR)"
        Write-Host "$($script:Ui.VLine)  $line1Plain$pad1$($script:Ui.VLine)"
        Write-Host "$($script:Ui.VLine)  $line2$pad2$($script:Ui.VLine)"
        Write-Host "$($script:Ui.BL)$hbar$($script:Ui.BR)"
    }
}

function Reset-DeployStats {
    $script:CurrentDeployStats = @{
        RulesNew = 0; RulesUpd = 0; RulesOk = 0; RulesPrune = 0; RulesBak = 0
        SkillsNew = 0; SkillsUpd = 0; SkillsOk = 0; SkillsPrune = 0; SkillsBak = 0
        HookStatus = ''
    }
}

function Add-DeployStat([string]$Kind, [string]$Metric) {
    $prefix = if ($Kind -ceq 'rules') { 'Rules' } elseif ($Kind -ceq 'skills') { 'Skills' } else { return }
    $suffix = switch -Exact ($Metric) {
        'new'   { 'New' }
        'upd'   { 'Upd' }
        'ok'    { 'Ok' }
        'prune' { 'Prune' }
        'bak'   { 'Bak' }
        default { '' }
    }
    if ($suffix) {
        $key = $prefix + $suffix
        $script:CurrentDeployStats[$key] = [int]$script:CurrentDeployStats[$key] + 1
    }
}

function Format-ChangeCounts {
    param(
        [int]$Created = 0,
        [int]$Updated = 0,
        [int]$Unchanged = 0,
        [int]$Pruned = 0,
        [int]$BackedUp = 0
    )
    $parts = New-Object System.Collections.Generic.List[string]
    if ($Created -gt 0)   { $parts.Add("+$Created") }
    if ($Updated -gt 0)   { $parts.Add("~$Updated") }
    if ($Unchanged -gt 0) { $parts.Add("=$Unchanged") }
    if ($Pruned -gt 0)    { $parts.Add("-$Pruned") }
    if ($BackedUp -gt 0)  { $parts.Add("!$BackedUp") }
    if ($parts.Count -eq 0) { return '-' }
    return ($parts -join ' ')
}

function Write-UiBoxTable {
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][string[]]$Headers,
        [object[]]$Rows = @(),
        [bool]$ShowHeaderInRich = $true
    )
    $normRows = New-Object System.Collections.Generic.List[object]
    foreach ($r in @($Rows)) {
        if ($null -eq $r) { continue }
        if (($r -is [pscustomobject]) -and ($null -ne $r.PSObject.Properties['Cells'])) {
            $normRows.Add([string[]]@($r.Cells))
        } else {
            $normRows.Add([string[]]@($r))
        }
    }
    if ($normRows.Count -eq 0) { return }

    $ncols = $Headers.Count
    $widths = New-Object int[] $ncols
    for ($j = 0; $j -lt $ncols; $j++) { $widths[$j] = $Headers[$j].Length }
    foreach ($r in $normRows) {
        for ($j = 0; $j -lt $ncols; $j++) {
            $cell = if ($j -lt $r.Length) { [string]$r[$j] } else { '' }
            if ($cell.Length -gt $widths[$j]) { $widths[$j] = $cell.Length }
        }
    }

    if ($script:UiRich) {
        $innerW = 2
        for ($j = 0; $j -lt $ncols; $j++) {
            $innerW += $widths[$j]
            if ($j -lt ($ncols - 1)) { $innerW += 2 }
        }
        $minW = $Title.Length + 5
        if ($innerW -lt $minW) {
            $widths[$ncols - 1] += ($minW - $innerW)
            $innerW = $minW
        }
        $topRem = $script:Ui.HLine * ($innerW - $Title.Length - 3)
        Write-Host "$($script:Ui.Cyan)$($script:Ui.TL)$($script:Ui.HLine) $($script:Ui.Bold)$Title$($script:Ui.Reset)$($script:Ui.Cyan) $topRem$($script:Ui.TR)$($script:Ui.Reset)"
        if ($ShowHeaderInRich) {
            $hCells = for ($j = 0; $j -lt $ncols; $j++) {
                "$($script:Ui.Bold)$($Headers[$j].PadRight($widths[$j]))$($script:Ui.Reset)"
            }
            Write-Host "$($script:Ui.Cyan)$($script:Ui.VLine)$($script:Ui.Reset) $($hCells -join '  ') $($script:Ui.Cyan)$($script:Ui.VLine)$($script:Ui.Reset)"
            $dCells = for ($j = 0; $j -lt $ncols; $j++) { $script:Ui.HLine * $widths[$j] }
            Write-Host "$($script:Ui.Cyan)$($script:Ui.VLine)$($script:Ui.Reset) $($script:Ui.Dim)$($dCells -join '  ')$($script:Ui.Reset) $($script:Ui.Cyan)$($script:Ui.VLine)$($script:Ui.Reset)"
        }
        foreach ($r in $normRows) {
            $rCells = for ($j = 0; $j -lt $ncols; $j++) {
                $val = if ($j -lt $r.Length) { [string]$r[$j] } else { '' }
                $padded = $val.PadRight($widths[$j])
                if (($j -eq 0) -and (-not $ShowHeaderInRich)) {
                    "$($script:Ui.Dim)$padded$($script:Ui.Reset)"
                } else {
                    $padded
                }
            }
            Write-Host "$($script:Ui.Cyan)$($script:Ui.VLine)$($script:Ui.Reset) $($rCells -join '  ') $($script:Ui.Cyan)$($script:Ui.VLine)$($script:Ui.Reset)"
        }
        $botBar = $script:Ui.HLine * $innerW
        Write-Host "$($script:Ui.Cyan)$($script:Ui.BL)$botBar$($script:Ui.BR)$($script:Ui.Reset)"
    } else {
        Write-Host "${Title}:"
        $borderParts = for ($j = 0; $j -lt $ncols; $j++) { '-' * ($widths[$j] + 2) }
        $border = '+' + ($borderParts -join '+') + '+'
        Write-Host $border
        $hParts = for ($j = 0; $j -lt $ncols; $j++) { ' ' + $Headers[$j].PadRight($widths[$j]) + ' ' }
        Write-Host ('|' + ($hParts -join '|') + '|')
        Write-Host $border
        foreach ($r in $normRows) {
            $rParts = for ($j = 0; $j -lt $ncols; $j++) {
                $val = if ($j -lt $r.Length) { [string]$r[$j] } else { '' }
                ' ' + $val.PadRight($widths[$j]) + ' '
            }
            Write-Host ('|' + ($rParts -join '|') + '|')
        }
        Write-Host $border
    }
}

# Detect local status of a catalog target purely from targets.tsv (zero hardcoded IDs):
#   'synced'   - <config_dir>/.agent-trunk-manifest.json exists
#   'detected' - config_dir exists (excluding child target subdirs) or CLI binary found on PATH
#   ''         - not detected
function Get-TargetInstallStatus {
    param(
        [Parameter(Mandatory)][string]$TargetId,
        [string]$HomeDir = '',
        [string]$CatalogPath = ''
    )
    $resolvedHome = if (-not [string]::IsNullOrWhiteSpace($HomeDir)) { $HomeDir } else { Get-HomeDirectory }
    $specs = Read-TargetCatalog -CatalogPath $CatalogPath
    $allMap = @{}
    foreach ($s in $specs) {
        $cfg = Resolve-TargetConfigDir -ConfigRelDir $s.ConfigRelDir -HomeDir $resolvedHome
        $allMap[$s.Id] = Get-NormalizedPath $cfg
    }
    if (-not $allMap.ContainsKey($TargetId)) { return '' }
    $wantCfg = $allMap[$TargetId]

    $manifestPath = Join-Path $wantCfg '.agent-trunk-manifest.json'
    if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
        return 'synced'
    }

    $sep = [System.IO.Path]::DirectorySeparatorChar
    $childCfgs = New-Object System.Collections.Generic.List[string]
    foreach ($k in $allMap.Keys) {
        if ($k -cne $TargetId) {
            $other = $allMap[$k]
            if ($other.StartsWith(($wantCfg + $sep), [System.StringComparison]::OrdinalIgnoreCase)) {
                $childCfgs.Add($other)
            }
        }
    }

    if (Test-Path -LiteralPath $wantCfg -PathType Container) {
        if ($childCfgs.Count -eq 0) {
            return 'detected'
        }
        try {
            foreach ($entry in [System.IO.Directory]::EnumerateFileSystemEntries($wantCfg)) {
                $normEntry = Get-NormalizedPath $entry
                $isChildPath = $false
                foreach ($cCfg in $childCfgs) {
                    if (($normEntry -ieq $cCfg) -or
                        $cCfg.StartsWith(($normEntry + $sep), [System.StringComparison]::OrdinalIgnoreCase)) {
                        $isChildPath = $true
                        break
                    }
                }
                if (-not $isChildPath) {
                    return 'detected'
                }
            }
        } catch {
            # Ignore unreadable directory during passive detection.
        }
    }

    if ($null -ne (Get-Command -Name $TargetId -CommandType Application -ErrorAction SilentlyContinue)) {
        return 'detected'
    }
    return ''
}

function Get-CatalogPresetDetails([string]$CatalogPath) {
    $cat = Read-ModelCatalog -CatalogPath $CatalogPath
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($presetId in $cat.PresetOrder) {
        $p = $cat.Presets[$presetId]
        $list.Add([pscustomobject]@{
            Id         = $presetId
            Kind       = $p.Kind
            Label      = $p.Label
            PriceRange = $p.PriceRangeUsd1M
            Summary    = $p.Summary
        })
    }
    return ,([object[]]$list.ToArray())
}

# Only forward validator/notification hooks; never shim hooks whose mere existence
# changes Git's built-in behavior or expects protocol stdout (push-to-checkout, proc-receive, fsmonitor-watchman).
$ForwardedGitHooks = @(
    'applypatch-msg',
    'pre-applypatch',
    'post-applypatch',
    'pre-merge-commit',
    'prepare-commit-msg',
    'commit-msg',
    'post-commit',
    'pre-rebase',
    'post-checkout',
    'post-merge',
    'pre-push',
    'pre-receive',
    'update',
    'post-receive',
    'post-update',
    'pre-auto-gc',
    'post-rewrite',
    'sendemail-validate',
    'p4-changelist',
    'p4-prepare-changelist',
    'p4-post-changelist',
    'p4-pre-submit',
    'post-index-change',
    'reference-transaction'
)
$UnsafeShimHooks = @('push-to-checkout', 'proc-receive', 'fsmonitor-watchman')

function Get-HomeDirectory {
    if ($env:OS -eq 'Windows_NT') {
        if (-not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) { return $env:USERPROFILE }
        if (-not [string]::IsNullOrWhiteSpace($env:HOME)) { return $env:HOME }
    } else {
        if (-not [string]::IsNullOrWhiteSpace($env:HOME)) { return $env:HOME }
    }
    return $HOME
}

function Get-TargetCatalogPath([string]$RepoRoot = '') {
    if (-not [string]::IsNullOrWhiteSpace($RepoRoot)) {
        return [System.IO.Path]::Combine($RepoRoot, 'scripts', 'targets', 'targets.tsv')
    }
    $libDir = $PSScriptRoot
    if ([string]::IsNullOrWhiteSpace($libDir)) {
        $libDir = Split-Path -Parent $MyInvocation.ScriptName
    }
    return [System.IO.Path]::Combine((Split-Path -Parent $libDir), 'targets', 'targets.tsv')
}

function Test-SafeRelativeTargetPath([string]$RelPath) {
    if ([string]::IsNullOrWhiteSpace($RelPath) -or ($RelPath -ceq '-')) { return $false }
    if ($RelPath.StartsWith('/') -or $RelPath.StartsWith('\') -or $RelPath.Contains('\') -or [System.IO.Path]::IsPathRooted($RelPath)) {
        return $false
    }
    foreach ($seg in ($RelPath -split '/')) {
        if ([string]::IsNullOrEmpty($seg) -or ($seg -ceq '.') -or ($seg -ceq '..')) {
            return $false
        }
    }
    return $true
}

function Test-SafeTargetConfigRelDir([string]$ConfigRelDir) {
    if ([string]::IsNullOrWhiteSpace($ConfigRelDir)) { return $false }
    if ($ConfigRelDir.StartsWith('@xdg/', [System.StringComparison]::Ordinal)) {
        return (Test-SafeRelativeTargetPath $ConfigRelDir.Substring(5))
    }
    if ($ConfigRelDir.StartsWith('@', [System.StringComparison]::Ordinal)) { return $false }
    return (Test-SafeRelativeTargetPath $ConfigRelDir)
}

function Read-TargetCatalog([string]$CatalogPath = '') {
    $resolved = if (-not [string]::IsNullOrWhiteSpace($CatalogPath)) { $CatalogPath } else { Get-TargetCatalogPath }
    if (-not (Test-Path -LiteralPath $resolved -PathType Leaf)) {
        throw "Target catalog not found: $resolved"
    }
    $raw = [System.IO.File]::ReadAllText($resolved, [System.Text.Encoding]::UTF8)
    $specs = New-Object System.Collections.Generic.List[object]
    $seen = @{}
    foreach ($rawLine in ($raw -split "`n")) {
        $line = $rawLine.TrimEnd("`r")
        if ([string]::IsNullOrWhiteSpace($line) -or $line.TrimStart().StartsWith('#')) { continue }
        if ($line.StartsWith("id`tdisplay_name`t")) { continue }
        $cols = $line -split "`t"
        if ($cols.Count -ne 10) {
            throw "Invalid column count in targets.tsv (expected 10, got $($cols.Count)): $line"
        }
        $id = $cols[0]
        $disp = $cols[1]
        $cfg = $cols[2]
        $sk = $cols[3]
        $rmode = $cols[4]
        $rpath = $cols[5]
        $sp = $cols[6]
        $sa = $cols[7]
        $tdir = $cols[8]
        $phook = $cols[9]

        if (($id -cnotmatch '^[a-z][a-z0-9_-]*$') -or ($id -ceq 'all')) {
            throw "Invalid target id in targets.tsv: $id"
        }
        if ($seen.ContainsKey($id)) {
            throw "Duplicate target id in targets.tsv: $id"
        }
        $seen[$id] = $true

        if ([string]::IsNullOrWhiteSpace($disp) -or (-not (Test-SafeTargetConfigRelDir $cfg)) -or (-not (Test-SafeRelativeTargetPath $sk))) {
            throw "Invalid display_name or relative dir in targets.tsv (id=$id)"
        }
        if ($rmode -cnotin @('dir', 'managed-file', 'manual')) {
            throw "Invalid rules_mode in targets.tsv (id=$id): $rmode"
        }
        if ($rmode -ceq 'manual') {
            if ($rpath -cne '-') {
                throw "rules_rel_path must be '-' when rules_mode=manual (id=$id)"
            }
            $rpath = ''
        } elseif (-not (Test-SafeRelativeTargetPath $rpath)) {
            throw "Invalid rules_rel_path in targets.tsv (id=$id): $rpath"
        }
        if (($sp -cnotin @('0', '1')) -or ($sa -cnotin @('0', '1'))) {
            throw "Boolean flags must be 0 or 1 in targets.tsv (id=$id)"
        }
        if ($tdir -ceq '-') {
            $tdir = ''
        } elseif ($tdir -cnotmatch '^[a-z][a-z0-9_-]*$') {
            throw "Invalid template_dir in targets.tsv (id=$id): $tdir"
        }
        if ($phook -ceq '-') {
            $phook = ''
        } elseif ($phook -cnotmatch '^[a-z][a-z0-9_-]*$') {
            throw "Invalid post_hook in targets.tsv (id=$id): $phook"
        }

        $specs.Add([pscustomobject]@{
            Id                 = $id
            DisplayName        = $disp
            ConfigRelDir       = $cfg
            SkillsRelDir       = $sk
            RulesMode          = $rmode
            RulesRelPath       = $rpath
            SupportsPresets    = ($sp -ceq '1')
            SupportsAlsoSkills = ($sa -ceq '1')
            TemplateDir        = $tdir
            PostHook           = $phook
        })
    }
    if ($specs.Count -eq 0) {
        throw "No targets defined in targets.tsv: $resolved"
    }
    return ,([object[]]$specs.ToArray())
}

function Get-TargetIds([string]$CatalogPath = '') {
    $specs = Read-TargetCatalog -CatalogPath $CatalogPath
    $ids = New-Object System.Collections.Generic.List[string]
    foreach ($s in $specs) { $ids.Add($s.Id) }
    return ,([string[]]$ids.ToArray())
}

function Get-DefaultTargetId([string]$CatalogPath = '') {
    $specs = Read-TargetCatalog -CatalogPath $CatalogPath
    return $specs[0].Id
}

function Get-TargetSpec {
    param(
        [AllowEmptyString()][AllowNull()][string]$TargetId,
        [string]$CatalogPath = ''
    )
    if ([string]::IsNullOrWhiteSpace($TargetId)) { return $null }
    foreach ($s in (Read-TargetCatalog -CatalogPath $CatalogPath)) {
        if ($s.Id -ceq $TargetId) { return $s }
    }
    return $null
}

function Join-RelativeTargetPath([string]$BaseDir, [string]$RelPath) {
    $cur = $BaseDir
    foreach ($seg in ($RelPath -split '/')) {
        if (-not [string]::IsNullOrEmpty($seg)) {
            $cur = Join-Path $cur $seg
        }
    }
    return $cur
}

function Resolve-TargetConfigDir {
    param(
        [Parameter(Mandatory)][string]$ConfigRelDir,
        [string]$HomeDir = '',
        [AllowEmptyString()][AllowNull()][string]$XdgConfigHome = $null
    )
    $effectiveHome = if (-not [string]::IsNullOrWhiteSpace($HomeDir)) { $HomeDir } else { Get-UserHomeDir }
    if ($ConfigRelDir.StartsWith('@xdg/', [System.StringComparison]::Ordinal)) {
        $sub = $ConfigRelDir.Substring(5)
        $xdgRaw = if ($PSBoundParameters.ContainsKey('XdgConfigHome')) { $XdgConfigHome } else { $env:XDG_CONFIG_HOME }
        $xdgValid = $false
        if ((-not [string]::IsNullOrWhiteSpace($xdgRaw)) -and (-not $xdgRaw.Contains("`n")) -and (-not $xdgRaw.Contains("`r"))) {
            if ([System.IO.Path]::IsPathFullyQualified($xdgRaw)) {
                $xdgValid = $true
            }
        }
        $base = if ($xdgValid) { $xdgRaw } else { Join-Path $effectiveHome '.config' }
        return Join-RelativeTargetPath -BaseDir $base -RelPath $sub
    }
    return Join-RelativeTargetPath -BaseDir $effectiveHome -RelPath $ConfigRelDir
}

function Get-TargetForbiddenPaths {
    param(
        [string]$HomeDir = '',
        [string]$RepoRoot = '',
        [string]$CatalogPath = '',
        [switch]$ConfigDirsOnly
    )
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($s in (Read-TargetCatalog -CatalogPath $CatalogPath)) {
        if (-not [string]::IsNullOrWhiteSpace($HomeDir)) {
            $cfgDirs = New-Object System.Collections.Generic.List[string]
            $resolvedCfg = Resolve-TargetConfigDir -ConfigRelDir $s.ConfigRelDir -HomeDir $HomeDir
            $cfgDirs.Add($resolvedCfg)
            if ($s.ConfigRelDir.StartsWith('@xdg/', [System.StringComparison]::Ordinal)) {
                $defaultXdgCfg = Join-RelativeTargetPath -BaseDir (Join-Path $HomeDir '.config') -RelPath $s.ConfigRelDir.Substring(5)
                if ($defaultXdgCfg -cne $resolvedCfg) {
                    $cfgDirs.Add($defaultXdgCfg)
                }
            }
            foreach ($cfgDir in $cfgDirs) {
                $list.Add($cfgDir)
                if (-not $ConfigDirsOnly.IsPresent) {
                    $list.Add((Join-RelativeTargetPath -BaseDir $cfgDir -RelPath $s.SkillsRelDir))
                    if (($s.RulesMode -ceq 'dir') -and (-not [string]::IsNullOrEmpty($s.RulesRelPath))) {
                        $list.Add((Join-RelativeTargetPath -BaseDir $cfgDir -RelPath $s.RulesRelPath))
                    }
                }
            }
        }
        if ((-not $ConfigDirsOnly.IsPresent) -and (-not [string]::IsNullOrWhiteSpace($RepoRoot)) -and (-not [string]::IsNullOrEmpty($s.TemplateDir))) {
            $tDir = [System.IO.Path]::Combine($RepoRoot, 'templates', $s.TemplateDir)
            $list.Add($tDir)
            $list.Add((Join-Path $tDir 'hooks'))
        }
    }
    return ,([string[]]$list.ToArray())
}

function Test-TargetSupportsManagedRules {
    param(
        [AllowEmptyString()][AllowNull()][string]$TargetName,
        [string]$CatalogPath = ''
    )
    $spec = Get-TargetSpec -TargetId $TargetName -CatalogPath $CatalogPath
    return (($null -ne $spec) -and $spec.SupportsPresets)
}

function Test-AnyTargetSupportsManagedRules {
    param(
        [string[]]$SelectedTargets = @(),
        [string]$CatalogPath = ''
    )
    foreach ($t in @($SelectedTargets)) {
        if (Test-TargetSupportsManagedRules -TargetName $t -CatalogPath $CatalogPath) {
            return $true
        }
    }
    return $false
}

function Get-EntryAttributes([string]$Path) {
    try {
        return [System.IO.File]::GetAttributes($Path)
    } catch {
        return $null
    }
}

function Get-NormalizedPath([string]$Path) {
    $clean = $Path -replace '^(\\\?\?\\|\\\\\?\\)', ''
    return [System.IO.Path]::GetFullPath($clean).TrimEnd('\', '/')
}

function Expand-TildePath([string]$RawPath, [string]$HomeDir = '') {
    $resolvedHome = if ($HomeDir) { $HomeDir } else { Get-HomeDirectory }
    if ($RawPath -eq '~') { return $resolvedHome }
    if ($RawPath.StartsWith('~/') -or $RawPath.StartsWith('~\')) {
        return Join-Path $resolvedHome $RawPath.Substring(2)
    }
    return $RawPath
}

function Get-AgentTrunkHome {
    param(
        [AllowEmptyString()][AllowNull()][string]$HomeDir = '',
        [AllowEmptyString()][AllowNull()][string]$RawOverride = $null,
        [string]$RepoRoot = '',
        [string[]]$ForbiddenPaths = @()
    )
    $resolvedHome = if (-not [string]::IsNullOrWhiteSpace($HomeDir)) { $HomeDir } else { Get-HomeDirectory }
    $raw = ''
    $fromOverride = $false
    if ($PSBoundParameters.ContainsKey('RawOverride')) {
        $raw = if ($null -eq $RawOverride) { '' } else { $RawOverride }
        $fromOverride = $true
    } elseif (Test-Path -LiteralPath 'Env:AGENT_TRUNK_HOME') {
        $raw = $env:AGENT_TRUNK_HOME
        $fromOverride = $true
    } else {
        if ([string]::IsNullOrWhiteSpace($resolvedHome)) {
            throw 'HOME/USERPROFILE is unset; specify AGENT_TRUNK_HOME as an absolute path.'
        }
        $raw = Join-Path $resolvedHome '.agent-trunk'
    }

    if ($null -eq $raw -or $raw.Contains("`n") -or $raw.Contains("`r") -or ($raw.IndexOf([char]0) -ge 0)) {
        throw 'AGENT_TRUNK_HOME must not contain newline or NUL characters.'
    }
    if ([string]::IsNullOrWhiteSpace($raw)) {
        throw 'AGENT_TRUNK_HOME must not be empty or whitespace.'
    }
    if ($fromOverride -and ($raw.Trim() -cne $raw)) {
        throw "AGENT_TRUNK_HOME must not have leading or trailing whitespace: '$raw'"
    }
    if (-not [System.IO.Path]::IsPathFullyQualified($raw)) {
        throw "AGENT_TRUNK_HOME must be an absolute path: $raw"
    }
    foreach ($seg in ($raw -split '[/\\]')) {
        if ($seg -eq '.' -or $seg -eq '..') {
            throw "AGENT_TRUNK_HOME must not contain '.' or '..' path segments: $raw"
        }
    }

    $full = [System.IO.Path]::GetFullPath($raw)
    $trimmed = $full.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $root = [System.IO.Path]::GetPathRoot($full)
    $trimmedRoot = if ($root) { $root.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) } else { '' }
    if ([string]::IsNullOrEmpty($trimmed) -or
        ($trimmed -ieq $trimmedRoot) -or
        [string]::IsNullOrEmpty([System.IO.Path]::GetDirectoryName($trimmed))) {
        throw "AGENT_TRUNK_HOME must not be a filesystem or drive root: $raw"
    }

    $attrs = Get-EntryAttributes $trimmed
    if ($null -ne $attrs) {
        if ([bool]($attrs -band [System.IO.FileAttributes]::ReparsePoint)) {
            throw "AGENT_TRUNK_HOME must not be a symlink or reparse point: $trimmed"
        }
        if (-not [bool]($attrs -band [System.IO.FileAttributes]::Directory)) {
            throw "AGENT_TRUNK_HOME must not be an existing regular file: $trimmed"
        }
    }

    $sep = [System.IO.Path]::DirectorySeparatorChar
    $candNorm = Get-NormalizedPath $trimmed
    $isSameOrSub = {
        param([string]$TargetPath, [string]$BasePath)
        $baseNorm = Get-NormalizedPath $BasePath
        if ($TargetPath -ieq $baseNorm) { return $true }
        return $TargetPath.StartsWith(($baseNorm + $sep), [System.StringComparison]::OrdinalIgnoreCase)
    }

    if (-not [string]::IsNullOrWhiteSpace($resolvedHome)) {
        $homeNorm = Get-NormalizedPath $resolvedHome
        if ($candNorm -ieq $homeNorm) {
            throw "AGENT_TRUNK_HOME must not equal HOME directory: $candNorm"
        }
        $gitHooks = Join-Path $resolvedHome '.git-hooks'
        $targetForbs = Get-TargetForbiddenPaths -HomeDir $resolvedHome -ConfigDirsOnly
        foreach ($forb in (@($targetForbs) + @($gitHooks))) {
            if (& $isSameOrSub $candNorm $forb) {
                throw "AGENT_TRUNK_HOME must not point to forbidden path: $candNorm"
            }
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($RepoRoot)) {
        if (& $isSameOrSub $candNorm $RepoRoot) {
            throw "AGENT_TRUNK_HOME must not point inside repository root: $candNorm"
        }
    }
    foreach ($fp in @($ForbiddenPaths)) {
        if (-not [string]::IsNullOrWhiteSpace($fp)) {
            if (& $isSameOrSub $candNorm $fp) {
                throw "AGENT_TRUNK_HOME must not point to forbidden path: $candNorm"
            }
        }
    }

    return $candNorm
}

function Get-TrunkConfig {
    param(
        [Parameter(Mandatory)][string]$AgentTrunkHome
    )
    $empty = [pscustomobject]@{
        Exists             = $false
        SchemaVersion      = 0
        BaseRepo           = ''
        BaseGenericDir     = ''
        ExtraDirs          = [string[]]@()
        Preset             = ''
        PresetSource       = ''
        Lang               = ''
        BudgetProfile      = ''
        BacklogThreshold   = ''
        BacklogAutoTrigger = ''
    }
    $configPath = Join-Path $AgentTrunkHome 'config.json'
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
        return $empty
    }
    try {
        $raw = [System.IO.File]::ReadAllText($configPath, [System.Text.Encoding]::UTF8)
        $obj = $raw | ConvertFrom-Json -NoEnumerate
        if ($null -eq $obj -or (-not ($obj -is [System.Management.Automation.PSCustomObject]))) {
            Write-Warning ($CommonMessages.WarnInvalidTrunkConfig + $configPath)
            return $empty
        }
        $svProp = $obj.PSObject.Properties | Where-Object { $_.Name -ceq 'schemaVersion' } | Select-Object -First 1
        if ($null -eq $svProp -or (-not (($svProp.Value -is [int]) -or ($svProp.Value -is [long]))) -or ($svProp.Value -ne 1)) {
            Write-Warning ($CommonMessages.WarnInvalidTrunkConfig + $configPath)
            return $empty
        }

        $getStr = {
            param([string]$Key)
            $p = $obj.PSObject.Properties | Where-Object { $_.Name -ceq $Key } | Select-Object -First 1
            if ($null -ne $p -and ($p.Value -is [string])) { return $p.Value }
            return ''
        }
        $getScalarStr = {
            param([string]$Key)
            $p = $obj.PSObject.Properties | Where-Object { $_.Name -ceq $Key } | Select-Object -First 1
            if ($null -eq $p -or $null -eq $p.Value) { return '' }
            if ($p.Value -is [string]) { return $p.Value }
            if (($p.Value -is [int]) -or ($p.Value -is [long])) { return ([string]$p.Value) }
            return ''
        }
        $extrasList = New-Object System.Collections.Generic.List[string]
        $exProp = $obj.PSObject.Properties | Where-Object { $_.Name -ceq 'extraDirs' } | Select-Object -First 1
        if ($null -ne $exProp -and $null -ne $exProp.Value) {
            foreach ($item in @($exProp.Value)) {
                if (($item -is [string]) -and (-not [string]::IsNullOrWhiteSpace($item))) {
                    $extrasList.Add($item)
                }
            }
        }

        return [pscustomobject]@{
            Exists             = $true
            SchemaVersion      = 1
            BaseRepo           = (& $getStr 'baseRepo')
            BaseGenericDir     = (& $getStr 'baseGenericDir')
            ExtraDirs          = [string[]]$extrasList.ToArray()
            Preset             = (& $getStr 'preset')
            PresetSource       = (& $getStr 'presetSource')
            Lang               = (& $getStr 'lang')
            BudgetProfile      = (& $getStr 'budgetProfile')
            BacklogThreshold   = (& $getScalarStr 'backlogThreshold')
            BacklogAutoTrigger = (& $getStr 'backlogAutoTrigger')
        }
    } catch {
        Write-Warning ($CommonMessages.WarnInvalidTrunkConfig + $configPath)
        return $empty
    }
}

function Save-TrunkConfig {
    param(
        [Parameter(Mandatory)][string]$AgentTrunkHome,
        [Parameter(Mandatory)][string]$BaseRepo,
        [Parameter(Mandatory)][string]$BaseGenericDir,
        [string[]]$ExtraDirs = @(),
        [string]$Preset = 'google',
        [string]$PresetSource = 'built-in',
        [string]$Lang = 'auto',
        [string]$BudgetProfile = 'economy',
        [int]$BacklogThreshold = 3,
        [string]$BacklogAutoTrigger = 'notify'
    )
    $stateDir = Join-Path $AgentTrunkHome 'state'
    New-Item -ItemType Directory -Path $AgentTrunkHome, $stateDir -Force | Out-Null

    $configPath = Join-Path $AgentTrunkHome 'config.json'
    $payload = [ordered]@{
        schemaVersion      = 1
        baseRepo           = $BaseRepo
        baseGenericDir     = $BaseGenericDir
        extraDirs          = [string[]]@($ExtraDirs | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        preset             = $Preset
        presetSource       = $PresetSource
        lang               = $Lang
        budgetProfile      = $BudgetProfile
        backlogThreshold   = $BacklogThreshold
        backlogAutoTrigger = $BacklogAutoTrigger
    }
    $json = ($payload | ConvertTo-Json -Depth 6) -replace "`r`n", "`n"
    $tmpPath = Join-Path $AgentTrunkHome ('.config.json.tmp.' + $PID + '.' + [guid]::NewGuid().ToString('N'))
    try {
        [System.IO.File]::WriteAllText($tmpPath, ($json + "`n"), (New-Object System.Text.UTF8Encoding $false))
        [System.IO.File]::Move($tmpPath, $configPath, $true)
    } catch {
        if (Test-Path -LiteralPath $tmpPath -PathType Leaf) {
            Remove-Item -LiteralPath $tmpPath -Force -ErrorAction SilentlyContinue
        }
        throw
    }
}

function New-BackupPath {
    param(
        [Parameter(Mandatory)][string]$BasePath,
        [string]$Timestamp = '',
        [string]$Separator = '_backup_',
        [string]$Extension = ''
    )
    $prefix = if ($Timestamp) { '{0}{1}{2}' -f $BasePath, $Separator, $Timestamp } else { $BasePath }
    $candidate = $prefix + $Extension
    $n = 1
    while ($null -ne (Get-EntryAttributes $candidate)) {
        $candidate = '{0}_{1}{2}' -f $prefix, $n, $Extension
        $n++
    }
    return $candidate
}

# True when the text has // or /* comments or trailing commas outside of strings.
# ConvertTo-Json cannot round-trip those, so such files are not rewritten.
function Test-JsoncSyntax([string]$Text) {
    $withoutStrings = [regex]::Replace($Text, '"(?:[^"\\]|\\.)*"', '""')
    return $withoutStrings -match '//|/\*|,\s*[\]}]'
}

# PowerShell 7 converts ISO-8601 strings to DateTime by default; keep them verbatim when round-tripping user JSON.
function ConvertFrom-JsonPreserveStrings([string]$Text) {
    $convertArgs = @{}
    if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) {
        $convertArgs['DateKind'] = 'String'
    }
    return ($Text | ConvertFrom-Json @convertArgs)
}

function Write-Utf8NoBomFile([string]$Path, [string]$Content) {
    $parent = Split-Path -Parent $Path
    if ($parent -and (-not (Test-Path -LiteralPath $parent))) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $Content, (New-Object System.Text.UTF8Encoding $false))
}

function Test-IsInteractive {
    try {
        foreach ($arg in [Environment]::GetCommandLineArgs()) {
            if ($arg -imatch '^-noni') { return $false }
        }
        return ([Environment]::UserInteractive -and (-not [Console]::IsInputRedirected) -and (-not [Console]::IsOutputRedirected))
    } catch {
        return $false
    }
}

function Get-FileSha256([string]$Path) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
        $hash = $sha.ComputeHash($bytes)
        return ([System.BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Get-DirectorySha256([string]$Path) {
    $rootAttrs = Get-EntryAttributes $Path
    if ($null -eq $rootAttrs) { return $null }
    if (-not [bool]($rootAttrs -band [System.IO.FileAttributes]::Directory)) { return $null }
    if ([bool]($rootAttrs -band [System.IO.FileAttributes]::ReparsePoint)) { return $null }

    $entries = New-Object 'System.Collections.Generic.SortedDictionary[string, object]' ([System.StringComparer]::Ordinal)
    $pending = New-Object 'System.Collections.Generic.Stack[object]'
    $pending.Push([pscustomobject]@{ FullPath = $Path; RelPrefix = '' })

    while ($pending.Count -gt 0) {
        $cur = $pending.Pop()
        $dirInfo = [System.IO.DirectoryInfo]::new($cur.FullPath)
        foreach ($child in $dirInfo.EnumerateFileSystemInfos()) {
            $childAttrs = $child.Attributes
            if ([bool]($childAttrs -band [System.IO.FileAttributes]::ReparsePoint) -or ($null -ne $child.LinkTarget)) {
                return $null
            }
            $relPath = if ($cur.RelPrefix) { "$($cur.RelPrefix)/$($child.Name)" } else { $child.Name }
            if ([bool]($childAttrs -band [System.IO.FileAttributes]::Directory)) {
                $entries[$relPath] = [pscustomobject]@{
                    IsDir    = $true
                    FullPath = $child.FullName
                }
                $pending.Push([pscustomobject]@{ FullPath = $child.FullName; RelPrefix = $relPath })
            } else {
                $entries[$relPath] = [pscustomobject]@{
                    IsDir    = $false
                    FullPath = $child.FullName
                }
            }
        }
    }

    $utf8 = [System.Text.UTF8Encoding]::new($false)
    $hasher = [System.Security.Cryptography.IncrementalHash]::CreateHash([System.Security.Cryptography.HashAlgorithmName]::SHA256)
    try {
        $buf = New-Object byte[] 65536
        foreach ($kvp in $entries.GetEnumerator()) {
            $entry = $kvp.Value
            if ($entry.IsDir) {
                $header = $utf8.GetBytes("D:$($kvp.Key)`0")
                $hasher.AppendData($header)
            } else {
                $fs = [System.IO.File]::OpenRead($entry.FullPath)
                try {
                    $fileLen = $fs.Length
                    $header = $utf8.GetBytes("F:$($kvp.Key)`0$fileLen`0")
                    $hasher.AppendData($header)
                    [long]$totalRead = 0
                    while (($read = $fs.Read($buf, 0, $buf.Length)) -gt 0) {
                        $hasher.AppendData($buf, 0, $read)
                        $totalRead += $read
                    }
                    if ($totalRead -ne $fileLen) {
                        return $null
                    }
                } finally {
                    $fs.Dispose()
                }
            }
        }
        $hashBytes = $hasher.GetHashAndReset()
        return ([System.BitConverter]::ToString($hashBytes) -replace '-', '').ToLowerInvariant()
    } finally {
        $hasher.Dispose()
    }
}

function Copy-ManagedDirectory {
    param(
        [Parameter(Mandatory)][string]$SourceDir,
        [Parameter(Mandatory)][string]$DestDir
    )
    $rootAttrs = Get-EntryAttributes $SourceDir
    if ($null -eq $rootAttrs) {
        throw "Source directory does not exist: $SourceDir"
    }
    $rootInfo = [System.IO.DirectoryInfo]::new($SourceDir)
    $effectiveRoot = $rootInfo
    if ($null -ne $rootInfo.LinkTarget) {
        $resolvedRoot = $rootInfo.ResolveLinkTarget($true)
        if ($null -eq $resolvedRoot -or (-not $resolvedRoot.Exists) -or (-not ($resolvedRoot -is [System.IO.DirectoryInfo]))) {
            throw "Source directory link target is missing or not a directory: $SourceDir"
        }
        $effectiveRoot = $resolvedRoot
    } elseif (-not [bool]($rootAttrs -band [System.IO.FileAttributes]::Directory)) {
        throw "Source path is not a directory: $SourceDir"
    }

    $comparer = if ($env:OS -eq 'Windows_NT') { [System.StringComparer]::OrdinalIgnoreCase } else { [System.StringComparer]::Ordinal }
    $visited = New-Object 'System.Collections.Generic.HashSet[string]' ($comparer)

    $copySubtree = {
        param([string]$CurSrc, [string]$CurDest)
        [void][System.IO.Directory]::CreateDirectory($CurDest)
        $dirInfo = [System.IO.DirectoryInfo]::new($CurSrc)
        foreach ($item in $dirInfo.EnumerateFileSystemInfos()) {
            $effectiveItem = $item
            if ($null -ne $item.LinkTarget) {
                try {
                    $resolved = $item.ResolveLinkTarget($true)
                } catch {
                    continue
                }
                if ($null -eq $resolved -or (-not $resolved.Exists)) {
                    continue
                }
                $effectiveItem = $resolved
            }

            $childDest = [System.IO.Path]::Combine($CurDest, $item.Name)
            if ($effectiveItem -is [System.IO.DirectoryInfo]) {
                $canonicalDir = Get-NormalizedPath $effectiveItem.FullName
                if (-not $visited.Add($canonicalDir)) {
                    continue
                }
                try {
                    & $copySubtree $effectiveItem.FullName $childDest
                } finally {
                    [void]$visited.Remove($canonicalDir)
                }
            } elseif ($effectiveItem -is [System.IO.FileInfo]) {
                [System.IO.File]::Copy($effectiveItem.FullName, $childDest, $true)
                $fAttrs = [System.IO.File]::GetAttributes($childDest)
                if ($fAttrs -band [System.IO.FileAttributes]::ReadOnly) {
                    [System.IO.File]::SetAttributes($childDest, ($fAttrs -band (-bnot [System.IO.FileAttributes]::ReadOnly)))
                }
            }
        }
    }

    $rootSrcNorm = Get-NormalizedPath $rootInfo.FullName
    $rootEffectiveNorm = Get-NormalizedPath $effectiveRoot.FullName
    [void]$visited.Add($rootSrcNorm)
    $addedEffective = $visited.Add($rootEffectiveNorm)
    try {
        & $copySubtree $effectiveRoot.FullName $DestDir
    } finally {
        if ($addedEffective) { [void]$visited.Remove($rootEffectiveNorm) }
        [void]$visited.Remove($rootSrcNorm)
    }
}

function Resolve-ExtraDirs {
    param(
        [string[]]$RawDirs = @(),
        [bool]$Explicit = $false,
        [string[]]$ForbiddenPaths = @(),
        [string[]]$ExpectedSubdirs = @('rules', 'skills', 'presets'),
        [string]$HomeDir = '',
        [string]$AgentTrunkHome = ''
    )
    $resolvedHome = if ($HomeDir) { $HomeDir } else { Get-HomeDirectory }
    $inputList = @()
    if ($Explicit) {
        if ($null -eq $RawDirs -or @($RawDirs).Count -eq 0) {
            [Console]::Error.WriteLine($CommonMessages.ErrExtraDirMissing + '(empty)')
            exit 1
        }
        foreach ($d in @($RawDirs)) {
            if ([string]::IsNullOrWhiteSpace($d)) {
                [Console]::Error.WriteLine($CommonMessages.ErrExtraDirMissing + '(empty)')
                exit 1
            }
            $expanded = Expand-TildePath -RawPath $d -HomeDir $resolvedHome
            if ((Test-Path -LiteralPath $expanded -PathType Container) -or ($d -notmatch '[,;]')) {
                $inputList += $d
            } else {
                $splitParts = @($d -split '[,;]' | ForEach-Object { $_.Trim().Trim('"', "'") } | Where-Object { $_ })
                $allExist = ($splitParts.Count -gt 1)
                foreach ($sp in $splitParts) {
                    if (-not (Test-Path -LiteralPath (Expand-TildePath -RawPath $sp -HomeDir $resolvedHome) -PathType Container)) {
                        $allExist = $false
                        break
                    }
                }
                if ($allExist) {
                    $inputList += $splitParts
                } else {
                    $inputList += $d
                }
            }
        }
    } elseif (-not [string]::IsNullOrWhiteSpace($env:AGENT_TRUNK_EXTRA_DIR)) {
        $sep = [System.IO.Path]::PathSeparator
        foreach ($part in $env:AGENT_TRUNK_EXTRA_DIR.Split($sep)) {
            $trimmed = $part.Trim()
            if ($trimmed) { $inputList += $trimmed }
        }
    }
    if ($inputList.Count -eq 0) {
        return ,@()
    }

    $normForbidden = @()
    foreach ($fp in @($ForbiddenPaths)) {
        if ($fp) { $normForbidden += (Get-NormalizedPath $fp) }
    }
    $normTrunkHome = if (-not [string]::IsNullOrWhiteSpace($AgentTrunkHome)) { Get-NormalizedPath $AgentTrunkHome } else { '' }
    $dirSep = [System.IO.Path]::DirectorySeparatorChar

    $resolved = New-Object System.Collections.Generic.List[string]
    foreach ($raw in $inputList) {
        $expanded = Expand-TildePath -RawPath $raw -HomeDir $resolvedHome
        if (-not (Test-Path -LiteralPath $expanded -PathType Container)) {
            [Console]::Error.WriteLine($CommonMessages.ErrExtraDirMissing + $raw)
            exit 1
        }
        $abs = Get-NormalizedPath ((Resolve-Path -LiteralPath $expanded).ProviderPath)
        foreach ($nf in $normForbidden) {
            if ($abs -ieq $nf) {
                [Console]::Error.WriteLine($CommonMessages.ErrExtraDirSelf + $abs)
                exit 1
            }
        }
        if ($normTrunkHome) {
            if (($abs -ieq $normTrunkHome) -or
                $abs.StartsWith(($normTrunkHome + $dirSep), [System.StringComparison]::OrdinalIgnoreCase) -or
                $normTrunkHome.StartsWith(($abs + $dirSep), [System.StringComparison]::OrdinalIgnoreCase)) {
                [Console]::Error.WriteLine($CommonMessages.ErrExtraDirSelf + $abs)
                exit 1
            }
        }
        $hasExpected = $false
        foreach ($sub in @($ExpectedSubdirs)) {
            if (Test-Path -LiteralPath (Join-Path $abs $sub) -PathType Container) {
                $hasExpected = $true
                break
            }
        }
        if (-not $hasExpected) {
            Write-Warning ($CommonMessages.WarnExtraDirEmpty + $abs)
        }
        $resolved.Add($abs)
    }
    return ,([string[]]$resolved.ToArray())
}

function Resolve-AlsoLinkSkillsDir {
    param(
        [string]$RawPath = '',
        [bool]$Explicit = $false,
        [Parameter(Mandatory)][string]$RepoRoot,
        [string[]]$ForbiddenPaths = @(),
        [string[]]$ExtraDirs = @(),
        [string]$HomeDir = '',
        [string]$AgentTrunkHome = ''
    )
    if ((-not $Explicit) -and [string]::IsNullOrWhiteSpace($RawPath)) {
        return ''
    }
    if ([string]::IsNullOrWhiteSpace($RawPath)) {
        [Console]::Error.WriteLine($CommonMessages.ErrAlsoEmpty)
        exit 1
    }

    $resolvedHome = if ($HomeDir) { $HomeDir } else { Get-HomeDirectory }
    $expanded = Expand-TildePath -RawPath $RawPath -HomeDir $resolvedHome
    $attrs = Get-EntryAttributes $expanded
    if ($null -ne $attrs) {
        if ([bool]($attrs -band [System.IO.FileAttributes]::ReparsePoint)) {
            [Console]::Error.WriteLine($CommonMessages.ErrAlsoSymlink + $RawPath)
            exit 1
        }
        if (-not [bool]($attrs -band [System.IO.FileAttributes]::Directory)) {
            [Console]::Error.WriteLine($CommonMessages.ErrAlsoFile + $RawPath)
            exit 1
        }
    }

    if (Test-Path -LiteralPath $expanded -PathType Container) {
        $normAlso = Get-NormalizedPath ((Resolve-Path -LiteralPath $expanded).ProviderPath)
    } else {
        $alsoParent = Split-Path -Parent $expanded
        $alsoLeaf = Split-Path -Leaf $expanded
        if ($alsoParent -and (Test-Path -LiteralPath $alsoParent -PathType Container)) {
            $normParent = Get-NormalizedPath ((Resolve-Path -LiteralPath $alsoParent).ProviderPath)
            $normAlso = Get-NormalizedPath (Join-Path $normParent $alsoLeaf)
        } else {
            $normAlso = Get-NormalizedPath $expanded
        }
    }

    $normRepo = Get-NormalizedPath $RepoRoot
    $repoPrefix = $normRepo + [System.IO.Path]::DirectorySeparatorChar
    if (($normAlso -ieq $normRepo) -or $normAlso.StartsWith($repoPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        [Console]::Error.WriteLine($CommonMessages.ErrAlsoForbidden + $normAlso)
        exit 1
    }
    if (-not [string]::IsNullOrWhiteSpace($AgentTrunkHome)) {
        $normTrunkHome = Get-NormalizedPath $AgentTrunkHome
        $trunkPrefix = $normTrunkHome + [System.IO.Path]::DirectorySeparatorChar
        if (($normAlso -ieq $normTrunkHome) -or $normAlso.StartsWith($trunkPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            [Console]::Error.WriteLine($CommonMessages.ErrAlsoForbidden + $normAlso)
            exit 1
        }
    }
    foreach ($fp in @($ForbiddenPaths)) {
        if ($fp -and ($normAlso -ieq (Get-NormalizedPath $fp))) {
            [Console]::Error.WriteLine($CommonMessages.ErrAlsoForbidden + $normAlso)
            exit 1
        }
    }
    foreach ($ex in @($ExtraDirs)) {
        if (-not $ex) { continue }
        $normEx = Get-NormalizedPath $ex
        if (($normAlso -ieq $normEx) -or
            ($normAlso -ieq (Get-NormalizedPath (Join-Path $normEx 'skills'))) -or
            ($normAlso -ieq (Get-NormalizedPath (Join-Path $normEx 'rules'))) -or
            ($normAlso -ieq (Get-NormalizedPath (Join-Path $normEx 'presets')))) {
            [Console]::Error.WriteLine($CommonMessages.ErrAlsoExtra + $normAlso)
            exit 1
        }
    }
    return $expanded
}

function Test-ValidPresetName {
    param(
        [AllowEmptyString()][AllowNull()][string]$Name
    )
    return (-not [string]::IsNullOrEmpty($Name)) -and ($Name -cmatch '\A[A-Za-z0-9][A-Za-z0-9_-]*\z')
}

function Assert-ValidPresetName {
    param(
        [AllowEmptyString()][AllowNull()][string]$Name
    )
    if (-not (Test-ValidPresetName -Name $Name)) {
        $display = if ([string]::IsNullOrEmpty($Name)) { '(empty)' } else { $Name }
        [Console]::Error.WriteLine($CommonMessages.ErrInvalidPreset + $display)
        exit 1
    }
}

function Resolve-ResponseLang {
    param(
        [AllowEmptyString()][AllowNull()][string]$RawLang
    )
    if ($null -eq $RawLang -or $RawLang.Contains("`n") -or $RawLang.Contains("`r")) {
        $display = if ($null -eq $RawLang) { '(empty)' } else { $RawLang }
        [Console]::Error.WriteLine($CommonMessages.ErrInvalidLang + $display)
        exit 1
    }
    $norm = $RawLang.Trim().ToLowerInvariant()
    if ($norm -in @('auto', 'en', 'ja')) {
        return $norm
    }
    $display = if ([string]::IsNullOrEmpty($norm)) { '(empty)' } else { $RawLang }
    [Console]::Error.WriteLine($CommonMessages.ErrInvalidLang + $display)
    exit 1
}

function ConvertTo-NormalizedBudgetProfile {
    param(
        [AllowEmptyString()][AllowNull()][string]$RawValue
    )
    if ($null -eq $RawValue -or $RawValue.Contains("`n") -or $RawValue.Contains("`r")) {
        $display = if ($null -eq $RawValue) { '(empty)' } else { $RawValue }
        throw ($CommonMessages.ErrInvalidBudgetProfile + $display)
    }
    $norm = $RawValue.Trim().ToLowerInvariant()
    if ($norm -in @('economy', 'full')) {
        return $norm
    }
    $display = if ([string]::IsNullOrEmpty($norm)) { '(empty)' } else { $RawValue }
    throw ($CommonMessages.ErrInvalidBudgetProfile + $display)
}

function Resolve-BudgetProfile {
    param(
        [AllowEmptyString()][AllowNull()][string]$RawValue = '',
        [bool]$Explicit = $false,
        [AllowEmptyString()][AllowNull()][string]$SavedBudgetProfile = ''
    )
    if ($Explicit) {
        return (ConvertTo-NormalizedBudgetProfile -RawValue $RawValue)
    }
    if (-not [string]::IsNullOrEmpty($env:AGENT_TRUNK_BUDGET_PROFILE)) {
        return (ConvertTo-NormalizedBudgetProfile -RawValue $env:AGENT_TRUNK_BUDGET_PROFILE)
    }
    if (-not [string]::IsNullOrWhiteSpace($SavedBudgetProfile)) {
        try {
            return (ConvertTo-NormalizedBudgetProfile -RawValue $SavedBudgetProfile)
        } catch {
            [Console]::Error.WriteLine(($CommonMessages.WarnSavedBudgetFallback -f $SavedBudgetProfile))
            return 'economy'
        }
    }
    return 'economy'
}

function ConvertTo-NormalizedBacklogThreshold {
    param(
        [AllowEmptyString()][AllowNull()][string]$RawValue
    )
    if ($null -eq $RawValue -or $RawValue.Contains("`n") -or $RawValue.Contains("`r")) {
        $display = if ($null -eq $RawValue) { '(empty)' } else { $RawValue }
        throw ($CommonMessages.ErrInvalidBacklogThreshold + $display)
    }
    $norm = $RawValue.Trim()
    if ($norm -cmatch '^[1-9][0-9]{0,8}$') {
        return [int]$norm
    }
    $display = if ([string]::IsNullOrEmpty($norm)) { '(empty)' } else { $RawValue }
    throw ($CommonMessages.ErrInvalidBacklogThreshold + $display)
}

function Resolve-BacklogThreshold {
    param(
        [AllowEmptyString()][AllowNull()][string]$RawValue = '',
        [bool]$Explicit = $false,
        [AllowEmptyString()][AllowNull()][string]$SavedBacklogThreshold = ''
    )
    if ($Explicit) {
        return (ConvertTo-NormalizedBacklogThreshold -RawValue $RawValue)
    }
    if (-not [string]::IsNullOrEmpty($env:AGENT_TRUNK_BACKLOG_THRESHOLD)) {
        return (ConvertTo-NormalizedBacklogThreshold -RawValue $env:AGENT_TRUNK_BACKLOG_THRESHOLD)
    }
    if (-not [string]::IsNullOrWhiteSpace($SavedBacklogThreshold)) {
        try {
            return (ConvertTo-NormalizedBacklogThreshold -RawValue $SavedBacklogThreshold)
        } catch {
            [Console]::Error.WriteLine(($CommonMessages.WarnSavedThresholdFallback -f $SavedBacklogThreshold))
            return 3
        }
    }
    return 3
}

function ConvertTo-NormalizedBacklogAutoTrigger {
    param(
        [AllowEmptyString()][AllowNull()][string]$RawValue
    )
    if ($null -eq $RawValue -or $RawValue.Contains("`n") -or $RawValue.Contains("`r")) {
        $display = if ($null -eq $RawValue) { '(empty)' } else { $RawValue }
        throw ($CommonMessages.ErrInvalidBacklogTrigger + $display)
    }
    $norm = $RawValue.Trim().ToLowerInvariant()
    if ($norm -in @('notify', 'evolve')) {
        return $norm
    }
    $display = if ([string]::IsNullOrEmpty($norm)) { '(empty)' } else { $RawValue }
    throw ($CommonMessages.ErrInvalidBacklogTrigger + $display)
}

function Resolve-BacklogAutoTrigger {
    param(
        [AllowEmptyString()][AllowNull()][string]$RawValue = '',
        [bool]$Explicit = $false,
        [AllowEmptyString()][AllowNull()][string]$SavedBacklogAutoTrigger = ''
    )
    if ($Explicit) {
        return (ConvertTo-NormalizedBacklogAutoTrigger -RawValue $RawValue)
    }
    if (-not [string]::IsNullOrEmpty($env:AGENT_TRUNK_BACKLOG_AUTO_TRIGGER)) {
        return (ConvertTo-NormalizedBacklogAutoTrigger -RawValue $env:AGENT_TRUNK_BACKLOG_AUTO_TRIGGER)
    }
    if (-not [string]::IsNullOrWhiteSpace($SavedBacklogAutoTrigger)) {
        try {
            return (ConvertTo-NormalizedBacklogAutoTrigger -RawValue $SavedBacklogAutoTrigger)
        } catch {
            [Console]::Error.WriteLine(($CommonMessages.WarnSavedTriggerFallback -f $SavedBacklogAutoTrigger))
            return 'notify'
        }
    }
    return 'notify'
}

function Test-EffectiveRegularFile([string]$Path) {
    $attrs = Get-EntryAttributes $Path
    if ($null -eq $attrs) { return $false }
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($null -eq $item) { return $false }
    if ($null -ne $item.LinkType) {
        try {
            $resolved = $item.ResolveLinkTarget($true)
            if ($null -eq $resolved -or (-not $resolved.Exists)) { return $false }
            return ($resolved -is [System.IO.FileInfo])
        } catch {
            return $false
        }
    }
    return ($item -is [System.IO.FileInfo])
}

function Get-ModelCatalogPath {
    param(
        [Parameter(Mandatory)][string]$GenericDir
    )
    return (Join-Path (Join-Path $GenericDir 'presets') 'catalog.tsv')
}

function Read-ModelCatalog {
    param(
        [Parameter(Mandatory)][string]$CatalogPath
    )
    if (-not (Test-EffectiveRegularFile $CatalogPath)) {
        throw "Model catalog not found: $CatalogPath"
    }
    $raw = [System.IO.File]::ReadAllText($CatalogPath, [System.Text.Encoding]::UTF8)
    $lines = $raw.Split("`n")

    $modelOrder = New-Object System.Collections.Generic.List[string]
    $models = New-Object 'System.Collections.Generic.Dictionary[string, object]' ([System.StringComparer]::Ordinal)
    $presetOrder = New-Object System.Collections.Generic.List[string]
    $presets = New-Object 'System.Collections.Generic.Dictionary[string, object]' ([System.StringComparer]::Ordinal)
    $roles = New-Object 'System.Collections.Generic.Dictionary[string, object]' ([System.StringComparer]::Ordinal)
    $escalations = New-Object 'System.Collections.Generic.Dictionary[string, object]' ([System.StringComparer]::Ordinal)
    $audits = New-Object 'System.Collections.Generic.Dictionary[string, object]' ([System.StringComparer]::Ordinal)

    $lineNo = 0
    foreach ($rawLine in $lines) {
        $lineNo++
        $line = $rawLine.TrimEnd("`r")
        if ([string]::IsNullOrWhiteSpace($line) -or $line.StartsWith('#')) { continue }

        $cols = $line.Split("`t")
        $recType = $cols[0]
        $expectedColCount = switch -CaseSensitive ($recType) {
            'MODEL'    { 10 }
            'PRESET'   { 8 }
            'ROLE'     { 6 }
            'ESCALATE' { 5 }
            'AUDIT'    { 4 }
            default    { throw "Unknown catalog record type '$recType' at line $lineNo in $CatalogPath" }
        }
        if ($cols.Count -ne $expectedColCount) {
            throw "Malformed $recType record at line $lineNo in $CatalogPath (expected $expectedColCount columns, got $($cols.Count))"
        }
        for ($ci = 1; $ci -lt $expectedColCount; $ci++) {
            if ([string]::IsNullOrWhiteSpace($cols[$ci])) {
                throw "Incomplete $recType record (empty column $($ci + 1)) at line $lineNo in $CatalogPath"
            }
        }
        switch -CaseSensitive ($recType) {
            'MODEL' {
                $mid = $cols[1]
                if ($models.ContainsKey($mid)) {
                    throw "Duplicate model_id '$mid' at line $lineNo in $CatalogPath"
                }
                if (($cols[6] -cnotmatch '^[0-9]+(\.[0-9]+)?$') -or ($cols[7] -cnotmatch '^[0-9]+(\.[0-9]+)?$')) {
                    throw "Invalid MODEL USD/1M price for '$mid' at line $lineNo in ${CatalogPath}: $($cols[6])/$($cols[7])"
                }
                $modelOrder.Add($mid)
                $models[$mid] = [pscustomobject]@{
                    ModelId         = $mid
                    DisplayName     = $cols[2]
                    Vendor          = $cols[3]
                    VendorLabel     = $cols[4]
                    Band            = $cols[5]
                    InputUsdPer1M   = $cols[6]
                    OutputUsdPer1M  = $cols[7]
                    ReasoningEffort = $cols[8]
                    RoleTags        = $cols[9]
                }
            }
            'PRESET' {
                $presetId = $cols[1]
                if ($presets.ContainsKey($presetId)) {
                    throw "Duplicate preset_id '$presetId' at line $lineNo in $CatalogPath"
                }
                $presetOrder.Add($presetId)
                $presets[$presetId] = [pscustomobject]@{
                    PresetId        = $presetId
                    Kind            = $cols[2]
                    VendorKey       = $cols[3]
                    Label           = $cols[4]
                    PriceRangeUsd1M = $cols[5]
                    ImplVendor      = $cols[6]
                    Summary         = $cols[7]
                }
            }
            'ROLE' {
                $presetId = $cols[1]
                $rk = $cols[2]
                if (-not $roles.ContainsKey($presetId)) {
                    $roles[$presetId] = New-Object 'System.Collections.Generic.Dictionary[string, object]' ([System.StringComparer]::Ordinal)
                }
                $presetRoles = $roles[$presetId]
                if ($presetRoles.ContainsKey($rk)) {
                    throw "Duplicate ROLE '$rk' for preset '$presetId' at line $lineNo in $CatalogPath"
                }
                $presetRoles[$rk] = [pscustomobject]@{
                    PresetId        = $presetId
                    RoleKey         = $rk
                    DefaultModelIds = $cols[3]
                    AltTemplate     = $cols[4]
                    SubagentTier    = $cols[5]
                }
            }
            'ESCALATE' {
                $presetId = $cols[1]
                if (-not $escalations.ContainsKey($presetId)) {
                    $escalations[$presetId] = New-Object System.Collections.Generic.List[object]
                }
                $escalations[$presetId].Add([pscustomobject]@{
                    PresetId     = $presetId
                    FromModelIds = $cols[2]
                    ToModelIds   = $cols[3]
                    Note         = $cols[4]
                })
            }
            'AUDIT' {
                $presetId = $cols[1]
                if ($audits.ContainsKey($presetId)) {
                    throw "Duplicate AUDIT record for preset '$presetId' at line $lineNo in $CatalogPath"
                }
                $audits[$presetId] = [pscustomobject]@{
                    PresetId      = $presetId
                    Tier1ModelIds = $cols[2]
                    Tier2ModelIds = $cols[3]
                }
            }
        }
    }

    return [pscustomobject]@{
        ModelOrder  = [string[]]$modelOrder.ToArray()
        Models      = $models
        PresetOrder = [string[]]$presetOrder.ToArray()
        Presets     = $presets
        Roles       = $roles
        Escalations = $escalations
        Audits      = $audits
    }
}

function Get-CatalogPresetNames {
    param(
        [Parameter(Mandatory)][string]$CatalogPath
    )
    if (-not (Test-EffectiveRegularFile $CatalogPath)) {
        return ,@()
    }
    $cat = Read-ModelCatalog -CatalogPath $CatalogPath
    return ,([string[]]@($cat.PresetOrder))
}

function Test-CatalogPreset {
    param(
        [Parameter(Mandatory)][string]$CatalogPath,
        [AllowEmptyString()][AllowNull()][string]$PresetName
    )
    if ([string]::IsNullOrEmpty($PresetName)) { return $false }
    if (-not (Test-EffectiveRegularFile $CatalogPath)) { return $false }
    $cat = Read-ModelCatalog -CatalogPath $CatalogPath
    return $cat.Presets.ContainsKey($PresetName)
}

function Render-CatalogPresetMarkdown {
    param(
        [Parameter(Mandatory)][string]$CatalogPath,
        [Parameter(Mandatory)][string]$PresetName,
        [Parameter(Mandatory)][string]$OutputPath
    )
    $cat = Read-ModelCatalog -CatalogPath $CatalogPath
    if (-not $cat.Presets.ContainsKey($PresetName)) {
        throw "Unknown preset '$PresetName' in catalog: $CatalogPath"
    }
    if (-not $cat.Roles.ContainsKey($PresetName)) {
        throw "Missing ROLE entries for preset '$PresetName' in catalog: $CatalogPath"
    }
    if (-not $cat.Audits.ContainsKey($PresetName)) {
        throw "Missing AUDIT entry for preset '$PresetName' in catalog: $CatalogPath"
    }
    if ((-not $cat.Escalations.ContainsKey($PresetName)) -or ($cat.Escalations[$PresetName].Count -lt 1)) {
        throw "Missing ESCALATE entries for preset '$PresetName' in catalog: $CatalogPath"
    }

    $preset = $cat.Presets[$PresetName]
    $presetRoles = $cat.Roles[$PresetName]
    $audit = $cat.Audits[$PresetName]

    $swarmRoleDefs = @(
        @{ Key = 'commander';      Label = '**Commander**' },
        @{ Key = 'investigator';   Label = '**Investigator**' },
        @{ Key = 'implementer';    Label = '**Implementer**' },
        @{ Key = 'auditor';        Label = '**Auditor (Internal)**' },
        @{ Key = 'consistency';    Label = '**Consistency**' },
        @{ Key = 'external_audit'; Label = '**External Audit**' }
    )
    $specialistDefs = @(
        @{ Key = 'till-repo';  Label = '`till-repo`' },
        @{ Key = 'grow-roots'; Label = '`grow-roots` / `evolve-trunk`' }
    )
    foreach ($rd in (@($swarmRoleDefs) + @($specialistDefs))) {
        if (-not $presetRoles.ContainsKey($rd.Key)) {
            throw "Missing required role '$($rd.Key)' for preset '$PresetName' in catalog: $CatalogPath"
        }
    }

    $used = New-Object 'System.Collections.Generic.Dictionary[string, bool]' ([System.StringComparer]::Ordinal)
    $emDash = [string][char]0x2014

    $fmtModels = {
        param([string]$IdsStr)
        $parts = New-Object System.Collections.Generic.List[string]
        foreach ($mid in $IdsStr.Split('/')) {
            if ([string]::IsNullOrEmpty($mid) -or (-not $cat.Models.ContainsKey($mid))) {
                throw "Unknown model_id '$mid' in preset '$PresetName'"
            }
            $used[$mid] = $true
            $parts.Add($cat.Models[$mid].DisplayName)
        }
        return ($parts -join ' / ')
    }

    $fmtBands = {
        param([string]$IdsStr)
        $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
        $parts = New-Object System.Collections.Generic.List[string]
        foreach ($mid in $IdsStr.Split('/')) {
            if ([string]::IsNullOrEmpty($mid) -or (-not $cat.Models.ContainsKey($mid))) {
                throw "Unknown model_id '$mid' in preset '$PresetName'"
            }
            $used[$mid] = $true
            $band = $cat.Models[$mid].Band
            if ($seen.Add($band)) {
                $parts.Add(('`' + $band + '`'))
            }
        }
        return ($parts -join ' / ')
    }

    $expandTpl = {
        param([string]$Tpl)
        $reModel = [regex]::new('\{([a-z0-9._-]+)\}')
        $sb = New-Object System.Text.StringBuilder
        $pos = 0
        foreach ($m in $reModel.Matches($Tpl)) {
            [void]$sb.Append($Tpl, $pos, $m.Index - $pos)
            $mid = $m.Groups[1].Value
            if (-not $cat.Models.ContainsKey($mid)) {
                throw "Unknown model_id '$mid' in template: $Tpl"
            }
            $used[$mid] = $true
            [void]$sb.Append($cat.Models[$mid].DisplayName)
            $pos = $m.Index + $m.Length
        }
        [void]$sb.Append($Tpl, $pos, $Tpl.Length - $pos)
        $res = $sb.ToString()

        if ($res.Contains('{') -or $res.Contains('}')) {
            throw "Unresolved template token in: $res"
        }
        return $res
    }

    $fmtAuditModels = {
        param([string]$IdsStr)
        $parts = New-Object System.Collections.Generic.List[string]
        foreach ($mid in $IdsStr.Split('/')) {
            if ([string]::IsNullOrEmpty($mid) -or (-not $cat.Models.ContainsKey($mid))) {
                throw "Unknown model_id '$mid' in audit entry for preset '$PresetName'"
            }
            $used[$mid] = $true
            $m = $cat.Models[$mid]
            $parts.Add(($m.VendorLabel + ' ' + $emDash + ' `' + $m.DisplayName + '`'))
        }
        return ($parts -join ' or ')
    }

    $out = New-Object System.Collections.Generic.List[string]
    $out.Add('# Model Map: `' + $preset.PresetId + '` (' + $preset.Label + ' ' + $emDash + ' ' + $preset.PriceRangeUsd1M + ' per 1M in/out)')
    $out.Add('')
    $out.Add('On-demand concrete model map for **Landscaper (Heavy Harness ' + $emDash + ' internal `Swarm`)** and Sealed Independent Audit (' + $preset.Summary + '). Stored at `~/.agent-trunk/model-map.md` and never injected into always-on target rules; invariants, escalation mechanics, and audit protocols live in `model-routing.md`, `principles.md`, `AUDIT.md`, and `commander/references/swarm-routing.md`.')
    $out.Add('')
    $out.Add('## Swarm Role Assignments')
    $out.Add('')
    $out.Add('| Role | Default Model | Band | Higher or Reserve | Subagent Abstract Tier |')
    $out.Add('| --- | --- | --- | --- | --- |')
    foreach ($rd in $swarmRoleDefs) {
        $r = $presetRoles[$rd.Key]
        $dm = & $fmtModels $r.DefaultModelIds
        $bd = & $fmtBands $r.DefaultModelIds
        $alt = & $expandTpl $r.AltTemplate
        $out.Add('| ' + $rd.Label + ' | **' + $dm + '** | ' + $bd + ' | ' + $alt + ' | `' + $r.SubagentTier + '` |')
    }
    $out.Add('')
    $out.Add('## Standalone Specialist Skills')
    $out.Add('')
    $out.Add('| Specialist Skill | Default Model | Band |')
    $out.Add('| --- | --- | --- |')
    foreach ($sd in $specialistDefs) {
        $r = $presetRoles[$sd.Key]
        $dm = & $fmtModels $r.DefaultModelIds
        $bd = & $fmtBands $r.DefaultModelIds
        $out.Add('| ' + $sd.Label + ' | **' + $dm + '** | ' + $bd + ' |')
    }
    $out.Add('')
    $out.Add('## Two-Failure 0 -> 1 Escalation Mapping')
    $out.Add('')
    foreach ($esc in $cat.Escalations[$PresetName]) {
        $fromFmt = & $fmtModels $esc.FromModelIds
        if ($esc.ToModelIds -ceq '-') {
            if ($esc.Note -ceq '-') {
                $out.Add('- `' + $fromFmt + '` -> none')
            } else {
                $noteFmt = & $expandTpl $esc.Note
                $out.Add('- `' + $fromFmt + '` -> none (' + $noteFmt + ')')
            }
        } elseif ($esc.Note -ceq '-') {
            $toFmt = & $fmtModels $esc.ToModelIds
            $out.Add('- `' + $fromFmt + '` -> `' + $toFmt + '`')
        } else {
            $toFmt = & $fmtModels $esc.ToModelIds
            $noteFmt = & $expandTpl $esc.Note
            $out.Add('- `' + $fromFmt + '` -> `' + $toFmt + '` (' + $noteFmt + ')')
        }
    }
    $out.Add('')
    $out.Add('## Cross-Vendor External Audit Backend')
    $out.Add('')
    $out.Add('- **Implementation Vendor**: ' + $preset.ImplVendor)
    if ($audit.Tier1ModelIds -ceq $audit.Tier2ModelIds) {
        $t2Fmt = & $fmtAuditModels $audit.Tier2ModelIds
        $out.Add('- **External Audit Model(s)**: Tier 1 (budget) / Tier 2 (final-gate): ' + $t2Fmt)
    } else {
        $t1Fmt = & $fmtAuditModels $audit.Tier1ModelIds
        $t2Fmt = & $fmtAuditModels $audit.Tier2ModelIds
        $out.Add('- **External Audit Model(s)**: Tier 1 (budget): ' + $t1Fmt + ' / Tier 2 (final-gate): ' + $t2Fmt)
    }
    $out.Add('')
    $out.Add('## Referenced Models (Catalog Metadata)')
    $out.Add('')
    $out.Add('| Model | Vendor | Band | Reasoning Effort | List Price (USD / 1M in/out) |')
    $out.Add('| --- | --- | --- | --- | --- |')
    foreach ($mid in $cat.ModelOrder) {
        if ($used.ContainsKey($mid) -and $used[$mid]) {
            $m = $cat.Models[$mid]
            $out.Add('| `' + $m.DisplayName + '` | ' + $m.VendorLabel + ' | `' + $m.Band + '` | `' + $m.ReasoningEffort + '` | `$' + $m.InputUsdPer1M + ' / $' + $m.OutputUsdPer1M + '` |')
        }
    }

    $content = ($out -join "`n") + "`n"
    $parent = Split-Path -Parent $OutputPath
    if ($parent -and (-not (Test-Path -LiteralPath $parent))) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $tmpDir = if ($parent) { $parent } else { '.' }
    $tmpPath = Join-Path $tmpDir ('.model-map.tmp.' + $PID + '.' + [guid]::NewGuid().ToString('N'))
    try {
        [System.IO.File]::WriteAllText($tmpPath, $content, (New-Object System.Text.UTF8Encoding $false))
        [System.IO.File]::Move($tmpPath, $OutputPath, $true)
    } catch {
        if (Test-Path -LiteralPath $tmpPath -PathType Leaf) {
            Remove-Item -LiteralPath $tmpPath -Force -ErrorAction SilentlyContinue
        }
        throw
    }
}

function Get-AvailablePresetNames {
    param(
        [Parameter(Mandatory)][string]$GenericDir,
        [string[]]$ExtraDirs = @()
    )
    $names = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    [void]$names.Add('host-default')
    $catalogPath = Get-ModelCatalogPath -GenericDir $GenericDir
    $catalogNames = Get-CatalogPresetNames -CatalogPath $catalogPath
    foreach ($cn in $catalogNames) {
        if ($cn -cmatch '\A[A-Za-z0-9][A-Za-z0-9_-]*\z') {
            [void]$names.Add($cn)
        }
    }
    foreach ($root in @($ExtraDirs)) {
        if (-not $root) { continue }
        $presetsDir = Join-Path $root 'presets'
        if (-not (Test-Path -LiteralPath $presetsDir -PathType Container)) { continue }
        foreach ($item in (Get-ChildItem -LiteralPath $presetsDir -Force)) {
            if ($item.Name.StartsWith('.')) { continue }
            if (-not $item.Name.EndsWith('.md', [System.StringComparison]::OrdinalIgnoreCase)) { continue }
            if (-not (Test-EffectiveRegularFile $item.FullName)) { continue }
            $baseName = $item.Name.Substring(0, $item.Name.Length - 3)
            if ($baseName -cmatch '\A[A-Za-z0-9][A-Za-z0-9_-]*\z') {
                [void]$names.Add($baseName)
            }
        }
    }
    $arr = [string[]]@($names)
    [System.Array]::Sort($arr, [System.StringComparer]::Ordinal)
    return ,$arr
}

function Invoke-MaterializeGeneratedRules {
    param(
        [Parameter(Mandatory)][string]$AgentTrunkHome,
        [Parameter(Mandatory)][string]$GenericDir,
        [AllowEmptyString()][string]$PresetName = 'host-default',
        [AllowEmptyString()][string]$PresetPath = '',
        [string]$PresetSource = '',
        [string]$PresetKind = '',
        [string]$ResponseLang = 'auto'
    )
    $ResponseLang = Resolve-ResponseLang -RawLang $ResponseLang
    $generatedRulesDir = [System.IO.Path]::Combine($AgentTrunkHome, 'generated', 'rules')
    $legacyPresetFile = Join-Path $generatedRulesDir 'model-preset.md'
    $modelMapFile = Join-Path $AgentTrunkHome 'model-map.md'
    $generatedLangFile = Join-Path $generatedRulesDir 'response-language.md'

    # Always remove legacy always-on generated/rules/model-preset.md artifact.
    if ($null -ne (Get-EntryAttributes $legacyPresetFile)) {
        Remove-Item -LiteralPath $legacyPresetFile -Force -ErrorAction SilentlyContinue
    }

    $effectivePresetKind = if (-not [string]::IsNullOrWhiteSpace($PresetKind)) {
        $PresetKind
    } elseif ([string]::IsNullOrWhiteSpace($PresetName) -or ($PresetName -ceq 'host-default')) {
        'none'
    } elseif ((-not [string]::IsNullOrWhiteSpace($PresetPath)) -and ([System.IO.Path]::GetFileName($PresetPath) -ieq 'catalog.tsv')) {
        'catalog'
    } else {
        'file'
    }

    $effectivePresetSource = $PresetSource
    $modelMapOutPath = ''
    if (($effectivePresetKind -ceq 'none') -or ($PresetName -ceq 'host-default')) {
        if ($null -ne (Get-EntryAttributes $modelMapFile)) {
            Remove-Item -LiteralPath $modelMapFile -Force -ErrorAction SilentlyContinue
        }
        $effectivePresetSource = 'host-default'
        $modelMapOutPath = ''
    } elseif ($effectivePresetKind -ceq 'catalog') {
        if ([string]::IsNullOrWhiteSpace($PresetPath) -or (-not (Test-EffectiveRegularFile $PresetPath))) {
            throw "Resolved model catalog not found: $PresetPath"
        }
        Render-CatalogPresetMarkdown `
            -CatalogPath $PresetPath `
            -PresetName $PresetName `
            -OutputPath $modelMapFile
        $modelMapOutPath = $modelMapFile
        $effectivePresetSource = 'built-in'
    } else {
        if ([string]::IsNullOrWhiteSpace($PresetPath) -or (-not (Test-EffectiveRegularFile $PresetPath))) {
            throw "Resolved preset file not found: $PresetPath"
        }
        if (-not (Test-Path -LiteralPath $AgentTrunkHome -PathType Container)) {
            New-Item -ItemType Directory -Path $AgentTrunkHome -Force | Out-Null
        }
        $tmpMap = Join-Path $AgentTrunkHome ('.model-map.tmp.' + $PID + '.' + [guid]::NewGuid().ToString('N'))
        try {
            $ovBytes = [System.IO.File]::ReadAllBytes($PresetPath)
            [System.IO.File]::WriteAllBytes($tmpMap, $ovBytes)
            [System.IO.File]::Move($tmpMap, $modelMapFile, $true)
        } catch {
            if (Test-Path -LiteralPath $tmpMap -PathType Leaf) {
                Remove-Item -LiteralPath $tmpMap -Force -ErrorAction SilentlyContinue
            }
            throw
        }
        $modelMapOutPath = $modelMapFile
        $effectivePresetSource = 'overlay'
    }

    $langRulePath = ''
    if ($ResponseLang -in @('en', 'ja')) {
        Write-ResponseLanguageRule -DestPath $generatedLangFile -Lang $ResponseLang
        $langRulePath = $generatedLangFile
    } else {
        if ($null -ne (Get-EntryAttributes $generatedLangFile)) {
            Remove-Item -LiteralPath $generatedLangFile -Force -ErrorAction SilentlyContinue
        }
    }

    return [pscustomobject]@{
        PresetPath        = $modelMapOutPath
        PresetSource      = $effectivePresetSource
        LangRulePath      = $langRulePath
        GeneratedRulesDir = $generatedRulesDir
    }
}

function ConvertTo-StrippedRuleBody {
    param(
        [Parameter(Mandatory)][string]$RulePath
    )
    $raw = [System.IO.File]::ReadAllText($RulePath, [System.Text.Encoding]::UTF8)
    $normalized = ($raw -replace "`r`n", "`n") -replace "`r", "`n"
    $lines = $normalized.Split("`n")
    $n = $lines.Length
    if ($n -gt 0 -and $normalized.EndsWith("`n") -and $lines[$n - 1] -eq '') {
        $n--
    }
    $start = 0
    if ($n -ge 2 -and $lines[0] -ceq '---') {
        for ($i = 1; $i -lt $n; $i++) {
            if ($lines[$i] -ceq '---') {
                $start = $i + 1
                break
            }
        }
    }
    while ($start -lt $n -and $lines[$start] -ceq '') { $start++ }
    $finish = $n - 1
    while ($finish -ge $start -and $lines[$finish] -ceq '') { $finish-- }
    if ($finish -lt $start) {
        return ''
    }
    $out = New-Object System.Collections.Generic.List[string]
    for ($i = $start; $i -le $finish; $i++) {
        $out.Add($lines[$i])
    }
    return ($out -join "`n")
}

function Sync-ManagedRulesFile {
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$DestPath,
        [Parameter(Mandatory)][string[]]$RuleFiles,
        [string]$Timestamp = ''
    )
    if ([string]::IsNullOrWhiteSpace($DestPath)) {
        throw 'Sync-ManagedRulesFile requires a non-empty DestPath.'
    }
    if ($null -eq $RuleFiles -or @($RuleFiles).Count -eq 0) {
        throw 'Sync-ManagedRulesFile requires at least one rule file.'
    }

    $destAttrs = Get-EntryAttributes $DestPath
    if ($null -ne $destAttrs) {
        if ([bool]($destAttrs -band [System.IO.FileAttributes]::ReparsePoint)) {
            Write-Warning ($CommonMessages.WarnManagedBlockCorrupt + $DestPath)
            throw "Refusing to update symlink or reparse point: $DestPath"
        }
        if ([bool]($destAttrs -band [System.IO.FileAttributes]::Directory)) {
            Write-Warning ($CommonMessages.WarnManagedBlockCorrupt + $DestPath)
            throw "Refusing to update directory path: $DestPath"
        }
    }

    foreach ($rf in @($RuleFiles)) {
        if ([string]::IsNullOrWhiteSpace($rf) -or (-not (Test-EffectiveRegularFile $rf))) {
            throw "Rule file not found for managed block sync: $rf"
        }
    }

    $beginMarker = '<!-- BEGIN agent-trunk managed rules -->'
    $endMarker = '<!-- END agent-trunk managed rules -->'

    $bodies = New-Object System.Collections.Generic.List[string]
    foreach ($rf in @($RuleFiles)) {
        $body = ConvertTo-StrippedRuleBody -RulePath $rf
        if ($body.Contains($beginMarker) -or $body.Contains($endMarker)) {
            throw "Rule source file contains reserved managed block marker: $rf"
        }
        if ($body.Length -gt 0) {
            $bodies.Add($body)
        }
    }

    $blockLines = New-Object System.Collections.Generic.List[string]
    $blockLines.Add($beginMarker)
    if ($bodies.Count -gt 0) {
        $blockLines.Add(($bodies -join "`n`n---`n`n"))
    }
    $blockLines.Add($endMarker)
    $blockText = ($blockLines -join "`n") + "`n"
    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
    $blockBytes = $utf8NoBom.GetBytes($blockText)

    $destParent = Split-Path -Parent $DestPath
    $tmpDir = if ($destParent) { $destParent } else { '.' }
    if ($null -eq $destAttrs) {
        if ($destParent -and (-not (Test-Path -LiteralPath $destParent))) {
            New-Item -ItemType Directory -Path $destParent -Force | Out-Null
        }
        $tmpNew = Join-Path $tmpDir ('.managed-rules.tmp.' + $PID + '.' + [guid]::NewGuid().ToString('N'))
        try {
            [System.IO.File]::WriteAllBytes($tmpNew, $blockBytes)
            [System.IO.File]::Move($tmpNew, $DestPath, $true)
        } catch {
            if (Test-Path -LiteralPath $tmpNew -PathType Leaf) {
                Remove-Item -LiteralPath $tmpNew -Force -ErrorAction SilentlyContinue
            }
            throw
        }
        Add-DeployStat -Kind 'rules' -Metric 'new'
        if ($script:DetailOutput) {
            Write-Host "[write]  $DestPath"
        }
        return
    }

    $origBytes = [System.IO.File]::ReadAllBytes($DestPath)
    $origText = $utf8NoBom.GetString($origBytes)
    $rawLines = $origText.Split("`n")
    $lineCount = $rawLines.Length
    $hadTrailingLf = $origText.EndsWith("`n")
    if ($hadTrailingLf -and $lineCount -gt 0 -and $rawLines[$lineCount - 1] -eq '') {
        $lineCount--
    }

    $beginCount = 0
    $endCount = 0
    $beginIdx = -1
    $endIdx = -1
    $malformed = $false

    for ($i = 0; $i -lt $lineCount; $i++) {
        $cleanLine = $rawLines[$i].TrimEnd("`r")
        $hasB = $cleanLine.Contains($beginMarker)
        $hasE = $cleanLine.Contains($endMarker)
        if ($hasB -and $hasE) {
            $beginCount++
            $endCount++
            $malformed = $true
        } elseif ($hasB) {
            $beginCount++
            if ($beginIdx -lt 0) { $beginIdx = $i }
            if ($cleanLine -cne $beginMarker) { $malformed = $true }
        } elseif ($hasE) {
            $endCount++
            if ($endIdx -lt 0) { $endIdx = $i }
            if ($cleanLine -cne $endMarker) { $malformed = $true }
        }
    }

    if ($malformed -or ($beginCount -gt 1) -or ($endCount -gt 1) -or ($beginCount -ne $endCount) -or (($beginCount -eq 1) -and ($beginIdx -ge $endIdx))) {
        Write-Warning ($CommonMessages.WarnManagedBlockCorrupt + $DestPath)
        throw "Corrupted managed rules markers in: $DestPath"
    }

    $tmpDir = if ($destParent) { $destParent } else { '.' }
    $tmpOut = Join-Path $tmpDir ('.managed-rules.tmp.' + $PID + '.' + [guid]::NewGuid().ToString('N'))

    if (($beginCount -eq 1) -and ($endCount -eq 1)) {
        $outLines = New-Object System.Collections.Generic.List[string]
        for ($i = 0; $i -lt $beginIdx; $i++) {
            $outLines.Add($rawLines[$i])
        }
        foreach ($bl in $blockText.TrimEnd("`n").Split("`n")) {
            $outLines.Add($bl)
        }
        for ($i = $endIdx + 1; $i -lt $lineCount; $i++) {
            $outLines.Add($rawLines[$i])
        }
        $newBytes = $utf8NoBom.GetBytes((($outLines -join "`n") + "`n"))
        if ([System.Linq.Enumerable]::SequenceEqual($origBytes, $newBytes)) {
            Add-DeployStat -Kind 'rules' -Metric 'ok'
            return
        }
        try {
            [System.IO.File]::WriteAllBytes($tmpOut, $newBytes)
            [System.IO.File]::Move($tmpOut, $DestPath, $true)
        } catch {
            if (Test-Path -LiteralPath $tmpOut -PathType Leaf) {
                Remove-Item -LiteralPath $tmpOut -Force -ErrorAction SilentlyContinue
            }
            throw
        }
        Add-DeployStat -Kind 'rules' -Metric 'upd'
        if ($script:DetailOutput) {
            Write-Host "[update] $DestPath"
        }
        return
    }

    # Existing user file with no managed markers: back up (.bak) and append block preserving 100% of existing bytes.
    $ts = if (-not [string]::IsNullOrWhiteSpace($Timestamp)) { $Timestamp } else { Get-Date -Format 'yyyyMMdd_HHmmss' }
    $backup = New-BackupPath -BasePath $DestPath -Timestamp $ts -Separator '.' -Extension '.bak'
    Copy-Item -LiteralPath $DestPath -Destination $backup -Force
    Add-DeployStat -Kind 'rules' -Metric 'bak'
    Write-Host "[backup] $backup"

    $ms = New-Object System.IO.MemoryStream
    try {
        if ($origBytes.Length -gt 0) {
            $ms.Write($origBytes, 0, $origBytes.Length)
            if ($origBytes[$origBytes.Length - 1] -ne 0x0A) {
                $sepBytes = $utf8NoBom.GetBytes("`n`n")
                $ms.Write($sepBytes, 0, $sepBytes.Length)
            } else {
                $lastIsBlank = ($lineCount -gt 0) -and ($rawLines[$lineCount - 1].TrimEnd("`r") -ceq '')
                if (-not $lastIsBlank) {
                    $sepBytes = $utf8NoBom.GetBytes("`n")
                    $ms.Write($sepBytes, 0, $sepBytes.Length)
                }
            }
        }
        $ms.Write($blockBytes, 0, $blockBytes.Length)
        $finalBytes = $ms.ToArray()
    } finally {
        $ms.Dispose()
    }

    try {
        [System.IO.File]::WriteAllBytes($tmpOut, $finalBytes)
        [System.IO.File]::Move($tmpOut, $DestPath, $true)
    } catch {
        if (Test-Path -LiteralPath $tmpOut -PathType Leaf) {
            Remove-Item -LiteralPath $tmpOut -Force -ErrorAction SilentlyContinue
        }
        throw
    }
    Add-DeployStat -Kind 'rules' -Metric 'new'
    if ($script:DetailOutput) {
        Write-Host "[append] $DestPath"
    }
}

function Sync-OverlayManagedRulesFile {
    param(
        [Parameter(Mandatory)][string]$DestPath,
        [Parameter(Mandatory)][string]$GenericDir,
        [string[]]$ExtraDirs = @(),
        [string]$LangRulePath = '',
        [string]$Timestamp = ''
    )
    $baseRulesDir = Join-Path $GenericDir 'rules'
    if (-not (Test-Path -LiteralPath $baseRulesDir -PathType Container)) {
        throw "Rules directory not found: $baseRulesDir"
    }

    $map = New-Object 'System.Collections.Generic.Dictionary[string, string]' ([System.StringComparer]::Ordinal)
    foreach ($f in @(Get-ChildItem -LiteralPath $baseRulesDir -Filter '*.md' -File -ErrorAction SilentlyContinue | Sort-Object -Property Name)) {
        $map[$f.Name] = $f.FullName
    }
    foreach ($extra in @($ExtraDirs)) {
        if ([string]::IsNullOrWhiteSpace($extra)) { continue }
        $exRulesDir = Join-Path $extra 'rules'
        if (-not (Test-Path -LiteralPath $exRulesDir -PathType Container)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $exRulesDir -Filter '*.md' -File -ErrorAction SilentlyContinue | Sort-Object -Property Name)) {
            $map[$f.Name] = $f.FullName
        }
    }
    if ((-not [string]::IsNullOrWhiteSpace($LangRulePath)) -and (Test-EffectiveRegularFile $LangRulePath)) {
        $map['response-language.md'] = $LangRulePath
    }

    $priorityNames = @('principles.md', 'model-routing.md', 'roots.md', 'response-language.md')
    $ordered = New-Object System.Collections.Generic.List[string]
    foreach ($pn in $priorityNames) {
        if ($map.ContainsKey($pn)) {
            $ordered.Add($map[$pn])
        }
    }

    $restKeys = New-Object System.Collections.Generic.List[string]
    foreach ($k in $map.Keys) {
        if ($priorityNames -cnotcontains $k) {
            $restKeys.Add($k)
        }
    }
    $restKeys.Sort([System.StringComparer]::Ordinal)
    foreach ($rk in $restKeys) {
        $ordered.Add($map[$rk])
    }

    if ($ordered.Count -eq 0) {
        throw "No rule files found to merge into managed block: $baseRulesDir"
    }

    Sync-ManagedRulesFile -DestPath $DestPath -RuleFiles ([string[]]$ordered.ToArray()) -Timestamp $Timestamp
}

function Find-PresetFilePath {
    param(
        [Parameter(Mandatory)][string]$GenericDir,
        [string[]]$ExtraDirs = @(),
        [Parameter(Mandatory)][string]$PresetName
    )
    if ($PresetName -ceq 'host-default') {
        return [pscustomobject]@{
            Path   = ''
            Source = 'host-default'
            Kind   = 'none'
        }
    }
    $resolvedPath = ''
    $source = ''
    $kind = ''
    $catalogPath = Get-ModelCatalogPath -GenericDir $GenericDir
    if (Test-CatalogPreset -CatalogPath $catalogPath -PresetName $PresetName) {
        $resolvedPath = $catalogPath
        $source = 'built-in'
        $kind = 'catalog'
    }
    foreach ($extra in @($ExtraDirs)) {
        if (-not $extra) { continue }
        $extraCandidate = Join-Path (Join-Path $extra 'presets') "$PresetName.md"
        if (Test-EffectiveRegularFile $extraCandidate) {
            $resolvedPath = $extraCandidate
            $source = 'overlay'
            $kind = 'file'
        }
    }
    return [pscustomobject]@{
        Path   = $resolvedPath
        Source = $source
        Kind   = $kind
    }
}

function Resolve-PresetFile {
    param(
        [Parameter(Mandatory)][string]$GenericDir,
        [string[]]$ExtraDirs = @(),
        [AllowEmptyString()][string]$PresetName = '',
        [bool]$PresetExplicit = $false,
        [bool]$RequirePreset = $false,
        [AllowEmptyString()][string]$SavedPreset = '',
        [AllowEmptyString()][string]$SavedPresetSource = ''
    )
    if ((-not $RequirePreset) -and (-not $PresetExplicit)) {
        return [pscustomobject]@{
            Name   = ''
            Path   = ''
            Source = ''
            Kind   = ''
        }
    }

    $fromSavedManifest = $false
    $activePreset = ''
    if ($PresetExplicit) {
        $activePreset = $PresetName
    } elseif (-not [string]::IsNullOrEmpty($PresetName)) {
        $activePreset = $PresetName
    } elseif (-not [string]::IsNullOrEmpty($env:AGENT_TRUNK_PRESET)) {
        $activePreset = $env:AGENT_TRUNK_PRESET
    } elseif (-not [string]::IsNullOrEmpty($SavedPreset)) {
        if (Test-ValidPresetName -Name $SavedPreset) {
            $activePreset = $SavedPreset
            $fromSavedManifest = $true
        } else {
            [Console]::Error.WriteLine(($CommonMessages.WarnSavedPresetFallback -f $SavedPreset))
            $activePreset = 'host-default'
        }
    } else {
        $activePreset = 'host-default'
    }

    Assert-ValidPresetName -Name $activePreset

    if ($fromSavedManifest -and ($SavedPresetSource -ceq 'custom override')) {
        [Console]::Error.WriteLine(($CommonMessages.WarnLegacyCustomOverride -f $activePreset))
    }

    $lookup = Find-PresetFilePath -GenericDir $GenericDir -ExtraDirs $ExtraDirs -PresetName $activePreset
    $resolvedPath = $lookup.Path
    $source = $lookup.Source
    $kind = $lookup.Kind

    if (($kind -cne 'none') -and (-not $resolvedPath) -and $fromSavedManifest) {
        [Console]::Error.WriteLine(($CommonMessages.WarnSavedPresetFallback -f $activePreset))
        $activePreset = 'host-default'
        $fromSavedManifest = $false
        $lookup = Find-PresetFilePath -GenericDir $GenericDir -ExtraDirs $ExtraDirs -PresetName $activePreset
        $resolvedPath = $lookup.Path
        $source = $lookup.Source
        $kind = $lookup.Kind
    }

    if (($RequirePreset -or $PresetExplicit) -and ($kind -cne 'none') -and (-not $resolvedPath)) {
        $available = Get-AvailablePresetNames -GenericDir $GenericDir -ExtraDirs $ExtraDirs
        $errMsg = $CommonMessages.ErrPresetNotFound + $activePreset
        if ($available.Count -gt 0) {
            $errMsg += "`n" + $CommonMessages.ErrAvailablePresets + ($available -join ', ')
        }
        throw $errMsg
    }

    return [pscustomobject]@{
        Name   = $activePreset
        Path   = $resolvedPath
        Source = $source
        Kind   = $kind
    }
}

function Write-ResponseLanguageRule {
    param(
        [Parameter(Mandatory)][string]$DestPath,
        [Parameter(Mandatory)][ValidateSet('en', 'ja')][string]$Lang
    )
    $langName = if ($Lang -eq 'ja') { 'Japanese' } else { 'English' }
    $lines = @(
        '---',
        'trigger: always_on',
        "description: Preferred response language override ($langName)",
        '---',
        '',
        '# Response Language',
        '',
        "Always respond in $langName unless the user explicitly asks for another language."
    )
    $content = ($lines -join "`n") + "`n"
    Write-Utf8NoBomFile -Path $DestPath -Content $content
}

function Remove-ManagedEntry([string]$Path, [string]$ExpectedCopyHash = '') {
    $attrs = Get-EntryAttributes $Path
    if ($null -eq $attrs) { return $true }
    $isReparse = [bool]($attrs -band [System.IO.FileAttributes]::ReparsePoint)
    $isDir = [bool]($attrs -band [System.IO.FileAttributes]::Directory)
    if ($isReparse) {
        if ($isDir) {
            [System.IO.Directory]::Delete($Path, $false)
        } else {
            [System.IO.File]::Delete($Path)
        }
        return $true
    }
    if ((-not $isDir) -and $ExpectedCopyHash) {
        try {
            if ((Get-FileSha256 $Path) -ieq $ExpectedCopyHash) {
                [System.IO.File]::Delete($Path)
                return $true
            }
        } catch {
            # Treat unreadable files as user-owned; do not delete.
        }
    }
    if ($isDir -and $ExpectedCopyHash) {
        $actualHash = $null
        try {
            $actualHash = Get-DirectorySha256 $Path
        } catch {
            # Treat unreadable directories as user-owned; do not delete.
            $actualHash = $null
        }
        if ($null -ne $actualHash -and ($actualHash -ieq $ExpectedCopyHash)) {
            $trimmedPath = $Path.TrimEnd('\', '/')
            $parentDir = Split-Path -Parent $trimmedPath
            $leafName = Split-Path -Leaf $trimmedPath
            if ([string]::IsNullOrWhiteSpace($parentDir) -or [string]::IsNullOrWhiteSpace($leafName)) {
                throw "Cannot stage removal for root or invalid directory path: $Path"
            }
            $stagingPath = Join-Path $parentDir ('.agent-trunk-removing-{0}-{1}' -f $leafName, [System.Guid]::NewGuid().ToString('N'))
            $movedToStaging = $false
            try {
                [System.IO.Directory]::Move($trimmedPath, $stagingPath)
                $movedToStaging = $true
                [System.IO.Directory]::Delete($stagingPath, $true)
                return $true
            } catch {
                $removeErr = $_
                if ($movedToStaging -and ($null -ne (Get-EntryAttributes $stagingPath))) {
                    $stillIntact = $false
                    try {
                        $stagingHash = Get-DirectorySha256 $stagingPath
                        $stillIntact = ($null -ne $stagingHash -and ($stagingHash -ieq $ExpectedCopyHash))
                    } catch {
                        $stillIntact = $false
                    }
                    if ($stillIntact) {
                        $rolledBack = $false
                        try {
                            [System.IO.Directory]::Move($stagingPath, $trimmedPath)
                            $rolledBack = $true
                        } catch {
                            $rolledBack = $false
                        }
                        if (-not $rolledBack) {
                            Write-Warning "Managed directory could not be deleted or rolled back from staging: $stagingPath"
                        }
                    } else {
                        Write-Warning "Managed directory was partially deleted in staging and could not be fully removed: $stagingPath"
                    }
                }
                throw $removeErr
            }
        }
    }
    return $false
}

function Clear-StagingDirectories([string]$Dest) {
    if (-not (Test-Path -LiteralPath $Dest -PathType Container)) { return }
    $dirInfo = [System.IO.DirectoryInfo]::new($Dest)
    foreach ($entry in $dirInfo.EnumerateFileSystemInfos()) {
        if (-not ($entry.Name.StartsWith('.agent-trunk-removing-', [System.StringComparison]::Ordinal) -or $entry.Name.StartsWith('.agent-trunk-staging-', [System.StringComparison]::Ordinal))) {
            continue
        }
        $entryAttrs = $entry.Attributes
        if (-not [bool]($entryAttrs -band [System.IO.FileAttributes]::Directory)) { continue }
        if ([bool]($entryAttrs -band [System.IO.FileAttributes]::ReparsePoint) -or ($null -ne $entry.LinkTarget)) {
            [System.IO.Directory]::Delete($entry.FullName, $false)
            continue
        }
        if ($null -eq (Get-DirectorySha256 $entry.FullName)) {
            throw "Refusing to delete staging directory containing reparse point: $($entry.FullName)"
        }
        [System.IO.Directory]::Delete($entry.FullName, $true)
    }
}

function Read-OverlayManifest([string]$ManifestPath) {
    if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
        return $null
    }
    try {
        $raw = [System.IO.File]::ReadAllText($ManifestPath)
        $obj = $raw | ConvertFrom-Json
        if ($obj -is [System.Management.Automation.PSCustomObject]) {
            return $obj
        }
    } catch {
        # Ignore malformed manifest
    }
    return $null
}

function Convert-ManifestPropertyToHashtable($Manifest, [string]$PropertyName) {
    $ht = @{}
    if ($null -ne $Manifest -and $null -ne $Manifest.PSObject.Properties[$PropertyName] -and $null -ne $Manifest.$PropertyName) {
        foreach ($prop in $Manifest.$PropertyName.PSObject.Properties) {
            $ht[$prop.Name] = [string]$prop.Value
        }
    }
    return $ht
}

function Merge-StringHashtable([hashtable]$Base, [hashtable]$Overlay) {
    $merged = @{}
    if ($null -ne $Base) {
        foreach ($k in $Base.Keys) { $merged[$k] = [string]$Base[$k] }
    }
    if ($null -ne $Overlay) {
        foreach ($k in $Overlay.Keys) { $merged[$k] = [string]$Overlay[$k] }
    }
    return $merged
}

function ConvertTo-SortedOrderedHashtable([hashtable]$Table) {
    $sorted = [ordered]@{}
    if ($null -ne $Table) {
        foreach ($k in ($Table.Keys | Sort-Object)) {
            $sorted[$k] = $Table[$k]
        }
    }
    return $sorted
}

function Write-OverlayManifest {
    param(
        [Parameter(Mandatory)][string]$ManifestPath,
        [Parameter(Mandatory)][System.Collections.Specialized.OrderedDictionary]$Payload
    )
    New-Item -ItemType Directory -Path (Split-Path -Parent $ManifestPath) -Force | Out-Null
    $json = $Payload | ConvertTo-Json -Depth 6
    $tmpPath = "$ManifestPath.tmp.$PID"
    Write-Utf8NoBomFile -Path $tmpPath -Content ($json + "`n")
    Move-Item -LiteralPath $tmpPath -Destination $ManifestPath -Force
}

function Backup-UnmanagedCollision {
    param(
        [Parameter(Mandatory)][string]$BackupBaseDir,
        [Parameter(Mandatory)][string]$Kind,
        [Parameter(Mandatory)][string]$EntryDest,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Timestamp
    )
    $backupRoot = Join-Path $BackupBaseDir ('{0}_unmanaged_backup_{1}' -f $Kind, $Timestamp)
    $createdRoot = -not (Test-Path -LiteralPath $backupRoot -PathType Container)
    if ($createdRoot) {
        New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null
    }
    $target = New-BackupPath -BasePath (Join-Path $backupRoot $Name) -Timestamp '' -Separator ''
    try {
        Move-Item -LiteralPath $EntryDest -Destination $target
    } catch {
        if ($createdRoot -and (Test-Path -LiteralPath $backupRoot -PathType Container)) {
            try {
                if (@(Get-ChildItem -LiteralPath $backupRoot -Force).Count -eq 0) {
                    [System.IO.Directory]::Delete($backupRoot, $false)
                }
            } catch {}
        }
        throw
    }
    Write-Host "$($script:Ui.Yellow)[backup] $EntryDest -> $target$($script:Ui.Reset)"
}

function Prepare-OverlayDir {
    param(
        [Parameter(Mandatory)][string]$Dest,
        [Parameter(Mandatory)][bool]$IsManaged,
        [Parameter(Mandatory)][string]$Timestamp
    )
    $parent = Split-Path -Parent $Dest
    if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $attrs = Get-EntryAttributes $Dest
    if ($null -ne $attrs) {
        $isReparse = [bool]($attrs -band [System.IO.FileAttributes]::ReparsePoint)
        $isDir = [bool]($attrs -band [System.IO.FileAttributes]::Directory)
        if ($isReparse) {
            if ($isDir) {
                [System.IO.Directory]::Delete($Dest, $false)
            } else {
                [System.IO.File]::Delete($Dest)
            }
            New-Item -ItemType Directory -Path $Dest -Force | Out-Null
        } elseif ($isDir -and $IsManaged) {
            # Already our managed overlay directory; preserve unmanaged user entries.
        } else {
            $backupPath = New-BackupPath -BasePath $Dest -Timestamp $Timestamp -Separator '_backup_'
            $backupName = Split-Path -Leaf $backupPath
            Rename-Item -LiteralPath $Dest -NewName $backupName
            Write-Host "$($script:Ui.Yellow)[backup] $Dest -> $backupPath$($script:Ui.Reset)"
            New-Item -ItemType Directory -Path $Dest -Force | Out-Null
        }
    } else {
        New-Item -ItemType Directory -Path $Dest -Force | Out-Null
    }
}

function Sync-OverlayKind {
    param(
        [Parameter(Mandatory)][string]$Kind,
        [Parameter(Mandatory)][ValidateSet('File', 'Directory')][string]$EntryType,
        [string]$FileExtension = '',
        [Parameter(Mandatory)][string]$BaseDir,
        [Parameter(Mandatory)][string]$Dest,
        [Parameter(Mandatory)][string]$BackupBaseDir,
        [string[]]$ExtraDirs = @(),
        [hashtable[]]$ExtraEntries = @(),
        [string[]]$PrevManaged = @(),
        [hashtable]$PrevCopyHashes = @{},
        [hashtable]$OutCopyHashes = $null,
        [Parameter(Mandatory)][string]$Timestamp,
        [switch]$SkipStats
    )
    if ($EntryType -eq 'Directory') {
        Clear-StagingDirectories -Dest $Dest
    }

    $prevSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($p in @($PrevManaged)) {
        if ($p) { [void]$prevSet.Add($p) }
    }

    $desired = [ordered]@{}
    $sources = @($BaseDir) + @($ExtraDirs)
    for ($i = 0; $i -lt $sources.Count; $i++) {
        $srcDir = Join-Path $sources[$i] $Kind
        if (-not (Test-Path -LiteralPath $srcDir -PathType Container)) { continue }
        $items = Get-ChildItem -LiteralPath $srcDir -Force
        foreach ($item in $items) {
            if ($item.Name.StartsWith('.')) { continue }
            $effectiveItem = $item
            if ($null -ne $item.LinkType) {
                try {
                    $resolvedTarget = $item.ResolveLinkTarget($true)
                    if ($null -eq $resolvedTarget -or (-not $resolvedTarget.Exists)) { continue }
                    $effectiveItem = $resolvedTarget
                } catch {
                    continue
                }
            }
            $isEffectiveDir = ($effectiveItem -is [System.IO.DirectoryInfo])
            if ($EntryType -eq 'File') {
                if ($isEffectiveDir) { continue }
                if ($FileExtension -and (-not $item.Name.EndsWith($FileExtension, [System.StringComparison]::OrdinalIgnoreCase))) { continue }
            } else {
                if (-not $isEffectiveDir) { continue }
            }
            $desired[$item.Name] = @{
                Path    = $item.FullName
                IsExtra = ($i -gt 0)
            }
        }
    }

    foreach ($extraEntry in @($ExtraEntries)) {
        if ($null -eq $extraEntry) { continue }
        $entryName = if ($extraEntry.ContainsKey('Name')) { [string]$extraEntry['Name'] } else { '' }
        $entryPath = if ($extraEntry.ContainsKey('Path')) { [string]$extraEntry['Path'] } else { '' }
        if ([string]::IsNullOrWhiteSpace($entryName) -or [string]::IsNullOrWhiteSpace($entryPath)) { continue }
        $entryLabel = if ($extraEntry.ContainsKey('Label') -and (-not [string]::IsNullOrWhiteSpace([string]$extraEntry['Label']))) {
            [string]$extraEntry['Label']
        } else {
            '[overlay]'
        }
        $desired[$entryName] = @{
            Path    = $entryPath
            IsExtra = $true
            Label   = $entryLabel
        }
    }

    $isWin = ($env:OS -eq 'Windows_NT')
    $newManaged = New-Object System.Collections.Generic.List[string]
    foreach ($name in $desired.Keys) {
        $info = $desired[$name]
        $srcPath = $info.Path
        $entryDest = Join-Path $Dest $name
        $existingAttrs = Get-EntryAttributes $entryDest

        $hasCustomLabel = ($info.ContainsKey('Label') -and (-not [string]::IsNullOrWhiteSpace([string]$info['Label'])))
        $tag = if ($hasCustomLabel) { [string]$info['Label'] } elseif ($info.IsExtra) { '[overlay]' } else { '[link]   ' }
        $copyTag = if ($hasCustomLabel) {
            $trimmedLabel = ([string]$info['Label']).Trim()
            if ($trimmedLabel.EndsWith(']')) { $trimmedLabel.Substring(0, $trimmedLabel.Length - 1) + '-copy]' } else { $trimmedLabel }
        } elseif ($info.IsExtra) {
            '[overlay-copy]'
        } else {
            '[copy]   '
        }

        if ($EntryType -eq 'Directory' -and $isWin) {
            $stageDest = Join-Path $Dest ('.agent-trunk-staging-{0}-{1}' -f $name, [System.Guid]::NewGuid().ToString('N'))
            $movedStage = $false
            try {
                Copy-ManagedDirectory -SourceDir $srcPath -DestDir $stageDest
                $dirHash = Get-DirectorySha256 $stageDest
                if ($null -eq $dirHash) {
                    throw "Failed to compute SHA-256 hash for staged directory copy: $stageDest"
                }
                $metric = 'new'
                $alreadyIdentical = $false
                if ($null -ne $existingAttrs) {
                    $expectedHash = ''
                    if ($null -ne $PrevCopyHashes -and $PrevCopyHashes.ContainsKey($name)) {
                        $expectedHash = [string]$PrevCopyHashes[$name]
                    }
                    $isPlainDir = [bool]($existingAttrs -band [System.IO.FileAttributes]::Directory) -and
                        (-not [bool]($existingAttrs -band [System.IO.FileAttributes]::ReparsePoint))
                    if ($isPlainDir -and (-not [string]::IsNullOrEmpty($expectedHash)) -and ($expectedHash -ceq $dirHash)) {
                        $curHash = Get-DirectorySha256 $entryDest
                        if ($curHash -ceq $dirHash) {
                            $alreadyIdentical = $true
                            $metric = 'ok'
                        }
                    }
                    if (-not $alreadyIdentical) {
                        $removedSafely = Remove-ManagedEntry -Path $entryDest -ExpectedCopyHash $expectedHash
                        if (-not $removedSafely) {
                            Backup-UnmanagedCollision -BackupBaseDir $BackupBaseDir -Kind $Kind -EntryDest $entryDest -Name $name -Timestamp $Timestamp
                            if (-not $SkipStats.IsPresent) { Add-DeployStat -Kind $Kind -Metric 'bak' }
                            $metric = 'new'
                        } else {
                            $metric = 'upd'
                        }
                    }
                }
                if (-not $alreadyIdentical) {
                    [System.IO.Directory]::Move($stageDest, $entryDest)
                    $movedStage = $true
                }
                if ($null -ne $OutCopyHashes) {
                    $OutCopyHashes[$name] = $dirHash
                }
                if (-not $SkipStats.IsPresent) { Add-DeployStat -Kind $Kind -Metric $metric }
                if ($script:DetailOutput) {
                    if ($alreadyIdentical) {
                        Write-Host "[ok]      $entryDest <- $srcPath"
                    } else {
                        Write-Host "$copyTag $entryDest <- $srcPath"
                    }
                }
            } finally {
                if (-not $movedStage -and ($null -ne (Get-EntryAttributes $stageDest))) {
                    try {
                        [System.IO.Directory]::Delete($stageDest, $true)
                    } catch {
                        Write-Warning "Failed to clean up staging directory: $stageDest ($($_.Exception.Message))"
                    }
                }
            }
        } else {
            $alreadyIdentical = $false
            $metric = 'new'
            if ($null -ne $existingAttrs) {
                $isReparse = [bool]($existingAttrs -band [System.IO.FileAttributes]::ReparsePoint)
                if ($isReparse) {
                    try {
                        $curItem = Get-Item -LiteralPath $entryDest -Force
                        if ($curItem.LinkType -eq 'SymbolicLink') {
                            $curTarget = if ($curItem.LinkTarget -is [array]) { [string]$curItem.LinkTarget[0] } else { [string]$curItem.LinkTarget }
                            if ($curTarget -ceq $srcPath) {
                                $alreadyIdentical = $true
                                $metric = 'ok'
                            }
                        }
                    } catch {
                        $alreadyIdentical = $false
                    }
                }
            }

            if ($alreadyIdentical) {
                if (-not $SkipStats.IsPresent) { Add-DeployStat -Kind $Kind -Metric 'ok' }
                if ($script:DetailOutput) {
                    Write-Host "[ok]      $entryDest -> $srcPath"
                }
            } else {
                $prevExpectedHash = ''
                if ($null -ne $PrevCopyHashes -and $PrevCopyHashes.ContainsKey($name)) {
                    $prevExpectedHash = [string]$PrevCopyHashes[$name]
                }
                if ($null -ne $existingAttrs) {
                    $removedSafely = Remove-ManagedEntry -Path $entryDest -ExpectedCopyHash $prevExpectedHash
                    if (-not $removedSafely) {
                        Backup-UnmanagedCollision -BackupBaseDir $BackupBaseDir -Kind $Kind -EntryDest $entryDest -Name $name -Timestamp $Timestamp
                        if (-not $SkipStats.IsPresent) { Add-DeployStat -Kind $Kind -Metric 'bak' }
                        $metric = 'new'
                    } else {
                        $metric = 'upd'
                    }
                }
                if ($EntryType -eq 'Directory') {
                    New-Item -ItemType SymbolicLink -Path $entryDest -Target $srcPath | Out-Null
                    if (-not $SkipStats.IsPresent) { Add-DeployStat -Kind $Kind -Metric $metric }
                    if ($script:DetailOutput) {
                        Write-Host "$tag $entryDest -> $srcPath"
                    }
                } else {
                    try {
                        New-Item -ItemType SymbolicLink -Path $entryDest -Target $srcPath | Out-Null
                        if (-not $SkipStats.IsPresent) { Add-DeployStat -Kind $Kind -Metric $metric }
                        if ($script:DetailOutput) {
                            Write-Host "$tag $entryDest -> $srcPath"
                        }
                    } catch {
                        [System.IO.File]::Copy($srcPath, $entryDest, $true)
                        $copiedHash = Get-FileSha256 $entryDest
                        if ($null -ne $OutCopyHashes) {
                            $OutCopyHashes[$name] = $copiedHash
                        }
                        if (($metric -ceq 'upd') -and (-not [string]::IsNullOrEmpty($prevExpectedHash)) -and ($prevExpectedHash -ceq $copiedHash)) {
                            $metric = 'ok'
                        }
                        if (-not $SkipStats.IsPresent) { Add-DeployStat -Kind $Kind -Metric $metric }
                        if ($script:DetailOutput) {
                            Write-Host "$copyTag $entryDest <- $srcPath"
                        }
                    }
                }
            }
        }
        $newManaged.Add($name)
    }

    $newSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($n in $newManaged) { [void]$newSet.Add($n) }
    foreach ($oldName in $prevSet) {
        if (-not $newSet.Contains($oldName)) {
            $oldDest = Join-Path $Dest $oldName
            if ($null -ne (Get-EntryAttributes $oldDest)) {
                $expectedHash = ''
                if ($null -ne $PrevCopyHashes -and $PrevCopyHashes.ContainsKey($oldName)) {
                    $expectedHash = [string]$PrevCopyHashes[$oldName]
                }
                if (Remove-ManagedEntry -Path $oldDest -ExpectedCopyHash $expectedHash) {
                    if (-not $SkipStats.IsPresent) { Add-DeployStat -Kind $Kind -Metric 'prune' }
                    Write-Host "[prune]  $oldDest"
                } else {
                    Write-Host "[keep]   $oldDest (modified or user-owned; preserved)"
                }
            }
        }
    }

    return ,([string[]]$newManaged.ToArray())
}

function Sync-AlsoLinkSkills {
    param(
        [Parameter(Mandatory)][string]$AlsoSkillsDir,
        [Parameter(Mandatory)][string]$BaseDir,
        [Parameter(Mandatory)][string]$BackupBaseDir,
        [string[]]$ExtraDirs = @(),
        [string[]]$PrevSkills = @(),
        [hashtable]$PrevCopyHashes = @{},
        [hashtable]$OutCopyHashes = $null,
        [Parameter(Mandatory)][string]$Timestamp,
        [switch]$SkipStats
    )
    if (-not (Test-Path -LiteralPath $AlsoSkillsDir -PathType Container)) {
        New-Item -ItemType Directory -Path $AlsoSkillsDir -Force | Out-Null
    }
    [void](Sync-OverlayKind `
        -Kind 'skills' `
        -EntryType 'Directory' `
        -BaseDir $BaseDir `
        -Dest $AlsoSkillsDir `
        -BackupBaseDir $BackupBaseDir `
        -ExtraDirs $ExtraDirs `
        -PrevManaged $PrevSkills `
        -PrevCopyHashes $PrevCopyHashes `
        -OutCopyHashes $OutCopyHashes `
        -Timestamp $Timestamp `
        -SkipStats:$SkipStats.IsPresent)
}

function Set-UnixExecutableBit([string]$FilePath) {
    if ($env:OS -ne 'Windows_NT' -and (Get-Command chmod -ErrorAction SilentlyContinue)) {
        try {
            & chmod +x $FilePath 2>$null
        } catch {
            # Non-fatal on filesystems without POSIX mode bits
        }
    }
}

function Install-GitleaksHook {
    param(
        [Parameter(Mandatory)][string]$GenericDir,
        [Parameter(Mandatory)][string]$HomeDir,
        [Parameter(Mandatory)][string]$Timestamp,
        [switch]$ForceGitHook
    )
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        $script:GitHookStatus = 'skipped (git not found)'
        Write-Warning $CommonMessages.NoGit
        return
    }

    $gitHooksDir = Join-Path $HomeDir '.git-hooks'
    $current = $null
    try {
        $current = & git config --global --get core.hooksPath
        if ($LASTEXITCODE -ne 0) { $current = $null }
    } catch {
        $current = $null
    }
    if ($current) {
        $expandedCurrent = Expand-TildePath -RawPath $current -HomeDir $HomeDir
        if (((Get-NormalizedPath $expandedCurrent) -ine (Get-NormalizedPath $gitHooksDir)) -and (-not $ForceGitHook.IsPresent)) {
            $script:GitHookStatus = 'preserved (existing hooksPath)'
            Write-Warning ($CommonMessages.ExistingHooksPath + $current)
            Write-Host $CommonMessages.ForceGitHookHint
            return
        }
    }

    New-Item -ItemType Directory -Path $gitHooksDir -Force | Out-Null
    $src = Join-Path (Join-Path $GenericDir 'hooks') 'pre-commit'
    $dest = Join-Path $gitHooksDir 'pre-commit'
    if (Test-Path -LiteralPath $dest -PathType Leaf) {
        $existingPre = [System.IO.File]::ReadAllText($dest)
        if ($existingPre -notmatch 'Global pre-commit hook installed by (cursor-)?agent-trunk') {
            if (-not $ForceGitHook.IsPresent) {
                $script:GitHookStatus = 'preserved (custom pre-commit)'
                Write-Warning ($CommonMessages.ExistingPreCommit + $dest)
                Write-Host $CommonMessages.ForceGitHookHint
                return
            }
            $preBak = New-BackupPath -BasePath $dest -Timestamp $Timestamp -Separator '.backup_'
            Copy-Item -LiteralPath $dest -Destination $preBak -Force
            Write-Host "[backup] $dest -> $preBak"
        }
    }
    # Force LF so Git sh executes hooks cleanly regardless of autocrlf.
    $body = [System.IO.File]::ReadAllText($src) -replace "`r`n", "`n"
    Write-Utf8NoBomFile -Path $dest -Content $body
    Set-UnixExecutableBit $dest
    if ($script:DetailOutput) {
        Write-Host "[hooks]  $dest"
    }

    $chainSrc = Join-Path (Join-Path $GenericDir 'hooks') 'chain-local'
    $chainBody = [System.IO.File]::ReadAllText($chainSrc) -replace "`r`n", "`n"
    foreach ($hookName in $ForwardedGitHooks) {
        $hookDest = Join-Path $gitHooksDir $hookName
        $canWrite = -not (Test-Path -LiteralPath $hookDest)
        if (-not $canWrite) {
            $existingText = [System.IO.File]::ReadAllText($hookDest)
            if ($existingText.Contains('Global hook forwarder installed by agent-trunk')) {
                $canWrite = $true
            }
        }
        if ($canWrite) {
            Write-Utf8NoBomFile -Path $hookDest -Content $chainBody
            Set-UnixExecutableBit $hookDest
        }
    }
    foreach ($unsafeHook in $UnsafeShimHooks) {
        $unsafeDest = Join-Path $gitHooksDir $unsafeHook
        if (Test-Path -LiteralPath $unsafeDest -PathType Leaf) {
            $unsafeText = [System.IO.File]::ReadAllText($unsafeDest)
            if ($unsafeText.Contains('Global hook forwarder installed by agent-trunk')) {
                Remove-Item -LiteralPath $unsafeDest -Force
            }
        }
    }
    if ($script:DetailOutput) {
        Write-Host "[hooks]  installed $($ForwardedGitHooks.Count) local hook forwarders (pre-push, commit-msg, post-checkout, etc.)"
    }

    & git config --global core.hooksPath $gitHooksDir
    if ($script:DetailOutput) {
        Write-Host "[hooks]  git config --global core.hooksPath $gitHooksDir"
    }

    $shortHooksDir = Format-ShortPath -Path $gitHooksDir -HomeDir $HomeDir
    if (Get-Command gitleaks -ErrorAction SilentlyContinue) {
        $script:GitHookStatus = 'active (gitleaks)'
        $script:NextGitleaksMissing = $false
        Write-Host ("  $($script:Ui.Cyan)$($script:Ui.Arrow)$($script:Ui.Reset) " + ('Git Hook'.PadRight(18)) + " $($script:Ui.Dim)$($shortHooksDir.PadRight(22))$($script:Ui.Reset) gitleaks pre-commit: active ($($ForwardedGitHooks.Count) local forwarders)")
        return
    }

    $script:GitHookStatus = 'active (gitleaks not installed)'
    $script:NextGitleaksMissing = $true
    Write-Host ("  $($script:Ui.Cyan)$($script:Ui.Arrow)$($script:Ui.Reset) " + ('Git Hook'.PadRight(18)) + " $($script:Ui.Dim)$($shortHooksDir.PadRight(22))$($script:Ui.Reset) gitleaks pre-commit: active ($($script:Ui.Yellow)install gitleaks$($script:Ui.Reset))")
    if ($env:OS -eq 'Windows_NT') {
        Write-Warning $CommonMessages.NoGitleaksWin
    } else {
        Write-Warning $CommonMessages.NoGitleaksUnix
    }
}

function Read-ReleaseAsset {
    param(
        [Parameter(Mandatory)][string]$ManifestPath,
        [Parameter(Mandatory)][string]$PlatformKey
    )
    if ([string]::IsNullOrWhiteSpace($ManifestPath) -or [string]::IsNullOrWhiteSpace($PlatformKey)) {
        return $null
    }
    if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
        return $null
    }
    try {
        $rawText = [System.IO.File]::ReadAllText($ManifestPath, [System.Text.Encoding]::UTF8)

        $svIntOk = $false
        $len = $rawText.Length
        $idx = 0
        $depth = 0
        while ($idx -lt $len) {
            $ch = $rawText[$idx]
            if ($ch -eq '"') {
                $start = $idx
                $idx++
                while ($idx -lt $len) {
                    if ($rawText[$idx] -eq '\') {
                        $idx += 2
                    } elseif ($rawText[$idx] -eq '"') {
                        $idx++
                        break
                    } else {
                        $idx++
                    }
                }
                if ($depth -eq 1 -and $rawText.Substring($start, $idx - $start) -ceq '"schemaVersion"') {
                    $j = $idx
                    while ($j -lt $len -and [char]::IsWhiteSpace($rawText[$j])) { $j++ }
                    if ($j -lt $len -and $rawText[$j] -eq ':') {
                        $j++
                        while ($j -lt $len -and [char]::IsWhiteSpace($rawText[$j])) { $j++ }
                        $tokStart = $j
                        while ($j -lt $len -and (-not [char]::IsWhiteSpace($rawText[$j])) -and $rawText[$j] -ne ',' -and $rawText[$j] -ne '}' -and $rawText[$j] -ne ']') {
                            $j++
                        }
                        $tok = $rawText.Substring($tokStart, $j - $tokStart)
                        if ($tok -cne '1') {
                            return $null
                        }
                        $svIntOk = $true
                    }
                }
                continue
            }
            if ($ch -eq '{' -or $ch -eq '[') {
                $depth++
            } elseif ($ch -eq '}' -or $ch -eq ']') {
                $depth--
            }
            $idx++
        }
        if (-not $svIntOk) {
            return $null
        }

        $data = $rawText | ConvertFrom-Json -NoEnumerate
        if ($null -eq $data -or (-not ($data -is [System.Management.Automation.PSCustomObject]))) {
            return $null
        }

        $svProp = $data.PSObject.Properties | Where-Object { $_.Name -ceq 'schemaVersion' } | Select-Object -First 1
        if ($null -eq $svProp -or (-not (($svProp.Value -is [int]) -or ($svProp.Value -is [long]))) -or ($svProp.Value -ne 1)) {
            return $null
        }

        $verProp = $data.PSObject.Properties | Where-Object { $_.Name -ceq 'version' } | Select-Object -First 1
        $baseProp = $data.PSObject.Properties | Where-Object { $_.Name -ceq 'baseUrl' } | Select-Object -First 1
        $assetsProp = $data.PSObject.Properties | Where-Object { $_.Name -ceq 'assets' } | Select-Object -First 1
        if ($null -eq $verProp -or $null -eq $baseProp -or $null -eq $assetsProp) {
            return $null
        }
        if (-not ($assetsProp.Value -is [System.Management.Automation.PSCustomObject])) {
            return $null
        }

        $platProp = $assetsProp.Value.PSObject.Properties | Where-Object { $_.Name -ceq $PlatformKey } | Select-Object -First 1
        if ($null -eq $platProp -or (-not ($platProp.Value -is [System.Management.Automation.PSCustomObject]))) {
            return $null
        }
        $entry = $platProp.Value

        $fileProp = $entry.PSObject.Properties | Where-Object { $_.Name -ceq 'file' } | Select-Object -First 1
        $shaProp = $entry.PSObject.Properties | Where-Object { $_.Name -ceq 'sha256' } | Select-Object -First 1
        $binProp = $entry.PSObject.Properties | Where-Object { $_.Name -ceq 'binary' } | Select-Object -First 1
        if ($null -eq $fileProp -or $null -eq $shaProp -or $null -eq $binProp) {
            return $null
        }

        foreach ($prop in @($verProp, $baseProp, $fileProp, $shaProp, $binProp)) {
            if (-not ($prop.Value -is [string])) {
                return $null
            }
            $s = $prop.Value
            if ([string]::IsNullOrEmpty($s) -or ($s -match '\s') -or ($s -match '\\')) {
                return $null
            }
        }

        $version = $verProp.Value
        $normalizedBaseUrl = $baseProp.Value.TrimEnd('/')
        $assetFile = $fileProp.Value
        $assetSha = $shaProp.Value
        $assetBin = $binProp.Value

        if (($normalizedBaseUrl -cnotmatch '^https://[^/]+') -or ($assetSha -cnotmatch '^[0-9a-f]{64}$')) {
            return $null
        }
        if ($assetFile.Contains('/') -or $assetFile.Contains('\') -or $assetFile.Contains('..') -or
            $assetBin.Contains('/') -or $assetBin.Contains('\') -or $assetBin.Contains('..')) {
            return $null
        }

        return [pscustomobject]@{
            Version = $version
            BaseUrl = $normalizedBaseUrl
            File    = $assetFile
            Sha256  = $assetSha
            Binary  = $assetBin
        }
    } catch {
        return $null
    }
}

function Get-SwarmPresetTableRows {
    param(
        [Parameter(Mandatory)][string]$PresetFilePath
    )
    $rows = New-Object System.Collections.Generic.List[object]
    if (-not (Test-Path -LiteralPath $PresetFilePath -PathType Leaf)) {
        return ,($rows.ToArray())
    }
    $raw = [System.IO.File]::ReadAllText($PresetFilePath, [System.Text.Encoding]::UTF8)
    $lines = (($raw -replace "`r`n", "`n") -replace "`r", "`n").Split("`n")
    $cleanCell = {
        param([string]$s)
        $t = (($s -replace '\*\*', '') -replace '`', '') -replace '<br\s*/?>', '; '
        $t = $t -replace '[\u2013\u2014]', '-'
        return ($t -replace '\s+', ' ').Trim()
    }
    $state = 0
    $roleIdx = -1
    $modelIdx = -1
    $bandIdx = -1
    $tierIdx = -1
    foreach ($line in $lines) {
        if ($state -eq 0) {
            if ($line -match '^\s*\|(.*)\|\s*$') {
                $cells = @($Matches[1].Split('|'))
                $rIdx = -1
                $mIdx = -1
                $bIdx = -1
                $tIdx = -1
                for ($ci = 0; $ci -lt $cells.Count; $ci++) {
                    $hdr = & $cleanCell $cells[$ci]
                    if ($rIdx -lt 0 -and $hdr -ieq 'Role') { $rIdx = $ci }
                    if ($mIdx -lt 0 -and $hdr.IndexOf('Default Model', [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { $mIdx = $ci }
                    if ($bIdx -lt 0 -and $hdr -ieq 'Band') { $bIdx = $ci }
                    if ($tIdx -lt 0 -and
                        $hdr.IndexOf('Subagent', [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -and
                        $hdr.IndexOf('Tier', [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { $tIdx = $ci }
                }
                if ($rIdx -ge 0 -and $mIdx -ge 0 -and $rIdx -ne $mIdx) {
                    $roleIdx = $rIdx
                    $modelIdx = $mIdx
                    $bandIdx = $bIdx
                    $tierIdx = $tIdx
                    $state = 1
                }
            }
            continue
        }
        if ($state -eq 1) {
            if ($line -match '^\s*\|[\s:\|\-]+$') {
                $state = 2
            } else {
                $state = 0
                $roleIdx = -1
                $modelIdx = -1
                $bandIdx = -1
                $tierIdx = -1
            }
            continue
        }
        if ($state -eq 2) {
            if ($line -notmatch '^\s*\|(.*)\|\s*$') {
                break
            }
            $cells = @($Matches[1].Split('|'))
            if ($cells.Count -gt [Math]::Max($roleIdx, $modelIdx)) {
                $role = & $cleanCell $cells[$roleIdx]
                $model = & $cleanCell $cells[$modelIdx]
                $band = if ($bandIdx -ge 0 -and $cells.Count -gt $bandIdx) { & $cleanCell $cells[$bandIdx] } else { '-' }
                $tier = if ($tierIdx -ge 0 -and $cells.Count -gt $tierIdx) { & $cleanCell $cells[$tierIdx] } else { '-' }
                if ([string]::IsNullOrEmpty($band)) { $band = '-' }
                if ([string]::IsNullOrEmpty($tier)) { $tier = '-' }
                if ($role) {
                    $rows.Add([pscustomobject]@{
                        Role  = $role
                        Model = $model
                        Band  = $band
                        Tier  = $tier
                    })
                }
            }
        }
    }
    return ,($rows.ToArray())
}

function Show-ConsoleDashboard {
    param(
        [Parameter(Mandatory)][string[]]$SelectedTargets,
        [string]$CommonHome = '',
        [string]$BudgetProfile = 'economy',
        [int]$BacklogThreshold = 3,
        [string]$BacklogAutoTrigger = 'notify',
        [string]$PresetName = '',
        [string]$PresetSource = '',
        [string]$ResponseLang = 'auto',
        [string[]]$ExtraDirs = @(),
        [string]$DeployedPresetPath = '',
        [string]$GitHookStatus = '',
        [object[]]$DeploySummaryRows = @()
    )
    $hasManagedRules = Test-AnyTargetSupportsManagedRules -SelectedTargets $SelectedTargets
    $targetText = ($SelectedTargets -join ', ')
    $homeDirResolved = Get-HomeDirectory
    $homeText = if (-not [string]::IsNullOrWhiteSpace($CommonHome)) {
        $CommonHome
    } else {
        Join-Path $homeDirResolved '.agent-trunk'
    }
    $shortHome = Format-ShortPath -Path $homeText -HomeDir $homeDirResolved
    $budgetText = if (-not [string]::IsNullOrWhiteSpace($BudgetProfile)) { $BudgetProfile } else { 'economy' }
    $triggerText = if (-not [string]::IsNullOrWhiteSpace($BacklogAutoTrigger)) { $BacklogAutoTrigger } else { 'notify' }
    $backlogHookText = "threshold=$BacklogThreshold, trigger=$triggerText"
    $activePreset = if (-not [string]::IsNullOrWhiteSpace($PresetName)) { $PresetName } else { 'host-default' }
    $trunkRulesText = if ($hasManagedRules) {
        'model-agnostic (principles, model-routing, roots)'
    } else {
        "manual ($targetText only)"
    }
    $presetText = if ($hasManagedRules) {
        if ($activePreset -ceq 'host-default') {
            'host-default (use host-selected model)'
        } else {
            $srcLabel = if (-not [string]::IsNullOrWhiteSpace($PresetSource)) { $PresetSource } else { 'built-in' }
            "$activePreset ($srcLabel -> $shortHome/model-map.md)"
        }
    } else {
        "N/A ($targetText only)"
    }
    $langText = if ($hasManagedRules) {
        if ($ResponseLang -in @('en', 'ja')) {
            "$ResponseLang (response-language.md)"
        } else {
            'auto'
        }
    } else {
        "N/A ($targetText only)"
    }
    $extraText = if (@($ExtraDirs).Count -gt 0) { ($ExtraDirs -join ', ') } else { '(none)' }

    $effectiveGitStatus = if (-not [string]::IsNullOrWhiteSpace($GitHookStatus)) { $GitHookStatus } else { $script:GitHookStatus }
    $summaryList = New-Object System.Collections.Generic.List[object]
    $summaryList.Add([pscustomobject]@{ Cells = [string[]]@('Common Home', $homeText) })
    $summaryList.Add([pscustomobject]@{ Cells = [string[]]@('Target', $targetText) })
    $summaryList.Add([pscustomobject]@{ Cells = [string[]]@('Trunk Rules', $trunkRulesText) })
    $summaryList.Add([pscustomobject]@{ Cells = [string[]]@('Response Language', $langText) })
    $summaryList.Add([pscustomobject]@{ Cells = [string[]]@('Budget Profile', $budgetText) })
    $summaryList.Add([pscustomobject]@{ Cells = [string[]]@('Model Map', $presetText) })
    $summaryList.Add([pscustomobject]@{ Cells = [string[]]@('Backlog Hook', $backlogHookText) })
    $summaryList.Add([pscustomobject]@{ Cells = [string[]]@('Extra Overlay', $extraText) })
    if (-not [string]::IsNullOrWhiteSpace($effectiveGitStatus)) {
        $summaryList.Add([pscustomobject]@{ Cells = [string[]]@('Git Pre-Commit', $effectiveGitStatus) })
    }
    Write-UiBoxTable `
        -Title 'Setup Summary' `
        -Headers @('Setting', 'Value') `
        -Rows ([object[]]$summaryList.ToArray()) `
        -ShowHeaderInRich $false

    $deployList = New-Object System.Collections.Generic.List[object]
    foreach ($dr in @($DeploySummaryRows)) {
        if ($null -ne $dr) { $deployList.Add($dr) }
    }
    if (($deployList.Count -eq 0) -and ($null -ne $script:DeploySummaryRows)) {
        for ($di = 0; $di -lt $script:DeploySummaryRows.Count; $di++) {
            $dr = $script:DeploySummaryRows[$di]
            if ($null -ne $dr) { $deployList.Add($dr) }
        }
    }
    if ($deployList.Count -gt 0) {
        Write-Host ''
        Write-UiBoxTable `
            -Title 'Deployment Changes' `
            -Headers @('Target', 'Rules', 'Skills', 'Hooks / Extras') `
            -Rows ([object[]]$deployList.ToArray()) `
            -ShowHeaderInRich $true
    }

    if ($hasManagedRules -and ($activePreset -cne 'host-default')) {
        $effectiveMapPath = if (-not [string]::IsNullOrWhiteSpace($DeployedPresetPath)) {
            $DeployedPresetPath
        } else {
            Join-Path $homeText 'model-map.md'
        }
        if (-not [string]::IsNullOrWhiteSpace($effectiveMapPath)) {
            $rows = Get-SwarmPresetTableRows -PresetFilePath $effectiveMapPath
            if ($rows.Count -gt 0) {
                $roleTableRows = New-Object System.Collections.Generic.List[object]
                foreach ($r in $rows) {
                    $roleTableRows.Add([pscustomobject]@{ Cells = [string[]]@($r.Role, $r.Model, $r.Band, $r.Tier) })
                }
                $presetTitle = "On-Demand Model Map ($activePreset - Landscaper / Heavy Harness)"
                Write-Host ''
                Write-UiBoxTable `
                    -Title $presetTitle `
                    -Headers @('Role', 'Default Model', 'Band', 'Subagent Tier') `
                    -Rows ([object[]]$roleTableRows.ToArray()) `
                    -ShowHeaderInRich $true
            }
        }
    }
}

function Show-NextSteps {
    param(
        [string[]]$ExtraDirs = @()
    )
    $step = 1
    Write-Host ''
    if ($script:UiRich) {
        Write-Host "$($script:Ui.Bold)$($script:Ui.Cyan)Next Steps$($script:Ui.Reset)"
    } else {
        Write-Host 'Next Steps:'
    }

    Write-Host "  $step. Initialize a project repository:"
    Write-Host '       pwsh -NoProfile -ExecutionPolicy Bypass -File .\setup.ps1 <repo-path>'
    Write-Host '     Then ask your agent to run the `till-repo` skill to craft AGENTS.md and sensors,'
    Write-Host '     and use the `lamp` skill for daily tasks (Execution Brief -> verification -> Sealed Audit).'
    $step++

    if ($script:NextCursorSelected) {
        if ($script:NextCursorClipboardOk) {
            Write-Host "  $step. Paste copied rules (principles.md + roots.md) into Cursor Settings > Rules > User Rules."
        } else {
            Write-Host "  $step. Copy templates/generic/rules/{principles.md,roots.md} into Cursor Settings > Rules > User Rules."
        }
        if ($script:NextCursorIgnoreUpdated) {
            Write-Host '     Restart Cursor if global ignore patterns do not take effect immediately.'
        }
        $step++
    }

    if ($script:NextGitleaksMissing) {
        if ($env:OS -eq 'Windows_NT') {
            Write-Host "  $step. Install gitleaks to activate secret scanning: winget install Gitleaks.Gitleaks"
        } else {
            Write-Host "  $step. Install gitleaks to activate secret scanning: brew install gitleaks"
        }
        $step++
    }

    if (@($ExtraDirs).Count -eq 0) {
        Write-Host "  $step. Layer personal rules/skills anytime with: .\install.ps1 -ExtraDir <private-overlay-path>"
    }
}

function Assert-SafePesterBasePath {
    param(
        [AllowEmptyString()][AllowNull()][string]$Path,
        [string]$SourceName = 'Pester base path'
    )
    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw "$SourceName must not be empty or whitespace."
    }
    if ($Path.IndexOf([char]0) -ge 0) {
        throw "$SourceName must not contain NUL characters."
    }
    if (-not [System.IO.Path]::IsPathFullyQualified($Path)) {
        throw "$SourceName must be a fully qualified path: $Path"
    }
    foreach ($seg in ($Path -split '[/\\]')) {
        if ($seg -eq '.' -or $seg -eq '..') {
            throw "$SourceName must not contain '.' or '..' segments: $Path"
        }
    }
    $full = [System.IO.Path]::GetFullPath($Path)
    $trimmed = $full.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $root = [System.IO.Path]::GetPathRoot($full)
    $trimmedRoot = if ($root) { $root.TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar) } else { '' }
    if ([string]::IsNullOrEmpty($trimmed) -or
        ($trimmed -ieq $trimmedRoot) -or
        [string]::IsNullOrEmpty([System.IO.Path]::GetDirectoryName($trimmed))) {
        throw "$SourceName must not be a filesystem or drive root: $Path"
    }
    $attrs = Get-EntryAttributes $trimmed
    if ($null -ne $attrs) {
        if ([bool]($attrs -band [System.IO.FileAttributes]::ReparsePoint)) {
            throw "$SourceName must not be a symlink or reparse point: $trimmed"
        }
        if (-not [bool]($attrs -band [System.IO.FileAttributes]::Directory)) {
            throw "$SourceName must not be an existing regular file: $trimmed"
        }
    }
    return $trimmed
}

function Test-SafePesterBasePath {
    param(
        [AllowEmptyString()][AllowNull()][string]$Path
    )
    try {
        [void](Assert-SafePesterBasePath -Path $Path -SourceName 'Pester base path')
        return $true
    } catch {
        return $false
    }
}

function Test-PesterManifestVersion {
    param(
        [AllowEmptyString()][AllowNull()][string]$ManifestPath,
        [AllowEmptyString()][AllowNull()][string]$ExpectedVersion
    )
    if ([string]::IsNullOrWhiteSpace($ManifestPath) -or [string]::IsNullOrWhiteSpace($ExpectedVersion)) {
        return $false
    }
    [version]$expectedVer = $null
    if (-not [version]::TryParse($ExpectedVersion, [ref]$expectedVer)) {
        return $false
    }
    $attrs = Get-EntryAttributes $ManifestPath
    if ($null -eq $attrs) { return $false }
    if ([bool]($attrs -band [System.IO.FileAttributes]::Directory)) { return $false }
    if ([bool]($attrs -band [System.IO.FileAttributes]::ReparsePoint)) { return $false }

    $parentDir = Split-Path -Parent $ManifestPath
    if (-not [string]::IsNullOrWhiteSpace($parentDir)) {
        $parentAttrs = Get-EntryAttributes $parentDir
        if ($null -eq $parentAttrs -or
            (-not [bool]($parentAttrs -band [System.IO.FileAttributes]::Directory)) -or
            [bool]($parentAttrs -band [System.IO.FileAttributes]::ReparsePoint)) {
            return $false
        }
    }

    try {
        $data = Import-PowerShellDataFile -LiteralPath $ManifestPath
        if ($null -eq $data -or (-not ($data -is [hashtable])) -or (-not $data.ContainsKey('ModuleVersion'))) {
            return $false
        }
        $rawVer = [string]$data['ModuleVersion']
        [version]$actualVer = $null
        if (-not [version]::TryParse($rawVer, [ref]$actualVer)) {
            return $false
        }
        return ($actualVer -eq $expectedVer)
    } catch {
        return $false
    }
}

function Find-PinnedPesterManifest {
    param(
        [Parameter(Mandatory)][pscustomobject]$ReleaseMeta,
        [AllowEmptyString()][AllowNull()][string]$BaseDir,
        [switch]$AllowDirectModuleDir
    )
    if ([string]::IsNullOrWhiteSpace($BaseDir)) {
        return $null
    }
    try {
        $safeBase = Assert-SafePesterBasePath -Path $BaseDir -SourceName 'Pester base path'
    } catch {
        return $null
    }
    if (-not (Test-Path -LiteralPath $safeBase -PathType Container)) {
        return $null
    }

    $pesterRoot = Join-Path $safeBase 'Pester'
    $pesterRootAttrs = Get-EntryAttributes $pesterRoot
    if ($null -ne $pesterRootAttrs -and
        [bool]($pesterRootAttrs -band [System.IO.FileAttributes]::Directory) -and
        (-not [bool]($pesterRootAttrs -band [System.IO.FileAttributes]::ReparsePoint))) {
        $versionDir = Join-Path $pesterRoot $ReleaseMeta.Version
        $versionDirAttrs = Get-EntryAttributes $versionDir
        if ($null -ne $versionDirAttrs -and
            [bool]($versionDirAttrs -band [System.IO.FileAttributes]::Directory) -and
            (-not [bool]($versionDirAttrs -band [System.IO.FileAttributes]::ReparsePoint))) {
            $versionedManifest = Join-Path $versionDir $ReleaseMeta.Binary
            if (Test-PesterManifestVersion -ManifestPath $versionedManifest -ExpectedVersion $ReleaseMeta.Version) {
                return $versionedManifest
            }
        }
    }

    if ($AllowDirectModuleDir) {
        $directManifest = Join-Path $safeBase $ReleaseMeta.Binary
        if ($null -ne (Get-EntryAttributes $directManifest)) {
            if (Test-PesterManifestVersion -ManifestPath $directManifest -ExpectedVersion $ReleaseMeta.Version) {
                return $directManifest
            }
            throw "Pinned Pester version mismatch in direct module directory '$safeBase': expected version $($ReleaseMeta.Version) at $directManifest"
        }
    }

    return $null
}

function Install-PinnedPester {
    param(
        [Parameter(Mandatory)][pscustomobject]$ReleaseMeta,
        [Parameter(Mandatory)][string]$BaseDir
    )
    $safeBase = Assert-SafePesterBasePath -Path $BaseDir -SourceName 'Pester install base path'
    $pesterRoot = Join-Path $safeBase 'Pester'
    $installDir = Join-Path $pesterRoot $ReleaseMeta.Version
    $expectedManifest = Join-Path $installDir $ReleaseMeta.Binary

    $pesterRootAttrs = Get-EntryAttributes $pesterRoot
    if ($null -ne $pesterRootAttrs) {
        if ([bool]($pesterRootAttrs -band [System.IO.FileAttributes]::ReparsePoint)) {
            throw "Refusing to install Pester through reparse point: $pesterRoot"
        }
        if (-not [bool]($pesterRootAttrs -band [System.IO.FileAttributes]::Directory)) {
            throw "Refusing to install Pester over non-directory path: $pesterRoot"
        }
    }

    $installDirAttrs = Get-EntryAttributes $installDir
    $reuseEmptyInstallDir = $false
    if ($null -ne $installDirAttrs) {
        if ([bool]($installDirAttrs -band [System.IO.FileAttributes]::ReparsePoint)) {
            throw "Refusing to install Pester into reparse point: $installDir"
        }
        if (-not [bool]($installDirAttrs -band [System.IO.FileAttributes]::Directory)) {
            throw "Refusing to install Pester over non-directory path: $installDir"
        }
        if (Test-PesterManifestVersion -ManifestPath $expectedManifest -ExpectedVersion $ReleaseMeta.Version) {
            return $expectedManifest
        }
        $existingEntries = @([System.IO.Directory]::EnumerateFileSystemEntries($installDir))
        if ($existingEntries.Count -gt 0) {
            throw "Refusing to overwrite existing unmanaged or mismatched Pester directory: $installDir"
        }
        $reuseEmptyInstallDir = $true
    }

    $archivePath = Join-Path ([System.IO.Path]::GetTempPath()) ("agent-trunk-pester-$($ReleaseMeta.Version)-$PID-" + [guid]::NewGuid().ToString('N') + '.zip')
    $stageDir = Join-Path $pesterRoot (".staging-$($ReleaseMeta.Version)-$PID-" + [guid]::NewGuid().ToString('N'))
    $downloadUrl = "$($ReleaseMeta.BaseUrl)/$($ReleaseMeta.File)"

    try {
        $prevProgress = $ProgressPreference
        try {
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -Uri $downloadUrl -OutFile $archivePath -TimeoutSec 60
        } finally {
            $ProgressPreference = $prevProgress
        }

        if (-not (Test-Path -LiteralPath $archivePath -PathType Leaf)) {
            throw "Failed to download Pester package from $downloadUrl"
        }

        $actualSha = Get-FileSha256 $archivePath
        if ($actualSha -ine $ReleaseMeta.Sha256) {
            throw "Pester archive SHA-256 mismatch (expected=$($ReleaseMeta.Sha256), actual=$actualSha)"
        }

        [void][System.IO.Directory]::CreateDirectory($pesterRoot)
        [void][System.IO.Directory]::CreateDirectory($stageDir)
        Expand-Archive -LiteralPath $archivePath -DestinationPath $stageDir -Force

        $stagedManifest = Join-Path $stageDir $ReleaseMeta.Binary
        if (-not (Test-PesterManifestVersion -ManifestPath $stagedManifest -ExpectedVersion $ReleaseMeta.Version)) {
            throw "Extracted Pester archive failed exact version pinning check (expected=$($ReleaseMeta.Version), manifest=$stagedManifest)"
        }

        if ($reuseEmptyInstallDir -and (Test-Path -LiteralPath $installDir -PathType Container)) {
            if (@([System.IO.Directory]::EnumerateFileSystemEntries($installDir)).Count -eq 0) {
                [System.IO.Directory]::Delete($installDir, $false)
            }
        }

        try {
            [System.IO.Directory]::Move($stageDir, $installDir)
        } catch {
            if (Test-PesterManifestVersion -ManifestPath $expectedManifest -ExpectedVersion $ReleaseMeta.Version) {
                return $expectedManifest
            }
            throw
        }

        return $expectedManifest
    } finally {
        if (Test-Path -LiteralPath $archivePath -PathType Leaf) {
            Remove-Item -LiteralPath $archivePath -Force -ErrorAction SilentlyContinue
        }
        if (Test-Path -LiteralPath $stageDir) {
            Remove-Item -LiteralPath $stageDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Install-TargetOverlay {
    param(
        [Parameter(Mandatory)][string]$TargetId,
        [Parameter(Mandatory)][string]$GenericDir,
        [Parameter(Mandatory)][string]$HomeDir,
        [string]$RepoRoot = '',
        [string]$CatalogPath = '',
        [string[]]$ExtraDirs = @(),
        [string]$AlsoLinkSkillsDir = '',
        [string]$LangRulePath = '',
        [Parameter(Mandatory)][string]$Timestamp
    )
    $resolvedCatalog = if (-not [string]::IsNullOrWhiteSpace($CatalogPath)) { $CatalogPath } else { Get-TargetCatalogPath -RepoRoot $RepoRoot }
    $spec = Get-TargetSpec -TargetId $TargetId -CatalogPath $resolvedCatalog
    if ($null -eq $spec) {
        throw "Unknown target id in catalog: $TargetId"
    }

    $baseRules = Join-Path $GenericDir 'rules'
    $baseSkills = Join-Path $GenericDir 'skills'
    if (($spec.RulesMode -cne 'manual') -and (-not (Test-Path -LiteralPath $baseRules -PathType Container))) {
        throw "Generic rules directory not found: $baseRules"
    }
    if (-not (Test-Path -LiteralPath $baseSkills -PathType Container)) {
        throw "Generic skills directory not found: $baseSkills"
    }

    $configDir = Resolve-TargetConfigDir -ConfigRelDir $spec.ConfigRelDir -HomeDir $HomeDir
    $skillsDir = Join-RelativeTargetPath -BaseDir $configDir -RelPath $spec.SkillsRelDir
    $manifestJson = Join-Path $configDir '.agent-trunk-manifest.json'
    $rulesDir = if ($spec.RulesMode -ceq 'dir') { Join-RelativeTargetPath -BaseDir $configDir -RelPath $spec.RulesRelPath } else { '' }

    New-Item -ItemType Directory -Path $configDir -Force | Out-Null
    $manifest = Read-OverlayManifest $manifestJson
    $isManaged = ($null -ne $manifest -and $null -ne $manifest.PSObject.Properties['mode'] -and $manifest.mode -eq 'overlay')
    $prevRules = if ($isManaged -and ($spec.RulesMode -ceq 'dir') -and $null -ne $manifest.PSObject.Properties['rules']) { [string[]]@($manifest.rules) } else { [string[]]@() }
    $prevSkills = if ($isManaged -and $null -ne $manifest.PSObject.Properties['skills']) { [string[]]@($manifest.skills) } else { [string[]]@() }
    $prevRuleHashes = Convert-ManifestPropertyToHashtable -Manifest $manifest -PropertyName 'copiedRuleHashes'
    $newRuleHashes = @{}
    $prevSkillHashes = Convert-ManifestPropertyToHashtable -Manifest $manifest -PropertyName 'copiedSkillHashes'
    $newSkillHashes = @{}
    $prevAlsoSkillHashes = Convert-ManifestPropertyToHashtable -Manifest $manifest -PropertyName 'copiedAlsoSkillHashes'
    $newAlsoSkillHashes = @{}

    if ($spec.RulesMode -ceq 'dir') {
        Prepare-OverlayDir -Dest $rulesDir -IsManaged $isManaged -Timestamp $Timestamp
    }
    Prepare-OverlayDir -Dest $skillsDir -IsManaged $isManaged -Timestamp $Timestamp

    $extraRuleEntries = New-Object System.Collections.Generic.List[hashtable]
    if (($spec.RulesMode -ceq 'dir') -and $spec.SupportsPresets) {
        if ((-not [string]::IsNullOrWhiteSpace($LangRulePath)) -and (Test-EffectiveRegularFile $LangRulePath)) {
            $extraRuleEntries.Add(@{
                Name  = 'response-language.md'
                Path  = $LangRulePath
                Label = '[lang]   '
            })
        }
    }

    $newRules = [string[]]@()
    $newSkills = [string[]]@()
    $syncedAlsoSkills = $false
    try {
        if ($spec.RulesMode -ceq 'dir') {
            $newRules = Sync-OverlayKind `
                -Kind 'rules' `
                -EntryType 'File' `
                -FileExtension '.md' `
                -BaseDir $GenericDir `
                -Dest $rulesDir `
                -BackupBaseDir $configDir `
                -ExtraDirs $ExtraDirs `
                -ExtraEntries ([hashtable[]]$extraRuleEntries.ToArray()) `
                -PrevManaged $prevRules `
                -PrevCopyHashes $prevRuleHashes `
                -OutCopyHashes $newRuleHashes `
                -Timestamp $Timestamp
        }

        $newSkills = Sync-OverlayKind `
            -Kind 'skills' `
            -EntryType 'Directory' `
            -BaseDir $GenericDir `
            -Dest $skillsDir `
            -BackupBaseDir $configDir `
            -ExtraDirs $ExtraDirs `
            -PrevManaged $prevSkills `
            -PrevCopyHashes $prevSkillHashes `
            -OutCopyHashes $newSkillHashes `
            -Timestamp $Timestamp

        if ($spec.SupportsAlsoSkills -and (-not [string]::IsNullOrWhiteSpace($AlsoLinkSkillsDir))) {
            $prevAlsoSkills = [string[]]@((@($prevSkills) + @($prevAlsoSkillHashes.Keys)) | Where-Object { $_ } | Sort-Object -Unique)
            Sync-AlsoLinkSkills `
                -AlsoSkillsDir $AlsoLinkSkillsDir `
                -BaseDir $GenericDir `
                -BackupBaseDir $configDir `
                -ExtraDirs $ExtraDirs `
                -PrevSkills $prevAlsoSkills `
                -PrevCopyHashes $prevAlsoSkillHashes `
                -OutCopyHashes $newAlsoSkillHashes `
                -Timestamp $Timestamp `
                -SkipStats
            $syncedAlsoSkills = $true
        }
    } catch {
        if ($newRuleHashes.Count -gt 0 -or $newSkillHashes.Count -gt 0 -or $newAlsoSkillHashes.Count -gt 0 -or $newRules.Count -gt 0 -or $newSkills.Count -gt 0) {
            try {
                $partialSkills = [string[]]@((@($prevSkills) + @($newSkills) + @($newSkillHashes.Keys)) | Where-Object { $_ } | Sort-Object -Unique)
                $partialPayload = [ordered]@{
                    schemaVersion = 1
                    mode          = 'overlay'
                }
                if ($spec.RulesMode -ceq 'dir') {
                    $partialRules = [string[]]@((@($prevRules) + @($newRules) + @($newRuleHashes.Keys)) | Where-Object { $_ } | Sort-Object -Unique)
                    $partialPayload['rules'] = $partialRules
                }
                $partialPayload['skills'] = $partialSkills
                if ($spec.RulesMode -ceq 'dir') {
                    $partialPayload['copiedRuleHashes'] = ConvertTo-SortedOrderedHashtable (Merge-StringHashtable -Base $prevRuleHashes -Overlay $newRuleHashes)
                    $partialPayload['copiedSkillHashes'] = ConvertTo-SortedOrderedHashtable (Merge-StringHashtable -Base $prevSkillHashes -Overlay $newSkillHashes)
                    $partialPayload['copiedAlsoSkillHashes'] = ConvertTo-SortedOrderedHashtable (Merge-StringHashtable -Base $prevAlsoSkillHashes -Overlay $newAlsoSkillHashes)
                } else {
                    $mergedSkHashes = Merge-StringHashtable -Base $prevSkillHashes -Overlay $newSkillHashes
                    if ($mergedSkHashes.Count -gt 0) {
                        $partialPayload['copiedSkillHashes'] = ConvertTo-SortedOrderedHashtable $mergedSkHashes
                    }
                }
                Write-OverlayManifest -ManifestPath $manifestJson -Payload $partialPayload
            } catch {
                # Do not mask the primary sync error.
            }
        }
        throw
    }

    $payload = [ordered]@{
        schemaVersion = 1
        mode          = 'overlay'
    }
    if ($spec.RulesMode -ceq 'dir') {
        $finalAlsoSkillHashes = if ($syncedAlsoSkills) { $newAlsoSkillHashes } else { $prevAlsoSkillHashes }
        $payload['rules'] = [string[]]@($newRules | Sort-Object -Unique)
        $payload['skills'] = [string[]]@($newSkills | Sort-Object -Unique)
        $payload['copiedRuleHashes'] = ConvertTo-SortedOrderedHashtable $newRuleHashes
        $payload['copiedSkillHashes'] = ConvertTo-SortedOrderedHashtable $newSkillHashes
        $payload['copiedAlsoSkillHashes'] = ConvertTo-SortedOrderedHashtable $finalAlsoSkillHashes
    } else {
        $payload['skills'] = [string[]]@($newSkills | Sort-Object -Unique)
        if ($newSkillHashes.Count -gt 0) {
            $payload['copiedSkillHashes'] = ConvertTo-SortedOrderedHashtable $newSkillHashes
        }
    }
    Write-OverlayManifest -ManifestPath $manifestJson -Payload $payload

    if ($spec.RulesMode -ceq 'managed-file') {
        $rulesFilePath = Join-RelativeTargetPath -BaseDir $configDir -RelPath $spec.RulesRelPath
        Sync-OverlayManagedRulesFile `
            -DestPath $rulesFilePath `
            -GenericDir $GenericDir `
            -ExtraDirs $ExtraDirs `
            -LangRulePath $LangRulePath `
            -Timestamp $Timestamp
    }
}

function Invoke-TargetSpecDeploy {
    param(
        [Parameter(Mandatory)][string]$TargetId,
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$HomeDir,
        [string]$CatalogPath = '',
        [string[]]$ExtraDirs = @(),
        [string]$AlsoLinkSkillsDir = '',
        [string]$LangRulePath = '',
        [string]$ResponseLang = 'auto',
        [Parameter(Mandatory)][string]$Timestamp,
        [switch]$SkipShellGuard
    )
    $resolvedCatalog = if (-not [string]::IsNullOrWhiteSpace($CatalogPath)) { $CatalogPath } else { Get-TargetCatalogPath -RepoRoot $RepoRoot }
    $spec = Get-TargetSpec -TargetId $TargetId -CatalogPath $resolvedCatalog
    if ($null -eq $spec) {
        throw "Unknown target id in catalog: $TargetId"
    }

    $genericDir = [System.IO.Path]::Combine($RepoRoot, 'templates', 'generic')
    $templateDir = ''
    if (-not [string]::IsNullOrEmpty($spec.TemplateDir)) {
        $templateDir = [System.IO.Path]::Combine($RepoRoot, 'templates', $spec.TemplateDir)
        if (-not (Test-Path -LiteralPath $templateDir -PathType Container)) {
            throw "$($spec.DisplayName) template directory not found: $templateDir"
        }
    }

    $configDir = Resolve-TargetConfigDir -ConfigRelDir $spec.ConfigRelDir -HomeDir $HomeDir
    Reset-DeployStats

    if ($script:DetailOutput) {
        if (-not [string]::IsNullOrEmpty($templateDir)) {
            Write-Host "agent-trunk ($($spec.Id) global): $genericDir (adapter: $templateDir)"
        } else {
            Write-Host "agent-trunk ($($spec.Id) global): $genericDir"
        }
        foreach ($ex in @($ExtraDirs)) {
            if ($ex) { Write-Host "  + overlay: $ex" }
        }
    }

    Install-TargetOverlay `
        -TargetId $spec.Id `
        -GenericDir $genericDir `
        -HomeDir $HomeDir `
        -RepoRoot $RepoRoot `
        -CatalogPath $resolvedCatalog `
        -ExtraDirs $ExtraDirs `
        -AlsoLinkSkillsDir $AlsoLinkSkillsDir `
        -LangRulePath $LangRulePath `
        -Timestamp $Timestamp

    if (-not [string]::IsNullOrEmpty($spec.PostHook)) {
        $hookScript = [System.IO.Path]::Combine($RepoRoot, 'scripts', 'targets', ($spec.PostHook + '.ps1'))
        if (-not (Test-Path -LiteralPath $hookScript -PathType Leaf)) {
            throw "Target post-hook script not found: $hookScript"
        }
        $fnName = 'Invoke-TargetPostInstall-' + $spec.PostHook
        if (-not (Get-Command -Name $fnName -CommandType Function -ErrorAction SilentlyContinue)) {
            . $hookScript
        }
        & $fnName `
            -RepoRoot $RepoRoot `
            -GenericDir $genericDir `
            -TemplateDir $templateDir `
            -HomeDir $HomeDir `
            -ConfigDir $configDir `
            -Timestamp $Timestamp `
            -SkipShellGuard:$SkipShellGuard
    }

    $rulesCell = if ($spec.RulesMode -ceq 'manual') {
        'manual'
    } else {
        Format-ChangeCounts `
            -Created $script:CurrentDeployStats.RulesNew `
            -Updated $script:CurrentDeployStats.RulesUpd `
            -Unchanged $script:CurrentDeployStats.RulesOk `
            -Pruned $script:CurrentDeployStats.RulesPrune `
            -BackedUp $script:CurrentDeployStats.RulesBak
    }
    $skillsCell = Format-ChangeCounts `
        -Created $script:CurrentDeployStats.SkillsNew `
        -Updated $script:CurrentDeployStats.SkillsUpd `
        -Unchanged $script:CurrentDeployStats.SkillsOk `
        -Pruned $script:CurrentDeployStats.SkillsPrune `
        -BackedUp $script:CurrentDeployStats.SkillsBak
    $hooksCell = if (-not [string]::IsNullOrEmpty([string]$script:CurrentDeployStats.HookStatus)) {
        [string]$script:CurrentDeployStats.HookStatus
    } else {
        '-'
    }
    $shortCfg = Format-ShortPath -Path $configDir -HomeDir $HomeDir

    Write-Host ("  $($script:Ui.Cyan)$($script:Ui.Arrow)$($script:Ui.Reset) " +
        $spec.DisplayName.PadRight(18) + ' ' +
        "$($script:Ui.Dim)$($shortCfg.PadRight(22))$($script:Ui.Reset) " +
        "rules: $($rulesCell.PadRight(12)) skills: $($skillsCell.PadRight(10)) hooks: $hooksCell")

    $script:DeploySummaryRows.Add([pscustomobject]@{ Cells = [string[]]@($spec.Id, $rulesCell, $skillsCell, $hooksCell) })
}

