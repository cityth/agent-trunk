#Requires -Version 7.0
<#
.SYNOPSIS
    Install agent-trunk generic templates (AGENTS.md / AUDIT.md) into a target project root (PowerShell 7).

.DESCRIPTION
    Step 2 of 2-step onboarding: run .\install.ps1 once per machine for global rules/skills/hooks,
    then run .\setup.ps1 per repository (followed by the `till-repo` skill, and `lamp` for daily tasks).

    Copies templates\generic\AGENTS.md and templates\generic\AUDIT.md into the
    target project root directory (defaults to the current directory ".").

    Existing file handling:
      - Identical content: skipped.
      - Differing content (default, interactive): prompts per file for
        [b] backup and install (default) / [o] overwrite / [s] skip.
      - Differing content (non-interactive or -Backup): backs up to
        <file>.backup_YYYYMMDD_HHMMSS before installing.
      - Differing content (-Force): overwrites without prompting.

.PARAMETER TargetDir
    Destination project root directory (defaults to ".").

.PARAMETER ExtraDir
    One or more private overlay directories that can override AGENTS.md / AUDIT.md
    via <extra>\templates\<file> (last one wins; pass "dir1;dir2" via pwsh -File or
    a string array inside pwsh). Falls back to AGENT_TRUNK_EXTRA_DIR when omitted.

.PARAMETER Backup
    Back up existing differing files to <file>.backup_YYYYMMDD_HHMMSS without prompting.

.PARAMETER Force
    Overwrite existing differing files without prompting.

.PARAMETER Help
    Display usage information and exit.

.EXAMPLE
    pwsh -NoProfile -ExecutionPolicy Bypass -File .\setup.ps1
    pwsh -NoProfile -ExecutionPolicy Bypass -File .\setup.ps1 C:\path\to\project
    pwsh -NoProfile -ExecutionPolicy Bypass -File .\setup.ps1 -ExtraDir C:\path\to\agent-trunk-private C:\path\to\project
    pwsh -NoProfile -ExecutionPolicy Bypass -File .\setup.ps1 -Backup C:\path\to\project
    pwsh -NoProfile -ExecutionPolicy Bypass -File .\setup.ps1 -Force C:\path\to\project
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$TargetDir = '.',

    [string[]]$ExtraDir = @(),
    [switch]$Backup,
    [switch]$Force,
    [switch]$Help
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
} catch {
    # Some restricted hosts do not allow changing the console encoding.
}

$Messages = @{
    ErrConflict            = 'Error: -Backup and -Force cannot be specified together.'
    ErrTargetMissing       = 'Error: destination directory does not exist: '
    ErrExtraDirMissing     = 'Error: -ExtraDir directory does not exist: '
    ErrTemplateDirMissing  = 'Error: template directory not found: '
    ErrSelfTarget          = 'Error: cannot install into the template source directory itself: '
    ErrTemplateFileMissing = 'Error: template file not found: '
    ErrDestIsDir           = 'Error: a directory with the same name exists at destination: '
    SkipSame               = '(identical; skipped)'
    SkipEof                = '(EOF; skipped)'
    PromptExists           = 'Existing file found: '
    PromptChoice           = '  [b] Back up and install (default) / [o] Overwrite / [s] Skip'
    PromptInvalid          = 'Please enter b, o, or s.'
    Done                   = 'Setup complete.'
    NextTitle              = 'Next steps:'
    NextStep1Prefix        = '  1. Ask your agent to run the `till-repo` skill (or fill in '
    NextStep1Suffix        = ' with Absolute Rules & Verification Commands).'
    NextStep2              = '  2. Start daily tasks with the `lamp` skill (Execution Brief -> primary verification -> Sealed Independent Audit).'
    NextStep3              = '  3. For manual Sealed Independent Audit runs, pass AUDIT.md, unmodified Execution Proof, and the full diff:'
}

