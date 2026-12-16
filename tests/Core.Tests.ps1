#Requires -Version 7.0
<#
.SYNOPSIS
    Shared core PowerShell 7 Pester v5 verification suite for agent-trunk (Windows SSOT).

.DESCRIPTION
    Covers all target-independent invariants and shared engines without touching real
    USERPROFILE / HOME / APPDATA / XDG_CONFIG_HOME / GIT_CONFIG_GLOBAL / HKCU / worktree:
      1. PowerShell AST syntax checks across all repository *.ps1 files + CLI contract.
      2. templates/generic/hooks/guard-shell.ps1 (125+ fixture cases in-process + UTF-8
         non-ASCII subprocess + fail-closed malformed/CLI + Japanese cwd + ASCII console sim).
      3. Shared overlay/manifest engine, directory helper unit tests (in-process), and
         Windows real-copy skill sync (copiedSkillHashes, edit backup, prune, Junction
         migration, mid-sync lock recovery).
      4. Shared Gitleaks global Git hook installer (in-process with isolated GIT_CONFIG_GLOBAL).
      5. Shared Read-ReleaseAsset validation across all 5 manifests + 33 invalid manifests.
      6. Presets, -Lang lifecycle, custom role overrides, persistence/fallback, and O(1)
         multi-target & preset isolation contracts.
      7. Project initialization via setup.ps1.
      8. Pester v5 SHA-256 pinning, path safety, exact version checks, and read-only HOME
         non-mutation regressions (PESTER-01 .. PESTER-08).
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

BeforeDiscovery {
    $script:IsWinHost = ($env:OS -eq 'Windows_NT')
}

