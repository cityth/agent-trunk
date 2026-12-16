#Requires -Version 7.0
<#
.SYNOPSIS
    Target-specific Pester v5 verification suite for Antigravity (<= 350 lines).

.DESCRIPTION
    Covers Antigravity-specific wiring only (shared core contracts live in Core.Tests.ps1):
      1. Default layout, manifest, hooks.json, idempotent re-run, and -Skip* flags.
      2. Install-AntigravityShellGuard in-process merge, array serialization, .bak, and JSONC safety.
      3. Windows-only E2E: registered hooks.json cmd.exe /c execution and dangling Junction conversion.
      4. -AlsoLinkSkills external skill protection, collision backup, prune, Windows hash independence,
         and invalid path rejections.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

BeforeDiscovery {
    $script:IsWinHost = ($env:OS -eq 'Windows_NT')
}

BeforeAll {
    $script:IsWinHost = ($env:OS -eq 'Windows_NT')
    $script:PrevAgentTrunkAuditModel = $env:AGENT_TRUNK_AUDIT_MODEL
    Remove-Item Env:AGENT_TRUNK_AUDIT_MODEL -ErrorAction SilentlyContinue

    $script:HelpersPath = [System.IO.Path]::Combine($PSScriptRoot, 'lib', 'test_helpers.ps1')
    . $script:HelpersPath

    $script:RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath
    $script:InstallPs1 = Join-Path $script:RepoRoot 'install.ps1'
    $script:CommonPs1 = [System.IO.Path]::Combine($script:RepoRoot, 'scripts', 'lib', 'common.ps1')
    $script:AgyTargetPs1 = [System.IO.Path]::Combine($script:RepoRoot, 'scripts', 'targets', 'antigravity.ps1')
    $script:GenericDir = [System.IO.Path]::Combine($script:RepoRoot, 'templates', 'generic')
    $script:Utf8NoBom = [System.Text.UTF8Encoding]::new($false)

    . $script:CommonPs1
    . $script:AgyTargetPs1

    $script:TmpRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('agent-trunk-agy-target-ps-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $script:TmpRoot -Force | Out-Null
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

Describe 'Antigravity target wiring' {
    It 'AGY-01: deploys default layout, stays idempotent on re-run, prints ASCII Dashboard, and respects -Skip* flags' {
        $cliHome = Join-Path $script:TmpRoot 'cli-home'
        $cliEnv = New-IsolatedEnv -HomeDir $cliHome -GitCfg (Join-Path $script:TmpRoot 'cli-gitconfig') -Overrides @{ AGENT_TRUNK_AUDIT_MODEL = '' }

        $rAgy = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt') -EnvMap $cliEnv
        $rAgy.ExitCode | Should -Be 0 -Because "stderr=$($rAgy.Stderr)"

        $agyCfg = [System.IO.Path]::Combine($cliHome, '.gemini', 'config')
        (Get-Item -LiteralPath (Join-Path $agyCfg 'rules') -Force).LinkType | Should -BeNullOrEmpty
        (Get-Item -LiteralPath (Join-Path $agyCfg 'skills') -Force).LinkType | Should -BeNullOrEmpty
        Test-Path -LiteralPath ([System.IO.Path]::Combine($agyCfg, 'rules', 'principles.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($agyCfg, 'rules', 'model-routing.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($agyCfg, 'rules', 'roots.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($agyCfg, 'rules', 'model-preset.md')) | Should -BeFalse
        Test-Path -LiteralPath ([System.IO.Path]::Combine($agyCfg, 'rules', 'response-language.md')) | Should -BeFalse
        Test-Path -LiteralPath ([System.IO.Path]::Combine($agyCfg, 'skills', 'lamp', 'SKILL.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $agyCfg 'hooks.json') -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($cliHome, '.git-hooks', 'pre-commit')) -PathType Leaf | Should -BeTrue

        $m1 = [System.IO.File]::ReadAllText((Join-Path $agyCfg '.agent-trunk-manifest.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $m1.mode | Should -Be 'overlay'
        $m1.rules | Should -Contain 'principles.md'
        $m1.rules | Should -Not -Contain 'model-preset.md'
        $m1.skills | Should -Contain 'lamp'
        foreach ($forbiddenKey in @('preset', 'presetSource', 'lang', 'auditModel', 'budgetProfile', 'extraDirs', 'baseGenericDir')) {
            $m1.PSObject.Properties[$forbiddenKey] | Should -BeNullOrEmpty -Because "target manifest must not duplicate '$forbiddenKey'"
        }
        $cfg1 = [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($cliHome, '.agent-trunk', 'config.json')), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $cfg1.schemaVersion | Should -Be 1
        $cfg1.lang | Should -Be 'auto'
        $cfg1.auditModel | Should -Be ''
        $cfg1.PSObject.Properties['preset'] | Should -BeNullOrEmpty
        $cfg1.PSObject.Properties['budgetProfile'] | Should -BeNullOrEmpty
        Test-Path -LiteralPath ([System.IO.Path]::Combine($cliHome, '.agent-trunk', 'model-map.md')) | Should -BeFalse
        Test-Path -LiteralPath ([System.IO.Path]::Combine($cliHome, '.agent-trunk', 'generated', 'rules', 'model-preset.md')) | Should -BeFalse
        Assert-AsciiDashboard -OutputText $rAgy.Stdout -Label 'Default host-auto Dashboard' -ExpectedTokens @(
            'host-auto (cross-vendor preferred)', 'model-agnostic (principles, model-routing, roots)'
        )

        # Idempotent re-run produces zero hooks.json .bak files
        $rRerun = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt') -EnvMap $cliEnv
        $rRerun.ExitCode | Should -Be 0 -Because "stderr=$($rRerun.Stderr)"
        @(Get-ChildItem -LiteralPath $agyCfg -File -Filter 'hooks.json.*.bak').Count | Should -Be 0

        # -SkipShellGuard and -SkipGitHook deploy skills while skipping hooks.json and .git-hooks
        $skipHome = Join-Path $script:TmpRoot 'skip-home'
        $skipEnv = New-IsolatedEnv -HomeDir $skipHome -GitCfg (Join-Path $script:TmpRoot 'skip-gitconfig') -Overrides @{ AGENT_TRUNK_AUDIT_MODEL = '' }
        $rSkip = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $skipEnv
        $rSkip.ExitCode | Should -Be 0 -Because "stderr=$($rSkip.Stderr)"
        Test-Path -LiteralPath ([System.IO.Path]::Combine($skipHome, '.gemini', 'config', '.agent-trunk-manifest.json')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($skipHome, '.gemini', 'config', 'hooks.json')) | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $skipHome '.git-hooks') | Should -BeFalse
    }

    It 'AGY-02: Install-AntigravityShellGuard in-process merges JSON arrays, stays idempotent, preserves custom hooks with .bak, and protects JSONC' {
        $hookHome = Join-Path $script:TmpRoot 'hook-inproc-home'
        $agyCfg = [System.IO.Path]::Combine($hookHome, '.gemini', 'config')
        $hooksJson = Join-Path $agyCfg 'hooks.json'

        Install-AntigravityShellGuard -GenericDir $script:GenericDir -HomeDir $hookHome -Timestamp '20261121_130000' 6>$null | Out-Null
        $raw1 = [System.IO.File]::ReadAllText($hooksJson)
        $raw1 | Should -Match '"PreToolUse"\s*:\s*\['
        $raw1 | Should -Match '"hooks"\s*:\s*\['
        $j1 = $raw1 | ConvertFrom-Json
        $cmd1 = @(@($j1.'agent-trunk-shell-guard'.PreToolUse)[0].hooks)[0].command
        $cmd1 | Should -Match 'pwsh -NoProfile -ExecutionPolicy Bypass -File ".*guard-shell\.ps1"'

        # Idempotent re-run creates zero .bak
        Install-AntigravityShellGuard -GenericDir $script:GenericDir -HomeDir $hookHome -Timestamp '20261121_130001' 6>$null | Out-Null
        @(Get-ChildItem -LiteralPath $agyCfg -File -Filter 'hooks.json.*.bak').Count | Should -Be 0

        # Preserve custom hook & update stale guard with .bak
        $existing = @{
            'user-custom-hook'        = @{ Stop = @(@{ type = 'command'; command = 'echo done' }) }
            'agent-trunk-shell-guard' = @{ PreToolUse = @(@{ matcher = 'run_command'; hooks = @(@{ type = 'command'; command = 'old'; timeout = 5 }) }) }
        } | ConvertTo-Json -Depth 8
        Write-Utf8NoBomFile -Path $hooksJson -Content $existing
        Install-AntigravityShellGuard -GenericDir $script:GenericDir -HomeDir $hookHome -Timestamp '20261121_130002' 6>$null | Out-Null
        $j2 = [System.IO.File]::ReadAllText($hooksJson) | ConvertFrom-Json
        $j2.PSObject.Properties['user-custom-hook'] | Should -Not -BeNullOrEmpty
        @(@($j2.'agent-trunk-shell-guard'.PreToolUse)[0].hooks)[0].command | Should -BeExactly $cmd1
        Test-Path -LiteralPath "$hooksJson.20261121_130002.bak" -PathType Leaf | Should -BeTrue

        # JSONC, top-level array, and malformed JSON remain untouched
        foreach ($bad in @("// comment`n{}", '[1, 2, 3]', '{bad json')) {
            Write-Utf8NoBomFile -Path $hooksJson -Content $bad
            Install-AntigravityShellGuard -GenericDir $script:GenericDir -HomeDir $hookHome -Timestamp '20261121_130003' 3>$null 6>$null | Out-Null
            [System.IO.File]::ReadAllText($hooksJson) | Should -BeExactly $bad
        }
    }

    It 'AGY-03: Windows E2E executes registered hooks.json command via cmd.exe /c and converts dangling directory Junction' -Skip:(-not $script:IsWinHost) {
        $winHome = Join-Path $script:TmpRoot 'win-agy-home'
        $winCfg = [System.IO.Path]::Combine($winHome, '.gemini', 'config')
        $winSkills = Join-Path $winCfg 'skills'
        $winHooksJson = Join-Path $winCfg 'hooks.json'

        Install-AntigravityShellGuard -GenericDir $script:GenericDir -HomeDir $winHome -Timestamp '20261124_100000' 6>$null | Out-Null
        $winHooksObj = [System.IO.File]::ReadAllText($winHooksJson) | ConvertFrom-Json
        $hookCmd = @(@($winHooksObj.'agent-trunk-shell-guard'.PreToolUse)[0].hooks)[0].command
        $cmdPayload = @{
            toolCall = @{ name = 'run_command'; args = @{ CommandLine = 'git push --force origin main' } }
            cwd      = $script:RepoRoot
        } | ConvertTo-Json -Depth 6 -Compress

        $psi = [System.Diagnostics.ProcessStartInfo]::new('cmd.exe')
        $psi.Arguments = '/c ' + $hookCmd
        $psi.WorkingDirectory = $script:RepoRoot
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $proc = [System.Diagnostics.Process]::Start($psi)
        $writer = [System.IO.StreamWriter]::new($proc.StandardInput.BaseStream, $script:Utf8NoBom)
        $writer.Write($cmdPayload)
        $writer.Flush()
        $writer.Close()
        $cmdOut = $proc.StandardOutput.ReadToEnd()
        $cmdErr = $proc.StandardError.ReadToEnd()
        $proc.WaitForExit()
        $proc.ExitCode | Should -Be 0 -Because "stderr=$cmdErr"
        ($cmdOut.Trim() | ConvertFrom-Json).decision | Should -Be 'deny'

        # Dangling skills directory Junction is cleanly replaced with real copy directory
        $danglingTarget = Join-Path $script:TmpRoot 'win-missing-skills-target'
        New-Item -ItemType Directory -Path $winCfg, $danglingTarget -Force | Out-Null
        New-Item -ItemType Junction -Path $winSkills -Target $danglingTarget | Out-Null
        Remove-Item -LiteralPath $danglingTarget -Force

        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $winHome -Timestamp '20261124_100001' 6>$null | Out-Null
        (Get-Item -LiteralPath $winSkills -Force).LinkType | Should -BeNullOrEmpty
        (Get-Item -LiteralPath (Join-Path $winSkills 'lamp') -Force).LinkType | Should -BeNullOrEmpty
        Test-Path -LiteralPath ([System.IO.Path]::Combine($winSkills, 'lamp', 'SKILL.md')) -PathType Leaf | Should -BeTrue
        $mDang = [System.IO.File]::ReadAllText((Join-Path $winCfg '.agent-trunk-manifest.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        [string]$mDang.copiedSkillHashes.lamp | Should -MatchExactly '^[0-9a-f]{64}$'
    }

    It 'AGY-04: -AlsoLinkSkills protects external skills, backs up collisions, prunes extras, isolates Windows hashes, and rejects 6 invalid paths' {
        $alsoHome = Join-Path $script:TmpRoot 'also-home'
        $alsoCfg = [System.IO.Path]::Combine($alsoHome, '.gemini', 'config')
        $alsoDir = [System.IO.Path]::Combine($alsoHome, '.agents', 'skills')
        $alsoExtra = Join-Path $script:TmpRoot 'also-extra'
        New-Item -ItemType Directory -Path `
            (Join-Path $alsoDir 'external-tool-skill'), `
            (Join-Path $alsoDir 'lamp'), `
            ([System.IO.Path]::Combine($alsoExtra, 'skills', 'priv-also')), `
            ([System.IO.Path]::Combine($alsoExtra, 'skills', 'lamp')) -Force | Out-Null
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($alsoDir, 'external-tool-skill', 'SKILL.md')), "# external skill`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($alsoDir, 'lamp', 'SKILL.md')), "# user unmanaged lamp`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($alsoExtra, 'skills', 'priv-also', 'SKILL.md')), "# priv also v1`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($alsoExtra, 'skills', 'lamp', 'SKILL.md')), "# extra lamp`n", $script:Utf8NoBom)

        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $alsoHome -ExtraDirs @($alsoExtra) -AlsoLinkSkillsDir $alsoDir -Timestamp '20261124_110000' 6>$null | Out-Null
        (Get-Item -LiteralPath $alsoDir -Force).LinkType | Should -BeNullOrEmpty
        [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($alsoDir, 'external-tool-skill', 'SKILL.md'))) | Should -Match 'external skill'
        [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($alsoDir, 'lamp', 'SKILL.md'))) | Should -Match 'extra lamp'
        Test-Path -LiteralPath ([System.IO.Path]::Combine($alsoDir, 'priv-also', 'SKILL.md')) -PathType Leaf | Should -BeTrue
        $bakCount1 = @(Get-ChildItem -LiteralPath $alsoCfg -Directory -Filter 'skills_unmanaged_backup_*').Count
        $bakCount1 | Should -Be 1

        # Idempotent re-run creates no extra backups
        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $alsoHome -ExtraDirs @($alsoExtra) -AlsoLinkSkillsDir $alsoDir -Timestamp '20261124_110001' 6>$null | Out-Null
        @(Get-ChildItem -LiteralPath $alsoCfg -Directory -Filter 'skills_unmanaged_backup_*').Count | Should -Be $bakCount1

        # Windows copiedAlsoSkillHashes stays independent when plain run updates main skills first
        if ($script:IsWinHost) {
            $mAlso1 = [System.IO.File]::ReadAllText((Join-Path $alsoCfg '.agent-trunk-manifest.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
            [string]$mAlso1.copiedAlsoSkillHashes.'priv-also' | Should -MatchExactly '^[0-9a-f]{64}$'
            [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($alsoExtra, 'skills', 'priv-also', 'SKILL.md')), "# priv also v2`n", $script:Utf8NoBom)
            Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $alsoHome -ExtraDirs @($alsoExtra) -Timestamp '20261124_110002' 6>$null | Out-Null
            Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $alsoHome -ExtraDirs @($alsoExtra) -AlsoLinkSkillsDir $alsoDir -Timestamp '20261124_110003' 6>$null | Out-Null
            @(Get-ChildItem -LiteralPath $alsoCfg -Directory -Filter 'skills_unmanaged_backup_*').Count | Should -Be $bakCount1
            [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($alsoDir, 'priv-also', 'SKILL.md'))) | Should -Match 'priv also v2'
        }

        # Prune stale extra while preserving external skill
        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $alsoHome -AlsoLinkSkillsDir $alsoDir -Timestamp '20261124_110004' 6>$null | Out-Null
        Test-Path -LiteralPath (Join-Path $alsoDir 'priv-also') | Should -BeFalse
        Test-Path -LiteralPath ([System.IO.Path]::Combine($alsoDir, 'external-tool-skill', 'SKILL.md')) -PathType Leaf | Should -BeTrue

        # Reject all 6 invalid paths (empty, repo root, repo subdir, extra-dir, regular file, symlink/Junction)
        $alsoFile = Join-Path $script:TmpRoot 'also-is-file.txt'
        [System.IO.File]::WriteAllText($alsoFile, 'file', $script:Utf8NoBom)
        $alsoLinkTarget = Join-Path $script:TmpRoot 'also-link-target'
        $alsoLinkPath = Join-Path $script:TmpRoot 'also-is-link'
        New-Item -ItemType Directory -Path $alsoLinkTarget -Force | Out-Null
        New-TestDirectoryLink -LinkPath $alsoLinkPath -TargetPath $alsoLinkTarget

        $alsoEnv = New-IsolatedEnv -HomeDir $alsoHome -GitCfg (Join-Path $script:TmpRoot 'also-gitconfig')
        $badInputs = @('', $script:RepoRoot, (Join-Path $script:RepoRoot 'templates'), $alsoExtra, $alsoFile, $alsoLinkPath)
        $escapedCommon = $script:CommonPs1 -replace "'", "''"
        $escapedRepo = $script:RepoRoot -replace "'", "''"
        $escapedExtra = $alsoExtra -replace "'", "''"
        foreach ($bp in $badInputs) {
            $escapedBp = $bp -replace "'", "''"
            $cmd = ". '$escapedCommon'; Resolve-AlsoLinkSkillsDir -RawPath '$escapedBp' -Explicit `$true -RepoRoot '$escapedRepo' -ExtraDirs @('$escapedExtra') | Out-Null"
            (Invoke-PwshIsolated -Command $cmd -EnvMap $alsoEnv).ExitCode | Should -Not -Be 0 -Because "invalid -AlsoLinkSkills '$bp' must be rejected"
        }
    }
}