function Show-Usage {
    Write-Host 'Step 2 of 2-step onboarding (run .\install.ps1 once per machine first for global rules/skills/hooks):'
    Write-Host 'Usage:'
    Write-Host '  pwsh -NoProfile -ExecutionPolicy Bypass -File .\setup.ps1 [-ExtraDir "<dir1>;<dir2>"] [-Backup | -Force] [TargetDir]'
    Write-Host ''
    Write-Host 'Arguments:'
    Write-Host '  TargetDir  Destination project root directory (defaults to ".")'
    Write-Host ''
    Write-Host 'Options:'
    Write-Host '  -ExtraDir  Private overlay directory path(s) whose templates\{AGENTS.md,AUDIT.md} override defaults (last wins; pass "dir1;dir2" via pwsh -File)'
    Write-Host '  -Backup    Back up existing differing files to .backup_YYYYMMDD_HHMMSS without prompting'
    Write-Host '  -Force     Overwrite existing differing files without prompting'
    Write-Host '  -Help      Show this help message'
    Write-Host ''
    Write-Host 'Environment:'
    Write-Host '  AGENT_TRUNK_EXTRA_DIR  Fallback overlay path(s) when -ExtraDir is not passed'
}

if ($Help.IsPresent) {
    Show-Usage
    exit 0
}

if ($Backup.IsPresent -and $Force.IsPresent) {
    [Console]::Error.WriteLine($Messages.ErrConflict)
    exit 1
}

if ([string]::IsNullOrWhiteSpace($TargetDir)) {
    $TargetDir = '.'
}

if (-not (Test-Path -LiteralPath $TargetDir -PathType Container)) {
    [Console]::Error.WriteLine($Messages.ErrTargetMissing + $TargetDir)
    exit 1
}