BeforeAll {
    $script:IsWinHost = ($env:OS -eq 'Windows_NT')
    $script:PrevAgentTrunkPreset = $env:AGENT_TRUNK_PRESET
    Remove-Item Env:AGENT_TRUNK_PRESET -ErrorAction SilentlyContinue

    $script:HelpersPath = [System.IO.Path]::Combine($PSScriptRoot, 'lib', 'test_helpers.ps1')
    . $script:HelpersPath

    $script:RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath
    $script:InstallPs1 = Join-Path $script:RepoRoot 'install.ps1'
    $script:SetupPs1 = Join-Path $script:RepoRoot 'setup.ps1'
    $script:CommonPs1 = [System.IO.Path]::Combine($script:RepoRoot, 'scripts', 'lib', 'common.ps1')
    $script:AgyTargetPs1 = [System.IO.Path]::Combine($script:RepoRoot, 'scripts', 'targets', 'antigravity.ps1')
    $script:GenericDir = [System.IO.Path]::Combine($script:RepoRoot, 'templates', 'generic')
    $script:GuardPs1 = [System.IO.Path]::Combine($script:GenericDir, 'hooks', 'guard-shell.ps1')
    $script:FixtureJson = [System.IO.Path]::Combine($script:RepoRoot, 'tests', 'fixtures', 'guard_shell_cases.json')
    $script:RunPwshPs1 = [System.IO.Path]::Combine($script:RepoRoot, 'tests', 'run_pwsh.ps1')
    $script:Utf8NoBom = [System.Text.UTF8Encoding]::new($false)

    . $script:CommonPs1
    . $script:AgyTargetPs1

    $script:TmpRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('agent-trunk-core-ps-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $script:TmpRoot -Force | Out-Null

    $script:BaseGitCfg = Join-Path $script:TmpRoot 'base-gitconfig'
    [System.IO.File]::WriteAllText($script:BaseGitCfg, '', $script:Utf8NoBom)

    function New-GuardPayload([string]$Cmd, [string]$TargetCwd, [hashtable]$Extra = $null) {
        $obj = @{
            toolCall = @{
                name = 'run_command'
                args = @{ CommandLine = $Cmd }
            }
            cwd = $TargetCwd
        }
        if ($null -ne $Extra) {
            foreach ($k in $Extra.Keys) { $obj[$k] = $Extra[$k] }
        }
        return ($obj | ConvertTo-Json -Depth 6 -Compress)
    }

    function Invoke-GuardSubprocess([string]$StdinText, [string[]]$ExtraArgs = @()) {
        return Invoke-PwshStdinJson -ScriptPath $script:GuardPs1 -ExtraArgs $ExtraArgs -StdinText $StdinText -WorkDir $script:RepoRoot -Label 'guard-shell.ps1'
    }

    function Invoke-GuardInProcess([string]$PayloadJson) {
        $origIn = [Console]::In
        $origOut = [Console]::Out
        $reader = [System.IO.StringReader]::new($PayloadJson)
        $buf = [System.IO.StringWriter]::new()
        try {
            [Console]::SetIn($reader)
            [Console]::SetOut($buf)
            & $script:GuardPs1
        } finally {
            [Console]::SetIn($origIn)
            [Console]::SetOut($origOut)
            $reader.Dispose()
            $buf.Dispose()
        }
        return ($buf.ToString().Trim() | ConvertFrom-Json)
    }

    function Invoke-GuardAsciiConsoleSubprocess([string]$StdinText) {
        $escapedGuard = $script:GuardPs1 -replace "'", "''"
        $cmd = "try { [Console]::InputEncoding = [System.Text.Encoding]::ASCII } catch {}; try { [Console]::OutputEncoding = [System.Text.Encoding]::ASCII } catch {}; & '$escapedGuard'"
        return Invoke-PwshStdinJson -Command $cmd -StdinText $StdinText -WorkDir $script:RepoRoot -Label 'guard-shell.ps1 (ASCII console sim)'
    }
}

AfterAll {
    if ($null -eq $script:PrevAgentTrunkPreset) {
        Remove-Item Env:AGENT_TRUNK_PRESET -ErrorAction SilentlyContinue
    } else {
        $env:AGENT_TRUNK_PRESET = $script:PrevAgentTrunkPreset
    }
    if ($script:TmpRoot -and (Test-Path -LiteralPath $script:TmpRoot)) {
        Remove-ReparsePointsRecursive $script:TmpRoot
        Remove-Item -LiteralPath $script:TmpRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# ---------------------------------------------------------------------------
# 1. Static AST checks & install.ps1 CLI contract
# ---------------------------------------------------------------------------
Describe 'Static AST checks and install.ps1 CLI contract' {
    BeforeAll {
        $script:CliHome = Join-Path $script:TmpRoot 'cli-contract-home'
        $script:CliEnv = New-IsolatedEnv -HomeDir $script:CliHome -GitCfg $script:BaseGitCfg -Overrides @{ AGENT_TRUNK_PRESET = '' }
    }

    It 'discovers all repository *.ps1 files and parses every file with zero AST errors' {
        $allPs1 = New-Object System.Collections.Generic.List[string]
        foreach ($rootPs1 in @($script:InstallPs1, $script:SetupPs1)) {
            Test-Path -LiteralPath $rootPs1 -PathType Leaf | Should -BeTrue
            $allPs1.Add($rootPs1)
        }
        foreach ($subDir in @('scripts', 'templates', 'tests')) {
            $subPath = Join-Path $script:RepoRoot $subDir
            if (Test-Path -LiteralPath $subPath -PathType Container) {
                foreach ($item in (Get-ChildItem -LiteralPath $subPath -Filter '*.ps1' -Recurse -File | Sort-Object FullName)) {
                    $allPs1.Add($item.FullName)
                }
            }
        }
        $allPs1 | Should -Contain $script:HelpersPath
        $allPs1.Count | Should -BeGreaterOrEqual 11
        foreach ($f in $allPs1) {
            $rel = [System.IO.Path]::GetRelativePath($script:RepoRoot, $f)
            $tokens = $null
            $errors = $null
            [void][System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$tokens, [ref]$errors)
            $errors.Count | Should -Be 0 -Because "AST parse should be clean for $rel"
        }
    }

    It 'validates install.ps1 -Help contract, in-process preset/lang validators, and representative CLI rejections' {
        $rHelp = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Help') -EnvMap $script:CliEnv
        $rHelp.ExitCode | Should -Be 0 -Because "stderr=$($rHelp.Stderr)"
        foreach ($tok in @('Usage:', 'AGENT_TRUNK_EXTRA_DIR', 'AGENT_TRUNK_PRESET', '-Target', '-Preset', '-Lang', '-AlsoLinkSkills', '-Detail', 'catalog.tsv', 'strong', 'balanced', 'light')) {
            $rHelp.Stdout | Should -Match ([regex]::Escape($tok))
        }
        foreach ($gone in @('-WithRtk', '-InstallTools', '-InstallSkills', 'google-{S,M,F}')) {
            $rHelp.Stdout | Should -Not -Match ([regex]::Escape($gone))
        }

        # In-process validation for all preset name shapes and response lang normalization
        Test-ValidPresetName -Name 'google' | Should -BeTrue
        Test-ValidPresetName -Name 'team-custom_1' | Should -BeTrue
        foreach ($badName in @('', '../escape', 'foo/bar', 'foo\bar', '.hidden', 'has space', "bad`nline")) {
            Test-ValidPresetName -Name $badName | Should -BeFalse -Because "preset '$badName' must be invalid"
        }
        Resolve-ResponseLang -RawLang '  JA ' | Should -BeExactly 'ja'
        Resolve-ResponseLang -RawLang 'En' | Should -BeExactly 'en'
        Resolve-ResponseLang -RawLang 'auto' | Should -BeExactly 'auto'

        # Representative CLI boundary rejections
        (Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity,bogus', '-NoPrompt') -EnvMap $script:CliEnv).ExitCode | Should -Not -Be 0
        (Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', '', '-NoPrompt') -EnvMap $script:CliEnv).ExitCode | Should -Not -Be 0
        (Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook', '-Preset', '../escape') -EnvMap $script:CliEnv).ExitCode | Should -Not -Be 0
        (Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook', '-Lang', 'fr') -EnvMap $script:CliEnv).ExitCode | Should -Not -Be 0

        # Resolve-InteractivePreset accepts 7 canonical presets and rejects removed legacy 'open'
        $instTokens = $null
        $instErrors = $null
        $instAst = [System.Management.Automation.Language.Parser]::ParseFile($script:InstallPs1, [ref]$instTokens, [ref]$instErrors)
        $instErrors.Count | Should -Be 0
        $resolveFnAst = $instAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Resolve-InteractivePreset' }, $true)
        $resolveFnAst | Should -Not -BeNullOrEmpty
        $interactiveProbe = Join-Path $script:TmpRoot 'probe-interactive-preset.ps1'
        $probeBody = @(
            '#Requires -Version 7.0',
            'param([string]$Choice)',
            '$InstallMessages = @{ ErrInvalidPresetChoice = ''Invalid preset choice: '' }',
            $resolveFnAst.Extent.Text,
            'Resolve-InteractivePreset -RawChoice $Choice'
        ) -join "`r`n"
        [System.IO.File]::WriteAllText($interactiveProbe, $probeBody + "`r`n", $script:Utf8NoBom)

        $rXai = Invoke-PwshIsolated -ScriptPath $interactiveProbe -ScriptArgs @('-Choice', 'xai') -EnvMap $script:CliEnv
        $rXai.ExitCode | Should -Be 0 -Because "stderr=$($rXai.Stderr)"
        $rXai.Stdout.Trim() | Should -BeExactly 'xai'

        $rHd = Invoke-PwshIsolated -ScriptPath $interactiveProbe -ScriptArgs @('-Choice', '0') -EnvMap $script:CliEnv
        $rHd.ExitCode | Should -Be 0 -Because "stderr=$($rHd.Stderr)"
        $rHd.Stdout.Trim() | Should -BeExactly 'host-default'

        $rOpen = Invoke-PwshIsolated -ScriptPath $interactiveProbe -ScriptArgs @('-Choice', 'open') -EnvMap $script:CliEnv
        $rOpen.ExitCode | Should -Not -Be 0
        $rOpen.Stderr | Should -Match 'Invalid preset choice: open'

        $rLegacy = Invoke-PwshIsolated -ScriptPath $interactiveProbe -ScriptArgs @('-Choice', 'google-S') -EnvMap $script:CliEnv
        $rLegacy.ExitCode | Should -Not -Be 0
    }
}

# ---------------------------------------------------------------------------
# 2. guard-shell.ps1 common core comprehensive suite (Tier S)
# ---------------------------------------------------------------------------
Describe 'guard-shell.ps1 common core suite' {
    BeforeAll {
        $script:MainRepo = Join-Path $script:TmpRoot 'repo-on-main'
        $script:FeatRepo = Join-Path $script:TmpRoot 'repo-on-feat'
        $script:OtherMainRepo = Join-Path $script:TmpRoot 'other-repo-on-main'
        $script:JpRepo = Join-Path $script:TmpRoot ([regex]::Unescape('\u30c6\u30b9\u30c8-repo'))
        Initialize-TestGitRepo -DirPath $script:MainRepo -Branch 'main' -GitCfg $script:BaseGitCfg
        Initialize-TestGitRepo -DirPath $script:FeatRepo -Branch 'feat' -GitCfg $script:BaseGitCfg
        Initialize-TestGitRepo -DirPath $script:OtherMainRepo -Branch 'main' -GitCfg $script:BaseGitCfg
        Initialize-TestGitRepo -DirPath $script:JpRepo -Branch 'main' -GitCfg $script:BaseGitCfg
        $script:ExpectedJpWord = [regex]::Unescape('\u906e\u65ad')
    }

    It 'passes all 125+ fixture cases in-process and non_ascii_payload cases in UTF-8 subprocess' {
        $fixture = [System.IO.File]::ReadAllText($script:FixtureJson, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $cases = @($fixture.cases)
        $cases.Count | Should -BeGreaterOrEqual 125

        $currentPlatform = if ($env:OS -eq 'Windows_NT') { 'windows' } else { 'unix' }
        $allowedPlatforms = @('all', 'ps1', $currentPlatform)
        $executedCount = 0
        $nonAsciiSubprocessCount = 0
        $nonAsciiDenyReasonCount = 0
        $failedCases = New-Object System.Collections.Generic.List[string]

        foreach ($c in $cases) {
            $plats = if ($null -ne $c.PSObject.Properties['platforms'] -and @($c.platforms).Count -gt 0) { @($c.platforms) } else { @('all') }
            if (@($plats | Where-Object { $allowedPlatforms -contains $_ }).Count -eq 0) { continue }
            $cmdText = [string]$c.command
            $targetCwd = switch ([string]$c.cwdMode) {
                'workspace'                { $script:RepoRoot }
                'git_main'                 { $script:MainRepo }
                'git_feat'                 { $script:FeatRepo }
                'git_feat_with_other_main' { $cmdText = $cmdText.Replace('__OTHER_MAIN__', $script:OtherMainRepo); $script:FeatRepo }
                default { throw "Unknown cwdMode in fixture: $($c.cwdMode)" }
            }
            $extraMap = $null
            if ($null -ne $c.PSObject.Properties['extraPayload'] -and $null -ne $c.extraPayload) {
                $extraMap = @{}
                foreach ($prop in $c.extraPayload.PSObject.Properties) { $extraMap[$prop.Name] = $prop.Value }
            }
            $payload = New-GuardPayload -Cmd $cmdText -TargetCwd $targetCwd -Extra $extraMap

            $res = Invoke-GuardInProcess $payload
            $executedCount++
            if ($res.decision -ne $c.expectedDecision) {
                $failedCases.Add("$($c.id): expected=$($c.expectedDecision) got=$($res.decision) cmd=$cmdText")
            }

            if ([string]$c.category -eq 'non_ascii_payload') {
                $subRes = Invoke-GuardSubprocess $payload
                $nonAsciiSubprocessCount++
                if ($subRes.decision -ne $c.expectedDecision) {
                    $failedCases.Add("$($c.id) [subprocess]: expected=$($c.expectedDecision) got=$($subRes.decision) cmd=$cmdText")
                } elseif ($c.expectedDecision -eq 'deny') {
                    $nonAsciiDenyReasonCount++
                    $reasonText = [string]$subRes.reason
                    if (($reasonText.IndexOf([char]0xFFFD) -ge 0) -or (-not $reasonText.Contains($script:ExpectedJpWord))) {
                        $failedCases.Add("$($c.id) [subprocess UTF-8 reason]: expected '$($script:ExpectedJpWord)' without U+FFFD, got=$reasonText")
                    }
                }
            }
        }

        $failedCases.Count | Should -Be 0 -Because ($failedCases -join "`n")
        $executedCount | Should -Be $cases.Count
        $executedCount | Should -BeGreaterOrEqual 125
        $nonAsciiSubprocessCount | Should -BeGreaterOrEqual 3
        $nonAsciiDenyReasonCount | Should -BeGreaterOrEqual 1
    }

    It 'fails closed on malformed/empty/array stdin, invalid -Protocol/unknown CLI args, and handles RTK, Japanese cwd, and ASCII console sim' {
        (Invoke-GuardSubprocess (New-GuardPayload -Cmd 'rtk git push --force' -TargetCwd $script:RepoRoot)).decision | Should -Be 'deny'
        (Invoke-GuardSubprocess (New-GuardPayload -Cmd 'rtk git status' -TargetCwd $script:RepoRoot)).decision | Should -Be 'ask'

        foreach ($badIn in @('{malformed-json', '', '   ', '[1, 2, 3]')) {
            (Invoke-GuardSubprocess $badIn).decision | Should -Be 'deny'
        }

        $safeStatusPayload = New-GuardPayload -Cmd 'rtk git status' -TargetCwd $script:RepoRoot
        $resBadProto = Invoke-GuardSubprocess -StdinText $safeStatusPayload -ExtraArgs @('-Protocol', 'invalid')
        $resBadProto.decision | Should -Be 'deny'
        [string]::IsNullOrWhiteSpace($resBadProto.reason) | Should -BeFalse

        $resUnknownArg = Invoke-GuardSubprocess -StdinText $safeStatusPayload -ExtraArgs @('--unknown', 'foo')
        $resUnknownArg.decision | Should -Be 'deny'
        [string]::IsNullOrWhiteSpace($resUnknownArg.reason) | Should -BeFalse

        $resPermUnknown = Invoke-GuardSubprocess -StdinText $safeStatusPayload -ExtraArgs @('-Protocol', 'permission', '--unknown', 'foo')
        $resPermUnknown.permission | Should -Be 'deny'
        [string]::IsNullOrWhiteSpace($resPermUnknown.agent_message) | Should -BeFalse

        (Invoke-GuardSubprocess (New-GuardPayload -Cmd 'git merge feat' -TargetCwd $script:JpRepo)).decision | Should -Be 'deny'
        (Invoke-GuardSubprocess (New-GuardPayload -Cmd 'rm -rf ./build' -TargetCwd $script:JpRepo)).decision | Should -Be 'ask'

        $asciiSafePayload = New-GuardPayload -Cmd 'git status' -TargetCwd $script:RepoRoot -Extra @{
            lastUserInput = [regex]::Unescape('\u30c6\u30b9\u30c8\u78ba\u8a8d\\main \u30d6\u30e9\u30f3\u30c1\u3078\\\u65e5\u672c\u8a9e\u30d1\u30b9')
        }
        (Invoke-GuardAsciiConsoleSubprocess $asciiSafePayload).decision | Should -Be 'ask'

        $asciiDenyPayload = New-GuardPayload -Cmd 'rtk git push --force origin main' -TargetCwd $script:RepoRoot -Extra @{
            lastUserInput = [regex]::Unescape('\u65e5\u672c\u8a9e\u30e1\u30c3\u30bb\u30fc\u30b8\\\u78ba\u8a8d\\\u30d1\u30b9\\m\u30c6\u30b9\u30c8')
        }
        $asciiDenyRes = Invoke-GuardAsciiConsoleSubprocess $asciiDenyPayload
        $asciiDenyRes.decision | Should -Be 'deny'
        ([string]$asciiDenyRes.reason).IndexOf([char]0xFFFD) | Should -BeLessThan 0
        ([string]$asciiDenyRes.reason).Contains($script:ExpectedJpWord) | Should -BeTrue

        $asciiJpCwdPayload = New-GuardPayload -Cmd 'git merge feat' -TargetCwd $script:JpRepo -Extra @{
            lastUserInput = [regex]::Unescape('\u65e5\u672c\u8a9e\u30d1\u30b9\\\u30de\u30fc\u30b8\u78ba\u8a8d')
        }
        $asciiJpCwdRes = Invoke-GuardAsciiConsoleSubprocess $asciiJpCwdPayload
        $asciiJpCwdRes.decision | Should -Be 'deny'
        ([string]$asciiJpCwdRes.reason).IndexOf([char]0xFFFD) | Should -BeLessThan 0
        ([string]$asciiJpCwdRes.reason).Contains($script:ExpectedJpWord) | Should -BeTrue
    }
}

# ---------------------------------------------------------------------------
# 3. Shared overlay & manifest engine, directory helpers, & Windows copy sync (Tier S)
# ---------------------------------------------------------------------------
Describe 'Shared overlay, manifest, directory helpers, and Windows copy sync' {
    BeforeAll {
        $script:ExtraA = Join-Path $script:TmpRoot 'ps extra A'
        $script:ExtraB = Join-Path $script:TmpRoot 'ps-extra-B'
        $script:ExtraPartial = Join-Path $script:TmpRoot 'ps-extra-partial'
        New-Item -ItemType Directory -Path `
            (Join-Path $script:ExtraA 'rules'), `
            ([System.IO.Path]::Combine($script:ExtraA, 'skills', 'priv-alpha')), `
            ([System.IO.Path]::Combine($script:ExtraA, 'skills', 'lamp')), `
            (Join-Path $script:ExtraB 'rules'), `
            ([System.IO.Path]::Combine($script:ExtraB, 'skills', 'priv-alpha')), `
            (Join-Path $script:ExtraPartial 'rules') -Force | Out-Null
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($script:ExtraA, 'rules', 'personal.md')), "---`ntrigger: always_on`ndescription: A`n---`n# personal A`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($script:ExtraA, 'rules', 'roots.md')), "---`ntrigger: always_on`ndescription: taste A`n---`n# taste A`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($script:ExtraA, 'skills', 'priv-alpha', 'SKILL.md')), "# priv A`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($script:ExtraA, 'skills', 'lamp', 'SKILL.md')), "# lamp override A`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($script:ExtraB, 'rules', 'roots.md')), "---`ntrigger: always_on`ndescription: taste B`n---`n# taste B`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($script:ExtraB, 'skills', 'priv-alpha', 'SKILL.md')), "# priv B`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($script:ExtraPartial, 'rules', 'partial.md')), "---`ntrigger: always_on`ndescription: partial`n---`n# partial`n", $script:Utf8NoBom)
    }

    It 'in-process overlay engine applies last-wins, prunes/reverts, backs up first-time dirs, and isolates third-party skills' {
        $ovHome = Join-Path $script:TmpRoot 'ov-inproc-home'
        $ovCfg = [System.IO.Path]::Combine($ovHome, '.gemini', 'config')
        $ovRules = Join-Path $ovCfg 'rules'
        $ovSkills = Join-Path $ovCfg 'skills'
        $ovManifest = Join-Path $ovCfg '.agent-trunk-manifest.json'

        # Seed unmanaged real rules/skills dirs for first-time backup check
        New-Item -ItemType Directory -Path $ovRules, (Join-Path $ovSkills 'local-skill') -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $ovRules 'existing.md'), "# existing`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($ovSkills, 'local-skill', 'SKILL.md')), "# local`n", $script:Utf8NoBom)

        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $ovHome -ExtraDirs @($script:ExtraA, $script:ExtraB) -Timestamp '20261124_010000' 6>$null | Out-Null
        @(Get-ChildItem -LiteralPath $ovCfg -Directory -Filter 'rules_backup_*').Count | Should -Be 1
        @(Get-ChildItem -LiteralPath $ovCfg -Directory -Filter 'skills_backup_*').Count | Should -Be 1
        [System.IO.File]::ReadAllText((Join-Path $ovRules 'personal.md')) | Should -Match 'personal A'
        [System.IO.File]::ReadAllText((Join-Path $ovRules 'roots.md')) | Should -Match 'taste B'
        [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($ovSkills, 'priv-alpha', 'SKILL.md'))) | Should -Match 'priv B'
        [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($ovSkills, 'lamp', 'SKILL.md'))) | Should -Match 'lamp override A'

        # Third-party skill stays isolated from repo worktree
        $tpSkill = Join-Path $ovSkills '_ps-third-party-test-skill'
        New-Item -ItemType Directory -Path $tpSkill -Force | Out-Null
        Test-Path -LiteralPath ([System.IO.Path]::Combine($script:GenericDir, 'skills', '_ps-third-party-test-skill')) | Should -BeFalse
        Remove-Item -LiteralPath $tpSkill -Recurse -Force

        # Partial re-run prunes stale entries & preserves unmanaged user file
        [System.IO.File]::WriteAllText((Join-Path $ovRules 'user-note.md'), "# user note`n", $script:Utf8NoBom)
        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $ovHome -ExtraDirs @($script:ExtraPartial) -Timestamp '20261124_010001' 6>$null | Out-Null
        Test-Path -LiteralPath (Join-Path $ovRules 'personal.md') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $ovSkills 'priv-alpha') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $ovRules 'partial.md') -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $ovRules 'user-note.md') -PathType Leaf | Should -BeTrue

        # Base-only revert prunes extras, keeps entry-tracking-only manifest, preserves user-note.md, and creates no extra rules_backup_*
        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $ovHome -Timestamp '20261124_010002' 6>$null | Out-Null
        $mBase = [System.IO.File]::ReadAllText($ovManifest) | ConvertFrom-Json
        $mBase.PSObject.Properties['extraDirs'] | Should -BeNullOrEmpty
        $mBase.rules | Should -Not -Contain 'partial.md'
        Test-Path -LiteralPath (Join-Path $ovRules 'partial.md') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $ovRules 'user-note.md') -PathType Leaf | Should -BeTrue
        @(Get-ChildItem -LiteralPath $ovCfg -Directory -Filter 'rules_backup_*').Count | Should -Be 1
    }

    It 'CLI overlay boundary supports native array -ExtraDir, AGENT_TRUNK_EXTRA_DIR fallback, and rejects missing/empty -ExtraDir' {
        $ovCliHome = Join-Path $script:TmpRoot 'ov-cli-home'
        $sep = [System.IO.Path]::PathSeparator
        $envFallback = New-IsolatedEnv -HomeDir $ovCliHome -GitCfg $script:BaseGitCfg -ExtraEnv ($script:ExtraA + $sep + $script:ExtraB)
        $rEnv = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $envFallback
        $rEnv.ExitCode | Should -Be 0 -Because "stderr=$($rEnv.Stderr)"
        [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($ovCliHome, '.gemini', 'config', 'rules', 'roots.md'))) | Should -Match 'taste B'

        $cleanEnv = New-IsolatedEnv -HomeDir $ovCliHome -GitCfg $script:BaseGitCfg
        $nativeCmd = "& '$($script:InstallPs1 -replace "'", "''")' -Target antigravity -NoPrompt -SkipShellGuard -SkipGitHook -ExtraDir @('$($script:ExtraA -replace "'", "''")', '$($script:ExtraB -replace "'", "''")')"
        (Invoke-PwshIsolated -Command $nativeCmd -EnvMap $cleanEnv).ExitCode | Should -Be 0

        (Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook', '-ExtraDir', (Join-Path $script:TmpRoot 'missing-extra')) -EnvMap $cleanEnv).ExitCode | Should -Not -Be 0
        (Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook', '-ExtraDir', '') -EnvMap $cleanEnv).ExitCode | Should -Not -Be 0
        Test-Path -LiteralPath ([System.IO.Path]::Combine($ovCliHome, '.gemini', 'config', '.agent-trunk-manifest.json')) -PathType Leaf | Should -BeTrue
    }

    It 'in-process unit tests for Get-DirectorySha256, Copy-ManagedDirectory, Remove-ManagedEntry, and Clear-StagingDirectories' {
        $workRoot = Join-Path $script:TmpRoot 'dir-unit-inproc'
        New-Item -ItemType Directory -Path $workRoot -Force | Out-Null
        $roSrcFile = ''
        try {
            # Get-DirectorySha256
            $hashDir = Join-Path $workRoot 'hash-dir'
            $hashSub = Join-Path $hashDir 'sub'
            $emptyDir = Join-Path $workRoot 'empty-dir'
            $extTarget = Join-Path $workRoot 'hash-ext-target'
            New-Item -ItemType Directory -Path $hashSub, $emptyDir, $extTarget -Force | Out-Null
            $hashSkillFile = Join-Path $hashDir 'SKILL.md'
            [System.IO.File]::WriteAllText($hashSkillFile, "# skill v1`n", $script:Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $hashSub 'note.txt'), "hello`n", $script:Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $extTarget 'ext.txt'), "ext`n", $script:Utf8NoBom)

            $hPop1 = Get-DirectorySha256 $hashDir
            $hPop1 | Should -MatchExactly '^[0-9a-f]{64}$'
            (Get-DirectorySha256 $hashDir) | Should -BeExactly $hPop1
            $hEmpty = Get-DirectorySha256 $emptyDir
            $hEmpty | Should -MatchExactly '^[0-9a-f]{64}$'
            $hEmpty | Should -Not -BeExactly $hPop1

            [System.IO.File]::WriteAllText($hashSkillFile, "# skill v2`n", $script:Utf8NoBom)
            (Get-DirectorySha256 $hashDir) | Should -Not -BeExactly $hPop1
            [System.IO.File]::WriteAllText($hashSkillFile, "# skill v1`n", $script:Utf8NoBom)
            (Get-DirectorySha256 $hashDir) | Should -BeExactly $hPop1

            $addedEmptySub = Join-Path $hashDir 'empty-child'
            New-Item -ItemType Directory -Path $addedEmptySub -Force | Out-Null
            (Get-DirectorySha256 $hashDir) | Should -Not -BeExactly $hPop1
            Remove-Item -LiteralPath $addedEmptySub -Force
            (Get-DirectorySha256 $hashDir) | Should -BeExactly $hPop1

            (Get-DirectorySha256 (Join-Path $workRoot 'nonexistent')) | Should -BeNullOrEmpty
            (Get-DirectorySha256 $hashSkillFile) | Should -BeNullOrEmpty
            $rootLink = Join-Path $workRoot 'root-dir-link'
            New-TestDirectoryLink -LinkPath $rootLink -TargetPath $hashDir
            (Get-DirectorySha256 $rootLink) | Should -BeNullOrEmpty
            New-TestDirectoryLink -LinkPath (Join-Path $hashDir 'nested-link') -TargetPath $extTarget
            (Get-DirectorySha256 $hashDir) | Should -BeNullOrEmpty

            # Copy-ManagedDirectory
            $copySrc = Join-Path $workRoot 'copy-src'
            $copySrcSub = Join-Path $copySrc 'sub'
            $copySrcEmpty = Join-Path $copySrc 'empty-sub'
            $copyExtTarget = Join-Path $workRoot 'copy-ext-target'
            $copyDanglingTarget = Join-Path $workRoot 'copy-dangling-target'
            New-Item -ItemType Directory -Path $copySrcSub, $copySrcEmpty, $copyExtTarget, $copyDanglingTarget -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path $copySrc 'SKILL.md'), "# sample`n", $script:Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $copySrc '.dotfile'), 'hidden-data', $script:Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $copySrcSub 'nested.txt'), 'nested-data', $script:Utf8NoBom)
            $roSrcFile = Join-Path $copySrcSub 'readonly.txt'
            [System.IO.File]::WriteAllText($roSrcFile, 'ro-data', $script:Utf8NoBom)
            [System.IO.File]::SetAttributes($roSrcFile, ([System.IO.File]::GetAttributes($roSrcFile) -bor [System.IO.FileAttributes]::ReadOnly))
            [System.IO.File]::WriteAllText((Join-Path $copyExtTarget 'linked.txt'), 'from-link', $script:Utf8NoBom)
            New-TestDirectoryLink -LinkPath (Join-Path $copySrc 'linked-dir') -TargetPath $copyExtTarget
            New-TestDirectoryLink -LinkPath (Join-Path $copySrc 'dangling-dir') -TargetPath $copyDanglingTarget
            Remove-Item -LiteralPath $copyDanglingTarget -Force

            $copyDest = Join-Path $workRoot 'copy-dest'
            Copy-ManagedDirectory -SourceDir $copySrc -DestDir $copyDest
            Test-Path -LiteralPath (Join-Path $copyDest 'SKILL.md') -PathType Leaf | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $copyDest 'copy-src') | Should -BeFalse
            [System.IO.File]::ReadAllText((Join-Path $copyDest '.dotfile'), $script:Utf8NoBom) | Should -BeExactly 'hidden-data'
            [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($copyDest, 'sub', 'nested.txt')), $script:Utf8NoBom) | Should -BeExactly 'nested-data'
            Test-Path -LiteralPath (Join-Path $copyDest 'empty-sub') -PathType Container | Should -BeTrue
            $copiedRo = [System.IO.Path]::Combine($copyDest, 'sub', 'readonly.txt')
            ([bool]([System.IO.File]::GetAttributes($copiedRo) -band [System.IO.FileAttributes]::ReadOnly)) | Should -BeFalse
            [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($copyDest, 'linked-dir', 'linked.txt')), $script:Utf8NoBom) | Should -BeExactly 'from-link'
            (Get-Item -LiteralPath (Join-Path $copyDest 'linked-dir') -Force).LinkType | Should -BeNullOrEmpty
            (Get-EntryAttributes (Join-Path $copyDest 'dangling-dir')) | Should -BeNullOrEmpty
            (Get-DirectorySha256 $copyDest) | Should -MatchExactly '^[0-9a-f]{64}$'

            # Remove-ManagedEntry (hash match, mismatch, injected reparse, top-level unlink, Windows lock)
            $rmMatchDir = Join-Path $workRoot 'rm-match'
            New-Item -ItemType Directory -Path $rmMatchDir -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path $rmMatchDir 'SKILL.md'), "# match`n", $script:Utf8NoBom)
            $matchHash = Get-DirectorySha256 $rmMatchDir
            (Remove-ManagedEntry -Path $rmMatchDir -ExpectedCopyHash $matchHash) | Should -BeTrue
            (Get-EntryAttributes $rmMatchDir) | Should -BeNullOrEmpty

            $rmMismatchDir = Join-Path $workRoot 'rm-mismatch'
            New-Item -ItemType Directory -Path $rmMismatchDir -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path $rmMismatchDir 'SKILL.md'), "# orig`n", $script:Utf8NoBom)
            $mismatchOrigHash = Get-DirectorySha256 $rmMismatchDir
            [System.IO.File]::WriteAllText((Join-Path $rmMismatchDir 'SKILL.md'), "# edited`n", $script:Utf8NoBom)
            (Remove-ManagedEntry -Path $rmMismatchDir -ExpectedCopyHash $mismatchOrigHash) | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $rmMismatchDir 'SKILL.md') -PathType Leaf | Should -BeTrue

            $rmInjectDir = Join-Path $workRoot 'rm-inject'
            $rmInjectTarget = Join-Path $workRoot 'rm-inject-target'
            New-Item -ItemType Directory -Path $rmInjectDir, $rmInjectTarget -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path $rmInjectDir 'SKILL.md'), "# orig`n", $script:Utf8NoBom)
            $injectSentinel = Join-Path $rmInjectTarget 'sentinel.txt'
            [System.IO.File]::WriteAllText($injectSentinel, 'do-not-delete-target', $script:Utf8NoBom)
            $injectOrigHash = Get-DirectorySha256 $rmInjectDir
            New-TestDirectoryLink -LinkPath (Join-Path $rmInjectDir 'injected-reparse') -TargetPath $rmInjectTarget
            (Remove-ManagedEntry -Path $rmInjectDir -ExpectedCopyHash $injectOrigHash) | Should -BeFalse
            [System.IO.File]::ReadAllText($injectSentinel, $script:Utf8NoBom) | Should -BeExactly 'do-not-delete-target'

            $rmTopTarget = Join-Path $workRoot 'rm-top-target'
            $rmTopLink = Join-Path $workRoot 'rm-top-link'
            New-Item -ItemType Directory -Path $rmTopTarget -Force | Out-Null
            $topSentinel = Join-Path $rmTopTarget 'sentinel.txt'
            [System.IO.File]::WriteAllText($topSentinel, 'keep-top-target', $script:Utf8NoBom)
            New-TestDirectoryLink -LinkPath $rmTopLink -TargetPath $rmTopTarget
            (Remove-ManagedEntry -Path $rmTopLink) | Should -BeTrue
            (Get-EntryAttributes $rmTopLink) | Should -BeNullOrEmpty
            [System.IO.File]::ReadAllText($topSentinel, $script:Utf8NoBom) | Should -BeExactly 'keep-top-target'

            if ($script:IsWinHost) {
                $rmLockDir = Join-Path $workRoot 'rm-locked'
                $rmLockSub = Join-Path $rmLockDir 'sub'
                New-Item -ItemType Directory -Path $rmLockSub -Force | Out-Null
                $rmLockTarget = Join-Path $rmLockSub 'z_locked.txt'
                [System.IO.File]::WriteAllText((Join-Path $rmLockDir 'a_first.txt'), "first`n", $script:Utf8NoBom)
                [System.IO.File]::WriteAllText($rmLockTarget, "locked`n", $script:Utf8NoBom)
                $rmLockHash = Get-DirectorySha256 $rmLockDir
                $lockStream = [System.IO.File]::Open($rmLockTarget, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
                try {
                    { [void](Remove-ManagedEntry -Path $rmLockDir -ExpectedCopyHash $rmLockHash) } | Should -Throw
                    Test-Path -LiteralPath (Join-Path $rmLockDir 'a_first.txt') -PathType Leaf | Should -BeTrue
                } finally {
                    $lockStream.Dispose()
                }
                (Remove-ManagedEntry -Path $rmLockDir -ExpectedCopyHash $rmLockHash) | Should -BeTrue
            }

            # Clear-StagingDirectories (sweeps staging/removing, refuses descendant reparse point)
            $sweepRoot = Join-Path $workRoot 'sweep-root'
            $sweepKeep = Join-Path $sweepRoot 'normal-skill'
            $sweepRem = Join-Path $sweepRoot '.agent-trunk-removing-old-1234'
            $sweepStg = Join-Path $sweepRoot '.agent-trunk-staging-old-5678'
            New-Item -ItemType Directory -Path $sweepKeep, $sweepRem, $sweepStg -Force | Out-Null
            Clear-StagingDirectories -Dest $sweepRoot
            Test-Path -LiteralPath $sweepKeep -PathType Container | Should -BeTrue
            (Get-EntryAttributes $sweepRem) | Should -BeNullOrEmpty
            (Get-EntryAttributes $sweepStg) | Should -BeNullOrEmpty

            $sweepBad = Join-Path $sweepRoot '.agent-trunk-staging-reparse-9999'
            $sweepBadTarget = Join-Path $workRoot 'sweep-bad-target'
            New-Item -ItemType Directory -Path $sweepBad, $sweepBadTarget -Force | Out-Null
            $sweepSentinel = Join-Path $sweepBadTarget 'sentinel.txt'
            [System.IO.File]::WriteAllText($sweepSentinel, 'sweep-safe', $script:Utf8NoBom)
            New-TestDirectoryLink -LinkPath (Join-Path $sweepBad 'link') -TargetPath $sweepBadTarget
            { Clear-StagingDirectories -Dest $sweepRoot } | Should -Throw
            [System.IO.File]::ReadAllText($sweepSentinel, $script:Utf8NoBom) | Should -BeExactly 'sweep-safe'
        } finally {
            if ($roSrcFile -and (Test-Path -LiteralPath $roSrcFile -PathType Leaf)) {
                try { [System.IO.File]::SetAttributes($roSrcFile, ([System.IO.File]::GetAttributes($roSrcFile) -band (-bnot [System.IO.FileAttributes]::ReadOnly))) } catch {}
            }
            Remove-ReparsePointsRecursive $workRoot
        }
    }

    It 'Windows copy-sync engine: copiedSkillHashes idempotency, user-edit backup, prune keep, legacy Junction migration, and lock recovery' -Skip:(-not $script:IsWinHost) {
        $winHome = Join-Path $script:TmpRoot 'win-copy-sync-home'
        $winCfg = [System.IO.Path]::Combine($winHome, '.gemini', 'config')
        $winSkills = Join-Path $winCfg 'skills'
        $winManifestPath = Join-Path $winCfg '.agent-trunk-manifest.json'
        $winAutoDir = Join-Path $winSkills 'lamp'
        $winAutoMd = Join-Path $winAutoDir 'SKILL.md'

        # 1) Initial real-directory copies + copiedSkillHashes + idempotency + user-edit backup
        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $winHome -Timestamp '20261124_020000' 6>$null | Out-Null
        (Get-Item -LiteralPath $winAutoDir -Force).LinkType | Should -BeNullOrEmpty
        $m1 = [System.IO.File]::ReadAllText($winManifestPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $hash1 = [string]$m1.copiedSkillHashes.lamp
        $hash1 | Should -MatchExactly '^[0-9a-f]{64}$'

        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $winHome -Timestamp '20261124_020001' 6>$null | Out-Null
        @(Get-ChildItem -LiteralPath $winCfg -Directory -Filter 'skills_unmanaged_backup_*').Count | Should -Be 0

        [System.IO.File]::WriteAllText($winAutoMd, "# user edited lamp`n", $script:Utf8NoBom)
        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $winHome -Timestamp '20261124_020002' 6>$null | Out-Null
        $editBaks = @(Get-ChildItem -LiteralPath $winCfg -Directory -Filter 'skills_unmanaged_backup_*' | ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Directory -Filter 'lamp*' })
        $editBaks.Count | Should -BeGreaterOrEqual 1
        [System.IO.File]::ReadAllText((Join-Path $editBaks[0].FullName 'SKILL.md'), [System.Text.Encoding]::UTF8) | Should -Match 'user edited lamp'
        [System.IO.File]::ReadAllText($winAutoMd, [System.Text.Encoding]::UTF8) | Should -Not -Match 'user edited lamp'

        # 2) -ExtraDir prune (delete unmodified, keep edited) + legacy per-skill Junction zero-loss migration
        $winExtra = Join-Path $script:TmpRoot 'win-sync-extra'
        New-Item -ItemType Directory -Path ([System.IO.Path]::Combine($winExtra, 'skills', 'win-clean')), ([System.IO.Path]::Combine($winExtra, 'skills', 'win-edited')) -Force | Out-Null
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($winExtra, 'skills', 'win-clean', 'SKILL.md')), "# clean`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($winExtra, 'skills', 'win-edited', 'SKILL.md')), "# edited orig`n", $script:Utf8NoBom)
        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $winHome -ExtraDirs @($winExtra) -Timestamp '20261124_020003' 6>$null | Out-Null
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($winSkills, 'win-edited', 'SKILL.md')), "# user kept edit`n", $script:Utf8NoBom)
        $pruneOut = (Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $winHome -Timestamp '20261124_020004' 6>&1) -join "`n"
        Test-Path -LiteralPath (Join-Path $winSkills 'win-clean') | Should -BeFalse
        [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($winSkills, 'win-edited', 'SKILL.md')), [System.Text.Encoding]::UTF8) | Should -Match 'user kept edit'
        $pruneOut | Should -Match '\[keep\]'

        $legacyTarget = Join-Path $script:TmpRoot 'win-legacy-junc-target'
        New-Item -ItemType Directory -Path $legacyTarget -Force | Out-Null
        $legacySentinel = Join-Path $legacyTarget 'sentinel.txt'
        [System.IO.File]::WriteAllText($legacySentinel, 'legacy-junction-sentinel', $script:Utf8NoBom)
        Remove-Item -LiteralPath $winAutoDir -Recurse -Force
        New-Item -ItemType Junction -Path $winAutoDir -Target $legacyTarget | Out-Null
        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $winHome -Timestamp '20261124_020005' 6>$null | Out-Null
        (Get-Item -LiteralPath $winAutoDir -Force).LinkType | Should -BeNullOrEmpty
        [System.IO.File]::ReadAllText($legacySentinel, [System.Text.Encoding]::UTF8) | Should -BeExactly 'legacy-junction-sentinel'

        # 3) Mid-sync locked skill interrupts cleanly and retries without false backup
        $lockExtra = Join-Path $script:TmpRoot 'win-lock-extra'
        $lockASrc = [System.IO.Path]::Combine($lockExtra, 'skills', 'win-lock-a')
        $lockBSrc = [System.IO.Path]::Combine($lockExtra, 'skills', 'win-lock-b')
        New-Item -ItemType Directory -Path $lockASrc, $lockBSrc -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $lockASrc 'SKILL.md'), "# lock-a v1`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $lockBSrc 'a_first.txt'), "first`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $lockBSrc 'SKILL.md'), "# lock-b v1`n", $script:Utf8NoBom)
        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $winHome -ExtraDirs @($lockExtra) -Timestamp '20261124_020006' 6>$null | Out-Null

        [System.IO.File]::WriteAllText((Join-Path $lockASrc 'SKILL.md'), "# lock-a v2`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $lockBSrc 'SKILL.md'), "# lock-b v2`n", $script:Utf8NoBom)
        $lockBSkill = [System.IO.Path]::Combine($winSkills, 'win-lock-b', 'SKILL.md')
        $baksBeforeLock = @(Get-ChildItem -LiteralPath $winCfg -Directory -Filter 'skills_unmanaged_backup_*').Count
        $lockStream = [System.IO.File]::Open($lockBSkill, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
        try {
            { Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $winHome -ExtraDirs @($lockExtra) -Timestamp '20261124_020007' 6>$null | Out-Null } | Should -Throw
            Test-Path -LiteralPath ([System.IO.Path]::Combine($winSkills, 'win-lock-b', 'a_first.txt')) -PathType Leaf | Should -BeTrue
        } finally {
            $lockStream.Dispose()
        }
        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $winHome -ExtraDirs @($lockExtra) -Timestamp '20261124_020008' 6>$null | Out-Null
        @(Get-ChildItem -LiteralPath $winCfg -Directory -Filter 'skills_unmanaged_backup_*').Count | Should -Be $baksBeforeLock
        [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($winSkills, 'win-lock-a', 'SKILL.md')), [System.Text.Encoding]::UTF8) | Should -Match 'lock-a v2'
        [System.IO.File]::ReadAllText($lockBSkill, [System.Text.Encoding]::UTF8) | Should -Match 'lock-b v2'
    }
}

