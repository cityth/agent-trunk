#Requires -Version 7.0
<#
.SYNOPSIS
    SHA-256 pinned Pester v5 runner for agent-trunk PowerShell 7 verification suites.

.DESCRIPTION
    Resolves or installs the exact Pester version pinned in scripts/lib/pester-release.json
    without mutating real USERPROFILE / HOME by default. When no explicit override or
    -InstallToHome is provided, probes ~/.local/share/powershell/Modules read-only and
    falls back to an isolated temporary install directory cleaned up on exit.
#>
[CmdletBinding()]
param(
    [string[]]$Path = @(),
    [AllowEmptyString()][string]$PesterDir,
    [switch]$EnsurePesterOnly,
    [switch]$InstallToHome
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath
$commonPs1 = [System.IO.Path]::Combine($repoRoot, 'scripts', 'lib', 'common.ps1')
$pesterManifestJson = [System.IO.Path]::Combine($repoRoot, 'scripts', 'lib', 'pester-release.json')

. $commonPs1

$releaseMeta = Read-ReleaseAsset -ManifestPath $pesterManifestJson -PlatformKey 'any'
if ($null -eq $releaseMeta) {
    throw "Failed to read Pester release manifest: $pesterManifestJson"
}

$pesterManifest = $null
$runTempDir = $null
$exitCode = 1

try {
    if ($PSBoundParameters.ContainsKey('PesterDir')) {
        $safeDir = Assert-SafePesterBasePath -Path $PesterDir -SourceName '-PesterDir'
        $pesterManifest = Find-PinnedPesterManifest -ReleaseMeta $releaseMeta -BaseDir $safeDir -AllowDirectModuleDir
        if ($null -eq $pesterManifest) {
            $pesterManifest = Install-PinnedPester -ReleaseMeta $releaseMeta -BaseDir $safeDir
        }
    } elseif (Test-Path -LiteralPath Env:AGENT_TRUNK_PESTER_DIR) {
        $safeDir = Assert-SafePesterBasePath -Path $env:AGENT_TRUNK_PESTER_DIR -SourceName 'AGENT_TRUNK_PESTER_DIR'
        $pesterManifest = Find-PinnedPesterManifest -ReleaseMeta $releaseMeta -BaseDir $safeDir -AllowDirectModuleDir
        if ($null -eq $pesterManifest) {
            $pesterManifest = Install-PinnedPester -ReleaseMeta $releaseMeta -BaseDir $safeDir
        }
    } elseif (Test-Path -LiteralPath Env:AGENT_TRUNK_TEST_TOOLS_DIR) {
        $safeDir = Assert-SafePesterBasePath -Path $env:AGENT_TRUNK_TEST_TOOLS_DIR -SourceName 'AGENT_TRUNK_TEST_TOOLS_DIR'
        $pesterManifest = Find-PinnedPesterManifest -ReleaseMeta $releaseMeta -BaseDir $safeDir
        if ($null -eq $pesterManifest) {
            $pesterManifest = Install-PinnedPester -ReleaseMeta $releaseMeta -BaseDir $safeDir
        }
    } elseif ($InstallToHome) {
        $safeHome = Assert-SafePesterBasePath -Path (Get-HomeDirectory) -SourceName 'HOME/USERPROFILE'
        $homeModulesBase = [System.IO.Path]::Combine($safeHome, '.local', 'share', 'powershell', 'Modules')
        $safeDir = Assert-SafePesterBasePath -Path $homeModulesBase -SourceName 'Home Modules directory'
        $pesterManifest = Find-PinnedPesterManifest -ReleaseMeta $releaseMeta -BaseDir $safeDir
        if ($null -eq $pesterManifest) {
            $pesterManifest = Install-PinnedPester -ReleaseMeta $releaseMeta -BaseDir $safeDir
        }
    } elseif ($EnsurePesterOnly) {
        throw 'Refusing -EnsurePesterOnly without an explicit destination: specify -PesterDir, AGENT_TRUNK_PESTER_DIR, AGENT_TRUNK_TEST_TOOLS_DIR, or -InstallToHome.'
    } else {
        try {
            $safeHome = Assert-SafePesterBasePath -Path (Get-HomeDirectory) -SourceName 'HOME/USERPROFILE'
            $homeModulesBase = [System.IO.Path]::Combine($safeHome, '.local', 'share', 'powershell', 'Modules')
            $pesterManifest = Find-PinnedPesterManifest -ReleaseMeta $releaseMeta -BaseDir $homeModulesBase
        } catch {
            $pesterManifest = $null
        }
        if ($null -eq $pesterManifest) {
            $runTempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("agent-trunk-pester-run-$PID-" + [guid]::NewGuid().ToString('N'))
            [void][System.IO.Directory]::CreateDirectory($runTempDir)
            $pesterManifest = Install-PinnedPester -ReleaseMeta $releaseMeta -BaseDir $runTempDir
        }
    }

    if ($EnsurePesterOnly) {
        $exitCode = 0
    } else {
        $targetPaths = New-Object System.Collections.Generic.List[string]
        if (@($Path).Count -gt 0) {
            foreach ($p in @($Path)) {
                if ([string]::IsNullOrWhiteSpace($p) -or (-not (Test-Path -LiteralPath $p))) {
                    throw "Test path not found: $p"
                }
                $targetPaths.Add((Resolve-Path -LiteralPath $p).ProviderPath)
            }
        } else {
            foreach ($f in @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.Tests.ps1' -File | Sort-Object Name)) {
                $targetPaths.Add($f.FullName)
            }
            if ($targetPaths.Count -eq 0) {
                throw "No Pester test suites (*.Tests.ps1) found under $PSScriptRoot"
            }
        }

        if (-not $runTempDir) {
            $runTempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("agent-trunk-pester-run-$PID-" + [guid]::NewGuid().ToString('N'))
            [void][System.IO.Directory]::CreateDirectory($runTempDir)
        }

        # Always run Pester in a single shared child pwsh process so all Pester
        # sources share one execution path and Windows releases OS locks on
        # Pester.dll before finally removes $runTempDir.
        $childSpec = [ordered]@{
            manifest        = $pesterManifest
            expectedVersion = $releaseMeta.Version
            paths           = @($targetPaths.ToArray())
        }
        $childSpecPath = Join-Path $runTempDir 'run-spec.json'
        $childRunnerPath = Join-Path $runTempDir 'run-child.ps1'
        Write-Utf8NoBomFile -Path $childSpecPath -Content (($childSpec | ConvertTo-Json -Depth 4) + "`n")
        $childLines = @(
            '#Requires -Version 7.0',
            'param([Parameter(Mandatory)][string]$SpecPath)',
            'Set-StrictMode -Version Latest',
            '$ErrorActionPreference = ''Stop''',
            '$spec = [System.IO.File]::ReadAllText($SpecPath, [System.Text.UTF8Encoding]::new($false)) | ConvertFrom-Json',
            'if (Get-Module -Name Pester) { Remove-Module -Name Pester -Force }',
            'Import-Module -Name ([string]$spec.manifest) -Force',
            '$loadedPester = Get-Module -Name Pester | Select-Object -First 1',
            'if ($null -eq $loadedPester -or ($loadedPester.Version -ne [version][string]$spec.expectedVersion)) {',
            '    $actualVer = if ($null -ne $loadedPester) { $loadedPester.Version.ToString() } else { ''(none)'' }',
            '    throw "Loaded Pester module version mismatch (expected=$($spec.expectedVersion), actual=$actualVer)"',
            '}',
            '$config = New-PesterConfiguration',
            '$config.Run.Path = [string[]]@($spec.paths)',
            '$config.Run.Exit = $false',
            '$config.Run.PassThru = $true',
            '$config.Output.Verbosity = ''Detailed''',
            '$result = Invoke-Pester -Configuration $config',
            'if ($null -eq $result -or $result.FailedCount -gt 0 -or $result.FailedBlocksCount -gt 0 -or $result.FailedContainersCount -gt 0 -or $result.PassedCount -eq 0) {',
            '    exit 1',
            '}',
            'exit 0'
        )
        Write-Utf8NoBomFile -Path $childRunnerPath -Content (($childLines -join "`r`n") + "`r`n")

        $pwshExe = (Get-Process -Id $PID).Path
        if ([string]::IsNullOrWhiteSpace($pwshExe)) {
            $pwshExe = (Get-Command pwsh).Source
        }
        & $pwshExe -NoProfile -ExecutionPolicy Bypass -File $childRunnerPath -SpecPath $childSpecPath
        $exitCode = if ($null -ne $LASTEXITCODE) { [int]$LASTEXITCODE } else { 1 }
    }
} finally {
    if ($runTempDir -and (Test-Path -LiteralPath $runTempDir)) {
        for ($attempt = 0; $attempt -lt 5; $attempt++) {
            Remove-Item -LiteralPath $runTempDir -Recurse -Force -ErrorAction SilentlyContinue
            if (-not (Test-Path -LiteralPath $runTempDir)) {
                break
            }
            Start-Sleep -Milliseconds 100
        }
    }
}

exit $exitCode