function Get-NormalizedPath([string]$Path) {
    return [System.IO.Path]::GetFullPath($Path).TrimEnd('\', '/')
}

function Expand-TildePath([string]$RawPath) {
    if ($RawPath -eq '~') { return $HOME }
    if ($RawPath.StartsWith('~/') -or $RawPath.StartsWith('~\')) {
        return Join-Path $HOME $RawPath.Substring(2)
    }
    return $RawPath
}

$RepoRoot = $PSScriptRoot
if (-not $RepoRoot) { $RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path }
$RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).ProviderPath
$TemplateDir = Join-Path (Join-Path $RepoRoot 'templates') 'generic'
$TargetAbs = (Resolve-Path -LiteralPath $TargetDir).ProviderPath
$Timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$Files = @('AGENTS.md', 'AUDIT.md')

if (-not (Test-Path -LiteralPath $TemplateDir -PathType Container)) {
    [Console]::Error.WriteLine($Messages.ErrTemplateDirMissing + $TemplateDir)
    exit 1
}

if ((Get-NormalizedPath $TargetAbs) -ieq (Get-NormalizedPath $TemplateDir)) {
    [Console]::Error.WriteLine($Messages.ErrSelfTarget + $TargetAbs)
    exit 1
}

$RawExtras = @()
if ($PSBoundParameters.ContainsKey('ExtraDir')) {
    if ($null -eq $ExtraDir -or @($ExtraDir).Count -eq 0) {
        [Console]::Error.WriteLine($Messages.ErrExtraDirMissing + '(empty)')
        exit 1
    }
    foreach ($d in @($ExtraDir)) {
        if ([string]::IsNullOrWhiteSpace($d)) {
            [Console]::Error.WriteLine($Messages.ErrExtraDirMissing + '(empty)')
            exit 1
        }
        $expandedCheck = Expand-TildePath $d
        if ((Test-Path -LiteralPath $expandedCheck -PathType Container) -or ($d -notmatch '[,;]')) {
            $RawExtras += $d
        } else {
            $splitParts = @($d -split '[,;]' | ForEach-Object { $_.Trim().Trim('"', "'") } | Where-Object { $_ })
            $allExist = ($splitParts.Count -gt 1)
            foreach ($sp in $splitParts) {
                if (-not (Test-Path -LiteralPath (Expand-TildePath $sp) -PathType Container)) {
                    $allExist = $false
                    break
                }
            }
            if ($allExist) {
                $RawExtras += $splitParts
            } else {
                $RawExtras += $d
            }
        }
    }
} elseif (-not [string]::IsNullOrWhiteSpace($env:AGENT_TRUNK_EXTRA_DIR)) {
    $sep = [System.IO.Path]::PathSeparator
    foreach ($part in $env:AGENT_TRUNK_EXTRA_DIR.Split($sep)) {
        $trimmed = $part.Trim()
        if ($trimmed) { $RawExtras += $trimmed }
    }
}

$ResolvedExtraDirs = New-Object System.Collections.Generic.List[string]
foreach ($raw in $RawExtras) {
    $expanded = Expand-TildePath $raw
    if (-not (Test-Path -LiteralPath $expanded -PathType Container)) {
        [Console]::Error.WriteLine($Messages.ErrExtraDirMissing + $raw)
        exit 1
    }
    $abs = (Resolve-Path -LiteralPath $expanded).ProviderPath
    if ((Get-NormalizedPath $TargetAbs) -ieq (Get-NormalizedPath (Join-Path $abs 'templates'))) {
        [Console]::Error.WriteLine($Messages.ErrSelfTarget + $TargetAbs)
        exit 1
    }
    $ResolvedExtraDirs.Add($abs)
}

function Test-ValidLeafFile([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    try {
        $item = Get-Item -LiteralPath $Path -Force
        if ($null -ne $item.LinkType) {
            $rt = $item.ResolveLinkTarget($true)
            if ($null -eq $rt -or (-not $rt.Exists) -or ($rt -is [System.IO.DirectoryInfo])) {
                return $false
            }
        }
        return $true
    } catch {
        return $false
    }
}

function Resolve-TemplateSource([string]$Name) {
    $src = Join-Path $TemplateDir $Name
    foreach ($extra in $ResolvedExtraDirs) {
        $candTemplates = Join-Path (Join-Path $extra 'templates') $Name
        if (Test-ValidLeafFile $candTemplates) {
            $src = $candTemplates
        }
    }
    return $src
}

function Get-EntryAttributes([string]$Path) {
    try {
        return [System.IO.File]::GetAttributes($Path)
    } catch {
        return $null
    }
}

foreach ($f in $Files) {
    $srcCheck = Resolve-TemplateSource $f
    if (-not (Test-ValidLeafFile $srcCheck)) {
        [Console]::Error.WriteLine($Messages.ErrTemplateFileMissing + $srcCheck)
        exit 1
    }
    $destCheck = Join-Path $TargetAbs $f
    $attrsCheck = Get-EntryAttributes $destCheck
    if ($null -ne $attrsCheck) {
        $isReparseCheck = [bool]($attrsCheck -band [System.IO.FileAttributes]::ReparsePoint)
        $isDirCheck = [bool]($attrsCheck -band [System.IO.FileAttributes]::Directory)
        if ($isDirCheck -and -not $isReparseCheck) {
            [Console]::Error.WriteLine($Messages.ErrDestIsDir + $destCheck)
            exit 1
        }
    }
}

$Mode = 'prompt'
if ($Force.IsPresent) {
    $Mode = 'force'
} elseif ($Backup.IsPresent) {
    $Mode = 'backup'
}

function Test-SameFileBytes([string]$PathA, [string]$PathB) {
    $a = [System.IO.File]::ReadAllBytes($PathA)
    $b = [System.IO.File]::ReadAllBytes($PathB)
    if ($a.Length -ne $b.Length) { return $false }
    for ($i = 0; $i -lt $a.Length; $i++) {
        if ($a[$i] -ne $b[$i]) { return $false }
    }
    return $true
}

function Test-IsInteractive {
    if (-not [Environment]::UserInteractive) { return $false }
    try {
        return -not [Console]::IsInputRedirected
    } catch {
        # Some restricted hosts do not expose Console redirection state.
        return $true
    }
}

function Remove-TargetEntry([string]$Path, [System.IO.FileAttributes]$Attributes) {
    $isReparse = [bool]($Attributes -band [System.IO.FileAttributes]::ReparsePoint)
    $isDir = [bool]($Attributes -band [System.IO.FileAttributes]::Directory)
    if ($isReparse -and $isDir) {
        [System.IO.Directory]::Delete($Path, $false)
    } else {
        Remove-Item -LiteralPath $Path -Force
    }
}

function Backup-AndCopy([string]$Src, [string]$Dest) {
    $backupPath = '{0}.backup_{1}' -f $Dest, $Timestamp
    $n = 1
    while ($null -ne (Get-EntryAttributes $backupPath)) {
        $backupPath = '{0}.backup_{1}_{2}' -f $Dest, $Timestamp, $n
        $n++
    }
    Move-Item -LiteralPath $Dest -Destination $backupPath
    Write-Host "[backup]    $Dest -> $backupPath" -ForegroundColor Yellow
    Copy-Item -LiteralPath $Src -Destination $Dest -Force
    Write-Host "[install]   $Dest" -ForegroundColor Green
}

function Install-TemplateFile([string]$Name) {
    $src = Resolve-TemplateSource $Name
    $dest = Join-Path $TargetAbs $Name
    $attrs = Get-EntryAttributes $dest

    if ($null -ne $attrs) {
        $isReparse = [bool]($attrs -band [System.IO.FileAttributes]::ReparsePoint)
        $isDir = [bool]($attrs -band [System.IO.FileAttributes]::Directory)
        if ($isDir -and -not $isReparse) {
            [Console]::Error.WriteLine($Messages.ErrDestIsDir + $dest)
            exit 1
        }
        if (-not $isDir -and -not $isReparse -and (Test-SameFileBytes $src $dest)) {
            Write-Host "[skip]      $dest $($Messages.SkipSame)"
            return
        }
    } else {
        Copy-Item -LiteralPath $src -Destination $dest -Force
        Write-Host "[install]   $dest" -ForegroundColor Green
        return
    }

    switch ($Mode) {
        'force' {
            Remove-TargetEntry -Path $dest -Attributes $attrs
            Copy-Item -LiteralPath $src -Destination $dest -Force
            Write-Host "[overwrite] $dest" -ForegroundColor Cyan
        }
        'backup' {
            Backup-AndCopy -Src $src -Dest $dest
        }
        'prompt' {
            if (Test-IsInteractive) {
                while ($true) {
                    Write-Host ($Messages.PromptExists + $dest)
                    try {
                        $answer = Read-Host $Messages.PromptChoice
                    } catch {
                        $answer = $null
                    }
                    if ($null -eq $answer) {
                        Write-Host "[skip]      $dest $($Messages.SkipEof)"
                        return
                    }
                    switch -Exact ($answer.Trim().ToLowerInvariant()) {
                        '' {
                            Backup-AndCopy -Src $src -Dest $dest
                            return
                        }
                        'b' {
                            Backup-AndCopy -Src $src -Dest $dest
                            return
                        }
                        'o' {
                            Remove-TargetEntry -Path $dest -Attributes $attrs
                            Copy-Item -LiteralPath $src -Destination $dest -Force
                            Write-Host "[overwrite] $dest" -ForegroundColor Cyan
                            return
                        }
                        's' {
                            Write-Host "[skip]      $dest"
                            return
                        }
                        default {
                            Write-Host $Messages.PromptInvalid
                        }
                    }
                }
            } else {
                Backup-AndCopy -Src $src -Dest $dest
            }
        }
    }
}

Write-Host "agent-trunk (generic) -> $TargetAbs"
Write-Host ''

foreach ($f in $Files) {
    Install-TemplateFile -Name $f
}

Write-Host ''
Write-Host $Messages.Done -ForegroundColor Green
Write-Host $Messages.NextTitle
Write-Host ($Messages.NextStep1Prefix + (Join-Path $TargetAbs 'AGENTS.md') + $Messages.NextStep1Suffix)
Write-Host $Messages.NextStep2
Write-Host $Messages.NextStep3
Write-Host '     git add -N . && git diff HEAD'