# ---------------------------------------------------------------------------
# 4. Shared Gitleaks Git hook suite (in-process with isolated GIT_CONFIG_GLOBAL)
# ---------------------------------------------------------------------------
Describe 'Shared Gitleaks Git hook installer' {
    It 'preserves existing hooksPath, installs 24 safe forwarders + pre-commit (LF), removes unsafe shims, and backs up custom pre-commit' {
        $gitHome = Join-Path $script:TmpRoot 'git-hook-inproc-home'
        $gitCfg = Join-Path $script:TmpRoot 'git-hook-inproc-gitconfig'
        $gitHooksDir = Join-Path $gitHome '.git-hooks'
        $existingDir = Join-Path $gitHome 'existing-hooks'
        New-Item -ItemType Directory -Path $gitHome, $existingDir -Force | Out-Null
        [System.IO.File]::WriteAllText($gitCfg, '', $script:Utf8NoBom)

        $prevGitCfg = $env:GIT_CONFIG_GLOBAL
        $env:GIT_CONFIG_GLOBAL = $gitCfg
        try {
            & git config --global core.hooksPath $existingDir
            Install-GitleaksHook -GenericDir $script:GenericDir -HomeDir $gitHome -Timestamp '20261121_120000' 3>$null 6>$null | Out-Null
            (& git config --global --get core.hooksPath) | Should -BeExactly $existingDir

            New-Item -ItemType Directory -Path $gitHooksDir -Force | Out-Null
            Write-Utf8NoBomFile -Path (Join-Path $gitHooksDir 'push-to-checkout') -Content "#!/bin/sh`n# Global hook forwarder installed by agent-trunk`n"
            Install-GitleaksHook -GenericDir $script:GenericDir -HomeDir $gitHome -Timestamp '20261121_120001' -ForceGitHook 3>$null 6>$null | Out-Null
            (& git config --global --get core.hooksPath) | Should -BeExactly $gitHooksDir
            $ForwardedGitHooks.Count | Should -Be 24
            $ForwardedGitHooks | Should -Contain 'post-update'
            foreach ($h in (@('pre-commit') + $ForwardedGitHooks)) {
                $hp = Join-Path $gitHooksDir $h
                Test-Path -LiteralPath $hp -PathType Leaf | Should -BeTrue
                ([System.IO.File]::ReadAllText($hp)) | Should -Not -Match "`r`n"
            }
            foreach ($u in @('push-to-checkout', 'proc-receive', 'fsmonitor-watchman')) {
                Test-Path -LiteralPath (Join-Path $gitHooksDir $u) | Should -BeFalse
            }

            Write-Utf8NoBomFile -Path (Join-Path $gitHooksDir 'pre-commit') -Content "#!/bin/sh`necho custom-hook`n"
            Install-GitleaksHook -GenericDir $script:GenericDir -HomeDir $gitHome -Timestamp '20261121_120002' 3>$null 6>$null | Out-Null
            [System.IO.File]::ReadAllText((Join-Path $gitHooksDir 'pre-commit')) | Should -Match 'custom-hook'

            Install-GitleaksHook -GenericDir $script:GenericDir -HomeDir $gitHome -Timestamp '20261121_120003' -ForceGitHook 3>$null 6>$null | Out-Null
            $preBaks = @(Get-ChildItem -LiteralPath $gitHooksDir -File -Filter 'pre-commit.backup_*')
            $preBaks.Count | Should -BeGreaterOrEqual 1
            [System.IO.File]::ReadAllText($preBaks[0].FullName) | Should -Match 'custom-hook'
            [System.IO.File]::ReadAllText((Join-Path $gitHooksDir 'pre-commit')) | Should -Match 'Global pre-commit hook installed by'
        } finally {
            if ($null -eq $prevGitCfg) { Remove-Item Env:GIT_CONFIG_GLOBAL -ErrorAction SilentlyContinue } else { $env:GIT_CONFIG_GLOBAL = $prevGitCfg }
        }
    }
}

