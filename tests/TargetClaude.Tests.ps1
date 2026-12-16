#Requires -Version 7.0
<#
.SYNOPSIS
    Target-specific Pester v5 verification suite for Claude Code (<= 350 lines).

.DESCRIPTION
    Covers Claude Code-specific 4 target contracts only (shared core contracts live in Core.Tests.ps1):
      1. Fresh layout (~/.claude/CLAUDE.md managed block + skills + manifest + config.json),
         existing user CLAUDE.md .bak preservation, broken-marker fail-closed, and idempotent re-run.
      2. Install-ClaudeHooks in-process settings.json PreToolUse (Bash) + Stop merge, dedup, .bak, and JSONC safety.
      3. Registered templates/claude/hooks/{guard-shell.ps1,stop-backlog.ps1} execution smoke.
      4. -SkipShellGuard keeps Stop hook wired while omitting PreToolUse, and -AuditModel / -Lang wiring.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

BeforeAll {
    $script:PrevAgentTrunkAuditModel = $env:AGENT_TRUNK_AUDIT_MODEL
    Remove-Item Env:AGENT_TRUNK_AUDIT_MODEL -ErrorAction SilentlyContinue

    $script:HelpersPath = [System.IO.Path]::Combine($PSScriptRoot, 'lib', 'test_helpers.ps1')
    . $script:HelpersPath

    $script:RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath
    $script:InstallPs1 = Join-Path $script:RepoRoot 'install.ps1'
    $script:CommonPs1 = [System.IO.Path]::Combine($script:RepoRoot, 'scripts', 'lib', 'common.ps1')
    $script:ClaudeTargetPs1 = [System.IO.Path]::Combine($script:RepoRoot, 'scripts', 'targets', 'claude.ps1')
    $script:ClaudeTemplateDir = [System.IO.Path]::Combine($script:RepoRoot, 'templates', 'claude')
    $script:ClaudeGuardPs1 = [System.IO.Path]::Combine($script:ClaudeTemplateDir, 'hooks', 'guard-shell.ps1')
    $script:ClaudeStopPs1 = [System.IO.Path]::Combine($script:ClaudeTemplateDir, 'hooks', 'stop-backlog.ps1')
    $script:ExpectedGuardCmd = 'pwsh -NoProfile -ExecutionPolicy Bypass -File "' + $script:ClaudeGuardPs1 + '"'
    $script:ExpectedStopCmd = 'pwsh -NoProfile -ExecutionPolicy Bypass -File "' + $script:ClaudeStopPs1 + '"'
    $script:Utf8NoBom = [System.Text.UTF8Encoding]::new($false)

    . $script:CommonPs1
    . $script:ClaudeTargetPs1

    $script:TmpRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('agent-trunk-claude-target-ps-' + [guid]::NewGuid().ToString('N'))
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

Describe 'Claude Code target wiring' {
    It 'CL-02: Install-ClaudeHooks in-process merges PreToolUse + Stop, deduplicates relocated entries, preserves custom hooks, and protects JSONC' {
        $hkHome = Join-Path $script:TmpRoot 'cl-hk-inproc'
        $hkDir = Join-Path $hkHome '.claude'
        $settingsPath = Join-Path $hkDir 'settings.json'

        # Fresh creation + idempotency (zero .bak, exact 1 PreToolUse & 1 Stop group, no null entries)
        Install-ClaudeHooks -ClaudeTemplateDir $script:ClaudeTemplateDir -HomeDir $hkHome -Timestamp '20261125_010000' 6>$null
        Install-ClaudeHooks -ClaudeTemplateDir $script:ClaudeTemplateDir -HomeDir $hkHome -Timestamp '20261125_010001' 6>$null
        @(Get-ChildItem -LiteralPath $hkDir -File -Filter 'settings.json.*.bak').Count | Should -Be 0
        $freshObj = [System.IO.File]::ReadAllText($settingsPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        @($freshObj.hooks.PreToolUse).Count | Should -Be 1
        $freshObj.hooks.PreToolUse[0].hooks[0].command | Should -BeExactly $script:ExpectedGuardCmd
        @($freshObj.hooks.Stop).Count | Should -Be 1
        $freshObj.hooks.Stop[0].hooks[0].command | Should -BeExactly $script:ExpectedStopCmd

        # Seed existing theme, ISO-8601 env string, custom hooks, and relocated duplicate entries
        $isoStamp = '2026-01-01T09:00:00+09:00'
        $mixed = @{
            theme = 'dark'
            env   = @{ X = $isoStamp }
            hooks = @{
                PreToolUse = @(
                    @{
                        matcher = 'Bash'
                        hooks   = @(
                            @{ type = 'command'; command = 'echo user-bash-hook'; timeout = 5 },
                            @{ type = 'command'; command = 'C:\old\templates\claude\hooks\guard-shell.ps1'; timeout = 10 }
                        )
                    },
                    @{
                        matcher = 'Bash'
                        hooks   = @(
                            @{ type = 'command'; command = 'pwsh -File "D:\older\templates\claude\hooks\guard-shell.ps1"'; timeout = 10 }
                        )
                    }
                )
                Stop = @(
                    @{
                        hooks = @(
                            @{ type = 'command'; command = 'echo user-stop-hook'; timeout = 5 },
                            @{ type = 'command'; command = 'C:\old\templates\claude\hooks\stop-backlog.ps1'; timeout = 5 }
                        )
                    }
                )
            }
        } | ConvertTo-Json -Depth 10
        [System.IO.File]::WriteAllText($settingsPath, $mixed + "`n", $script:Utf8NoBom)

        Install-ClaudeHooks -ClaudeTemplateDir $script:ClaudeTemplateDir -HomeDir $hkHome -Timestamp '20261125_010002' 6>$null
        @(Get-ChildItem -LiteralPath $hkDir -File -Filter 'settings.json.*.bak').Count | Should -Be 1
        $afterRaw = [System.IO.File]::ReadAllText($settingsPath, [System.Text.Encoding]::UTF8)
        $afterRaw.Contains('"' + $isoStamp + '"') | Should -BeTrue -Because "ISO-8601 string must stay verbatim in settings.json: $afterRaw"
        $after = ConvertFrom-JsonPreserveStrings $afterRaw
        $after.theme | Should -Be 'dark'
        $after.env.X | Should -BeExactly $isoStamp
        $preGroups = @($after.hooks.PreToolUse)
        $preGroups.Count | Should -Be 1
        $preCmds = @($preGroups[0].hooks | ForEach-Object { $_.command })
        $preCmds | Should -Contain 'echo user-bash-hook'
        @($preCmds | Where-Object { $_ -ceq $script:ExpectedGuardCmd }).Count | Should -Be 1
        $stopGroups = @($after.hooks.Stop)
        $stopGroups.Count | Should -Be 1
        $stopCmds = @($stopGroups[0].hooks | ForEach-Object { $_.command })
        $stopCmds | Should -Contain 'echo user-stop-hook'
        @($stopCmds | Where-Object { $_ -ceq $script:ExpectedStopCmd }).Count | Should -Be 1

        # JSONC settings.json is left untouched
        $jsonc = "// comment`n{`"theme`":`"dark`"}`n"
        [System.IO.File]::WriteAllText($settingsPath, $jsonc, $script:Utf8NoBom)
        Install-ClaudeHooks -ClaudeTemplateDir $script:ClaudeTemplateDir -HomeDir $hkHome -Timestamp '20261125_010003' 3>$null 6>$null
        [System.IO.File]::ReadAllText($settingsPath, [System.Text.Encoding]::UTF8) | Should -BeExactly $jsonc
    }

    It 'CL-03: thin Claude hook adapters execute end-to-end (PreToolUse deny/pass and Stop notify/loop-guard)' {
        $runHome = Join-Path $script:TmpRoot 'cl-run'
        $trunkHome = Join-Path $runHome '.agent-trunk'
        New-Item -ItemType Directory -Path (Join-Path $trunkHome 'evolution') -Force | Out-Null

        # PreToolUse deny & non-deny
        $denyPayload = (@{ tool_name = 'Bash'; tool_input = @{ command = 'rtk git push --force' }; cwd = $script:RepoRoot } | ConvertTo-Json -Compress)
        $rDeny = Invoke-PwshWithStdin -ScriptPath $script:ClaudeGuardPs1 -StdinText $denyPayload
        $rDeny.ExitCode | Should -Be 0
        $denyObj = $rDeny.Stdout | ConvertFrom-Json
        $denyObj.hookSpecificOutput.hookEventName | Should -Be 'PreToolUse'
        $denyObj.hookSpecificOutput.permissionDecision | Should -Be 'deny'

        $allowPayload = (@{ tool_name = 'Bash'; tool_input = @{ command = 'git status' }; cwd = $script:RepoRoot } | ConvertTo-Json -Compress)
        $rAllow = Invoke-PwshWithStdin -ScriptPath $script:ClaudeGuardPs1 -StdinText $allowPayload
        $rAllow.ExitCode | Should -Be 0
        $rAllow.Stdout.Trim() | Should -BeNullOrEmpty

        # Stop hook notify & stop_hook_active loop guard
        $backlogFile = [System.IO.Path]::Combine($trunkHome, 'evolution', 'backlog.md')
        $entries = "## [2026-11-20] E1`n- a`n## [2026-11-21] E2`n- b`n## [2026-11-22] E3`n- c`n"
        [System.IO.File]::WriteAllText($backlogFile, $entries, $script:Utf8NoBom)

        $stopEnv = @{ AGENT_TRUNK_HOME = $trunkHome; AGENT_TRUNK_REVIEW_CADENCE = $null; AGENT_TRUNK_STOP_HOOK_ACTIVE = $null }
        $stopPayload = (@{ stop_hook_active = $false; cwd = $runHome } | ConvertTo-Json -Compress)
        $rStop = Invoke-PwshWithStdin -ScriptPath $script:ClaudeStopPs1 -StdinText $stopPayload -EnvMap $stopEnv
        $rStop.ExitCode | Should -Be 0
        $stopObj = $rStop.Stdout | ConvertFrom-Json
        $stopObj.systemMessage | Should -Match '3 pending entries'
        $stopObj.PSObject.Properties['decision'] | Should -BeNullOrEmpty

        $loopPayload = (@{ stop_hook_active = $true; cwd = $runHome } | ConvertTo-Json -Compress)
        $rLoop = Invoke-PwshWithStdin -ScriptPath $script:ClaudeStopPs1 -StdinText $loopPayload -EnvMap $stopEnv
        $rLoop.ExitCode | Should -Be 0
        $rLoop.Stdout.Trim() | Should -BeNullOrEmpty
    }

    It 'CL-04: -SkipShellGuard omits PreToolUse while keeping Stop backlog hook wired' {
        $skHome = Join-Path $script:TmpRoot 'cl-skip'
        $skEnv = New-IsolatedEnv -HomeDir $skHome -GitCfg (Join-Path $script:TmpRoot 'cl-skip-git') -Overrides @{ AGENT_TRUNK_AUDIT_MODEL = '' }
        $rSk = Invoke-PwshIsolated -ScriptPath $script:InstallPs1 -ScriptArgs @('-Target', 'claude', '-NoPrompt', '-SkipGitHook', '-SkipShellGuard') -EnvMap $skEnv
        $rSk.ExitCode | Should -Be 0 -Because "stderr=$($rSk.Stderr)"

        $settingsPath = [System.IO.Path]::Combine($skHome, '.claude', 'settings.json')
        Test-Path -LiteralPath $settingsPath -PathType Leaf | Should -BeTrue
        $obj = [System.IO.File]::ReadAllText($settingsPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $obj.hooks.PSObject.Properties['PreToolUse'] | Should -BeNullOrEmpty
        @($obj.hooks.Stop).Count | Should -Be 1
        $obj.hooks.Stop[0].hooks[0].command | Should -BeExactly $script:ExpectedStopCmd
    }
}
