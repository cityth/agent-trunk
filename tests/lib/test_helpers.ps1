#Requires -Version 7.0
<#
.SYNOPSIS
    Shared PowerShell 7 test helpers for agent-trunk verification suites.

.DESCRIPTION
    Provides common assertion, reparse-point cleanup, isolated environment construction
    (including DISPLAY/WAYLAND_DISPLAY suppression to prevent Linux X11 xclip leaks),
    and isolated pwsh subprocess execution helpers for tests/*.ps1.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:HelperRepoRoot = (Resolve-Path -LiteralPath ([System.IO.Path]::Combine($PSScriptRoot, '..', '..'))).ProviderPath
$script:HelperPwshExe = (Get-Command pwsh).Source

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) {
        throw "ASSERTION FAILED: $Message"
    }
    Write-Host "[PASS] $Message" -ForegroundColor Green
}

function Get-EntryAttrs([string]$Path) {
    try {
        return [System.IO.File]::GetAttributes($Path)
    } catch {
        return $null
    }
}

function Remove-ReparsePointsRecursive([string]$RootDir) {
    $attrs = Get-EntryAttrs $RootDir
    if ($null -eq $attrs) { return }
    if ([bool]($attrs -band [System.IO.FileAttributes]::ReparsePoint)) {
        if ([bool]($attrs -band [System.IO.FileAttributes]::Directory)) {
            [System.IO.Directory]::Delete($RootDir, $false)
        } else {
            [System.IO.File]::Delete($RootDir)
        }
        return
    }
    if (-not [bool]($attrs -band [System.IO.FileAttributes]::Directory)) { return }

    foreach ($entry in [System.IO.Directory]::EnumerateFileSystemEntries($RootDir)) {
        $eAttrs = Get-EntryAttrs $entry
        if ($null -eq $eAttrs) { continue }
        $isReparse = [bool]($eAttrs -band [System.IO.FileAttributes]::ReparsePoint)
        $isDir = [bool]($eAttrs -band [System.IO.FileAttributes]::Directory)
        if ($isReparse) {
            if ($isDir) {
                [System.IO.Directory]::Delete($entry, $false)
            } else {
                [System.IO.File]::Delete($entry)
            }
        } elseif ($isDir) {
            Remove-ReparsePointsRecursive $entry
        }
    }
}

function New-IsolatedEnv {
    param(
        [Parameter(Mandatory)][string]$HomeDir,
        [Parameter(Mandatory)][string]$GitCfg,
        [string]$ExtraEnv = '',
        [string]$AppDataDir = '',
        [string]$XdgDir = '',
        [hashtable]$Overrides = @{}
    )
    $xdg = if ($XdgDir) { $XdgDir } else { Join-Path $HomeDir '.config' }
    $appdata = if ($AppDataDir) { $AppDataDir } else { Join-Path $HomeDir 'AppData' }
    New-Item -ItemType Directory -Path $HomeDir, $xdg, $appdata -Force | Out-Null
    if (-not (Test-Path -LiteralPath $GitCfg -PathType Leaf)) {
        [System.IO.File]::WriteAllText($GitCfg, '', [System.Text.UTF8Encoding]::new($false))
    }
    $envMap = @{
        AGENT_TRUNK_ISOLATED_TEST  = '1'
        USERPROFILE                = $HomeDir
        HOME                       = $HomeDir
        XDG_CONFIG_HOME            = $xdg
        APPDATA                    = $appdata
        GIT_CONFIG_GLOBAL          = $GitCfg
        AGENT_TRUNK_HOME           = $null
        AGENT_TRUNK_EXTRA_DIR            = $ExtraEnv
        AGENT_TRUNK_PRESET               = ''
        AGENT_TRUNK_BUDGET_PROFILE       = ''
        AGENT_TRUNK_BACKLOG_THRESHOLD    = ''
        AGENT_TRUNK_BACKLOG_AUTO_TRIGGER = ''
        AGENT_TRUNK_STOP_HOOK_ACTIVE     = $null
        AGENT_TRUNK_PESTER_DIR           = $null
        AGENT_TRUNK_TEST_TOOLS_DIR       = $null
        DISPLAY                          = ''
        WAYLAND_DISPLAY                  = ''
    }
    foreach ($k in $Overrides.Keys) {
        $envMap[$k] = $Overrides[$k]
    }
    return $envMap
}

function Invoke-PwshIsolated {
    param(
        [string]$ScriptPath = '',
        [string[]]$ScriptArgs = @(),
        [string]$Command = '',
        [string]$WorkDir = '',
        [Parameter(Mandatory)][hashtable]$EnvMap
    )
    if (-not $WorkDir) {
        $WorkDir = $script:HelperRepoRoot
    }
    $psi = [System.Diagnostics.ProcessStartInfo]::new($script:HelperPwshExe)
    $psi.ArgumentList.Add('-NoProfile')
    $psi.ArgumentList.Add('-ExecutionPolicy')
    $psi.ArgumentList.Add('Bypass')
    if ($Command) {
        $psi.ArgumentList.Add('-Command')
        $psi.ArgumentList.Add($Command)
    } else {
        if (-not $ScriptPath) {
            throw 'Invoke-PwshIsolated requires -ScriptPath or -Command'
        }
        $psi.ArgumentList.Add('-File')
        $psi.ArgumentList.Add($ScriptPath)
        foreach ($a in @($ScriptArgs)) {
            $psi.ArgumentList.Add($a)
        }
    }
    $psi.WorkingDirectory = $WorkDir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    foreach ($k in $EnvMap.Keys) {
        if ($null -eq $EnvMap[$k]) {
            [void]$psi.Environment.Remove($k)
        } else {
            $psi.Environment[$k] = [string]$EnvMap[$k]
        }
    }
    $proc = [System.Diagnostics.Process]::Start($psi)
    $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
    $stderrTask = $proc.StandardError.ReadToEndAsync()
    $proc.WaitForExit()
    return [pscustomobject]@{
        ExitCode = $proc.ExitCode
        Stdout   = $stdoutTask.GetAwaiter().GetResult()
        Stderr   = $stderrTask.GetAwaiter().GetResult()
    }
}

function New-TestDirectoryLink {
    param(
        [Parameter(Mandatory)][string]$LinkPath,
        [Parameter(Mandatory)][string]$TargetPath
    )
    $parent = Split-Path -Parent $LinkPath
    if ($parent -and (-not (Test-Path -LiteralPath $parent))) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    if ($env:OS -eq 'Windows_NT') {
        New-Item -ItemType Junction -Path $LinkPath -Target $TargetPath | Out-Null
    } else {
        New-Item -ItemType SymbolicLink -Path $LinkPath -Target $TargetPath | Out-Null
    }
}

function Initialize-TestGitRepo {
    param(
        [Parameter(Mandatory)][string]$DirPath,
        [Parameter(Mandatory)][string]$Branch,
        [Parameter(Mandatory)][string]$GitCfg
    )
    New-Item -ItemType Directory -Path $DirPath -Force | Out-Null
    $prevGitCfg = $env:GIT_CONFIG_GLOBAL
    $env:GIT_CONFIG_GLOBAL = $GitCfg
    try {
        & git -C $DirPath init -q -b $Branch
        if ($LASTEXITCODE -ne 0) { throw "git init failed ($LASTEXITCODE) in $DirPath" }
        & git -C $DirPath config user.email 'test@example.com'
        if ($LASTEXITCODE -ne 0) { throw "git config user.email failed ($LASTEXITCODE) in $DirPath" }
        & git -C $DirPath config user.name 'Test'
        if ($LASTEXITCODE -ne 0) { throw "git config user.name failed ($LASTEXITCODE) in $DirPath" }
        [System.IO.File]::WriteAllText((Join-Path $DirPath 'a.txt'), 'init', [System.Text.UTF8Encoding]::new($false))
        & git -C $DirPath add a.txt
        if ($LASTEXITCODE -ne 0) { throw "git add failed ($LASTEXITCODE) in $DirPath" }
        & git -C $DirPath commit -q --no-verify -m 'init'
        if ($LASTEXITCODE -ne 0) { throw "git commit failed ($LASTEXITCODE) in $DirPath" }
    } finally {
        if ($null -eq $prevGitCfg) {
            Remove-Item Env:GIT_CONFIG_GLOBAL -ErrorAction SilentlyContinue
        } else {
            $env:GIT_CONFIG_GLOBAL = $prevGitCfg
        }
    }
}

function Invoke-ProcessJson {
    param(
        [Parameter(Mandatory)][string]$FileName,
        [string[]]$ArgumentList = @(),
        [AllowEmptyString()][string]$StdinText = '',
        [string]$WorkDir = '',
        [hashtable]$EnvMap = $null,
        [string]$Label = 'process'
    )
    if (-not $WorkDir) {
        $WorkDir = $script:HelperRepoRoot
    }
    $psi = [System.Diagnostics.ProcessStartInfo]::new($FileName)
    foreach ($a in @($ArgumentList)) {
        $psi.ArgumentList.Add($a)
    }
    $psi.WorkingDirectory = $WorkDir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    if ($null -ne $EnvMap) {
        foreach ($k in $EnvMap.Keys) {
            if ($null -eq $EnvMap[$k]) {
                [void]$psi.Environment.Remove($k)
            } else {
                $psi.Environment[$k] = [string]$EnvMap[$k]
            }
        }
    }
    $proc = [System.Diagnostics.Process]::Start($psi)
    $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
    $stderrTask = $proc.StandardError.ReadToEndAsync()
    $utf8Bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($StdinText)
    try {
        if ($utf8Bytes.Length -gt 0) {
            $proc.StandardInput.BaseStream.Write($utf8Bytes, 0, $utf8Bytes.Length)
        }
        $proc.StandardInput.BaseStream.Flush()
    } catch [System.IO.IOException] {
        # Child process may exit early (e.g. fail-closed CLI path) before reading stdin.
    } finally {
        try { $proc.StandardInput.Close() } catch [System.IO.IOException] {}
    }
    $proc.WaitForExit()
    $stdout = $stdoutTask.GetAwaiter().GetResult()
    $stderr = $stderrTask.GetAwaiter().GetResult()
    if ($proc.ExitCode -ne 0) {
        throw "$Label exited $($proc.ExitCode): $stderr"
    }
    return ($stdout.Trim() | ConvertFrom-Json)
}

function Invoke-PwshStdinJson {
    param(
        [string]$ScriptPath = '',
        [string[]]$ExtraArgs = @(),
        [string]$Command = '',
        [AllowEmptyString()][string]$StdinText = '',
        [string]$WorkDir = '',
        [hashtable]$EnvMap = $null,
        [string]$Label = 'pwsh'
    )
    $argsList = New-Object System.Collections.Generic.List[string]
    $argsList.Add('-NoProfile')
    $argsList.Add('-ExecutionPolicy')
    $argsList.Add('Bypass')
    if ($Command) {
        $argsList.Add('-Command')
        $argsList.Add($Command)
    } else {
        if (-not $ScriptPath) {
            throw 'Invoke-PwshStdinJson requires -ScriptPath or -Command'
        }
        $argsList.Add('-File')
        $argsList.Add($ScriptPath)
        foreach ($a in @($ExtraArgs)) {
            $argsList.Add($a)
        }
    }
    return Invoke-ProcessJson `
        -FileName $script:HelperPwshExe `
        -ArgumentList ($argsList.ToArray()) `
        -StdinText $StdinText `
        -WorkDir $WorkDir `
        -EnvMap $EnvMap `
        -Label $Label
}

function Invoke-PwshWithStdin {
    param(
        [Parameter(Mandatory)][string]$ScriptPath,
        [string[]]$ExtraArgs = @(),
        [AllowEmptyString()][string]$StdinText = '',
        [string]$WorkDir = '',
        [hashtable]$EnvMap = $null
    )
    if (-not $WorkDir) {
        $WorkDir = $script:HelperRepoRoot
    }
    $psi = [System.Diagnostics.ProcessStartInfo]::new($script:HelperPwshExe)
    $psi.ArgumentList.Add('-NoProfile')
    $psi.ArgumentList.Add('-ExecutionPolicy')
    $psi.ArgumentList.Add('Bypass')
    $psi.ArgumentList.Add('-File')
    $psi.ArgumentList.Add($ScriptPath)
    foreach ($a in @($ExtraArgs)) {
        $psi.ArgumentList.Add($a)
    }
    $psi.WorkingDirectory = $WorkDir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    if ($null -ne $EnvMap) {
        foreach ($k in $EnvMap.Keys) {
            if ($null -eq $EnvMap[$k]) {
                [void]$psi.Environment.Remove($k)
            } else {
                $psi.Environment[$k] = [string]$EnvMap[$k]
            }
        }
    }
    $proc = [System.Diagnostics.Process]::Start($psi)
    $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
    $stderrTask = $proc.StandardError.ReadToEndAsync()
    $utf8Bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($StdinText)
    try {
        if ($utf8Bytes.Length -gt 0) {
            $proc.StandardInput.BaseStream.Write($utf8Bytes, 0, $utf8Bytes.Length)
        }
        $proc.StandardInput.BaseStream.Flush()
    } catch [System.IO.IOException] {
    } finally {
        try { $proc.StandardInput.Close() } catch [System.IO.IOException] {}
    }
    $proc.WaitForExit()
    return [pscustomobject]@{
        ExitCode = $proc.ExitCode
        Stdout   = $stdoutTask.GetAwaiter().GetResult()
        Stderr   = $stderrTask.GetAwaiter().GetResult()
    }
}

function Assert-AsciiDashboard {
    param(
        [Parameter(Mandatory)][string]$OutputText,
        [string[]]$ExpectedTokens = @(),
        [string]$Label = 'Dashboard',
        [switch]$WithModelMap
    )
    $OutputText | Should -Not -Match '\x1b\[' -Because "$Label must contain no ANSI escape sequences"
    $OutputText | Should -Match '\+---+\+---+\+' -Because "$Label must have pure-ASCII summary border (+---+)"
    $OutputText | Should -Not -Match '[\u2500-\u257F]' -Because "$Label must contain no UTF-8 box-drawing characters"
    $baseTokens = @(
        'Common Home', 'Target', 'Trunk Rules', 'Budget Profile', 'Backlog Hook', 'Model Map', 'Response Language', 'Extra Overlay'
    )
    if ($WithModelMap) {
        $OutputText | Should -Match '\+---+\+---+\+---+\+---+\+' -Because "$Label must have pure-ASCII 4-col Model Map border (+---+---+---+---+)"
        $baseTokens += @(
            'On-Demand Model Map', 'Commander', 'Investigator', 'Implementer', 'Auditor (Internal)', 'Consistency', 'External Audit',
            'Band', 'flash', 'inherit'
        )
    } else {
        $OutputText.Contains('On-Demand Model Map') | Should -BeFalse -Because "$Label must omit On-Demand Model Map table under host-default"
    }
    foreach ($baseTok in $baseTokens) {
        $OutputText.Contains($baseTok) | Should -BeTrue -Because "$Label must contain '$baseTok'"
    }
    foreach ($tok in @($ExpectedTokens)) {
        $OutputText.Contains($tok) | Should -BeTrue -Because "$Label must contain '$tok'"
    }
}