# ---------------------------------------------------------------------------
# 5. Release manifests validation (5 manifests + 33 invalid)
# ---------------------------------------------------------------------------
Describe 'Release manifests validation' {
    It 'parses all 5 repository manifests, normalizes baseUrl, enforces case-sensitive platforms, and rejects all 33 invalid manifests' {
        $libDir = [System.IO.Path]::Combine($script:RepoRoot, 'scripts', 'lib')
        foreach ($mc in @(
            @{ Name = 'gitleaks-release.json';   Platforms = @('linux-x64', 'linux-arm64') },
            @{ Name = 'actionlint-release.json'; Platforms = @('linux-x64', 'linux-arm64') },
            @{ Name = 'pwsh-release.json';       Platforms = @('linux-x64', 'linux-arm64') },
            @{ Name = 'bats-release.json';       Platforms = @('any') },
            @{ Name = 'pester-release.json';     Platforms = @('any') }
        )) {
            $mPath = Join-Path $libDir $mc.Name
            foreach ($plat in $mc.Platforms) {
                $asset = Read-ReleaseAsset -ManifestPath $mPath -PlatformKey $plat
                $asset | Should -Not -BeNullOrEmpty
                $asset.BaseUrl | Should -Match '^https://[^/]+'
                $asset.BaseUrl.EndsWith('/') | Should -BeFalse
                $asset.Sha256 | Should -MatchExactly '^[0-9a-f]{64}$'
            }
        }

        $relTestDir = Join-Path $script:TmpRoot 'ps-release-parser'
        New-Item -ItemType Directory -Path $relTestDir -Force | Out-Null
        $goodSha = [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($script:Utf8NoBom.GetBytes('valid-asset-payload'))).ToLowerInvariant()
        $upperSha = $goodSha.ToUpperInvariant()

        $normPath = Join-Path $relTestDir 'trailing-slash.json'
        [System.IO.File]::WriteAllText($normPath, "{`"schemaVersion`": 1, `"version`": `"1.2.3`", `"baseUrl`": `"https://example.com/dl/1.2.3///`", `"assets`": {`"any`": {`"file`": `"tool.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"tool`"}}}", $script:Utf8NoBom)
        (Read-ReleaseAsset -ManifestPath $normPath -PlatformKey 'any').BaseUrl | Should -BeExactly 'https://example.com/dl/1.2.3'
        Read-ReleaseAsset -ManifestPath $normPath -PlatformKey 'unknown-plat' | Should -BeNullOrEmpty
        Read-ReleaseAsset -ManifestPath $normPath -PlatformKey 'ANY' | Should -BeNullOrEmpty
        Read-ReleaseAsset -ManifestPath (Join-Path $relTestDir 'missing.json') -PlatformKey 'any' | Should -BeNullOrEmpty

        $badCases = [ordered]@{
            'sv-float'              = "{`"schemaVersion`": 1.0, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'sv-exp'                = "{`"schemaVersion`": 1e0, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'sv-string'             = "{`"schemaVersion`": `"1`", `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'sv-bool'               = "{`"schemaVersion`": true, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'sv-two'                = "{`"schemaVersion`": 2, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'sv-missing'            = "{`"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'sv-nested-only'        = "{`"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"schemaVersion`": 1, `"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'root-array'            = '[{"schemaVersion": 1}]'
            'ws-version'            = "{`"schemaVersion`": 1, `"version`": `"v1.0.0 beta`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'ws-baseurl'            = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl\t1`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'ws-file'               = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a b.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'ws-sha'                = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `" $goodSha`", `"binary`": `"a`"}}}"
            'ws-binary'             = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a b`"}}}"
            'bs-version'            = "{`"schemaVersion`": 1, `"version`": `"v1\\0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'bs-baseurl'            = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com\\dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'bs-file'               = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a\\b.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'bs-sha'                = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$($goodSha.Substring(0, 62))\\a`", `"binary`": `"a`"}}}"
            'bs-binary'             = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a\\b`"}}}"
            'slash-file'            = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"sub/a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'dotdot-file'           = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"..a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'slash-binary'          = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"bin/a`"}}}"
            'dotdot-binary'         = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"..`"}}}"
            'http-baseurl'          = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"http://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'hostless-baseurl'      = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https:///dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'bare-https'            = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'upper-sha'             = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$upperSha`", `"binary`": `"a`"}}}"
            'short-sha'             = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"deadbeef`", `"binary`": `"a`"}}}"
            'non-str-ver'           = "{`"schemaVersion`": 1, `"version`": 123, `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'dup-assets-empty'      = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}, `"assets`": {}}"
            'dup-platform-partial'  = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}, `"linux-x64`": {`"file`": `"b.tar.gz`"}}}"
            'dup-sv-float-then-int' = "{`"schemaVersion`": 1.0, `"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'dup-sv-two-then-int'   = "{`"schemaVersion`": 2, `"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"https://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
            'uppercase-https'       = "{`"schemaVersion`": 1, `"version`": `"v1.0.0`", `"baseUrl`": `"HTTPS://example.com/dl`", `"assets`": {`"linux-x64`": {`"file`": `"a.tar.gz`", `"sha256`": `"$goodSha`", `"binary`": `"a`"}}}"
        }
        $badCases.Count | Should -Be 33
        foreach ($bName in $badCases.Keys) {
            $bPath = Join-Path $relTestDir ($bName + '.json')
            [System.IO.File]::WriteAllText($bPath, $badCases[$bName], $script:Utf8NoBom)
            Read-ReleaseAsset -ManifestPath $bPath -PlatformKey 'linux-x64' | Should -BeNullOrEmpty -Because "invalid manifest $bName must be rejected"
        }
    }
}

# ---------------------------------------------------------------------------
# 6. Presets, -Lang, custom role overrides, & O(1) multi-target contracts
# ---------------------------------------------------------------------------
Describe 'Presets, response language, role overrides, and O(1) multi-target contracts' {
    It 'catalog engine reads catalog.tsv, checks case-sensitive presets, renders all 7 canonical presets (LF no BOM), and fails closed on errors' {
        $catPath = Get-ModelCatalogPath -GenericDir $script:GenericDir
        Test-Path -LiteralPath $catPath -PathType Leaf | Should -BeTrue

        $cat = Read-ModelCatalog -CatalogPath $catPath
        $cat.ModelOrder.Count | Should -Be 12
        $expectedPresets = @('google', 'anthropic', 'openai', 'xai', 'strong', 'balanced', 'light')
        $cat.PresetOrder | Should -Be $expectedPresets
        (Get-CatalogPresetNames -CatalogPath $catPath) | Should -Be $expectedPresets

        foreach ($p in $expectedPresets) {
            Test-CatalogPreset -CatalogPath $catPath -PresetName $p | Should -BeTrue -Because "preset '$p' must exist in catalog"
        }
        Test-CatalogPreset -CatalogPath $catPath -PresetName 'Google' | Should -BeFalse
        Test-CatalogPreset -CatalogPath $catPath -PresetName 'google-S' | Should -BeFalse
        Test-CatalogPreset -CatalogPath $catPath -PresetName '' | Should -BeFalse

        $renderDir = Join-Path $script:TmpRoot 'catalog-render-all'
        New-Item -ItemType Directory -Path $renderDir -Force | Out-Null
        $emDash = [string][char]0x2014

        foreach ($p in $expectedPresets) {
            $outMd = Join-Path $renderDir "$p.md"
            Render-CatalogPresetMarkdown -CatalogPath $catPath -PresetName $p -OutputPath $outMd
            $bytes = [System.IO.File]::ReadAllBytes($outMd)
            $bytes.Length | Should -BeGreaterThan 200
            (($bytes.Length -ge 3) -and ($bytes[0] -eq 0xEF) -and ($bytes[1] -eq 0xBB) -and ($bytes[2] -eq 0xBF)) | Should -BeFalse -Because "$p must be UTF-8 no BOM"
            ($bytes -contains 0x0D) | Should -BeFalse -Because "$p must be LF-only"
            $bytes[$bytes.Length - 1] | Should -Be 0x0A
            $bytes[$bytes.Length - 2] | Should -Not -Be 0x0A

            $txt = [System.IO.File]::ReadAllText($outMd, [System.Text.Encoding]::UTF8)
            $txt.StartsWith("---`n") | Should -BeFalse -Because "$p on-demand Model Map must not start with YAML frontmatter"
            $txt.Contains('trigger: always_on') | Should -BeFalse -Because "$p on-demand Model Map must not contain trigger: always_on"
            $txt | Should -Match ([regex]::Escape("# Model Map: ``$p`` ("))
            $txt.Contains($emDash) | Should -BeTrue
            $txt.Contains('| Role | Default Model | Band | Higher or Reserve | Subagent Abstract Tier |') | Should -BeTrue
            $txt.Contains('## Standalone Specialist Skills') | Should -BeTrue
            $txt.Contains('## Two-Failure 0 -> 1 Escalation Mapping') | Should -BeTrue
            $txt.Contains('## Cross-Vendor External Audit Backend') | Should -BeTrue
            $txt.Contains('## Referenced Models (Catalog Metadata)') | Should -BeTrue
            $txt.Contains('| Model | Vendor | Band | Reasoning Effort | List Price (USD / 1M in/out) |') | Should -BeTrue
            $txt.Contains('CLI Fallback') | Should -BeFalse -Because "$p must not emit deprecated CLI Fallback line"
            $txt.Contains('{') | Should -BeFalse -Because "$p must have zero unresolved template tokens"
            $txt.Contains('}') | Should -BeFalse -Because "$p must have zero unresolved template tokens"

            $rows = Get-SwarmPresetTableRows -PresetFilePath $outMd
            $rows.Count | Should -Be 6 -Because "$p 5-column Swarm table must parse cleanly"
            $rows[0].Band | Should -Not -BeNullOrEmpty
        }

        $googleMd = [System.IO.File]::ReadAllText((Join-Path $renderDir 'google.md'), [System.Text.Encoding]::UTF8)
        $googleMd.Contains('| **Commander** | **Gemini 4 Carbon** | `heavy` | Reserve: Gemini 4 Neon | `inherit` |') | Should -BeTrue
        $googleMd.Contains('| **Implementer** | **Gemini 4 Carbon / Gemini 4 Neon** | `heavy` / `medium` | Hard spots: Gemini 4 Carbon (or Gemini 4 Neon alternate) | `inherit` |') | Should -BeTrue
        $googleMd.Contains("Tier 1 (budget): Anthropic $emDash ``Claude Sonnet 5.5`` / Tier 2 (final-gate): Anthropic $emDash ``Claude Opus 5.5``") | Should -BeTrue
        $googleMd.Contains('| `Gemini 4 Carbon` | Google | `heavy` | `yes` | `$4.00 / $20.00` |') | Should -BeTrue
        $googleMd.Contains('| `Gemini 4 Hydrogen` | Google | `light` | `no` | `$1.50 / $7.50` |') | Should -BeTrue

        $strongMd = [System.IO.File]::ReadAllText((Join-Path $renderDir 'strong.md'), [System.Text.Encoding]::UTF8)
        $strongMd.Contains('| **Investigator** | **Gemini 4 Hydrogen** | `light` |') | Should -BeTrue

        # Fail-closed error checks
        { Render-CatalogPresetMarkdown -CatalogPath $catPath -PresetName 'google-S' -OutputPath (Join-Path $renderDir 'err1.md') } | Should -Throw
        { Render-CatalogPresetMarkdown -CatalogPath $catPath -PresetName 'Google' -OutputPath (Join-Path $renderDir 'err2.md') } | Should -Throw

        $rawCat = [System.IO.File]::ReadAllText($catPath, [System.Text.Encoding]::UTF8)
        $badModelCat = Join-Path $renderDir 'bad-model.tsv'
        [System.IO.File]::WriteAllText($badModelCat, $rawCat.Replace("ROLE`tgoogle`tcommander`tgemini-4-carbon", "ROLE`tgoogle`tcommander`tno-such-model"), $script:Utf8NoBom)
        { Render-CatalogPresetMarkdown -CatalogPath $badModelCat -PresetName 'google' -OutputPath (Join-Path $renderDir 'err3.md') } | Should -Throw '*no-such-model*'

        $badCliCat = Join-Path $renderDir 'bad-cli.tsv'
        [System.IO.File]::WriteAllText($badCliCat, $rawCat.Replace('Reserve: {gemini-4-neon}', 'Reserve: {cli:gemini-4-neon}'), $script:Utf8NoBom)
        { Render-CatalogPresetMarkdown -CatalogPath $badCliCat -PresetName 'google' -OutputPath (Join-Path $renderDir 'err4.md') } | Should -Throw '*Unresolved*'

        $badTplCat = Join-Path $renderDir 'bad-tpl.tsv'
        [System.IO.File]::WriteAllText($badTplCat, $rawCat.Replace('Reserve: {gemini-4-neon}', 'Reserve: {BAD_UPPER}'), $script:Utf8NoBom)
        { Render-CatalogPresetMarkdown -CatalogPath $badTplCat -PresetName 'google' -OutputPath (Join-Path $renderDir 'err5.md') } | Should -Throw '*Unresolved*'

        $missingRoleCat = Join-Path $renderDir 'missing-role.tsv'
        $filteredLines = @($rawCat.Split("`n") | Where-Object { -not $_.StartsWith("ROLE`tgoogle`tconsistency`t") })
        [System.IO.File]::WriteAllText($missingRoleCat, ($filteredLines -join "`n"), $script:Utf8NoBom)
        { Render-CatalogPresetMarkdown -CatalogPath $missingRoleCat -PresetName 'google' -OutputPath (Join-Path $renderDir 'err6.md') } | Should -Throw '*consistency*'

        # Fail closed when a preset has zero ESCALATE rows
        $noEscCat = Join-Path $renderDir 'no-escalate.tsv'
        $noEscLines = @($rawCat.Split("`n") | Where-Object { -not $_.StartsWith("ESCALATE`tgoogle`t") })
        [System.IO.File]::WriteAllText($noEscCat, ($noEscLines -join "`n"), $script:Utf8NoBom)
        $err7Md = Join-Path $renderDir 'err7.md'
        { Render-CatalogPresetMarkdown -CatalogPath $noEscCat -PresetName 'google' -OutputPath $err7Md } | Should -Throw '*ESCALATE*'
        Test-Path -LiteralPath $err7Md | Should -BeFalse

        # Parity with common.sh: ESCALATE with ToModelIds='-' and Note='-' renders '-> none' (not '-> none (-)')
        $noneNoteCat = Join-Path $renderDir 'none-note.tsv'
        $noneNoteLines = @($rawCat.Split("`n") | ForEach-Object {
            if ($_.StartsWith("ESCALATE`tgoogle`tgemini-4-carbon`t-`t")) {
                "ESCALATE`tgoogle`tgemini-4-carbon`t-`t-"
            } else {
                $_
            }
        })
        [System.IO.File]::WriteAllText($noneNoteCat, ($noneNoteLines -join "`n"), $script:Utf8NoBom)
        $noneNoteMd = Join-Path $renderDir 'none-note.md'
        Render-CatalogPresetMarkdown -CatalogPath $noneNoteCat -PresetName 'google' -OutputPath $noneNoteMd
        $noneNoteTxt = [System.IO.File]::ReadAllText($noneNoteMd, [System.Text.Encoding]::UTF8)
        $noneNoteTxt | Should -Match '(?m)^- `Gemini 4 Carbon` -> none$'
        $noneNoteTxt.Contains('-> none (-)') | Should -BeFalse

        # Fail closed when any required MODEL column (display_name..role_tags, 10 cols total) is empty
        foreach ($colIdx in @(2, 3, 4, 5, 6, 7, 8, 9)) {
            $emptyColCat = Join-Path $renderDir "empty-model-col-$colIdx.tsv"
            $emptyColLines = @($rawCat.Split("`n") | ForEach-Object {
                $ln = $_.TrimEnd("`r")
                if ($ln.StartsWith("MODEL`tgemini-4-carbon`t")) {
                    $parts = $ln.Split("`t")
                    $parts[$colIdx] = ''
                    ($parts -join "`t")
                } else {
                    $ln
                }
            })
            [System.IO.File]::WriteAllText($emptyColCat, ($emptyColLines -join "`n"), $script:Utf8NoBom)
            $errColMd = Join-Path $renderDir "err-model-col-$colIdx.md"
            { Render-CatalogPresetMarkdown -CatalogPath $emptyColCat -PresetName 'google' -OutputPath $errColMd } | Should -Throw '*Incomplete MODEL*'
            Test-Path -LiteralPath $errColMd | Should -BeFalse
        }

        # Fail closed on non-numeric USD pricing in MODEL
        $badPriceCat = Join-Path $renderDir 'bad-price-model.tsv'
        $badPriceLines = @($rawCat.Split("`n") | ForEach-Object {
            $ln = $_.TrimEnd("`r")
            if ($ln.StartsWith("MODEL`tgemini-4-carbon`t")) {
                $parts = $ln.Split("`t")
                $parts[6] = 'not-a-price'
                ($parts -join "`t")
            } else {
                $ln
            }
        })
        [System.IO.File]::WriteAllText($badPriceCat, ($badPriceLines -join "`n"), $script:Utf8NoBom)
        { Render-CatalogPresetMarkdown -CatalogPath $badPriceCat -PresetName 'google' -OutputPath (Join-Path $renderDir 'err-price.md') } | Should -Throw '*USD*'

        # Fail closed when required columns on PRESET/ROLE/ESCALATE/AUDIT are empty
        $emptyRecordCases = @(
            @{ Tag = 'preset'; Prefix = "PRESET`tgoogle`t"; ColIdx = 4; Expected = '*Incomplete PRESET*' },
            @{ Tag = 'role'; Prefix = "ROLE`tgoogle`tcommander`t"; ColIdx = 4; Expected = '*Incomplete ROLE*' },
            @{ Tag = 'escalate'; Prefix = "ESCALATE`tgoogle`tgemini-4-hydrogen`t"; ColIdx = 4; Expected = '*Incomplete ESCALATE*' },
            @{ Tag = 'audit'; Prefix = "AUDIT`tgoogle`t"; ColIdx = 3; Expected = '*Incomplete AUDIT*' }
        )
        foreach ($ec in $emptyRecordCases) {
            $ecCat = Join-Path $renderDir "empty-$($ec.Tag)-col.tsv"
            $ecLines = @($rawCat.Split("`n") | ForEach-Object {
                $ln = $_.TrimEnd("`r")
                if ($ln.StartsWith($ec.Prefix)) {
                    $parts = $ln.Split("`t")
                    $parts[$ec.ColIdx] = ''
                    ($parts -join "`t")
                } else {
                    $ln
                }
            })
            [System.IO.File]::WriteAllText($ecCat, ($ecLines -join "`n"), $script:Utf8NoBom)
            $ecOut = Join-Path $renderDir "err-$($ec.Tag)-col.md"
            { Render-CatalogPresetMarkdown -CatalogPath $ecCat -PresetName 'google' -OutputPath $ecOut } | Should -Throw $ec.Expected
            Test-Path -LiteralPath $ecOut | Should -BeFalse
        }

        # Succeed on a catalog containing whitespace-only lines and match canonical output byte-for-byte
        $wsCat = Join-Path $renderDir 'whitespace-lines.tsv'
        [System.IO.File]::WriteAllText($wsCat, ("   `n" + $rawCat + "  `t  `n"), $script:Utf8NoBom)
        $wsMd = Join-Path $renderDir 'ws-google.md'
        Render-CatalogPresetMarkdown -CatalogPath $wsCat -PresetName 'google' -OutputPath $wsMd
        $wsBytes = [System.IO.File]::ReadAllBytes($wsMd)
        $origBytes = [System.IO.File]::ReadAllBytes((Join-Path $renderDir 'google.md'))
        [System.Linq.Enumerable]::SequenceEqual($wsBytes, $origBytes) | Should -BeTrue
    }

    It 'in-process preset/lang/dashboard engine handles host-default, overlay last-wins, legacy rejection/fallback, model-map.md isolation, and -Lang lifecycle' {
        $work = Join-Path $script:TmpRoot 'preset-inproc'
        $p1Dir = Join-Path $work 'ov1'
        $p2Dir = Join-Path $work 'ov2'
        New-Item -ItemType Directory -Path (Join-Path $p1Dir 'presets'), (Join-Path $p2Dir 'presets') -Force | Out-Null
        $p1Body = @(
            '# Model Map: `google` (Overlay)', '', '## Swarm Role Assignments', '',
            '| Role | Default Model | Band | Higher or Reserve | Subagent Abstract Tier |',
            '| --- | --- | --- | --- | --- |',
            '| **Commander** | **Overlay-P1-Cmd** | `heavy` | reserve | `inherit` |',
            '| **Investigator** | **Overlay-P1-Inv** | `light` | reserve | `flash` |',
            '| **Implementer** | **Overlay-P1-Impl** | `heavy` | reserve | `inherit` |',
            '| **Auditor (Internal)** | **Overlay-P1-Aud** | `medium` | reserve | `inherit` |',
            '| **Consistency** | **Overlay-P1-Con** | `heavy` | reserve | `inherit` |',
            '| **External Audit** | **Claude Opus 5.5** | `heavy` | reserve | `N/A (cross-vendor)` |'
        ) -join "`n"
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($p1Dir, 'presets', 'google.md')), $p1Body + "`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($p2Dir, 'presets', 'google.md')), ($p1Body.Replace('Overlay-P1-', 'Overlay-P2-')) + "`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($p2Dir, 'presets', 'team-custom.md')), ($p1Body.Replace('google', 'team-custom').Replace('Overlay-P1-', 'Team-Custom-')) + "`n", $script:Utf8NoBom)

        $prevPresetEnv = $env:AGENT_TRUNK_PRESET
        try {
            Remove-Item Env:AGENT_TRUNK_PRESET -ErrorAction SilentlyContinue
            $rDef = Resolve-PresetFile -GenericDir $script:GenericDir -RequirePreset $true
            $rDef.Name | Should -BeExactly 'host-default'
            $rDef.Source | Should -BeExactly 'host-default'
            $rDef.Kind | Should -BeExactly 'none'

            foreach ($crossP in @('strong', 'balanced', 'light')) {
                $rCross = Resolve-PresetFile -GenericDir $script:GenericDir -PresetName $crossP -PresetExplicit $true -RequirePreset $true
                $rCross.Name | Should -BeExactly $crossP
                $rCross.Source | Should -BeExactly 'built-in'
                $rCross.Kind | Should -BeExactly 'catalog'
            }

            $env:AGENT_TRUNK_PRESET = 'openai'
            (Resolve-PresetFile -GenericDir $script:GenericDir -RequirePreset $true).Name | Should -BeExactly 'openai'
            (Resolve-PresetFile -GenericDir $script:GenericDir -PresetName 'xai' -PresetExplicit $true -RequirePreset $true).Name | Should -BeExactly 'xai'

            # Explicit legacy google-S via param or env throws listing host-default + available presets
            $env:AGENT_TRUNK_PRESET = 'google-S'
            { Resolve-PresetFile -GenericDir $script:GenericDir -RequirePreset $true } | Should -Throw '*host-default*'
            Remove-Item Env:AGENT_TRUNK_PRESET -ErrorAction SilentlyContinue
            { Resolve-PresetFile -GenericDir $script:GenericDir -PresetName 'google-S' -PresetExplicit $true -RequirePreset $true } | Should -Throw '*host-default*'

            $rOv = Resolve-PresetFile -GenericDir $script:GenericDir -ExtraDirs @($p1Dir, $p2Dir) -PresetName 'google' -PresetExplicit $true -RequirePreset $true
            $rOv.Source | Should -BeExactly 'overlay'
            $rOv.Kind | Should -BeExactly 'file'
            [System.IO.File]::ReadAllText($rOv.Path) | Should -Match 'Overlay-P2-Cmd'

            $rCustom = Resolve-PresetFile -GenericDir $script:GenericDir -ExtraDirs @($p2Dir) -PresetName 'team-custom' -PresetExplicit $true -RequirePreset $true
            $rCustom.Source | Should -BeExactly 'overlay'
            $rCustom.Kind | Should -BeExactly 'file'
            $availNames = Get-AvailablePresetNames -GenericDir $script:GenericDir -ExtraDirs @($p2Dir)
            @($availNames) | Should -Contain 'host-default'
            @($availNames) | Should -Contain 'team-custom'
            @($availNames) | Should -Contain 'strong'

            # Saved legacy google-S and missing saved overlay both fall back cleanly to host-default
            $rFbLegacy = Resolve-PresetFile -GenericDir $script:GenericDir -RequirePreset $true -SavedPreset 'google-S'
            $rFbLegacy.Name | Should -BeExactly 'host-default'
            $rFbLegacy.Source | Should -BeExactly 'host-default'
            $rFbLegacy.Kind | Should -BeExactly 'none'

            $rFbMissing = Resolve-PresetFile -GenericDir $script:GenericDir -RequirePreset $true -SavedPreset 'team-custom'
            $rFbMissing.Name | Should -BeExactly 'host-default'
            $rFbMissing.Source | Should -BeExactly 'host-default'
            $rFbMissing.Kind | Should -BeExactly 'none'
        } finally {
            if ($null -eq $prevPresetEnv) { Remove-Item Env:AGENT_TRUNK_PRESET -ErrorAction SilentlyContinue } else { $env:AGENT_TRUNK_PRESET = $prevPresetEnv }
        }

        # Render on-demand ~/.agent-trunk/model-map.md (never deployed into target rules/) + Dashboard + -Lang ja -> en -> auto lifecycle
        $homeDir = Join-Path $work 'home'
        $trunkHome = Join-Path $homeDir '.agent-trunk'
        $cfgDir = [System.IO.Path]::Combine($homeDir, '.gemini', 'config')
        $rulesDir = Join-Path $cfgDir 'rules'
        $catPath = Get-ModelCatalogPath -GenericDir $script:GenericDir

        $mat1 = Invoke-MaterializeGeneratedRules -AgentTrunkHome $trunkHome -GenericDir $script:GenericDir -PresetName 'anthropic' -PresetPath $catPath -PresetSource 'built-in' -PresetKind 'catalog' -ResponseLang 'ja'
        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $homeDir -LangRulePath $mat1.LangRulePath -Timestamp '20261124_030000' 6>$null | Out-Null
        Save-TrunkConfig -AgentTrunkHome $trunkHome -BaseRepo $script:RepoRoot -BaseGenericDir $script:GenericDir -ExtraDirs @() -Preset 'anthropic' -PresetSource $mat1.PresetSource -Lang 'ja' -BudgetProfile 'economy'

        $modelMapPath = Join-Path $trunkHome 'model-map.md'
        Test-Path -LiteralPath $modelMapPath -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $rulesDir 'model-preset.md') | Should -BeFalse
        $mapText = [System.IO.File]::ReadAllText($modelMapPath, [System.Text.Encoding]::UTF8)
        $mapText.Contains('# Model Map: `anthropic` ') | Should -BeTrue
        $mapText.Contains('Claude Haiku 5.5') | Should -BeTrue
        [System.IO.File]::ReadAllText((Join-Path $rulesDir 'response-language.md'), [System.Text.Encoding]::UTF8) | Should -Match 'Always respond in Japanese'
        $savedCfg = Get-TrunkConfig -AgentTrunkHome $trunkHome
        $savedCfg.Exists | Should -BeTrue
        $savedCfg.Preset | Should -BeExactly 'anthropic'
        $savedCfg.PresetSource | Should -BeExactly 'built-in'
        $savedCfg.Lang | Should -BeExactly 'ja'
        $savedCfg.BudgetProfile | Should -BeExactly 'economy'

        $dashOut = (Show-ConsoleDashboard -SelectedTargets @('antigravity') -CommonHome $trunkHome -BudgetProfile 'economy' -PresetName 'anthropic' -PresetSource 'built-in' -ResponseLang 'ja' -ExtraDirs @() -DeployedPresetPath $mat1.PresetPath 6>&1) -join "`n"
        Assert-AsciiDashboard -WithModelMap -OutputText $dashOut -Label 'In-process Model Map Dashboard' -ExpectedTokens @($trunkHome, 'economy', 'anthropic (built-in ->', 'ja (response-language.md)', 'Claude Opus 5.5')

        # Switch -Lang en -> auto, switch to overlay file, then back to host-default (removes model-map.md)
        $mat2 = Invoke-MaterializeGeneratedRules -AgentTrunkHome $trunkHome -GenericDir $script:GenericDir -PresetName 'anthropic' -PresetPath $catPath -PresetSource 'built-in' -PresetKind 'catalog' -ResponseLang 'en'
        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $homeDir -LangRulePath $mat2.LangRulePath -Timestamp '20261124_030001' 6>$null | Out-Null
        [System.IO.File]::ReadAllText((Join-Path $rulesDir 'response-language.md'), [System.Text.Encoding]::UTF8) | Should -Match 'Always respond in English'

        $teamOverlayFile = [System.IO.Path]::Combine($p2Dir, 'presets', 'team-custom.md')
        $mat3 = Invoke-MaterializeGeneratedRules -AgentTrunkHome $trunkHome -GenericDir $script:GenericDir -PresetName 'team-custom' -PresetPath $teamOverlayFile -PresetSource 'overlay' -PresetKind 'file' -ResponseLang 'auto'
        Install-TargetOverlay -TargetId 'antigravity' -RepoRoot $script:RepoRoot -GenericDir $script:GenericDir -HomeDir $homeDir -ExtraDirs @($p2Dir) -LangRulePath $mat3.LangRulePath -Timestamp '20261124_030002' 6>$null | Out-Null
        Save-TrunkConfig -AgentTrunkHome $trunkHome -BaseRepo $script:RepoRoot -BaseGenericDir $script:GenericDir -ExtraDirs @($p2Dir) -Preset 'team-custom' -PresetSource $mat3.PresetSource -Lang 'auto' -BudgetProfile 'economy'
        Get-EntryAttrs (Join-Path $rulesDir 'response-language.md') | Should -BeNullOrEmpty
        Get-EntryAttrs ([System.IO.Path]::Combine($trunkHome, 'generated', 'rules', 'model-preset.md')) | Should -BeNullOrEmpty
        [System.IO.File]::ReadAllText($modelMapPath, [System.Text.Encoding]::UTF8) | Should -Match 'Team-Custom-Cmd'
        (Get-TrunkConfig -AgentTrunkHome $trunkHome).PresetSource | Should -BeExactly 'overlay'

        $mat4 = Invoke-MaterializeGeneratedRules -AgentTrunkHome $trunkHome -GenericDir $script:GenericDir -PresetName 'host-default' -PresetPath '' -PresetSource 'host-default' -PresetKind 'none' -ResponseLang 'auto'
        Test-Path -LiteralPath $modelMapPath | Should -BeFalse
        $dashHd = (Show-ConsoleDashboard -SelectedTargets @('antigravity') -CommonHome $trunkHome -BudgetProfile 'economy' -PresetName 'host-default' -PresetSource 'host-default' -ResponseLang 'auto' -ExtraDirs @() -DeployedPresetPath $mat4.PresetPath 6>&1) -join "`n"
        Assert-AsciiDashboard -OutputText $dashHd -Label 'In-process host-default Dashboard' -ExpectedTokens @($trunkHome, 'economy', 'host-default (use host-selected model)')
    }

    It 'non-interactive E2E rejects legacy -Preset google-S, migrates legacy custom override + auto-prunes target model-preset.md, and switches maps cleanly' {
        $pHome = Join-Path $script:TmpRoot 'preset-e2e-home'
        $pTrunkHome = Join-Path $pHome '.agent-trunk'
        $pEnv = New-IsolatedEnv -HomeDir $pHome -GitCfg (Join-Path $script:TmpRoot 'preset-e2e-gitconfig') -Overrides @{ AGENT_TRUNK_PRESET = '' }
        $pCfg = [System.IO.Path]::Combine($pHome, '.gemini', 'config')
        $pRules = Join-Path $pCfg 'rules'

        # Explicit legacy -Preset google-S fails closed with host-default + available presets listed
        $rLegacy = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook', '-Preset', 'google-S') -EnvMap $pEnv
        $rLegacy.ExitCode | Should -Not -Be 0
        ($rLegacy.Stderr + $rLegacy.Stdout) | Should -Match 'host-default'
        ($rLegacy.Stderr + $rLegacy.Stdout) | Should -Match 'google'

        # Seed initial install + legacy custom override state + legacy deployed target rules/model-preset.md
        $rInit = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook', '-Preset', 'anthropic', '-Lang', 'ja') -EnvMap $pEnv
        $rInit.ExitCode | Should -Be 0 -Because "stderr=$($rInit.Stderr)"
        $legacyGenDir = [System.IO.Path]::Combine($pTrunkHome, 'generated', 'rules')
        New-Item -ItemType Directory -Path $legacyGenDir -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $legacyGenDir 'model-preset.md'), "# Legacy custom override`n", $script:Utf8NoBom)
        $legacyTargetRule = Join-Path $pRules 'model-preset.md'
        [System.IO.File]::WriteAllText($legacyTargetRule, "# Legacy target model-preset`n", $script:Utf8NoBom)
        $legacyRuleHash = Get-FileSha256 $legacyTargetRule
        $mfSeed = [System.IO.File]::ReadAllText((Join-Path $pCfg '.agent-trunk-manifest.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $mfSeed.rules = @($mfSeed.rules) + @('model-preset.md')
        if ($null -eq $mfSeed.PSObject.Properties['copiedRuleHashes']) {
            $mfSeed | Add-Member -NotePropertyName 'copiedRuleHashes' -NotePropertyValue ([pscustomobject]@{})
        }
        $mfSeed.copiedRuleHashes | Add-Member -NotePropertyName 'model-preset.md' -NotePropertyValue $legacyRuleHash -Force
        [System.IO.File]::WriteAllText((Join-Path $pCfg '.agent-trunk-manifest.json'), (($mfSeed | ConvertTo-Json -Depth 10) + "`n"), $script:Utf8NoBom)
        $cfgSeed = [System.IO.File]::ReadAllText((Join-Path $pTrunkHome 'config.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $cfgSeed.presetSource = 'custom override'
        [System.IO.File]::WriteAllText((Join-Path $pTrunkHome 'config.json'), (($cfgSeed | ConvertTo-Json -Depth 10) + "`n"), $script:Utf8NoBom)

        # Non-interactive re-run warns on legacy custom override, deletes generated/rules/model-preset.md, auto-prunes target rules/model-preset.md, and regenerates clean anthropic model-map.md
        $rMig = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $pEnv
        $rMig.ExitCode | Should -Be 0 -Because "stderr=$($rMig.Stderr)"
        ($rMig.Stderr + $rMig.Stdout) | Should -Match 'custom override'
        Test-Path -LiteralPath (Join-Path $legacyGenDir 'model-preset.md') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $pRules 'model-preset.md') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $pTrunkHome 'model-map.md') -PathType Leaf | Should -BeTrue
        [System.IO.File]::ReadAllText((Join-Path $pTrunkHome 'model-map.md'), [System.Text.Encoding]::UTF8) | Should -Match '# Model Map: `anthropic`'
        Assert-AsciiDashboard -WithModelMap -OutputText $rMig.Stdout -Label 'Migrated E2E Dashboard' -ExpectedTokens @('economy', 'anthropic (built-in ->', 'ja (response-language.md)', 'Claude Opus 5.5')

        # Explicit -Preset google updates model-map.md while preserving lang=ja
        $rReset = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook', '-Preset', 'google') -EnvMap $pEnv
        $rReset.ExitCode | Should -Be 0 -Because "stderr=$($rReset.Stderr)"
        [System.IO.File]::ReadAllText((Join-Path $pTrunkHome 'model-map.md'), [System.Text.Encoding]::UTF8) | Should -Match '# Model Map: `google`'
        $cfgReset = [System.IO.File]::ReadAllText((Join-Path $pTrunkHome 'config.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $cfgReset.preset | Should -Be 'google'
        $cfgReset.presetSource | Should -Be 'built-in'
        $cfgReset.lang | Should -Be 'ja'
        $mReset = [System.IO.File]::ReadAllText((Join-Path $pCfg '.agent-trunk-manifest.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $mReset.PSObject.Properties['preset'] | Should -BeNullOrEmpty
        $mReset.PSObject.Properties['lang'] | Should -BeNullOrEmpty

        # Explicit -Preset host-default removes model-map.md cleanly
        $rHd = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook', '-Preset', 'host-default') -EnvMap $pEnv
        $rHd.ExitCode | Should -Be 0 -Because "stderr=$($rHd.Stderr)"
        Test-Path -LiteralPath (Join-Path $pTrunkHome 'model-map.md') | Should -BeFalse
        Assert-AsciiDashboard -OutputText $rHd.Stdout -Label 'Reset host-default Dashboard' -ExpectedTokens @('host-default (use host-selected model)', 'ja (response-language.md)')
    }

    It 'O(1) multi-target dispatch (-Target all) deploys all catalog targets non-interferingly with single common Git hook' {
        $multiHome = Join-Path $script:TmpRoot 'multi-all-home'
        $multiEnv = New-IsolatedEnv -HomeDir $multiHome -GitCfg (Join-Path $script:TmpRoot 'multi-all-gitconfig')
        $rMulti = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'all', '-NoPrompt') -EnvMap $multiEnv
        $rMulti.ExitCode | Should -Be 0 -Because "stderr=$($rMulti.Stderr)"
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.gemini', 'config', 'rules', 'principles.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.gemini', 'config', 'hooks.json')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.cursor', 'skills', 'lamp', 'SKILL.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.cursor', 'agents')) | Should -BeFalse
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.cursor', 'commands')) | Should -BeFalse
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.cursor', 'hooks.json')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.claude', 'CLAUDE.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.claude', 'skills', 'lamp', 'SKILL.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.claude', 'settings.json')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.codex', 'AGENTS.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.codex', 'skills', 'lamp', 'SKILL.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.config', 'opencode', 'AGENTS.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.config', 'opencode', 'skills', 'lamp', 'SKILL.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.copilot', 'copilot-instructions.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.copilot', 'skills', 'lamp', 'SKILL.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.gemini', 'GEMINI.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.gemini', 'skills', 'lamp', 'SKILL.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.qwen', 'QWEN.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.qwen', 'skills', 'lamp', 'SKILL.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.kimi-code', 'AGENTS.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.kimi-code', 'skills', 'lamp', 'SKILL.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.kiro', 'steering', 'AGENTS.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.kiro', 'skills', 'lamp', 'SKILL.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($multiHome, '.git-hooks', 'pre-commit')) -PathType Leaf | Should -BeTrue
    }

    It 'O(1) non-preset target (cursor only) ignores ambient AGENT_TRUNK_PRESET, updates config.json common fields preserving saved preset/lang, and enforces explicit -Preset' {
        $ambHome = Join-Path $script:TmpRoot 'amb-preset-home'
        $ambGit = Join-Path $script:TmpRoot 'amb-preset-gitconfig'
        $seedEnv = New-IsolatedEnv -HomeDir $ambHome -GitCfg $ambGit
        $rSeed = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-Preset', 'anthropic', '-Lang', 'ja', '-NoPrompt', '-SkipGitHook', '-SkipShellGuard') -EnvMap $seedEnv
        $rSeed.ExitCode | Should -Be 0 -Because "stderr=$($rSeed.Stderr)"

        $ambEnv = New-IsolatedEnv -HomeDir $ambHome -GitCfg $ambGit -Overrides @{ AGENT_TRUNK_PRESET = '../invalid-ambient' }
        $rAmb = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'cursor', '-BudgetProfile', 'full', '-NoPrompt', '-SkipGitHook', '-SkipShellGuard') -EnvMap $ambEnv
        $rAmb.ExitCode | Should -Be 0 -Because "stderr=$($rAmb.Stderr)"
        $rAmb.Stdout.Contains('N/A (cursor only)') | Should -BeTrue
        $ambCfg = [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($ambHome, '.agent-trunk', 'config.json')), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $ambCfg.preset | Should -Be 'anthropic'
        $ambCfg.presetSource | Should -Be 'built-in'
        $ambCfg.lang | Should -Be 'ja'
        $ambCfg.budgetProfile | Should -Be 'full'
        $ambCfg.baseGenericDir | Should -Be $script:GenericDir

        $cleanEnv = New-IsolatedEnv -HomeDir $ambHome -GitCfg $ambGit
        # Explicit valid -Preset/-Lang on cursor-only must NOT desynchronize config.json from model-map.md / generated/rules/
        $rCurExplicit = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'cursor', '-Preset', 'google', '-Lang', 'auto', '-NoPrompt', '-SkipGitHook', '-SkipShellGuard') -EnvMap $cleanEnv
        $rCurExplicit.ExitCode | Should -Be 0 -Because "stderr=$($rCurExplicit.Stderr)"
        $ambCfgAfter = [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($ambHome, '.agent-trunk', 'config.json')), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $ambCfgAfter.preset | Should -Be 'anthropic'
        $ambCfgAfter.presetSource | Should -Be 'built-in'
        $ambCfgAfter.lang | Should -Be 'ja'
        [System.IO.File]::ReadAllText(([System.IO.Path]::Combine($ambHome, '.agent-trunk', 'model-map.md')), [System.Text.Encoding]::UTF8) | Should -Match 'anthropic'

        (Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'cursor', '-NoPrompt', '-SkipGitHook', '-SkipShellGuard', '-Preset', 'overlay-only-preset') -EnvMap $cleanEnv).ExitCode | Should -Not -Be 0
        (Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'cursor', '-NoPrompt', '-SkipGitHook', '-SkipShellGuard', '-Preset', '../bad') -EnvMap $cleanEnv).ExitCode | Should -Not -Be 0
    }
}

