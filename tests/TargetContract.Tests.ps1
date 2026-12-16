#Requires -Version 7.0
<#
.SYNOPSIS
    Data-driven target contract suite powered by scripts/targets/targets.tsv (Pester v5).
    Validates catalog parsing, runs the shared deployment contract across every target
    declared in targets.tsv, and proves hookless targets (post_hook=-) deploy with zero
    target-specific .ps1 files.
#>

BeforeAll {
    $script:RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath
    $script:GenericDir = [System.IO.Path]::Combine($script:RepoRoot, 'templates', 'generic')
    $script:TargetsTsv = [System.IO.Path]::Combine($script:RepoRoot, 'scripts', 'targets', 'targets.tsv')
    $script:Utf8NoBom = [System.Text.UTF8Encoding]::new($false)

    . ([System.IO.Path]::Combine($script:RepoRoot, 'scripts', 'lib', 'common.ps1'))
    . ([System.IO.Path]::Combine($PSScriptRoot, 'lib', 'test_helpers.ps1'))

    $script:TmpRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('agent-trunk-contract-ps-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $script:TmpRoot -Force | Out-Null
}

AfterAll {
    if ($script:TmpRoot -and (Test-Path -LiteralPath $script:TmpRoot)) {
        Remove-ReparsePointsRecursive $script:TmpRoot
        Remove-Item -LiteralPath $script:TmpRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe 'Declarative target catalog contract' {
    It 'TC-01: Read-TargetCatalog validates targets.tsv schema, exposes capabilities/forbidden paths, and fails closed on invalid catalogs' {
        $specs = Read-TargetCatalog -CatalogPath $script:TargetsTsv
        $specs.Count | Should -BeGreaterOrEqual 10
        (Get-DefaultTargetId -CatalogPath $script:TargetsTsv) | Should -BeExactly 'antigravity'
        $allIds = Get-TargetIds -CatalogPath $script:TargetsTsv
        foreach ($expectedId in @('antigravity', 'cursor', 'claude', 'codex', 'opencode', 'copilot', 'gemini', 'qwen', 'kimi', 'kiro')) {
            $allIds | Should -Contain $expectedId
        }

        (Test-TargetSupportsManagedRules -TargetName 'antigravity' -CatalogPath $script:TargetsTsv) | Should -BeTrue
        (Test-TargetSupportsManagedRules -TargetName 'cursor' -CatalogPath $script:TargetsTsv) | Should -BeFalse
        (Test-TargetSupportsManagedRules -TargetName 'claude' -CatalogPath $script:TargetsTsv) | Should -BeTrue
        (Test-TargetSupportsManagedRules -TargetName 'codex' -CatalogPath $script:TargetsTsv) | Should -BeTrue
        (Test-TargetSupportsManagedRules -TargetName 'opencode' -CatalogPath $script:TargetsTsv) | Should -BeTrue
        (Test-TargetSupportsManagedRules -TargetName 'kiro' -CatalogPath $script:TargetsTsv) | Should -BeTrue
        (Test-TargetSupportsManagedRules -TargetName 'unknown' -CatalogPath $script:TargetsTsv) | Should -BeFalse

        $forb = Get-TargetForbiddenPaths -HomeDir (Join-Path $script:TmpRoot 'forb-home') -RepoRoot $script:RepoRoot -CatalogPath $script:TargetsTsv
        ($forb -join "`n") | Should -Match '\.claude'
        ($forb -join "`n") | Should -Match '\.cursor'
        ($forb -join "`n") | Should -Match '\.config[\\/]opencode'
        ($forb -join "`n") | Should -Match 'templates[\\/]claude'

        $badDir = Join-Path $script:TmpRoot 'bad-catalogs'
        New-Item -ItemType Directory -Path $badDir -Force | Out-Null
        $badCases = @{
            'empty.tsv'          = "id`tdisplay_name`tconfig_rel_dir`tskills_rel_dir`trules_mode`trules_rel_path`tsupports_managed_rules`tsupports_also_skills`ttemplate_dir`tpost_hook`n"
            'dup.tsv'            = "foo`tFoo`t.foo`tskills`tdir`trules`t1`t0`t-`t-`nfoo`tFoo2`t.foo2`tskills`tdir`trules`t1`t0`t-`t-`n"
            'bad-mode.tsv'       = "foo`tFoo`t.foo`tskills`tinvalid`trules`t1`t0`t-`t-`n"
            'bad-path.tsv'       = "foo`tFoo`t../escape`tskills`tdir`trules`t1`t0`t-`t-`n"
            'bad-xdg-empty.tsv'  = "foo`tFoo`t@xdg/`tskills`tdir`trules`t1`t0`t-`t-`n"
            'bad-xdg-prefix.tsv' = "foo`tFoo`t@other/foo`tskills`tdir`trules`t1`t0`t-`t-`n"
            'reserved-all.tsv'   = "all`tAll`t.all`tskills`tdir`trules`t1`t0`t-`t-`n"
            'short.tsv'          = "foo`tFoo`t.foo`n"
        }
        { Read-TargetCatalog -CatalogPath (Join-Path $badDir 'missing.tsv') } | Should -Throw
        foreach ($name in $badCases.Keys) {
            $p = Join-Path $badDir $name
            [System.IO.File]::WriteAllText($p, $badCases[$name], $script:Utf8NoBom)
            { Read-TargetCatalog -CatalogPath $p } | Should -Throw -Because "invalid catalog $name must fail closed"
        }
    }

    It 'TC-02: every target in targets.tsv satisfies fresh layout, rules_mode, overlay/prune, and idempotent re-run contracts' {
        $extraDir = Join-Path $script:TmpRoot 'contract-extra'
        New-Item -ItemType Directory -Path ([System.IO.Path]::Combine($extraDir, 'skills', 'contract-extra-skill')) -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $extraDir 'rules') -Force | Out-Null
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($extraDir, 'skills', 'contract-extra-skill', 'SKILL.md')), "# Contract Extra Skill`n", $script:Utf8NoBom)
        [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($extraDir, 'rules', 'zz-contract-extra.md')), "# Contract Extra Rule`n", $script:Utf8NoBom)

        $prevXdg = $env:XDG_CONFIG_HOME
        try {
            foreach ($spec in (Read-TargetCatalog -CatalogPath $script:TargetsTsv)) {
                $tHome = Join-Path $script:TmpRoot ("home-$($spec.Id)")
                $tXdg = Join-Path $tHome '.xdg-config'
                New-Item -ItemType Directory -Path $tHome, $tXdg -Force | Out-Null
                $env:XDG_CONFIG_HOME = $tXdg
                $tCfg = Resolve-TargetConfigDir -ConfigRelDir $spec.ConfigRelDir -HomeDir $tHome
                $tSkills = Join-RelativeTargetPath -BaseDir $tCfg -RelPath $spec.SkillsRelDir
                New-Item -ItemType Directory -Path (Join-Path $tCfg 'agents') -Force | Out-Null
                [System.IO.File]::WriteAllText(([System.IO.Path]::Combine($tCfg, 'agents', 'keep.md')), "user-agent`n", $script:Utf8NoBom)

                if ($spec.RulesMode -ceq 'managed-file') {
                    $rFile = Join-RelativeTargetPath -BaseDir $tCfg -RelPath $spec.RulesRelPath
                    $rParent = Split-Path -Parent $rFile
                    if ($rParent) { New-Item -ItemType Directory -Path $rParent -Force | Out-Null }
                    [System.IO.File]::WriteAllText($rFile, "# User Personal Note`nKeep me.`n", $script:Utf8NoBom)
                }

                Install-TargetOverlay `
                    -TargetId $spec.Id `
                    -GenericDir $script:GenericDir `
                    -HomeDir $tHome `
                    -RepoRoot $script:RepoRoot `
                    -CatalogPath $script:TargetsTsv `
                    -ExtraDirs @($extraDir) `
                    -Timestamp '20261125_050000' 6>$null | Out-Null

                Test-Path -LiteralPath (Join-Path $tSkills 'lamp') | Should -BeTrue -Because "$($spec.Id) must deploy lamp skill"
                Test-Path -LiteralPath (Join-Path $tSkills 'contract-extra-skill') | Should -BeTrue
                Test-Path -LiteralPath ([System.IO.Path]::Combine($tCfg, 'agents', 'keep.md')) | Should -BeTrue
                $manifest = Read-OverlayManifest (Join-Path $tCfg '.agent-trunk-manifest.json')
                $manifest.mode | Should -Be 'overlay'
                @($manifest.skills) | Should -Contain 'lamp'
                @($manifest.skills) | Should -Contain 'contract-extra-skill'

                if ($spec.RulesMode -ceq 'dir') {
                    $rDir = Join-RelativeTargetPath -BaseDir $tCfg -RelPath $spec.RulesRelPath
                    Test-Path -LiteralPath (Join-Path $rDir 'principles.md') | Should -BeTrue
                    Test-Path -LiteralPath (Join-Path $rDir 'model-routing.md') | Should -BeTrue
                    Test-Path -LiteralPath (Join-Path $rDir 'roots.md') | Should -BeTrue
                    Test-Path -LiteralPath (Join-Path $rDir 'model-preset.md') | Should -BeFalse
                    Test-Path -LiteralPath (Join-Path $rDir 'zz-contract-extra.md') | Should -BeTrue
                } elseif ($spec.RulesMode -ceq 'managed-file') {
                    $rFile = Join-RelativeTargetPath -BaseDir $tCfg -RelPath $spec.RulesRelPath
                    $rParent = Split-Path -Parent $rFile
                    $rTxt = [System.IO.File]::ReadAllText($rFile, [System.Text.Encoding]::UTF8)
                    $rTxt | Should -Match 'Keep me\.'
                    $rTxt | Should -Match '<!-- BEGIN agent-trunk managed rules -->'
                    $rTxt | Should -Match '# Contract Extra Rule'
                    $rTxt | Should -Not -Match 'Model Preset:'
                    $rTxt | Should -Not -Match 'Model Map:'
                    @(Get-ChildItem -LiteralPath $rParent -File -Filter "$([System.IO.Path]::GetFileName($rFile)).*.bak").Count | Should -Be 1
                } else {
                    Test-Path -LiteralPath (Join-Path $tCfg 'rules') | Should -BeFalse
                }

                # Idempotent re-run produces zero extra backups
                $beforeBaks = @(Get-ChildItem -LiteralPath $tCfg -Recurse -File -Filter '*.bak').Count
                Install-TargetOverlay `
                    -TargetId $spec.Id `
                    -GenericDir $script:GenericDir `
                    -HomeDir $tHome `
                    -RepoRoot $script:RepoRoot `
                    -CatalogPath $script:TargetsTsv `
                    -ExtraDirs @($extraDir) `
                    -Timestamp '20261125_050001' 6>$null | Out-Null
                @(Get-ChildItem -LiteralPath $tCfg -Recurse -File -Filter '*.bak').Count | Should -Be $beforeBaks

                # Revert without extra-dir prunes extra entries while keeping user dirs intact
                Install-TargetOverlay `
                    -TargetId $spec.Id `
                    -GenericDir $script:GenericDir `
                    -HomeDir $tHome `
                    -RepoRoot $script:RepoRoot `
                    -CatalogPath $script:TargetsTsv `
                    -Timestamp '20261125_050002' 6>$null | Out-Null
                Test-Path -LiteralPath (Join-Path $tSkills 'contract-extra-skill') | Should -BeFalse
                Test-Path -LiteralPath ([System.IO.Path]::Combine($tCfg, 'agents', 'keep.md')) | Should -BeTrue

                if ($spec.RulesMode -ceq 'managed-file') {
                    $rFile = Join-RelativeTargetPath -BaseDir $tCfg -RelPath $spec.RulesRelPath
                    ([System.IO.File]::ReadAllText($rFile, [System.Text.Encoding]::UTF8)).Contains('# Contract Extra Rule') | Should -BeFalse
                    $broken = "Top`n<!-- BEGIN agent-trunk managed rules -->`nunclosed`n"
                    [System.IO.File]::WriteAllText($rFile, $broken, $script:Utf8NoBom)
                    { Install-TargetOverlay -TargetId $spec.Id -GenericDir $script:GenericDir -HomeDir $tHome -RepoRoot $script:RepoRoot -CatalogPath $script:TargetsTsv -Timestamp '20261125_050003' 6>$null } | Should -Throw
                    [System.IO.File]::ReadAllText($rFile, [System.Text.Encoding]::UTF8) | Should -BeExactly $broken
                }
            }
        } finally {
            if ($null -eq $prevXdg) { Remove-Item Env:XDG_CONFIG_HOME -ErrorAction SilentlyContinue } else { $env:XDG_CONFIG_HOME = $prevXdg }
        }
    }

    It 'TC-03: synthetic hookless target deploys cleanly and @xdg opencode honors XDG_CONFIG_HOME with fallback' {
        $synthTsv = Join-Path $script:TmpRoot 'synth-targets.tsv'
        $synthContent = "id`tdisplay_name`tconfig_rel_dir`tskills_rel_dir`trules_mode`trules_rel_path`tsupports_managed_rules`tsupports_also_skills`ttemplate_dir`tpost_hook`n" +
            "synth-ade`tSynthetic ADE`t.synth-ade`tskills`tmanaged-file`tAGENTS.md`t1`t0`t-`t-`n"
        [System.IO.File]::WriteAllText($synthTsv, $synthContent, $script:Utf8NoBom)

        $synthHome = Join-Path $script:TmpRoot 'synth-home'

        Invoke-TargetSpecDeploy `
            -TargetId 'synth-ade' `
            -RepoRoot $script:RepoRoot `
            -HomeDir $synthHome `
            -CatalogPath $synthTsv `
            -Timestamp '20261125_050100' 6>$null | Out-Null

        $agentsMd = [System.IO.Path]::Combine($synthHome, '.synth-ade', 'AGENTS.md')
        Test-Path -LiteralPath $agentsMd -PathType Leaf | Should -BeTrue
        $txt = [System.IO.File]::ReadAllText($agentsMd, [System.Text.Encoding]::UTF8)
        $txt | Should -Match '<!-- BEGIN agent-trunk managed rules -->'
        $txt | Should -Match '# agent-trunk Core Principles'
        $txt | Should -Match '# Model Routing Constitution'
        $txt | Should -Not -Match 'Model Map:'
        Test-Path -LiteralPath ([System.IO.Path]::Combine($synthHome, '.synth-ade', 'skills', 'lamp')) | Should -BeTrue

        $xdgHome = Join-Path $script:TmpRoot 'xdg-home'
        $customXdg = Join-Path $script:TmpRoot 'custom-xdg'
        New-Item -ItemType Directory -Path $xdgHome, $customXdg -Force | Out-Null
        $prevXdg = $env:XDG_CONFIG_HOME
        try {
            $env:XDG_CONFIG_HOME = $customXdg
            Invoke-TargetSpecDeploy `
                -TargetId 'opencode' `
                -RepoRoot $script:RepoRoot `
                -HomeDir $xdgHome `
                -CatalogPath $script:TargetsTsv `
                -Timestamp '20261125_050101' 6>$null | Out-Null
            Test-Path -LiteralPath ([System.IO.Path]::Combine($customXdg, 'opencode', 'AGENTS.md')) -PathType Leaf | Should -BeTrue
            Test-Path -LiteralPath ([System.IO.Path]::Combine($customXdg, 'opencode', 'skills', 'lamp')) | Should -BeTrue
            Test-Path -LiteralPath ([System.IO.Path]::Combine($xdgHome, '.config', 'opencode')) | Should -BeFalse
            $forbXdg = Get-TargetForbiddenPaths -HomeDir $xdgHome -RepoRoot $script:RepoRoot -CatalogPath $script:TargetsTsv
            $forbXdg | Should -Contain (Join-Path $customXdg 'opencode')

            $env:XDG_CONFIG_HOME = 'relative/xdg'
            Invoke-TargetSpecDeploy `
                -TargetId 'opencode' `
                -RepoRoot $script:RepoRoot `
                -HomeDir $xdgHome `
                -CatalogPath $script:TargetsTsv `
                -Timestamp '20261125_050102' 6>$null | Out-Null
            Test-Path -LiteralPath ([System.IO.Path]::Combine($xdgHome, '.config', 'opencode', 'AGENTS.md')) -PathType Leaf | Should -BeTrue
        } finally {
            if ($null -eq $prevXdg) { Remove-Item Env:XDG_CONFIG_HOME -ErrorAction SilentlyContinue } else { $env:XDG_CONFIG_HOME = $prevXdg }
        }
    }
}
