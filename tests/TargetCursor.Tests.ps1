#Requires -Version 7.0
<#
.SYNOPSIS
    Target-specific Pester v5 verification suite for Cursor (<= 350 lines).

.DESCRIPTION
    Covers Cursor-specific wiring only (shared overlay, Windows copy-sync, multi-target,
    and auditModel config live in Core.Tests.ps1):
      1. Fresh install, idempotent re-run, registered hook execution, and settings.json
         globalCursorIgnoreList merge + JSONC safety.
      2. Install-CursorShellGuard in-process dedup of raw/legacy/relocated paths,
         failClosed=true enforcement, custom hook preservation with .bak, and JSONC safety.
      3. templates/cursor/hooks/guard-shell.ps1 permission protocol via -File and -Command
         UTF-8 stdin (allow/deny/malformed/non-ASCII and missing-core fail-closed).
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

BeforeAll {
    $script:PrevAgentTrunkAuditModel = $env:AGENT_TRUNK_AUDIT_MODEL
    Remove-Item Env:AGENT_TRUNK_AUDIT_MODEL -ErrorAction SilentlyContinue

    $script:HelpersPath = [System.IO.Path]::Combine($PSScriptRoot, 'lib', 'test_helpers.ps1')
    . $script:HelpersPath

    $script:RealRepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath
    $script:RealInstallPs1 = Join-Path $script:RealRepoRoot 'install.ps1'
    $script:CommonPs1 = [System.IO.Path]::Combine($script:RealRepoRoot, 'scripts', 'lib', 'common.ps1')
    $script:CursorTargetPs1 = [System.IO.Path]::Combine($script:RealRepoRoot, 'scripts', 'targets', 'cursor.ps1')
    $script:GenericDir = [System.IO.Path]::Combine($script:RealRepoRoot, 'templates', 'generic')
    $script:CursorTemplateDir = [System.IO.Path]::Combine($script:RealRepoRoot, 'templates', 'cursor')
    $script:RealCursorGuardPs1 = [System.IO.Path]::Combine($script:CursorTemplateDir, 'hooks', 'guard-shell.ps1')
    $script:ExpectedRealGuardCmd = 'pwsh -NoProfile -ExecutionPolicy Bypass -File "' + $script:RealCursorGuardPs1 + '"'
    $script:Utf8NoBom = [System.Text.UTF8Encoding]::new($false)

    . $script:CommonPs1
    . $script:CursorTargetPs1

    $script:TmpRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('agent-trunk-cursor-target-ps-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $script:TmpRoot -Force | Out-Null

    function Get-ExpectedCursorSettingsPath([string]$HomeDir, [string]$AppDataDir, [string]$XdgDir) {
        if ($env:OS -eq 'Windows_NT') { return [System.IO.Path]::Combine($AppDataDir, 'Cursor', 'User', 'settings.json') }
        if ($IsMacOS) { return [System.IO.Path]::Combine($HomeDir, 'Library', 'Application Support', 'Cursor', 'User', 'settings.json') }
        return [System.IO.Path]::Combine($XdgDir, 'Cursor', 'User', 'settings.json')
    }

    function Invoke-RegisteredHookCommand([string]$HookCommand, [string]$StdinText) {
        if ($env:OS -ne 'Windows_NT') {
            return Invoke-ProcessJson -FileName '/bin/sh' -ArgumentList @('-c', $HookCommand) -StdinText $StdinText -WorkDir $script:RealRepoRoot -Label 'Registered Cursor hook'
        }
        $psi = [System.Diagnostics.ProcessStartInfo]::new('cmd.exe')
        $psi.Arguments = '/c ' + $HookCommand
        $psi.WorkingDirectory = $script:RealRepoRoot
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
        $proc = [System.Diagnostics.Process]::Start($psi)
        $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
        $stderrTask = $proc.StandardError.ReadToEndAsync()
        $writer = [System.IO.StreamWriter]::new($proc.StandardInput.BaseStream, $script:Utf8NoBom)
        try { $writer.Write($StdinText); $writer.Flush() } catch [System.IO.IOException] {} finally { try { $writer.Close() } catch [System.IO.IOException] {} }
        $proc.WaitForExit()
        $stdout = $stdoutTask.GetAwaiter().GetResult()
        $stderr = $stderrTask.GetAwaiter().GetResult()
        if ($proc.ExitCode -ne 0) { throw "Registered Cursor hook exited $($proc.ExitCode): $stderr" }
        return ($stdout.Trim() | ConvertFrom-Json)
    }
}

AfterAll {
    if ($null -eq $script:PrevAgentTrunkAuditModel) {
        Remove-Item Env:AGENT_TRUNK_AUDIT_MODEL -ErrorAction SilentlyContinue
    } else {
        $env:AGENT_TRUNK_AUDIT_MODEL = $script:PrevAgentTrunkAuditModel
    }
    if ($script:TmpRoot -and (Test-Path -LiteralPath $script:TmpRoot)) {
        Remove-ReparsePointsRecursive $script:TmpRoot
        Remove-Item -LiteralPath $script:TmpRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe 'Cursor target wiring' {
    It 'CUR-01: deploys Cursor generic SSOT skills + User Rules, executes registered hook, stays idempotent, merges settings.json ignore list, and protects JSONC' {
        $curHome = Join-Path $script:TmpRoot 'cur-home'
        $curAppData = Join-Path $script:TmpRoot 'cur-appdata'
        $curXdg = Join-Path $script:TmpRoot 'cur-xdg'
        $curEnv = New-IsolatedEnv -HomeDir $curHome -AppDataDir $curAppData -XdgDir $curXdg -GitCfg (Join-Path $script:TmpRoot 'cur-gitconfig')
        $curDir = Join-Path $curHome '.cursor'
        $curHooksPath = Join-Path $curDir 'hooks.json'
        $curSettingsPath = Get-ExpectedCursorSettingsPath -HomeDir $curHome -AppDataDir $curAppData -XdgDir $curXdg

        New-Item -ItemType Directory -Path (Join-Path $curDir 'agents'), (Join-Path $curDir 'skills'), (Split-Path -Parent $curSettingsPath) -Force | Out-Null
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($curDir, 'agents', 'custom.md')), 'keep me', $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($curDir, 'skills', 'unmanaged.txt')), 'preexisting', $script:Utf8NoBom)
        [System.IO.File]::WriteAllText($curSettingsPath, "{`"editor.fontSize`": 14}`n", $script:Utf8NoBom)

        $rCur1 = Invoke-PwshIsolated -ScriptPath $script:RealInstallPs1 -ScriptArgs @('-Target', 'cursor', '-NoPrompt', '-SkipGitHook') -EnvMap $curEnv
        $rCur1.ExitCode | Should -Be 0 -Because "stderr=$($rCur1.Stderr)"

        $skillsSub = Join-Path $curDir 'skills'
        Test-Path -LiteralPath $skillsSub -PathType Container | Should -BeTrue
        (Get-Item -LiteralPath $skillsSub -Force).LinkType | Should -BeNullOrEmpty
        Test-Path -LiteralPath ([System.IO.Path]::Combine($curDir, 'skills', 'lamp', 'SKILL.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $curDir 'commands') | Should -BeFalse
        [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($curDir, 'agents', 'custom.md'))) | Should -BeExactly 'keep me'
        @(Get-ChildItem -LiteralPath $curDir -Directory -Filter 'agents_backup_*').Count | Should -Be 0
        @(Get-ChildItem -LiteralPath $curDir -Directory -Filter 'skills_backup_*').Count | Should -Be 1

        $manifestPath = Join-Path $curDir '.agent-trunk-manifest.json'
        Test-Path -LiteralPath $manifestPath -PathType Leaf | Should -BeTrue
        $manifestObj = [System.IO.File]::ReadAllText($manifestPath) | ConvertFrom-Json
        $manifestObj.mode | Should -Be 'overlay'
        $manifestObj.skills | Should -Contain 'lamp'
        $manifestObj.PSObject.Properties['agents'] | Should -BeNullOrEmpty
        $manifestObj.PSObject.Properties['commands'] | Should -BeNullOrEmpty
        $manifestObj.PSObject.Properties['baseGenericDir'] | Should -BeNullOrEmpty
        $curCfg = [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($curHome, '.agent-trunk', 'config.json'))) | ConvertFrom-Json
        $curCfg.baseGenericDir | Should -Be $script:GenericDir
        $curCfg.auditModel | Should -Be ''
        $curCfg.PSObject.Properties['budgetProfile'] | Should -BeNullOrEmpty

        $rulesText = Get-CursorUserRulesText -GenericDir $script:GenericDir
        $rulesText.Contains('# agent-trunk Core Principles') | Should -BeTrue
        $rulesText.Contains('# Engineering Roots') | Should -BeTrue
        $rulesText.Contains('trigger: always_on') | Should -BeFalse

        $hooksObj = [System.IO.File]::ReadAllText($curHooksPath) | ConvertFrom-Json
        $beforeHooks = @($hooksObj.hooks.beforeShellExecution)
        $beforeHooks.Count | Should -Be 1
        $beforeHooks[0].command | Should -BeExactly $script:ExpectedRealGuardCmd
        $beforeHooks[0].failClosed | Should -BeTrue
        $stopHooks = @($hooksObj.hooks.stop)
        $stopHooks.Count | Should -Be 1
        $stopHooks[0].command | Should -Match 'stop-backlog\.ps1'

        $regDenyPayload = (@{ command = 'rtk git push --force'; cwd = $script:RealRepoRoot } | ConvertTo-Json -Compress)
        (Invoke-RegisteredHookCommand -HookCommand $beforeHooks[0].command -StdinText $regDenyPayload).permission | Should -Be 'deny'

        $settingsRaw = [System.IO.File]::ReadAllText($curSettingsPath)
        $settingsRaw.EndsWith("`n") | Should -BeTrue
        $settingsObj = $settingsRaw | ConvertFrom-Json
        $settingsObj.'editor.fontSize' | Should -Be 14
        foreach ($pat in @('**/.env', '**/.env.*', '!**/.env.example', '**/*.pem', '**/*.key', '**/id_rsa*', '**/credentials*.json', '**/secrets*.json')) {
            $settingsObj.'cursor.general.globalCursorIgnoreList' | Should -Contain $pat
        }
        @(Get-ChildItem -LiteralPath (Split-Path -Parent $curSettingsPath) -File -Filter 'settings.json.*.bak').Count | Should -Be 1

        # Idempotent re-run creates zero additional backups
        $rCur2 = Invoke-PwshIsolated -ScriptPath $script:RealInstallPs1 -ScriptArgs @('-Target', 'cursor', '-NoPrompt', '-SkipGitHook') -EnvMap $curEnv
        $rCur2.ExitCode | Should -Be 0 -Because "stderr=$($rCur2.Stderr)"
        @(Get-ChildItem -LiteralPath $curDir -Directory -Filter 'skills_backup_*').Count | Should -Be 1
        @(Get-ChildItem -LiteralPath $curDir -File -Filter 'hooks.json.*.bak').Count | Should -Be 0
        @(Get-ChildItem -LiteralPath (Split-Path -Parent $curSettingsPath) -File -Filter 'settings.json.*.bak').Count | Should -Be 1

        # JSONC settings.json is left untouched (in-process Merge-CursorGlobalIgnore)
        $jsoncText = "// user comment`n{}`n"
        [System.IO.File]::WriteAllText($curSettingsPath, $jsoncText, $script:Utf8NoBom)
        $prevAppData = $env:APPDATA
        $prevXdg = $env:XDG_CONFIG_HOME
        try {
            $env:APPDATA = $curAppData
            $env:XDG_CONFIG_HOME = $curXdg
            Merge-CursorGlobalIgnore -HomeDir $curHome -Timestamp '20261124_120000' 3>$null 6>$null | Out-Null
        } finally {
            if ($null -eq $prevAppData) { Remove-Item Env:APPDATA -ErrorAction SilentlyContinue } else { $env:APPDATA = $prevAppData }
            if ($null -eq $prevXdg) { Remove-Item Env:XDG_CONFIG_HOME -ErrorAction SilentlyContinue } else { $env:XDG_CONFIG_HOME = $prevXdg }
        }
        [System.IO.File]::ReadAllText($curSettingsPath) | Should -BeExactly $jsoncText
    }

    It 'CUR-02: Install-CursorShellGuard in-process deduplicates raw/legacy/relocated entries, enforces failClosed=true, preserves custom hook with .bak, and protects JSONC' {
        $hookHome = Join-Path $script:TmpRoot 'cur-hook-inproc'
        $curDir = Join-Path $hookHome '.cursor'
        $hooksPath = Join-Path $curDir 'hooks.json'

        # Fresh creation + idempotency
        Install-CursorShellGuard -CursorTemplateDir $script:CursorTemplateDir -HomeDir $hookHome -Timestamp '20261124_120100' 6>$null | Out-Null
        Install-CursorShellGuard -CursorTemplateDir $script:CursorTemplateDir -HomeDir $hookHome -Timestamp '20261124_120101' 6>$null | Out-Null
        @(Get-ChildItem -LiteralPath $curDir -File -Filter 'hooks.json.*.bak').Count | Should -Be 0

        # Deduplicate raw, legacy, and relocated paths while preserving custom hook
        $mixedJson = @{
            version = 1
            hooks   = @{
                beforeShellExecution = @(
                    @{ command = 'echo user-cursor-hook'; failClosed = $false },
                    @{ command = $script:RealCursorGuardPs1; failClosed = $false },
                    @{ command = "& 'C:\old\agent-trunk\templates\cursor\hooks\guard-shell.ps1'"; failClosed = $true },
                    @{ command = 'C:\old\agent-trunk\hooks\guard-shell.ps1'; failClosed = $true },
                    @{ command = 'pwsh -NoProfile -ExecutionPolicy Bypass -File "C:\old\cursor-agent-trunk\templates\cursor\hooks\guard-shell.ps1"'; failClosed = $true }
                )
            }
        } | ConvertTo-Json -Depth 6
        [System.IO.File]::WriteAllText($hooksPath, $mixedJson + "`n", $script:Utf8NoBom)

        Install-CursorShellGuard -CursorTemplateDir $script:CursorTemplateDir -HomeDir $hookHome -Timestamp '20261124_120102' 6>$null | Out-Null
        $obj = [System.IO.File]::ReadAllText($hooksPath) | ConvertFrom-Json
        $list = @($obj.hooks.beforeShellExecution)
        $list.Count | Should -Be 2
        @($list | Where-Object { $_.command -eq 'echo user-cursor-hook' -and $_.failClosed -eq $false }).Count | Should -Be 1
        @($list | Where-Object { $_.command -eq $script:ExpectedRealGuardCmd -and $_.failClosed -eq $true }).Count | Should -Be 1
        @($list | Where-Object { $_.command -like '*C:\old\*' }).Count | Should -Be 0
        Test-Path -LiteralPath "$hooksPath.20261124_120102.bak" -PathType Leaf | Should -BeTrue

        # JSONC, top-level array, and invalid JSON left untouched
        foreach ($unsafeJson in @("// user comment`n{}`n", '[1, 2, 3]', '{bad json')) {
            [System.IO.File]::WriteAllText($hooksPath, $unsafeJson, $script:Utf8NoBom)
            Install-CursorShellGuard -CursorTemplateDir $script:CursorTemplateDir -HomeDir $hookHome -Timestamp '20261124_120103' 3>$null 6>$null | Out-Null
            [System.IO.File]::ReadAllText($hooksPath) | Should -BeExactly $unsafeJson
        }
    }

    It 'CUR-03: templates/cursor/hooks/guard-shell.ps1 enforces permission protocol (-File, -Command, non-ASCII UTF-8, and missing-core fail-closed)' {
        $denyPayload = (@{ command = 'rtk git push --force'; cwd = $script:RealRepoRoot } | ConvertTo-Json -Compress)
        $allowPayload = (@{ command = 'rtk git status'; cwd = $script:RealRepoRoot } | ConvertTo-Json -Compress)
        $jpSafeInput = [regex]::Unescape('\u30c6\u30b9\u30c8\u78ba\u8a8d\\main \u30d6\u30e9\u30f3\u30c1\u3078\\\u65e5\u672c\u8a9e\u30d1\u30b9')
        $jpDenyInput = [regex]::Unescape('\u65e5\u672c\u8a9e\u30e1\u30c3\u30bb\u30fc\u30b8\\\u78ba\u8a8d\\\u30d1\u30b9\\m\u30c6\u30b9\u30c8')
        $nonAsciiAllow = (@{ command = 'git status'; cwd = $script:RealRepoRoot; lastUserInput = $jpSafeInput } | ConvertTo-Json -Compress)
        $nonAsciiDeny = (@{ command = 'rtk git push --force origin main'; cwd = $script:RealRepoRoot; lastUserInput = $jpDenyInput } | ConvertTo-Json -Compress)
        $expectedJpWord = [regex]::Unescape('\u906e\u65ad')

        # -File delegation: deny, allow, malformed, non-ASCII allow & deny
        (Invoke-PwshStdinJson -ScriptPath $script:RealCursorGuardPs1 -StdinText $denyPayload -WorkDir $script:RealRepoRoot).permission | Should -Be 'deny'
        (Invoke-PwshStdinJson -ScriptPath $script:RealCursorGuardPs1 -StdinText $allowPayload -WorkDir $script:RealRepoRoot).permission | Should -Be 'allow'
        (Invoke-PwshStdinJson -ScriptPath $script:RealCursorGuardPs1 -StdinText '{malformed-json' -WorkDir $script:RealRepoRoot).permission | Should -Be 'deny'
        (Invoke-PwshStdinJson -ScriptPath $script:RealCursorGuardPs1 -StdinText $nonAsciiAllow -WorkDir $script:RealRepoRoot).permission | Should -Be 'allow'
        $sJpDeny = Invoke-PwshStdinJson -ScriptPath $script:RealCursorGuardPs1 -StdinText $nonAsciiDeny -WorkDir $script:RealRepoRoot
        $sJpDeny.permission | Should -Be 'deny'
        ([string]$sJpDeny.user_message).IndexOf([char]0xFFFD) | Should -BeLessThan 0
        ([string]$sJpDeny.user_message).Contains($expectedJpWord) | Should -BeTrue
        ([string]$sJpDeny.agent_message).Contains($expectedJpWord) | Should -BeTrue

        # -Command delegation representative deny + non-ASCII UTF-8
        $escapedGuard = $script:RealCursorGuardPs1 -replace "'", "''"
        $cJpDeny = Invoke-PwshStdinJson -Command "& '$escapedGuard'" -StdinText $nonAsciiDeny -WorkDir $script:RealRepoRoot
        $cJpDeny.permission | Should -Be 'deny'
        ([string]$cJpDeny.user_message).IndexOf([char]0xFFFD) | Should -BeLessThan 0
        ([string]$cJpDeny.user_message).Contains($expectedJpWord) | Should -BeTrue

        # Missing shared core fails closed
        $missingCoreDir = [System.IO.Path]::Combine($script:TmpRoot, 'missing-core', 'templates', 'cursor', 'hooks')
        New-Item -ItemType Directory -Path $missingCoreDir -Force | Out-Null
        $missingCoreGuard = Join-Path $missingCoreDir 'guard-shell.ps1'
        Copy-Item -LiteralPath $script:RealCursorGuardPs1 -Destination $missingCoreGuard -Force
        $sMissing = Invoke-PwshStdinJson -ScriptPath $missingCoreGuard -StdinText $allowPayload -WorkDir $script:RealRepoRoot
        $sMissing.permission | Should -Be 'deny'
        ([string]$sMissing.user_message) | Should -Match 'core not found'
    }
}