# ---------------------------------------------------------------------------
# 7. Project initialization setup.ps1 suite
# ---------------------------------------------------------------------------
Describe 'Project initialization setup.ps1 suite' {
    It 'installs AGENTS.md/AUDIT.md, supports -Backup/-Force, scopes -ExtraDir to templates/, rejects empty -ExtraDir, and supports self-init' {
        $work = Join-Path $script:TmpRoot 'setup-suite'
        $sHome = Join-Path $work 'home'
        $sGit = Join-Path $work 'gitconfig'
        $sExtraA = Join-Path $work 'extra A'
        $sExtraB = Join-Path $work 'extra-B'
        $sExtraSelf = Join-Path $work 'extra-self'
        $projFresh = Join-Path $work 'proj-fresh'
        $projEnv = Join-Path $work 'proj-env'
        New-Item -ItemType Directory -Path (Join-Path $sExtraA 'templates'), (Join-Path $sExtraB 'rules'), (Join-Path $sExtraSelf 'rules'), $projFresh, $projEnv -Force | Out-Null
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($sExtraA, 'templates', 'AGENTS.md')), "# Custom PS AGENTS`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $sExtraB 'AGENTS.md'), "# Private Repo Own AGENTS (must NOT leak)`n", $script:Utf8NoBom)

        $baseEnv = New-IsolatedEnv -HomeDir $sHome -GitCfg $sGit
        (Invoke-PwshIsolated -ScriptPath $script:SetupPs1 -ScriptArgs @($projFresh) -EnvMap $baseEnv).ExitCode | Should -Be 0
        Test-Path -LiteralPath (Join-Path $projFresh 'AGENTS.md') -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $projFresh 'AUDIT.md') -PathType Leaf | Should -BeTrue

        [System.IO.File]::WriteAllText((Join-Path $projFresh 'AGENTS.md'), 'custom', $script:Utf8NoBom)
        (Invoke-PwshIsolated -ScriptPath $script:SetupPs1 -ScriptArgs @('-Backup', '-ExtraDir', $sExtraA, $projFresh) -EnvMap $baseEnv).ExitCode | Should -Be 0
        $baks = @(Get-ChildItem -LiteralPath $projFresh -File -Filter 'AGENTS.md.backup_*')
        $baks.Count | Should -Be 1
        [System.IO.File]::ReadAllText($baks[0].FullName) | Should -Be 'custom'
        [System.IO.File]::ReadAllText((Join-Path $projFresh 'AGENTS.md')) | Should -Match 'Custom PS AGENTS'

        (Invoke-PwshIsolated -ScriptPath $script:SetupPs1 -ScriptArgs @('-Force', '-ExtraDir', '', $projEnv) -EnvMap $baseEnv).ExitCode | Should -Not -Be 0

        $envExtraB = New-IsolatedEnv -HomeDir $sHome -GitCfg $sGit -ExtraEnv $sExtraB
        (Invoke-PwshIsolated -ScriptPath $script:SetupPs1 -ScriptArgs @('-Force', $projEnv) -EnvMap $envExtraB).ExitCode | Should -Be 0
        [System.IO.File]::ReadAllText((Join-Path $projEnv 'AGENTS.md')) | Should -Not -Match 'must NOT leak'

        $envSelf = New-IsolatedEnv -HomeDir $sHome -GitCfg $sGit -ExtraEnv $sExtraSelf
        (Invoke-PwshIsolated -ScriptPath $script:SetupPs1 -ScriptArgs @('-Force', $sExtraSelf) -EnvMap $envSelf).ExitCode | Should -Be 0
    }
}

# ---------------------------------------------------------------------------
# 8. Pester v5 pinning & read-only HOME regression tests (PESTER-01 .. PESTER-08)
# ---------------------------------------------------------------------------
Describe 'Pester v5 SHA-256 pinning and non-destructive runner' {
    BeforeAll {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $script:PesterWork = Join-Path $script:TmpRoot 'pester-regressions'
        New-Item -ItemType Directory -Path $script:PesterWork -Force | Out-Null

        $loadedPester = Get-Module -Name Pester | Select-Object -First 1
        if ($null -eq $loadedPester -or [string]::IsNullOrWhiteSpace($loadedPester.ModuleBase)) {
            throw 'Expected Pester module to be loaded during Core.Tests.ps1 execution.'
        }
        $script:LoadedPesterVer = $loadedPester.Version.ToString()

        $script:IsoPesterRepo = Join-Path $script:PesterWork 'iso-pester-repo'
        $isoLibDir = [System.IO.Path]::Combine($script:IsoPesterRepo, 'scripts', 'lib')
        $isoTestsDir = Join-Path $script:IsoPesterRepo 'tests'
        New-Item -ItemType Directory -Path $isoLibDir, $isoTestsDir -Force | Out-Null
        [System.IO.File]::Copy($script:CommonPs1, (Join-Path $isoLibDir 'common.ps1'), $true)
        $script:IsoRunPwshPs1 = Join-Path $isoTestsDir 'run_pwsh.ps1'
        [System.IO.File]::Copy($script:RunPwshPs1, $script:IsoRunPwshPs1, $true)

        $script:IsoPesterZip = Join-Path $script:PesterWork 'pester-local-offline.zip'
        if (Test-Path -LiteralPath $script:IsoPesterZip) { Remove-Item -LiteralPath $script:IsoPesterZip -Force }
        [System.IO.Compression.ZipFile]::CreateFromDirectory($loadedPester.ModuleBase, $script:IsoPesterZip)
        $isoZipSha = Get-FileSha256 $script:IsoPesterZip

        $isoManifestObj = [ordered]@{
            schemaVersion = 1
            version       = $script:LoadedPesterVer
            baseUrl       = 'https://example.invalid/pester'
            assets        = [ordered]@{
                any = [ordered]@{
                    file   = $script:LoadedPesterVer
                    sha256 = $isoZipSha
                    binary = 'Pester.psd1'
                }
            }
        }
        [System.IO.File]::WriteAllText((Join-Path $isoLibDir 'pester-release.json'), (($isoManifestObj | ConvertTo-Json -Depth 5) + "`n"), $script:Utf8NoBom)

        function Invoke-OfflineRunPwsh {
            param(
                [Parameter(Mandatory)][hashtable]$EnvMap,
                [string]$MiniTestPath = '',
                [string]$PesterDir = '',
                [switch]$EnsurePesterOnly,
                [switch]$InstallToHome,
                [Parameter(Mandatory)][string]$DlLogPath,
                [Parameter(Mandatory)][string]$IsolatedTempDir
            )
            $runEnv = @{}
            foreach ($k in $EnvMap.Keys) { $runEnv[$k] = $EnvMap[$k] }
            $runEnv['TMPDIR'] = $IsolatedTempDir
            $runEnv['TEMP'] = $IsolatedTempDir
            $runEnv['TMP'] = $IsolatedTempDir
            $runEnv['TEST_LOCAL_PESTER_ZIP'] = $script:IsoPesterZip
            $runEnv['TEST_ISO_RUN_PWSH'] = $script:IsoRunPwshPs1
            $runEnv['TEST_DL_LOG'] = $DlLogPath
            $runEnv['TEST_MINI_PATH'] = $MiniTestPath
            $runEnv['TEST_PESTER_DIR'] = $PesterDir
            $runEnv['TEST_ASSERT_PARENT_NO_PESTER'] = if ($MiniTestPath) { '1' } else { '0' }

            $argParts = New-Object System.Collections.Generic.List[string]
            if ($EnsurePesterOnly) { $argParts.Add('-EnsurePesterOnly') }
            if ($InstallToHome) { $argParts.Add('-InstallToHome') }
            if ($PesterDir) { $argParts.Add('-PesterDir $env:TEST_PESTER_DIR') }
            if ($MiniTestPath) { $argParts.Add('-Path $env:TEST_MINI_PATH') }
            $argJoin = $argParts -join ' '

            $cmd = @(
                '$ErrorActionPreference = ''Stop''',
                'function global:Invoke-WebRequest {',
                '    param([string]$Uri, [string]$OutFile, [int]$TimeoutSec)',
                '    [System.IO.File]::AppendAllText($env:TEST_DL_LOG, ($Uri + "`n"), [System.Text.UTF8Encoding]::new($false))',
                '    [System.IO.File]::Copy($env:TEST_LOCAL_PESTER_ZIP, $OutFile, $true)',
                '}',
                "& `$env:TEST_ISO_RUN_PWSH $argJoin",
                '$rc = if ($null -ne $LASTEXITCODE) { [int]$LASTEXITCODE } else { 0 }',
                'if ($env:TEST_ASSERT_PARENT_NO_PESTER -eq ''1'' -and (Get-Module -Name Pester)) {',
                '    [Console]::Error.WriteLine(''Parent pwsh imported Pester during test run.'')',
                '    exit 99',
                '}',
                'exit $rc'
            ) -join "`n"
            return Invoke-PwshIsolated -Command $cmd -WorkDir $script:IsoPesterRepo -EnvMap $runEnv
        }
    }

    It 'PESTER-01: Test-PesterManifestVersion matches exact version and rejects mismatch, corrupt, missing, and symlink manifests' {
        $vDir = Join-Path $script:PesterWork 'p01-manifests'
        $exactDir = Join-Path $vDir 'exact'
        $oldDir = Join-Path $vDir 'old'
        $corruptDir = Join-Path $vDir 'corrupt'
        $noKeyDir = Join-Path $vDir 'nokey'
        New-Item -ItemType Directory -Path $exactDir, $oldDir, $corruptDir, $noKeyDir -Force | Out-Null

        $exactPsd1 = Join-Path $exactDir 'Pester.psd1'
        [System.IO.File]::WriteAllText($exactPsd1, "@{ ModuleVersion = '5.7.1' }`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $oldDir 'Pester.psd1'), "@{ ModuleVersion = '5.6.0' }`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $corruptDir 'Pester.psd1'), "@{ ModuleVersion = '5.7.1'`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $noKeyDir 'Pester.psd1'), "@{ RootModule = 'Pester.psm1' }`n", $script:Utf8NoBom)

        Test-PesterManifestVersion -ManifestPath $exactPsd1 -ExpectedVersion '5.7.1' | Should -BeTrue
        Test-PesterManifestVersion -ManifestPath (Join-Path $oldDir 'Pester.psd1') -ExpectedVersion '5.7.1' | Should -BeFalse
        Test-PesterManifestVersion -ManifestPath (Join-Path $corruptDir 'Pester.psd1') -ExpectedVersion '5.7.1' | Should -BeFalse
        Test-PesterManifestVersion -ManifestPath (Join-Path $noKeyDir 'Pester.psd1') -ExpectedVersion '5.7.1' | Should -BeFalse
        Test-PesterManifestVersion -ManifestPath (Join-Path $vDir 'missing.psd1') -ExpectedVersion '5.7.1' | Should -BeFalse
        Test-PesterManifestVersion -ManifestPath $exactPsd1 -ExpectedVersion 'not-a-version' | Should -BeFalse

        $linkedParent = Join-Path $vDir 'linked-exact-dir'
        New-TestDirectoryLink -LinkPath $linkedParent -TargetPath $exactDir
        Test-PesterManifestVersion -ManifestPath (Join-Path $linkedParent 'Pester.psd1') -ExpectedVersion '5.7.1' | Should -BeFalse
    }

    It 'PESTER-02: Assert-SafePesterBasePath rejects empty, whitespace, NUL, relative, dot-segments, root, file, and reparse points' {
        $p02Dir = Join-Path $script:PesterWork 'p02-paths'
        $realDir = Join-Path $p02Dir 'real-dir'
        New-Item -ItemType Directory -Path $realDir -Force | Out-Null
        $regFile = Join-Path $p02Dir 'regular.txt'
        [System.IO.File]::WriteAllText($regFile, 'not-a-dir', $script:Utf8NoBom)
        $linkDir = Join-Path $p02Dir 'link-dir'
        New-TestDirectoryLink -LinkPath $linkDir -TargetPath $realDir

        $fsRoot = [System.IO.Path]::GetPathRoot($p02Dir)
        foreach ($bp in @(
            $null, '', '   ', (Join-Path $p02Dir ("bad" + [char]0 + "dir")),
            'relative/pester-dir',
            ($p02Dir + [System.IO.Path]::DirectorySeparatorChar + '.' + [System.IO.Path]::DirectorySeparatorChar + 'child'),
            ($p02Dir + [System.IO.Path]::DirectorySeparatorChar + '..' + [System.IO.Path]::DirectorySeparatorChar + 'escape'),
            $fsRoot, $regFile, $linkDir
        )) {
            { Assert-SafePesterBasePath -Path $bp -SourceName 'test-path' } | Should -Throw
            Test-SafePesterBasePath -Path $bp | Should -BeFalse
        }
        Assert-SafePesterBasePath -Path ($realDir + [System.IO.Path]::DirectorySeparatorChar) -SourceName 'test-path' | Should -Be $realDir
        Test-SafePesterBasePath -Path $realDir | Should -BeTrue
    }

    It 'PESTER-03..05: Find-PinnedPesterManifest & Install-PinnedPester enforce SHA-256, exact version, idempotency, and fail-closed overwrites' {
        $pDir = Join-Path $script:PesterWork 'p0305'
        $directOk = Join-Path $pDir 'direct-ok'
        $directBad = Join-Path $pDir 'direct-bad'
        $verBase = Join-Path $pDir 'ver-base'
        $verSub = [System.IO.Path]::Combine($verBase, 'Pester', '5.7.1')
        $goodSrc = Join-Path $pDir 'good-src'
        $wrongVerSrc = Join-Path $pDir 'wrong-ver-src'
        $installBase = Join-Path $pDir 'install-base'
        $dirtyBase = Join-Path $pDir 'dirty-base'
        $tamperBase = Join-Path $pDir 'tamper-base'
        $wrongVerBase = Join-Path $pDir 'wrong-ver-base'
        New-Item -ItemType Directory -Path $directOk, $directBad, $verSub, $goodSrc, $wrongVerSrc, $installBase, $dirtyBase, $tamperBase, $wrongVerBase -Force | Out-Null

        [System.IO.File]::WriteAllText((Join-Path $directOk 'Pester.psd1'), "@{ ModuleVersion = '5.7.1' }`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $directBad 'Pester.psd1'), "@{ ModuleVersion = '5.6.0' }`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $verSub 'Pester.psd1'), "@{ ModuleVersion = '5.7.1' }`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $goodSrc 'Pester.psd1'), "@{ ModuleVersion = '5.7.1' }`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $wrongVerSrc 'Pester.psd1'), "@{ ModuleVersion = '5.6.0' }`n", $script:Utf8NoBom)

        $goodZip = Join-Path $pDir 'good-pester.zip'
        $wrongVerZip = Join-Path $pDir 'wrong-ver-pester.zip'
        Compress-Archive -Path (Join-Path $goodSrc '*') -DestinationPath $goodZip -Force
        Compress-Archive -Path (Join-Path $wrongVerSrc '*') -DestinationPath $wrongVerZip -Force
        $goodSha = Get-FileSha256 $goodZip
        $wrongPrefix = if ($goodSha.StartsWith('0')) { '1' } else { '0' }
        $badSha = $wrongPrefix + $goodSha.Substring(1)

        $goodMeta = [pscustomobject]@{ Version = '5.7.1'; BaseUrl = 'https://example.invalid/pester'; File = '5.7.1'; Sha256 = $goodSha; Binary = 'Pester.psd1' }
        $tamperMeta = [pscustomobject]@{ Version = '5.7.1'; BaseUrl = 'https://example.invalid/pester'; File = '5.7.1'; Sha256 = $badSha; Binary = 'Pester.psd1' }
        $wrongVerMeta = [pscustomobject]@{ Version = '5.7.1'; BaseUrl = 'https://example.invalid/pester'; File = '5.7.1'; Sha256 = (Get-FileSha256 $wrongVerZip); Binary = 'Pester.psd1' }

        Find-PinnedPesterManifest -ReleaseMeta $goodMeta -BaseDir $verBase | Should -Be (Join-Path $verSub 'Pester.psd1')
        Find-PinnedPesterManifest -ReleaseMeta $goodMeta -BaseDir $directOk | Should -BeNullOrEmpty
        Find-PinnedPesterManifest -ReleaseMeta $goodMeta -BaseDir $directOk -AllowDirectModuleDir | Should -Be (Join-Path $directOk 'Pester.psd1')
        { Find-PinnedPesterManifest -ReleaseMeta $goodMeta -BaseDir $directBad -AllowDirectModuleDir } | Should -Throw '*mismatch*'

        # Tampered SHA-256 rejected with zero artifacts
        {
            & {
                param($ZipSrc, $MetaObj, $BasePath)
                function Invoke-WebRequest { param([string]$Uri, [string]$OutFile, [int]$TimeoutSec) [System.IO.File]::Copy($ZipSrc, $OutFile, $true) }
                Install-PinnedPester -ReleaseMeta $MetaObj -BaseDir $BasePath
            } $goodZip $tamperMeta $tamperBase
        } | Should -Throw '*SHA-256*'
        Test-Path -LiteralPath ([System.IO.Path]::Combine($tamperBase, 'Pester', '5.7.1')) | Should -BeFalse

        # Verified zip installs once and reuses idempotently
        $dlState = @{ Count = 0 }
        $expectedPath = [System.IO.Path]::Combine($installBase, 'Pester', '5.7.1', 'Pester.psd1')
        1..2 | ForEach-Object {
            $got = & {
                param($ZipSrc, $MetaObj, $BasePath, $Counter)
                function Invoke-WebRequest { param([string]$Uri, [string]$OutFile, [int]$TimeoutSec) $Counter.Count++; [System.IO.File]::Copy($ZipSrc, $OutFile, $true) }
                Install-PinnedPester -ReleaseMeta $MetaObj -BaseDir $BasePath
            } $goodZip $goodMeta $installBase $dlState
            $got | Should -Be $expectedPath
        }
        $dlState.Count | Should -Be 1

        # Dirty non-empty target & wrong-version zip refused
        $dirtyVerDir = [System.IO.Path]::Combine($dirtyBase, 'Pester', '5.7.1')
        New-Item -ItemType Directory -Path $dirtyVerDir -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $dirtyVerDir 'Pester.psd1'), "@{ ModuleVersion = '5.6.0' }`n", $script:Utf8NoBom)
        { Install-PinnedPester -ReleaseMeta $goodMeta -BaseDir $dirtyBase } | Should -Throw '*Refusing*'

        {
            & {
                param($ZipSrc, $MetaObj, $BasePath)
                function Invoke-WebRequest { param([string]$Uri, [string]$OutFile, [int]$TimeoutSec) [System.IO.File]::Copy($ZipSrc, $OutFile, $true) }
                Install-PinnedPester -ReleaseMeta $MetaObj -BaseDir $BasePath
            } $wrongVerZip $wrongVerMeta $wrongVerBase
        } | Should -Throw '*version pinning*'
        Test-Path -LiteralPath ([System.IO.Path]::Combine($wrongVerBase, 'Pester', '5.7.1')) | Should -BeFalse
    }

    It 'PESTER-06..07: run_pwsh.ps1 rejects targetless -EnsurePesterOnly, isolates read-only/wrong-version HOME, and reuses -PesterDir cleanly' {
        $p07Home = Join-Path $script:PesterWork 'p07-ro-home'
        $p07Modules = [System.IO.Path]::Combine($p07Home, '.local', 'share', 'powershell', 'Modules')
        $p07WrongVer = [System.IO.Path]::Combine($p07Modules, 'Pester', '5.6.0')
        $p07Temp = Join-Path $script:PesterWork 'p07-tmp'
        New-Item -ItemType Directory -Path $p07WrongVer, $p07Temp -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $p07WrongVer 'Pester.psd1'), "@{ ModuleVersion = '5.6.0' }`n", $script:Utf8NoBom)
        $p07Env = New-IsolatedEnv -HomeDir $p07Home -GitCfg $script:BaseGitCfg
        $modulesHashBefore = Get-DirectorySha256 $p07Modules

        # PESTER-06: targetless -EnsurePesterOnly fails closed
        (Invoke-PwshIsolated -ScriptPath $script:RunPwshPs1 -ScriptArgs @('-EnsurePesterOnly') -EnvMap $p07Env).ExitCode | Should -Not -Be 0
        (Get-DirectorySha256 $p07Modules) | Should -BeExactly $modulesHashBefore

        # PESTER-07: offline isolated temp run + explicit -PesterDir pre-install & reuse
        $miniTestPath = Join-Path $script:PesterWork 'Mini07.Tests.ps1'
        [System.IO.File]::WriteAllText($miniTestPath, "#Requires -Version 7.0`r`nDescribe 'Mini07' {`r`n    It 'passes offline' {`r`n        1 | Should -Be 1`r`n    }`r`n}`r`n", $script:Utf8NoBom)
        $p07DlLog = Join-Path $script:PesterWork 'p07-dl.log'
        $rMini = Invoke-OfflineRunPwsh -EnvMap $p07Env -MiniTestPath $miniTestPath -DlLogPath $p07DlLog -IsolatedTempDir $p07Temp
        $rMini.ExitCode | Should -Be 0 -Because "stdout=$($rMini.Stdout)`nstderr=$($rMini.Stderr)"
        $rMini.Stdout | Should -Match 'Tests Passed:\s*1'
        Test-Path -LiteralPath $p07DlLog -PathType Leaf | Should -BeTrue
        @(Get-ChildItem -LiteralPath $p07Temp -Force -Filter 'agent-trunk-pester-run-*').Count | Should -Be 0
        (Get-DirectorySha256 $p07Modules) | Should -BeExactly $modulesHashBefore

        $p07ExplicitDir = Join-Path $script:PesterWork 'p07-explicit-pester'
        $rExplicitEnsure = Invoke-OfflineRunPwsh -EnvMap $p07Env -PesterDir $p07ExplicitDir -EnsurePesterOnly -DlLogPath (Join-Path $script:PesterWork 'p07-exp-ens.log') -IsolatedTempDir $p07Temp
        $rExplicitEnsure.ExitCode | Should -Be 0 -Because "stderr=$($rExplicitEnsure.Stderr)"
        $expRunLog = Join-Path $script:PesterWork 'p07-exp-run.log'
        $rExplicitRun = Invoke-OfflineRunPwsh -EnvMap $p07Env -PesterDir $p07ExplicitDir -MiniTestPath $miniTestPath -DlLogPath $expRunLog -IsolatedTempDir $p07Temp
        $rExplicitRun.ExitCode | Should -Be 0 -Because "stderr=$($rExplicitRun.Stderr)"
        Test-Path -LiteralPath $expRunLog | Should -BeFalse
        @(Get-ChildItem -LiteralPath $p07Temp -Force -Filter 'agent-trunk-pester-run-*').Count | Should -Be 0
    }

    It 'PESTER-08: run_pwsh.ps1 rejects root & symlink/Junction HOME on -InstallToHome and falls back safely on default runs' {
        $p08Root = Join-Path $script:PesterWork 'p08-invalid-home'
        $p08Scratch = Join-Path $p08Root 'scratch-xdg'
        $p08Temp = Join-Path $p08Root 'tmp'
        $p08LinkTarget = Join-Path $p08Root 'symlink-target'
        $p08LinkModules = [System.IO.Path]::Combine($p08LinkTarget, '.local', 'share', 'powershell', 'Modules')
        $p08LinkHome = Join-Path $p08Root 'symlink-home'
        New-Item -ItemType Directory -Path $p08Scratch, $p08Temp, $p08LinkModules -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $p08LinkModules 'sentinel.txt'), "keep`n", $script:Utf8NoBom)
        New-TestDirectoryLink -LinkPath $p08LinkHome -TargetPath $p08LinkTarget

        $miniTestPath = Join-Path $p08Root 'Mini08.Tests.ps1'
        [System.IO.File]::WriteAllText($miniTestPath, "#Requires -Version 7.0`r`nDescribe 'Mini08' {`r`n    It 'passes via fallback' {`r`n        1 | Should -Be 1`r`n    }`r`n}`r`n", $script:Utf8NoBom)

        $rootHomePath = if ($env:OS -eq 'Windows_NT') { 'C:\' } else { '/' }
        $envRootHome = New-IsolatedEnv -HomeDir $p08Scratch -GitCfg $script:BaseGitCfg -Overrides @{ HOME = $rootHomePath; USERPROFILE = $rootHomePath }
        $envLinkHome = New-IsolatedEnv -HomeDir $p08Scratch -GitCfg $script:BaseGitCfg -Overrides @{ HOME = $p08LinkHome; USERPROFILE = $p08LinkHome }

        # 1) Root HOME -InstallToHome fails closed
        $dlA = Join-Path $p08Root 'dl-a.log'
        $rRootInstall = Invoke-OfflineRunPwsh -EnvMap $envRootHome -EnsurePesterOnly -InstallToHome -DlLogPath $dlA -IsolatedTempDir $p08Temp
        $rRootInstall.ExitCode | Should -Not -Be 0
        ($rRootInstall.Stderr + $rRootInstall.Stdout) | Should -Match 'HOME/USERPROFILE'
        Test-Path -LiteralPath $dlA | Should -BeFalse

        # 2) Symlink/Junction HOME -InstallToHome fails closed without touching target
        $linkModulesHashBefore = Get-DirectorySha256 $p08LinkModules
        $dlB = Join-Path $p08Root 'dl-b.log'
        $rLinkInstall = Invoke-OfflineRunPwsh -EnvMap $envLinkHome -EnsurePesterOnly -InstallToHome -DlLogPath $dlB -IsolatedTempDir $p08Temp
        $rLinkInstall.ExitCode | Should -Not -Be 0
        ($rLinkInstall.Stderr + $rLinkInstall.Stdout) | Should -Match 'HOME/USERPROFILE'
        Test-Path -LiteralPath $dlB | Should -BeFalse
        (Get-DirectorySha256 $p08LinkModules) | Should -BeExactly $linkModulesHashBefore

        # 3) Default run with symlink/Junction HOME safely ignores symlinked home and falls back to isolated temp Pester
        $probeFakeVerDir = [System.IO.Path]::Combine($p08LinkModules, 'Pester', $script:LoadedPesterVer)
        New-Item -ItemType Directory -Path $probeFakeVerDir -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $probeFakeVerDir 'Pester.psd1'), "@{ ModuleVersion = '$($script:LoadedPesterVer)' }`n", $script:Utf8NoBom)
        $linkProbeHashBefore = Get-DirectorySha256 $p08LinkModules
        $dlD = Join-Path $p08Root 'dl-d.log'
        $rLinkDefault = Invoke-OfflineRunPwsh -EnvMap $envLinkHome -MiniTestPath $miniTestPath -DlLogPath $dlD -IsolatedTempDir $p08Temp
        $rLinkDefault.ExitCode | Should -Be 0 -Because "stdout=$($rLinkDefault.Stdout)`nstderr=$($rLinkDefault.Stderr)"
        $rLinkDefault.Stdout | Should -Match 'Tests Passed:\s*1'
        Test-Path -LiteralPath $dlD -PathType Leaf | Should -BeTrue
        (Get-DirectorySha256 $p08LinkModules) | Should -BeExactly $linkProbeHashBefore
        @(Get-ChildItem -LiteralPath $p08Temp -Force -Filter 'agent-trunk-pester-run-*').Count | Should -Be 0
    }
}

# ---------------------------------------------------------------------------
# 9. Common home (~/.agent-trunk / AGENT_TRUNK_HOME), budgetProfile & Sync-ManagedRulesFile
# ---------------------------------------------------------------------------
Describe 'Common home, budgetProfile, and Sync-ManagedRulesFile' {
    It 'CH-01: Get-AgentTrunkHome honors AGENT_TRUNK_HOME override and fails closed on invalid or colliding paths' {
        $chRoot = Join-Path $script:TmpRoot 'ch-01'
        $chHome = Join-Path $chRoot 'home'
        $customHome = Join-Path $chRoot 'custom-trunk'
        $regFile = Join-Path $chRoot 'not-a-dir.txt'
        $symTarget = Join-Path $chRoot 'sym-target'
        $symPath = Join-Path $chRoot 'sym-home'
        New-Item -ItemType Directory -Path $chHome, $symTarget -Force | Out-Null
        [System.IO.File]::WriteAllText($regFile, 'file', $script:Utf8NoBom)
        New-TestDirectoryLink -LinkPath $symPath -TargetPath $symTarget

        # Default resolves to <HomeDir>/.agent-trunk
        $prevTrunkEnv = $env:AGENT_TRUNK_HOME
        try {
            Remove-Item Env:AGENT_TRUNK_HOME -ErrorAction SilentlyContinue
            Get-AgentTrunkHome -HomeDir $chHome -RepoRoot $script:RepoRoot | Should -Be (Join-Path $chHome '.agent-trunk')
            Get-AgentTrunkHome -HomeDir $chHome -RawOverride $customHome -RepoRoot $script:RepoRoot | Should -Be $customHome

            $fsRoot = [System.IO.Path]::GetPathRoot($chRoot)
            $badInputs = @(
                '', '   ', "line1`nline2", "line1`rline2",
                'relative/home', './trunk',
                ($chRoot + [System.IO.Path]::DirectorySeparatorChar + '..' + [System.IO.Path]::DirectorySeparatorChar + 'escape'),
                ($chRoot + [System.IO.Path]::DirectorySeparatorChar + '.' + [System.IO.Path]::DirectorySeparatorChar + 'child'),
                $fsRoot, $regFile, $symPath, $chHome, $script:RepoRoot,
                (Join-Path $script:RepoRoot 'templates'),
                ([System.IO.Path]::Combine($chHome, '.gemini', 'config')),
                (Join-Path $chHome '.cursor')
            )
            foreach ($bp in $badInputs) {
                { Get-AgentTrunkHome -HomeDir $chHome -RawOverride $bp -RepoRoot $script:RepoRoot } | Should -Throw -Because "invalid AGENT_TRUNK_HOME '$bp' must fail closed"
            }
        } finally {
            if ($null -eq $prevTrunkEnv) { Remove-Item Env:AGENT_TRUNK_HOME -ErrorAction SilentlyContinue } else { $env:AGENT_TRUNK_HOME = $prevTrunkEnv }
        }

        # E2E override writes config.json, model-map.md, generated/rules/, state/ to AGENT_TRUNK_HOME and leaves default ~/.agent-trunk untouched
        $chEnv = New-IsolatedEnv -HomeDir $chHome -GitCfg $script:BaseGitCfg -Overrides @{ AGENT_TRUNK_HOME = $customHome }
        $rCustom = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-Preset', 'anthropic', '-Lang', 'ja', '-BudgetProfile', 'full', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $chEnv
        $rCustom.ExitCode | Should -Be 0 -Because "stderr=$($rCustom.Stderr)"
        Test-Path -LiteralPath (Join-Path $customHome 'config.json') -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $customHome 'model-map.md') -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath ([System.IO.Path]::Combine($customHome, 'generated', 'rules', 'model-preset.md')) | Should -BeFalse
        Test-Path -LiteralPath ([System.IO.Path]::Combine($customHome, 'generated', 'rules', 'response-language.md')) -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $customHome 'state') -PathType Container | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $chHome '.agent-trunk') | Should -BeFalse
        Assert-AsciiDashboard -WithModelMap -OutputText $rCustom.Stdout -Label 'Custom AGENT_TRUNK_HOME Dashboard' -ExpectedTokens @($customHome, 'full', 'anthropic (built-in ->', 'ja (response-language.md)')

        # Whitespace AGENT_TRUNK_HOME (cross-OS), empty AGENT_TRUNK_HOME (POSIX; Windows maps '' env vars to unset, covered in-process above), and -ExtraDir collision fail closed
        $wsEnv = New-IsolatedEnv -HomeDir $chHome -GitCfg $script:BaseGitCfg -Overrides @{ AGENT_TRUNK_HOME = '   ' }
        (Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $wsEnv).ExitCode | Should -Not -Be 0
        if (-not $script:IsWinHost) {
            $emptyEnv = New-IsolatedEnv -HomeDir $chHome -GitCfg $script:BaseGitCfg -Overrides @{ AGENT_TRUNK_HOME = '' }
            (Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $emptyEnv).ExitCode | Should -Not -Be 0
        }
        (Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-ExtraDir', $customHome, '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $chEnv).ExitCode | Should -Not -Be 0
    }

    It 'CH-02: budgetProfile enforces CLI > env > config.json > economy precedence, persists across re-runs, and handles invalid inputs' {
        $bpHome = Join-Path $script:TmpRoot 'ch-02-home'
        $bpCfgPath = [System.IO.Path]::Combine($bpHome, '.agent-trunk', 'config.json')
        $bpEnv = New-IsolatedEnv -HomeDir $bpHome -GitCfg $script:BaseGitCfg

        # Default = economy
        $r1 = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $bpEnv
        $r1.ExitCode | Should -Be 0 -Because "stderr=$($r1.Stderr)"
        ([System.IO.File]::ReadAllText($bpCfgPath) | ConvertFrom-Json).budgetProfile | Should -Be 'economy'

        # Env sets full -> persisted
        $bpEnvFull = New-IsolatedEnv -HomeDir $bpHome -GitCfg $script:BaseGitCfg -Overrides @{ AGENT_TRUNK_BUDGET_PROFILE = 'FULL' }
        $r2 = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $bpEnvFull
        $r2.ExitCode | Should -Be 0 -Because "stderr=$($r2.Stderr)"
        ([System.IO.File]::ReadAllText($bpCfgPath) | ConvertFrom-Json).budgetProfile | Should -Be 'full'

        # Re-run without CLI/env preserves saved full
        $r3 = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $bpEnv
        $r3.ExitCode | Should -Be 0 -Because "stderr=$($r3.Stderr)"
        ([System.IO.File]::ReadAllText($bpCfgPath) | ConvertFrom-Json).budgetProfile | Should -Be 'full'

        # CLI overrides env (economy beats env=full)
        $r4 = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-BudgetProfile', 'economy', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $bpEnvFull
        $r4.ExitCode | Should -Be 0 -Because "stderr=$($r4.Stderr)"
        ([System.IO.File]::ReadAllText($bpCfgPath) | ConvertFrom-Json).budgetProfile | Should -Be 'economy'

        # Invalid CLI and invalid env fail closed
        (Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-BudgetProfile', 'turbo', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $bpEnv).ExitCode | Should -Not -Be 0
        $bpEnvBad = New-IsolatedEnv -HomeDir $bpHome -GitCfg $script:BaseGitCfg -Overrides @{ AGENT_TRUNK_BUDGET_PROFILE = 'unlimited' }
        (Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $bpEnvBad).ExitCode | Should -Not -Be 0

        # Corrupted budgetProfile in config.json warns and falls back to economy
        $cfgObj = [System.IO.File]::ReadAllText($bpCfgPath) | ConvertFrom-Json
        $cfgObj.budgetProfile = 'bogus-saved'
        [System.IO.File]::WriteAllText($bpCfgPath, (($cfgObj | ConvertTo-Json -Depth 6) + "`n"), $script:Utf8NoBom)
        $rWarn = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $bpEnv
        $rWarn.ExitCode | Should -Be 0 -Because "stderr=$($rWarn.Stderr)"
        $rWarn.Stderr | Should -Match 'bogus-saved'
        ([System.IO.File]::ReadAllText($bpCfgPath) | ConvertFrom-Json).budgetProfile | Should -Be 'economy'
    }

    It 'CH-03: Sync-ManagedRulesFile handles create, idempotent re-run, block update, .bak append, and fail-closed broken markers' {
        $mbWork = Join-Path $script:TmpRoot 'ch-03-managed-block'
        New-Item -ItemType Directory -Path $mbWork -Force | Out-Null

        $rule1 = Join-Path $mbWork 'rule1.md'
        $rule2 = Join-Path $mbWork 'rule2.md'
        $rule2v2 = Join-Path $mbWork 'rule2_v2.md'
        [System.IO.File]::WriteAllText($rule1, "---`ntrigger: always_on`ndescription: Rule one`n---`n`n# Rule One`n`nAlpha body line.`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText($rule2, "---`ntrigger: always_on`n---`n# Rule Two`n`nBeta body line.`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText($rule2v2, "---`ntrigger: always_on`n---`n# Rule Two Updated`n`nGamma body line.`n", $script:Utf8NoBom)

        # 1. Create new file with frontmatter stripped & markers wrapped
        $fresh = Join-Path $mbWork 'fresh.md'
        Sync-ManagedRulesFile -DestPath $fresh -RuleFiles @($rule1, $rule2) -Timestamp '20261125_000001' 6>$null
        Test-Path -LiteralPath $fresh -PathType Leaf | Should -BeTrue
        $freshText = [System.IO.File]::ReadAllText($fresh, [System.Text.Encoding]::UTF8)
        $freshText.Contains('<!-- BEGIN agent-trunk managed rules -->') | Should -BeTrue
        $freshText.Contains('<!-- END agent-trunk managed rules -->') | Should -BeTrue
        $freshText.Contains('# Rule One') | Should -BeTrue
        $freshText.Contains('# Rule Two') | Should -BeTrue
        $freshText.Contains('trigger: always_on') | Should -BeFalse

        # 2. Idempotent re-run produces zero diff, zero [update], and zero .bak
        $idemOut = (Sync-ManagedRulesFile -DestPath $fresh -RuleFiles @($rule1, $rule2) -Timestamp '20261125_000002' 6>&1) -join "`n"
        $idemOut | Should -BeNullOrEmpty
        [System.IO.File]::ReadAllText($fresh, [System.Text.Encoding]::UTF8) | Should -BeExactly $freshText
        Test-Path -LiteralPath "$fresh.20261125_000002.bak" | Should -BeFalse

        # 3. Update existing managed block preserving surrounding user content
        $surrounded = Join-Path $mbWork 'surrounded.md'
        $surrOrig = "# User Header`n`nKeep top note.`n`n<!-- BEGIN agent-trunk managed rules -->`nold managed body`n<!-- END agent-trunk managed rules -->`n`n# User Footer`n`nKeep bottom note.`n"
        [System.IO.File]::WriteAllText($surrounded, $surrOrig, $script:Utf8NoBom)
        Sync-ManagedRulesFile -DestPath $surrounded -RuleFiles @($rule1, $rule2v2) -Timestamp '20261125_000003' 6>$null
        $surrAfter = [System.IO.File]::ReadAllText($surrounded, [System.Text.Encoding]::UTF8)
        $surrAfter.Contains('# User Header') | Should -BeTrue
        $surrAfter.Contains('Keep top note.') | Should -BeTrue
        $surrAfter.Contains('# Rule Two Updated') | Should -BeTrue
        $surrAfter.Contains('# User Footer') | Should -BeTrue
        $surrAfter.Contains('Keep bottom note.') | Should -BeTrue
        $surrAfter.Contains('old managed body') | Should -BeFalse
        Test-Path -LiteralPath "$surrounded.20261125_000003.bak" | Should -BeFalse

        # 4. Existing unmanaged user file (no trailing newline): creates .bak and appends block keeping 100% existing bytes
        $existing = Join-Path $mbWork 'existing.md'
        $existingOrig = "# My Custom Instructions`nDo not lose this line"
        [System.IO.File]::WriteAllText($existing, $existingOrig, $script:Utf8NoBom)
        Sync-ManagedRulesFile -DestPath $existing -RuleFiles @($rule1) -Timestamp '20261125_000004' 6>$null
        Test-Path -LiteralPath "$existing.20261125_000004.bak" -PathType Leaf | Should -BeTrue
        [System.IO.File]::ReadAllText("$existing.20261125_000004.bak", [System.Text.Encoding]::UTF8) | Should -BeExactly $existingOrig
        $existingAfter = [System.IO.File]::ReadAllText($existing, [System.Text.Encoding]::UTF8)
        $existingAfter.StartsWith($existingOrig) | Should -BeTrue
        $existingAfter.Contains('<!-- BEGIN agent-trunk managed rules -->') | Should -BeTrue
        $existingAfter.Contains('# Rule One') | Should -BeTrue

        # Second run is unchanged (zero extra .bak)
        $idem2Out = (Sync-ManagedRulesFile -DestPath $existing -RuleFiles @($rule1) -Timestamp '20261125_000005' 6>&1) -join "`n"
        $idem2Out | Should -BeNullOrEmpty
        Test-Path -LiteralPath "$existing.20261125_000005.bak" | Should -BeFalse

        # 5. Fail-closed on all 6 corrupted marker shapes (zero file mutation, zero .bak)
        $badCases = [ordered]@{
            missing_end   = "top`n<!-- BEGIN agent-trunk managed rules -->`nbody`n"
            missing_begin = "top`n<!-- END agent-trunk managed rules -->`nbody`n"
            dup_begin     = "<!-- BEGIN agent-trunk managed rules -->`n<!-- BEGIN agent-trunk managed rules -->`n<!-- END agent-trunk managed rules -->`n"
            dup_end       = "<!-- BEGIN agent-trunk managed rules -->`n<!-- END agent-trunk managed rules -->`n<!-- END agent-trunk managed rules -->`n"
            reversed      = "<!-- END agent-trunk managed rules -->`n<!-- BEGIN agent-trunk managed rules -->`n"
            inline_bad    = "prefix <!-- BEGIN agent-trunk managed rules -->`n<!-- END agent-trunk managed rules -->`n"
        }
        foreach ($name in $badCases.Keys) {
            $badFile = Join-Path $mbWork "bad_$name.md"
            [System.IO.File]::WriteAllText($badFile, $badCases[$name], $script:Utf8NoBom)
            { Sync-ManagedRulesFile -DestPath $badFile -RuleFiles @($rule1) -Timestamp '20261125_000006' 3>$null } | Should -Throw -Because "broken marker case '$name' must fail closed"
            [System.IO.File]::ReadAllText($badFile, [System.Text.Encoding]::UTF8) | Should -BeExactly $badCases[$name]
            Test-Path -LiteralPath "$badFile.20261125_000006.bak" | Should -BeFalse
        }

        # 6. Fail-closed when input rule body itself contains reserved BEGIN/END markers
        $ruleWithBegin = Join-Path $mbWork 'rule_has_begin.md'
        $ruleWithEnd = Join-Path $mbWork 'rule_has_end.md'
        [System.IO.File]::WriteAllText($ruleWithBegin, "Doc: <!-- BEGIN agent-trunk managed rules -->`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText($ruleWithEnd, "Doc: <!-- END agent-trunk managed rules -->`n", $script:Utf8NoBom)
        $neverWritten = Join-Path $mbWork 'never_written.md'
        foreach ($badRule in @($ruleWithBegin, $ruleWithEnd)) {
            { Sync-ManagedRulesFile -DestPath $neverWritten -RuleFiles @($badRule) -Timestamp '20261125_000007' } | Should -Throw -Because "rule containing marker '$badRule' must fail closed"
            Test-Path -LiteralPath $neverWritten | Should -BeFalse
            Test-Path -LiteralPath "$neverWritten.20261125_000007.bak" | Should -BeFalse
        }
    }

    It 'validates backlogThreshold / backlogAutoTrigger precedence, Sync-OverlayManagedRulesFile order, guard-shell hook-specific protocol, and stop-backlog.ps1 I/O boundaries' {
        $blHome = Join-Path $script:TmpRoot 'bl-home'
        $blTrunk = Join-Path $blHome '.agent-trunk'
        $blEnv = New-IsolatedEnv -HomeDir $blHome -GitCfg (Join-Path $script:TmpRoot 'bl-git')

        # 1. Precedence: CLI > env > config.json > defaults (3 / notify)
        $rDef = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipGitHook', '-SkipShellGuard') -EnvMap $blEnv
        $rDef.ExitCode | Should -Be 0 -Because "stderr=$($rDef.Stderr)"
        $cfg1 = Get-TrunkConfig -AgentTrunkHome $blTrunk
        $cfg1.BacklogThreshold | Should -Be '3'
        $cfg1.BacklogAutoTrigger | Should -Be 'notify'

        $rCli = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-BacklogThreshold', '5', '-BacklogAutoTrigger', 'evolve', '-NoPrompt', '-SkipGitHook', '-SkipShellGuard') -EnvMap $blEnv
        $rCli.ExitCode | Should -Be 0 -Because "stderr=$($rCli.Stderr)"
        $cfg2 = Get-TrunkConfig -AgentTrunkHome $blTrunk
        $cfg2.BacklogThreshold | Should -Be '5'
        $cfg2.BacklogAutoTrigger | Should -Be 'evolve'

        # Re-run without flags preserves saved values
        $rKeep = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipGitHook', '-SkipShellGuard') -EnvMap $blEnv
        $rKeep.ExitCode | Should -Be 0
        (Get-TrunkConfig -AgentTrunkHome $blTrunk).BacklogThreshold | Should -Be '5'
        (Get-TrunkConfig -AgentTrunkHome $blTrunk).BacklogAutoTrigger | Should -Be 'evolve'

        # Invalid CLI/env fail closed (in-process empty + subprocess whitespace/bad)
        { ConvertTo-NormalizedBacklogThreshold -RawValue '' } | Should -Throw
        { ConvertTo-NormalizedBacklogThreshold -RawValue '0' } | Should -Throw
        { ConvertTo-NormalizedBacklogThreshold -RawValue '03' } | Should -Throw
        { ConvertTo-NormalizedBacklogThreshold -RawValue '-2' } | Should -Throw
        { ConvertTo-NormalizedBacklogAutoTrigger -RawValue '' } | Should -Throw
        { ConvertTo-NormalizedBacklogAutoTrigger -RawValue 'auto' } | Should -Throw
        $badEnv = New-IsolatedEnv -HomeDir $blHome -GitCfg (Join-Path $script:TmpRoot 'bl-git') -Overrides @{ AGENT_TRUNK_BACKLOG_THRESHOLD = '   ' }
        (Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipGitHook', '-SkipShellGuard') -EnvMap $badEnv).ExitCode | Should -Not -Be 0

        # Corrupted saved config.json values warn and fall back to defaults (3 / notify)
        Resolve-BacklogThreshold -SavedBacklogThreshold 'bad' | Should -Be 3
        Resolve-BacklogAutoTrigger -SavedBacklogAutoTrigger 'bad' | Should -Be 'notify'

        # 2. Sync-OverlayManagedRulesFile canonical ordering & last-wins overlay (100% model-agnostic)
        $ovWork = Join-Path $script:TmpRoot 'ov-managed'
        $ovExtra = Join-Path $ovWork 'extra'
        New-Item -ItemType Directory -Path (Join-Path $ovExtra 'rules') -Force | Out-Null
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($ovExtra, 'rules', 'roots.md')), "---`ntrigger: always_on`ndescription: Custom taste`n---`n`n# Custom Taste Override`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($ovExtra, 'rules', 'aa-extra.md')), "# Extra A`n", $script:Utf8NoBom)
        $ovDest = Join-Path $ovWork 'merged.md'
        Sync-OverlayManagedRulesFile -DestPath $ovDest -GenericDir $script:GenericDir -ExtraDirs @($ovExtra) -Timestamp '20261125_020000' 6>$null
        $mergedText = [System.IO.File]::ReadAllText($ovDest, [System.Text.Encoding]::UTF8)
        $mergedText.Contains('# Custom Taste Override') | Should -BeTrue
        $mergedText.Contains('Model Preset:') | Should -BeFalse
        $mergedText.Contains('Model Map:') | Should -BeFalse
        $mergedText.IndexOf('# agent-trunk Core Principles') | Should -BeLessThan $mergedText.IndexOf('# Model Routing Constitution')
        $mergedText.IndexOf('# Model Routing Constitution') | Should -BeLessThan $mergedText.IndexOf('# Custom Taste Override')
        $mergedText.IndexOf('# Custom Taste Override') | Should -BeLessThan $mergedText.IndexOf('# Extra A')

        # 3. guard-shell.ps1 -Protocol hook-specific (deny JSON vs empty stdout on non-deny)
        $gPs1 = [System.IO.Path]::Combine($script:GenericDir, 'hooks', 'guard-shell.ps1')
        $rGDeny = Invoke-PwshWithStdin -ScriptPath $gPs1 -ExtraArgs @('-Protocol', 'hook-specific') -StdinText (@{ tool_input = @{ command = 'git reset --hard HEAD~1' }; cwd = $script:RepoRoot } | ConvertTo-Json -Compress)
        $rGDeny.ExitCode | Should -Be 0
        ($rGDeny.Stdout | ConvertFrom-Json).hookSpecificOutput.permissionDecision | Should -Be 'deny'
        $rGPass = Invoke-PwshWithStdin -ScriptPath $gPs1 -ExtraArgs @('-Protocol', 'hook-specific') -StdinText (@{ tool_input = @{ command = 'git status' }; cwd = $script:RepoRoot } | ConvertTo-Json -Compress)
        $rGPass.ExitCode | Should -Be 0
        $rGPass.Stdout.Trim() | Should -BeNullOrEmpty

        # 4. stop-backlog.ps1 I/O boundaries (absent, empty, <threshold, fenced headings ignored, >=threshold, consumed reset, loop guard, protocols, bad env fallback)
        $stopPs1 = [System.IO.Path]::Combine($script:GenericDir, 'hooks', 'stop-backlog.ps1')
        $sbHome = Join-Path $script:TmpRoot 'sb-trunk'
        $sbEvo = Join-Path $sbHome 'evolution'
        $sbFile = Join-Path $sbEvo 'backlog.md'
        New-Item -ItemType Directory -Path $sbEvo -Force | Out-Null
        $sbBaseEnv = @{ AGENT_TRUNK_HOME = $sbHome; AGENT_TRUNK_BACKLOG_THRESHOLD = $null; AGENT_TRUNK_BACKLOG_AUTO_TRIGGER = $null; AGENT_TRUNK_STOP_HOOK_ACTIVE = $null }

        # Absent & empty -> silent exit 0
        (Invoke-PwshWithStdin -ScriptPath $stopPs1 -ExtraArgs @('-Protocol', 'hook-stop') -StdinText '{}' -EnvMap $sbBaseEnv).Stdout.Trim() | Should -BeNullOrEmpty
        [System.IO.File]::WriteAllText($sbFile, '', $script:Utf8NoBom)
        (Invoke-PwshWithStdin -ScriptPath $stopPs1 -ExtraArgs @('-Protocol', 'hook-stop') -StdinText '{}' -EnvMap $sbBaseEnv).Stdout.Trim() | Should -BeNullOrEmpty

        # 2 real entries + fenced fake headings (backticks and tildes) -> still 2 < 3 -> silent
        $bt3 = [string]::new([char]96, 3)
        $twoPlusFenced = "## [2026-11-20] Real 1`n${bt3}markdown`n## [2026-11-21] Fake Inside Backticks`n${bt3}`n~~~`n## [2026-11-22] Fake Inside Tildes`n~~~`n## [2026-11-23] Real 2`n"
        [System.IO.File]::WriteAllText($sbFile, $twoPlusFenced, $script:Utf8NoBom)
        (Invoke-PwshWithStdin -ScriptPath $stopPs1 -ExtraArgs @('-Protocol', 'hook-stop') -StdinText '{}' -EnvMap $sbBaseEnv).Stdout.Trim() | Should -BeNullOrEmpty

        # 4-space indented ``` does NOT open a fence (CommonMark); append 3rd real entry -> triggers notify across plain / hook-stop / followup
        [System.IO.File]::WriteAllText($sbFile, ($twoPlusFenced + "    ${bt3}`n## [2026-11-24] Real 3`n"), $script:Utf8NoBom)
        (Invoke-PwshWithStdin -ScriptPath $stopPs1 -ExtraArgs @('-Protocol', 'plain') -StdinText '' -EnvMap $sbBaseEnv).Stdout | Should -Match '3 pending entries \(threshold: 3\)'
        $hsNotify = (Invoke-PwshWithStdin -ScriptPath $stopPs1 -ExtraArgs @('-Protocol', 'hook-stop') -StdinText '{"stop_hook_active":false}' -EnvMap $sbBaseEnv).Stdout | ConvertFrom-Json
        $hsNotify.systemMessage | Should -Match '3 pending entries'
        $hsNotify.PSObject.Properties['decision'] | Should -BeNullOrEmpty

        $rFuNotify = Invoke-PwshWithStdin -ScriptPath $stopPs1 -ExtraArgs @('-Protocol', 'followup') -StdinText '{"loop_count":0}' -EnvMap $sbBaseEnv
        $rFuNotify.Stdout.Trim() | Should -BeExactly '{}'
        $rFuNotify.Stderr | Should -Match '3 pending entries'

        # Opt-in evolve mode emits decision=block (hook-stop) and followup_message (followup)
        $evolveEnv = @{ AGENT_TRUNK_HOME = $sbHome; AGENT_TRUNK_BACKLOG_AUTO_TRIGGER = 'evolve'; AGENT_TRUNK_STOP_HOOK_ACTIVE = $null }
        $hsEvolve = (Invoke-PwshWithStdin -ScriptPath $stopPs1 -ExtraArgs @('-Protocol', 'hook-stop') -StdinText '{"stop_hook_active":false}' -EnvMap $evolveEnv).Stdout | ConvertFrom-Json
        $hsEvolve.decision | Should -Be 'block'
        $hsEvolve.reason | Should -Match 'evolve-trunk'
        $fuEvolve = (Invoke-PwshWithStdin -ScriptPath $stopPs1 -ExtraArgs @('-Protocol', 'followup') -StdinText '{"loop_count":0}' -EnvMap $evolveEnv).Stdout | ConvertFrom-Json
        $fuEvolve.followup_message | Should -Match 'evolve-trunk'

        # Loop guards: stop_hook_active: true, loop_count >= 1, and AGENT_TRUNK_STOP_HOOK_ACTIVE=1 -> silent exit 0
        (Invoke-PwshWithStdin -ScriptPath $stopPs1 -ExtraArgs @('-Protocol', 'hook-stop') -StdinText '{"stop_hook_active":true}' -EnvMap $evolveEnv).Stdout.Trim() | Should -BeNullOrEmpty
        (Invoke-PwshWithStdin -ScriptPath $stopPs1 -ExtraArgs @('-Protocol', 'followup') -StdinText '{"loop_count":1}' -EnvMap $evolveEnv).Stdout.Trim() | Should -BeNullOrEmpty
        $activeEnv = @{ AGENT_TRUNK_HOME = $sbHome; AGENT_TRUNK_BACKLOG_AUTO_TRIGGER = 'evolve'; AGENT_TRUNK_STOP_HOOK_ACTIVE = '1' }
        (Invoke-PwshWithStdin -ScriptPath $stopPs1 -ExtraArgs @('-Protocol', 'hook-stop') -StdinText '{}' -EnvMap $activeEnv).Stdout.Trim() | Should -BeNullOrEmpty

        # Invalid env threshold falls back safely to 3 with stderr warning and exit 0
        $badThEnv = @{ AGENT_TRUNK_HOME = $sbHome; AGENT_TRUNK_BACKLOG_THRESHOLD = 'zero'; AGENT_TRUNK_BACKLOG_AUTO_TRIGGER = 'bogus'; AGENT_TRUNK_STOP_HOOK_ACTIVE = $null }
        $rBadTh = Invoke-PwshWithStdin -ScriptPath $stopPs1 -ExtraArgs @('-Protocol', 'hook-stop') -StdinText '{}' -EnvMap $badThEnv
        $rBadTh.ExitCode | Should -Be 0
        $rBadTh.Stderr | Should -Match 'falling back to 3'
        ($rBadTh.Stdout | ConvertFrom-Json).systemMessage | Should -Match '3 pending entries \(threshold: 3\)'

        # Consuming entries drops below threshold -> silent again
        [System.IO.File]::WriteAllText($sbFile, "## [2026-11-24] Real 3`n", $script:Utf8NoBom)
        (Invoke-PwshWithStdin -ScriptPath $stopPs1 -ExtraArgs @('-Protocol', 'hook-stop') -StdinText '{}' -EnvMap $sbBaseEnv).Stdout.Trim() | Should -BeNullOrEmpty
    }
}

# ---------------------------------------------------------------------------
# 11. T7 installer UX, nested-dir detection, change counters, & -Detail flag
# ---------------------------------------------------------------------------
Describe 'T7 installer UX, target detection, change counters, and -Detail flag' {
    It 'detects synced/detected status without false-positive on nested .gemini/config vs .gemini and validates Resolve-TargetSelection ranges/d/a/-SoftError' {
        $t7Work = Join-Path $script:TmpRoot 't7-detect'
        $t7Home = Join-Path $t7Work 'home'
        $t7Git = Join-Path $t7Work 'gitconfig'
        New-Item -ItemType Directory -Path (Join-Path $t7Home '.gemini/config'), (Join-Path $t7Home '.claude') -Force | Out-Null
        [System.IO.File]::WriteAllText($t7Git, '', $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($t7Home, '.gemini', 'config', '.agent-trunk-manifest.json')), '{"schemaVersion":1,"mode":"overlay","rules":[],"skills":[]}' + "`n", $script:Utf8NoBom)

        $detectProbe = Join-Path $t7Work 'probe-detect.ps1'
        $detectBody = @(
            '#Requires -Version 7.0',
            'param([string]$RepoRoot, [string]$HomeDir)',
            '. (Join-Path (Join-Path (Join-Path $RepoRoot ''scripts'') ''lib'') ''common.ps1'')',
            '$cat = Get-TargetCatalogPath -RepoRoot $RepoRoot',
            '$res = [ordered]@{',
            '    agyBefore    = Get-TargetInstallStatus -TargetId ''antigravity'' -HomeDir $HomeDir -CatalogPath $cat',
            '    geminiBefore = Get-TargetInstallStatus -TargetId ''gemini'' -HomeDir $HomeDir -CatalogPath $cat',
            '    claudeBefore = Get-TargetInstallStatus -TargetId ''claude'' -HomeDir $HomeDir -CatalogPath $cat',
            '}',
            '[System.IO.File]::WriteAllText((Join-Path (Join-Path $HomeDir ''.gemini'') ''GEMINI.md''), "# Gemini`n", (New-Object System.Text.UTF8Encoding $false))',
            '$res[''geminiAfter''] = Get-TargetInstallStatus -TargetId ''gemini'' -HomeDir $HomeDir -CatalogPath $cat',
            '$res | ConvertTo-Json -Compress'
        ) -join "`r`n"
        [System.IO.File]::WriteAllText($detectProbe, $detectBody + "`r`n", $script:Utf8NoBom)

        $cleanPathEnv = New-IsolatedEnv -HomeDir $t7Home -GitCfg $t7Git
        $cleanPathEnv['PATH'] = Split-Path -Parent $script:HelperPwshExe
        $rDet = Invoke-PwshIsolated -ScriptPath $detectProbe -ScriptArgs @('-RepoRoot', $script:RepoRoot, '-HomeDir', $t7Home) -EnvMap $cleanPathEnv
        $rDet.ExitCode | Should -Be 0 -Because "stderr=$($rDet.Stderr)"
        $detObj = $rDet.Stdout.Trim() | ConvertFrom-Json
        $detObj.agyBefore | Should -BeExactly 'synced'
        $detObj.geminiBefore | Should -BeExactly '' -Because 'nested .gemini/config must not trigger false-positive [detected] on parent .gemini'
        $detObj.claudeBefore | Should -BeExactly 'detected'
        $detObj.geminiAfter | Should -BeExactly 'detected'

        # AST-extract Resolve-TargetSelection and Resolve-InteractivePreset from install.ps1
        $instTokens = $null
        $instErrors = $null
        $instAst = [System.Management.Automation.Language.Parser]::ParseFile($script:InstallPs1, [ref]$instTokens, [ref]$instErrors)
        $instErrors.Count | Should -Be 0
        $resolveTgtAst = $instAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Resolve-TargetSelection' }, $true)
        $resolveTgtAst | Should -Not -BeNullOrEmpty
        $resolvePresetAst = $instAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Resolve-InteractivePreset' }, $true)
        $resolvePresetAst | Should -Not -BeNullOrEmpty

        $tgtProbe = Join-Path $t7Work 'probe-target-selection.ps1'
        $tgtBody = @(
            '#Requires -Version 7.0',
            'param([string]$RepoRoot)',
            '. (Join-Path (Join-Path (Join-Path $RepoRoot ''scripts'') ''lib'') ''common.ps1'')',
            'Initialize-UiStyle',
            '$CatalogTargetIds = Get-TargetIds -CatalogPath (Get-TargetCatalogPath -RepoRoot $RepoRoot)',
            '$TargetListSlash = ($CatalogTargetIds -join '' / '') + '' / all''',
            '$InstallMessages = @{ ErrInvalidTgt = "Error: invalid -Target value (expected: $TargetListSlash): "; ErrInvalidPresetChoice = ''Error: invalid preset choice: '' }',
            $resolveTgtAst.Extent.Text,
            $resolvePresetAst.Extent.Text,
            '$rRange  = Resolve-TargetSelection -RawTargets @(''1-3'') -AllowNumbers $true -SoftError',
            '$rComma  = Resolve-TargetSelection -RawTargets @(''1,3'') -AllowNumbers $true -SoftError',
            '$rDet    = Resolve-TargetSelection -RawTargets @(''d'') -AllowNumbers $true -DetectedIds @(''antigravity'', ''claude'') -SoftError',
            '$rAll    = Resolve-TargetSelection -RawTargets @(''a'') -AllowNumbers $true -SoftError',
            '$rEmptyD = Resolve-TargetSelection -RawTargets @(''d'') -AllowNumbers $true -DetectedIds @() -SoftError',
            '$rBad    = Resolve-TargetSelection -RawTargets @(''bogus'') -AllowNumbers $true -SoftError',
            '$rRev    = Resolve-TargetSelection -RawTargets @(''3-1'') -AllowNumbers $true -SoftError',
            '$rOvf    = Resolve-TargetSelection -RawTargets @(''99999999999'') -AllowNumbers $true -SoftError',
            '$rOvfRng = Resolve-TargetSelection -RawTargets @(''1-99999999999'') -AllowNumbers $true -SoftError',
            '$rDynNum = Resolve-InteractivePreset -RawChoice ''02'' -PresetIds @(''alpha'', ''beta'') -SoftError',
            '$rDynId  = Resolve-InteractivePreset -RawChoice ''alpha'' -PresetIds @(''alpha'', ''beta'') -SoftError',
            '$rDynHd  = Resolve-InteractivePreset -RawChoice ''0'' -PresetIds @(''alpha'', ''beta'') -SoftError',
            '$rDynBad = Resolve-InteractivePreset -RawChoice ''google'' -PresetIds @(''alpha'', ''beta'') -SoftError',
            '$rDynOvf = Resolve-InteractivePreset -RawChoice ''99999999999'' -PresetIds @(''alpha'', ''beta'') -SoftError',
            '[ordered]@{',
            '    range      = ($rRange -join '','')',
            '    comma      = ($rComma -join '','')',
            '    detected   = ($rDet -join '','')',
            '    allCount   = @($rAll).Count',
            '    emptyDNull = ($null -eq $rEmptyD)',
            '    badNull    = ($null -eq $rBad)',
            '    revNull    = ($null -eq $rRev)',
            '    ovfNull    = ($null -eq $rOvf)',
            '    ovfRngNull = ($null -eq $rOvfRng)',
            '    dynNum     = $rDynNum',
            '    dynId      = $rDynId',
            '    dynHd      = $rDynHd',
            '    dynBadNull = ($null -eq $rDynBad)',
            '    dynOvfNull = ($null -eq $rDynOvf)',
            '} | ConvertTo-Json -Compress'
        ) -join "`r`n"
        [System.IO.File]::WriteAllText($tgtProbe, $tgtBody + "`r`n", $script:Utf8NoBom)

        $rSel = Invoke-PwshIsolated -ScriptPath $tgtProbe -ScriptArgs @('-RepoRoot', $script:RepoRoot) -EnvMap $cleanPathEnv
        $rSel.ExitCode | Should -Be 0 -Because "stderr=$($rSel.Stderr)"
        $selObj = $rSel.Stdout.Trim() | ConvertFrom-Json
        $selObj.range | Should -BeExactly 'antigravity,cursor,claude'
        $selObj.comma | Should -BeExactly 'antigravity,claude'
        $selObj.detected | Should -BeExactly 'antigravity,claude'
        $selObj.allCount | Should -Be 10
        $selObj.emptyDNull | Should -BeTrue
        $selObj.badNull | Should -BeTrue
        $selObj.revNull | Should -BeTrue
        $selObj.ovfNull | Should -BeTrue
        $selObj.ovfRngNull | Should -BeTrue
        $selObj.dynNum | Should -BeExactly 'beta'
        $selObj.dynId | Should -BeExactly 'alpha'
        $selObj.dynHd | Should -BeExactly 'host-default'
        $selObj.dynBadNull | Should -BeTrue
        $selObj.dynOvfNull | Should -BeTrue
    }

    It 'renders compact change counters (+3/=3 rules, +4/=4 skills, -1 auto-prune for legacy model-preset.md & bootstrap-harness), respects -Detail, and forces ASCII on NO_COLOR/TERM=dumb' {
        $t7Run = Join-Path $script:TmpRoot 't7-counters'
        $t7Home = Join-Path $t7Run 'home'
        $t7Git = Join-Path $t7Run 'gitconfig'
        New-Item -ItemType Directory -Path $t7Home -Force | Out-Null
        [System.IO.File]::WriteAllText($t7Git, '', $script:Utf8NoBom)
        $t7Env = New-IsolatedEnv -HomeDir $t7Home -GitCfg $t7Git

        # 1. Fresh compact install: +3 model-agnostic rules, +4 skills, Deployment Changes, till-repo in Next Steps, no per-entry [link]/[copy]
        $r1 = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $t7Env
        $r1.ExitCode | Should -Be 0 -Because "stderr=$($r1.Stderr)"
        Assert-AsciiDashboard -OutputText $r1.Stdout -ExpectedTokens @('Deployment Changes', 'antigravity', '+3', '+4', 'till-repo', 'Setup complete (targets: antigravity)')
        $r1.Stdout | Should -Not -Match '\[link\]|\[copy\]'

        # 2. Idempotent re-run: =3 rules, =4 skills
        $r2 = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $t7Env
        $r2.ExitCode | Should -Be 0 -Because "stderr=$($r2.Stderr)"
        Assert-AsciiDashboard -OutputText $r2.Stdout -ExpectedTokens @('=3', '=4')
        $r2.Stdout | Should -Not -Match '\[ok\]\s+/'

        # 3. Legacy bootstrap-harness -> till-repo AND legacy model-preset.md -> on-demand model-map.md auto-prune (-1 each)
        $rulesDir = [System.IO.Path]::Combine($t7Home, '.gemini', 'config', 'rules')
        $skillsDir = [System.IO.Path]::Combine($t7Home, '.gemini', 'config', 'skills')
        $legacyRule = Join-Path $rulesDir 'model-preset.md'
        $legacySkill = Join-Path $skillsDir 'bootstrap-harness'
        $manifestPath = [System.IO.Path]::Combine($t7Home, '.gemini', 'config', '.agent-trunk-manifest.json')
        [System.IO.File]::WriteAllText($legacyRule, "# legacy model-preset`n", $script:Utf8NoBom)
        $legacyRuleHash = Get-FileSha256 $legacyRule
        New-Item -ItemType Directory -Path $legacySkill -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $legacySkill 'SKILL.md'), "# legacy`n", $script:Utf8NoBom)
        $legacyHash = Get-DirectorySha256 -Path $legacySkill
        $mfObj = [System.IO.File]::ReadAllText($manifestPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $mfObj.rules = @($mfObj.rules) + @('model-preset.md')
        if ($null -eq $mfObj.PSObject.Properties['copiedRuleHashes']) {
            $mfObj | Add-Member -NotePropertyName 'copiedRuleHashes' -NotePropertyValue ([pscustomobject]@{})
        }
        $mfObj.copiedRuleHashes | Add-Member -NotePropertyName 'model-preset.md' -NotePropertyValue $legacyRuleHash -Force
        $mfObj.skills = @($mfObj.skills) + @('bootstrap-harness')
        $mfObj.copiedSkillHashes | Add-Member -NotePropertyName 'bootstrap-harness' -NotePropertyValue $legacyHash -Force
        [System.IO.File]::WriteAllText($manifestPath, (($mfObj | ConvertTo-Json -Depth 10) + "`n"), $script:Utf8NoBom)

        $r3 = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook') -EnvMap $t7Env
        $r3.ExitCode | Should -Be 0 -Because "stderr=$($r3.Stderr)"
        (Test-Path -LiteralPath $legacyRule) | Should -BeFalse
        (Test-Path -LiteralPath $legacySkill) | Should -BeFalse
        (Test-Path -LiteralPath (Join-Path $skillsDir 'till-repo')) | Should -BeTrue
        $r3.Stdout | Should -Match '\[prune\]'
        $r3.Stdout | Should -Match '=3 -1'
        $r3.Stdout | Should -Match '=4 -1'

        # 4. -Detail prints per-entry paths
        $r4 = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook', '-Detail') -EnvMap $t7Env
        $r4.ExitCode | Should -Be 0 -Because "stderr=$($r4.Stderr)"
        $r4.Stdout | Should -Match '\[ok\]'
        $r4.Stdout | Should -Match 'till-repo'

        # 5. Non-TTY warnings (e.g. empty -ExtraDir or missing gitleaks on Windows) must emit zero ANSI escapes
        $emptyExtra = Join-Path $t7Run 'empty-extra'
        New-Item -ItemType Directory -Path $emptyExtra -Force | Out-Null
        $rWarn = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'antigravity', '-NoPrompt', '-SkipShellGuard', '-SkipGitHook', '-ExtraDir', $emptyExtra) -EnvMap $t7Env
        $rWarn.ExitCode | Should -Be 0 -Because "stderr=$($rWarn.Stderr)"
        $rWarn.Stdout | Should -Match 'No overlay subdirectories found in -ExtraDir:'
        Assert-AsciiDashboard -OutputText $rWarn.Stdout -Label 'Non-TTY warning + Dashboard' -ExpectedTokens @('antigravity')

        # 6. NO_COLOR=1 and TERM=dumb guarantee pure-ASCII UI state and PSStyle PlainText
        $prevNoColor = $env:NO_COLOR
        $prevTerm = $env:TERM
        $hasPsStyle = [bool](Get-Variable -Name PSStyle -ErrorAction SilentlyContinue)
        $prevPsStyle = if ($hasPsStyle) { $PSStyle.OutputRendering } else { $null }
        try {
            $env:NO_COLOR = '1'
            $env:TERM = 'xterm-256color'
            Initialize-UiStyle
            $script:UiRich | Should -BeFalse
            $script:Ui.TL | Should -BeExactly '+'
            if ($hasPsStyle) {
                $PSStyle.OutputRendering | Should -Be ([System.Management.Automation.OutputRendering]::PlainText)
            }

            $env:NO_COLOR = ''
            $env:TERM = 'dumb'
            Initialize-UiStyle
            $script:UiRich | Should -BeFalse
            $script:Ui.TL | Should -BeExactly '+'
            if ($hasPsStyle) {
                $PSStyle.OutputRendering | Should -Be ([System.Management.Automation.OutputRendering]::PlainText)
            }
        } finally {
            $env:NO_COLOR = $prevNoColor
            $env:TERM = $prevTerm
            Initialize-UiStyle
            if ($hasPsStyle -and $null -ne $prevPsStyle) {
                $PSStyle.OutputRendering = $prevPsStyle
            }
        }
    }
}



