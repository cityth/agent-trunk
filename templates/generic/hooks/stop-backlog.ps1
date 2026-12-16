#Requires -Version 7.0
# Zero-token Stop hook trigger for evolution backlog and Git governance cadence (PowerShell 7).
# Triggers when EITHER:
#   1. Pending entries matching ^## \[[0-9]{4}-[0-9]{2}-[0-9]{2}\]( |$) outside code fences
#      across <AGENT_TRUNK_HOME>/evolution/backlog.md and (if already opted in)
#      <git-root>/.agents/evolution/backlog.md reach backlogThreshold (default: 3), OR
#   2. First-parent commits since last governance/Polar Star commit
#      (AGENTS.md, AUDIT.md, .agents/rules) reach reviewCadence (default: 8; 0 disables).
# Never blocks session exit on hook errors (fail-safe exit 0).
#
# Protocols:
#   -Protocol plain      (default): 1-line text reminder when triggered
#   -Protocol hook-stop           : {"systemMessage":"..."} (notify) | {"decision":"block","reason":"..."} (evolve)
#   -Protocol followup            : {} on stdout + 1-line reminder on stderr (notify) | {"followup_message":"..."} (evolve)
#
# ASCII-only: keeps PowerShell scripts safe across all code pages without BOM.
param(
    [string]$Protocol = 'plain',
    [string]$Threshold = '',
    [string]$AutoTrigger = '',
    [string]$BacklogPath = '',
    [string]$Cadence = '',
    [string]$RepoDir = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Test-IsInProcessStringReader([System.IO.TextReader]$Reader) {
    if ($Reader -is [System.IO.StringReader]) { return $true }
    foreach ($f in $Reader.GetType().GetFields([System.Reflection.BindingFlags]'Instance,NonPublic')) {
        if ([System.IO.TextReader].IsAssignableFrom($f.FieldType) -and ($f.GetValue($Reader) -is [System.IO.StringReader])) {
            return $true
        }
    }
    return $false
}

function Test-IsInProcessStringWriter([System.IO.TextWriter]$Writer) {
    if ($Writer -is [System.IO.StringWriter]) { return $true }
    foreach ($f in $Writer.GetType().GetFields([System.Reflection.BindingFlags]'Instance,NonPublic')) {
        if ([System.IO.TextWriter].IsAssignableFrom($f.FieldType) -and ($f.GetValue($Writer) -is [System.IO.StringWriter])) {
            return $true
        }
    }
    return $false
}

function Write-HookLine([string]$Line) {
    if (Test-IsInProcessStringWriter ([Console]::Out)) {
        [Console]::Out.WriteLine($Line)
    } else {
        $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($Line + "`n")
        $stdout = [Console]::OpenStandardOutput()
        try {
            $stdout.Write($bytes, 0, $bytes.Length)
            $stdout.Flush()
        } finally {
            $stdout.Dispose()
        }
    }
}

function Read-OptionalStdin {
    $isInProc = Test-IsInProcessStringReader ([Console]::In)
    if ($isInProc) {
        return [Console]::In.ReadToEnd()
    }
    if (-not [Console]::IsInputRedirected) {
        return ''
    }
    $stdin = [Console]::OpenStandardInput()
    try {
        $reader = [System.IO.StreamReader]::new($stdin, [System.Text.UTF8Encoding]::new($false), $true)
        try {
            return $reader.ReadToEnd()
        } finally {
            $reader.Dispose()
        }
    } finally {
        $stdin.Dispose()
    }
}

function Get-BacklogEntryCount([string]$FilePath) {
    if ([string]::IsNullOrWhiteSpace($FilePath) -or (-not (Test-Path -LiteralPath $FilePath -PathType Leaf))) {
        return 0
    }
    $rawContent = [System.IO.File]::ReadAllText($FilePath, [System.Text.Encoding]::UTF8)
    if ($rawContent.Length -eq 0) {
        return 0
    }
    $inFence = $false
    $fenceChar = ''
    $fenceLen = 0
    $entryCount = 0
    foreach ($rawLine in ($rawContent -split "`n")) {
        $line = $rawLine.TrimEnd("`r")
        $sp = 0
        while ($sp -lt $line.Length -and $line[$sp] -eq ' ') { $sp++ }
        $trimmed = $line.Substring($sp)
        if (-not $inFence) {
            if ($sp -le 3 -and ($trimmed.StartsWith('```') -or $trimmed.StartsWith('~~~'))) {
                $fc = $trimmed[0]
                $fl = 0
                while ($fl -lt $trimmed.Length -and $trimmed[$fl] -eq $fc) { $fl++ }
                $rest = $trimmed.Substring($fl)
                if (($fc -ne [char]96) -or ($rest.IndexOf([char]96) -lt 0)) {
                    $inFence = $true
                    $fenceChar = [string]$fc
                    $fenceLen = $fl
                    continue
                }
            }
            if ($line -cmatch '^## \[[0-9]{4}-[0-9]{2}-[0-9]{2}\]( |$)') {
                $entryCount++
            }
        } else {
            if ($sp -le 3 -and $trimmed.Length -gt 0 -and ([string]$trimmed[0]) -ceq $fenceChar) {
                $cl = 0
                while ($cl -lt $trimmed.Length -and ([string]$trimmed[$cl]) -ceq $fenceChar) { $cl++ }
                $rest = $trimmed.Substring($cl)
                if ($cl -ge $fenceLen -and ($rest -cmatch '^[ \t]*$')) {
                    $inFence = $false
                    $fenceChar = ''
                    $fenceLen = 0
                }
            }
        }
    }
    return $entryCount
}

function Get-CanonicalPath([string]$PathValue) {
    if ([string]::IsNullOrWhiteSpace($PathValue)) {
        return ''
    }
    try {
        $full = [System.IO.Path]::GetFullPath($PathValue)
        $item = Get-Item -LiteralPath $full -ErrorAction SilentlyContinue
        if ($null -ne $item -and $null -ne $item.PSObject.Properties['ResolvedTarget'] -and (-not [string]::IsNullOrWhiteSpace($item.ResolvedTarget))) {
            $full = [System.IO.Path]::GetFullPath($item.ResolvedTarget)
        }
        return $full
    } catch {
        return $PathValue
    }
}

function Invoke-GitQuiet([string]$GitExe, [string[]]$GitArgs) {
    if ([string]::IsNullOrWhiteSpace($GitExe)) {
        return $null
    }
    try {
        $psi = [System.Diagnostics.ProcessStartInfo]::new()
        $psi.FileName = $GitExe
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
        $psi.CreateNoWindow = $true
        foreach ($arg in $GitArgs) {
            [void]$psi.ArgumentList.Add($arg)
        }
        $proc = [System.Diagnostics.Process]::Start($psi)
        if ($null -eq $proc) {
            return $null
        }
        try {
            $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
            $stderrTask = $proc.StandardError.ReadToEndAsync()
            if (-not $proc.WaitForExit(5000)) {
                try { $proc.Kill() } catch {}
                return $null
            }
            $outText = $stdoutTask.GetAwaiter().GetResult()
            [void]$stderrTask.GetAwaiter().GetResult()
            if ($proc.ExitCode -ne 0) {
                return $null
            }
            return $outText.Trim()
        } finally {
            $proc.Dispose()
        }
    } catch {
        return $null
    }
}

try {
    if (($null -ne $args) -and ($args.Count -gt 0)) {
        [Console]::Error.WriteLine("stop-backlog.ps1: unknown argument '$($args[0])'")
        exit 0
    }

    if ($Protocol -cnotin @('plain', 'hook-stop', 'followup')) {
        [Console]::Error.WriteLine("stop-backlog.ps1: invalid -Protocol '$Protocol' (expected plain, hook-stop, or followup)")
        exit 0
    }

    if ($env:AGENT_TRUNK_STOP_HOOK_ACTIVE -ceq '1') {
        exit 0
    }

    $stdinCwd = ''
    $stdinPayload = Read-OptionalStdin
    if (-not [string]::IsNullOrWhiteSpace($stdinPayload)) {
        $stopActive = $false
        try {
            $parsed = $stdinPayload | ConvertFrom-Json -NoEnumerate
            if ($parsed -is [System.Management.Automation.PSCustomObject]) {
                $p = $parsed.PSObject.Properties | Where-Object { $_.Name -ceq 'stop_hook_active' } | Select-Object -First 1
                if ($null -ne $p -and ($p.Value -is [bool]) -and $p.Value) {
                    $stopActive = $true
                }
                $pLoop = $parsed.PSObject.Properties | Where-Object { $_.Name -ceq 'loop_count' } | Select-Object -First 1
                if ($null -ne $pLoop -and $null -ne $pLoop.Value -and ([string]$pLoop.Value -cmatch '^[1-9][0-9]*$')) {
                    $stopActive = $true
                }
                $pCwd = $parsed.PSObject.Properties | Where-Object { $_.Name -ceq 'cwd' } | Select-Object -First 1
                if ($null -ne $pCwd -and ($pCwd.Value -is [string]) -and (-not [string]::IsNullOrWhiteSpace($pCwd.Value))) {
                    $stdinCwd = $pCwd.Value
                }
            }
        } catch {
            if (($stdinPayload -cmatch '"stop_hook_active"\s*:\s*true(?:\s|,|\}|$)') -or
                ($stdinPayload -cmatch '"loop_count"\s*:\s*[1-9][0-9]*(?:\s|,|\}|$)')) {
                $stopActive = $true
            }
        }
        if ($stopActive) {
            exit 0
        }
    }

    $trunkHome = ''
    if (Test-Path -LiteralPath 'Env:AGENT_TRUNK_HOME') {
        $rawHome = $env:AGENT_TRUNK_HOME
        if ([string]::IsNullOrWhiteSpace($rawHome) -or ($rawHome.Trim() -cne $rawHome) -or $rawHome.Contains("`n") -or $rawHome.Contains("`r")) {
            exit 0
        }
        if (-not [System.IO.Path]::IsPathFullyQualified($rawHome)) {
            exit 0
        }
        foreach ($seg in ($rawHome -split '[/\\]')) {
            if ($seg -eq '.' -or $seg -eq '..') {
                exit 0
            }
        }
        $trunkHome = $rawHome.TrimEnd('/', '\')
        if ([string]::IsNullOrEmpty($trunkHome)) {
            exit 0
        }
    } else {
        $homeDir = ''
        if ($env:OS -eq 'Windows_NT') {
            if (-not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) { $homeDir = $env:USERPROFILE }
            elseif (-not [string]::IsNullOrWhiteSpace($env:HOME)) { $homeDir = $env:HOME }
        } else {
            if (-not [string]::IsNullOrWhiteSpace($env:HOME)) { $homeDir = $env:HOME }
        }
        if (-not [string]::IsNullOrWhiteSpace($homeDir)) {
            $trunkHome = Join-Path $homeDir '.agent-trunk'
        }
    }

    $cfgObj = $null
    if (-not [string]::IsNullOrWhiteSpace($trunkHome)) {
        $configFile = Join-Path $trunkHome 'config.json'
        if (Test-Path -LiteralPath $configFile -PathType Leaf) {
            try {
                $cfgRaw = [System.IO.File]::ReadAllText($configFile, [System.Text.Encoding]::UTF8)
                $parsedCfg = $cfgRaw | ConvertFrom-Json -NoEnumerate
                if ($parsedCfg -is [System.Management.Automation.PSCustomObject]) {
                    $cfgObj = $parsedCfg
                }
            } catch {
                $cfgObj = $null
            }
        }
    }

    $resolvedThreshold = 3
    $rawTh = ''
    $thSource = ''
    if (-not [string]::IsNullOrEmpty($Threshold)) {
        $rawTh = $Threshold
        $thSource = '-Threshold'
    } elseif (-not [string]::IsNullOrEmpty($env:AGENT_TRUNK_BACKLOG_THRESHOLD)) {
        $rawTh = $env:AGENT_TRUNK_BACKLOG_THRESHOLD
        $thSource = 'AGENT_TRUNK_BACKLOG_THRESHOLD'
    } elseif ($null -ne $cfgObj) {
        $pTh = $cfgObj.PSObject.Properties | Where-Object { $_.Name -ceq 'backlogThreshold' } | Select-Object -First 1
        if ($null -ne $pTh -and $null -ne $pTh.Value) {
            $rawTh = [string]$pTh.Value
            $thSource = 'config.json'
        }
    }

    if (-not [string]::IsNullOrEmpty($rawTh)) {
        $candTh = $rawTh.Trim()
        if ($candTh -cmatch '^[1-9][0-9]{0,8}$') {
            $resolvedThreshold = [int]$candTh
        } else {
            [Console]::Error.WriteLine("stop-backlog.ps1: invalid backlog threshold '$rawTh' from $thSource; falling back to 3")
            $resolvedThreshold = 3
        }
    }

    $resolvedTrigger = 'notify'
    $rawTr = ''
    $trSource = ''
    if (-not [string]::IsNullOrEmpty($AutoTrigger)) {
        $rawTr = $AutoTrigger
        $trSource = '-AutoTrigger'
    } elseif (-not [string]::IsNullOrEmpty($env:AGENT_TRUNK_BACKLOG_AUTO_TRIGGER)) {
        $rawTr = $env:AGENT_TRUNK_BACKLOG_AUTO_TRIGGER
        $trSource = 'AGENT_TRUNK_BACKLOG_AUTO_TRIGGER'
    } elseif ($null -ne $cfgObj) {
        $pTr = $cfgObj.PSObject.Properties | Where-Object { $_.Name -ceq 'backlogAutoTrigger' } | Select-Object -First 1
        if ($null -ne $pTr -and $null -ne $pTr.Value) {
            $rawTr = [string]$pTr.Value
            $trSource = 'config.json'
        }
    }

    if (-not [string]::IsNullOrEmpty($rawTr)) {
        $candTr = $rawTr.Trim().ToLowerInvariant()
        if ($candTr -in @('notify', 'evolve')) {
            $resolvedTrigger = $candTr
        } else {
            [Console]::Error.WriteLine("stop-backlog.ps1: invalid backlog auto-trigger '$rawTr' from $trSource; falling back to notify")
            $resolvedTrigger = 'notify'
        }
    }

    $resolvedCadence = 8
    $rawCad = ''
    $cadSource = ''
    if (-not [string]::IsNullOrEmpty($Cadence)) {
        $rawCad = $Cadence
        $cadSource = '-Cadence'
    } elseif (-not [string]::IsNullOrEmpty($env:AGENT_TRUNK_REVIEW_CADENCE)) {
        $rawCad = $env:AGENT_TRUNK_REVIEW_CADENCE
        $cadSource = 'AGENT_TRUNK_REVIEW_CADENCE'
    } elseif ($null -ne $cfgObj) {
        $pCad = $cfgObj.PSObject.Properties | Where-Object { $_.Name -ceq 'reviewCadence' } | Select-Object -First 1
        if ($null -ne $pCad -and $null -ne $pCad.Value) {
            $rawCad = [string]$pCad.Value
            $cadSource = 'config.json'
        }
    }

    if (-not [string]::IsNullOrEmpty($rawCad)) {
        $candCad = $rawCad.Trim()
        if ($candCad -ceq '0' -or ($candCad -cmatch '^[1-9][0-9]{0,8}$')) {
            $resolvedCadence = [int]$candCad
        } else {
            [Console]::Error.WriteLine("stop-backlog.ps1: invalid review cadence '$rawCad' from $cadSource; falling back to 8")
            $resolvedCadence = 8
        }
    }

    $targetDir = ''
    if (-not [string]::IsNullOrWhiteSpace($RepoDir)) {
        $targetDir = $RepoDir
    } elseif (-not [string]::IsNullOrWhiteSpace($stdinCwd) -and (Test-Path -LiteralPath $stdinCwd -PathType Container)) {
        $targetDir = $stdinCwd
    } else {
        $targetDir = (Get-Location).ProviderPath
    }

    $gitCmd = Get-Command -Name 'git' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $gitExe = if ($null -ne $gitCmd) { $gitCmd.Source } else { '' }
    $gitRoot = ''
    if (-not [string]::IsNullOrWhiteSpace($gitExe) -and (-not [string]::IsNullOrWhiteSpace($targetDir)) -and (Test-Path -LiteralPath $targetDir -PathType Container)) {
        $topOut = Invoke-GitQuiet -GitExe $gitExe -GitArgs @('-C', $targetDir, 'rev-parse', '--show-toplevel')
        if (-not [string]::IsNullOrWhiteSpace($topOut)) {
            $gitRoot = $topOut
        }
    }

    $globalBacklog = ''
    if (-not [string]::IsNullOrWhiteSpace($BacklogPath)) {
        $globalBacklog = $BacklogPath
    } elseif (-not [string]::IsNullOrWhiteSpace($trunkHome)) {
        $globalBacklog = [System.IO.Path]::Combine($trunkHome, 'evolution', 'backlog.md')
    }

    $globalCount = Get-BacklogEntryCount -FilePath $globalBacklog
    $repoCount = 0
    if (-not [string]::IsNullOrWhiteSpace($gitRoot)) {
        $repoBacklog = [System.IO.Path]::Combine($gitRoot, '.agents', 'evolution', 'backlog.md')
        if (Test-Path -LiteralPath $repoBacklog -PathType Leaf) {
            $globalCanon = Get-CanonicalPath -PathValue $globalBacklog
            $repoCanon = Get-CanonicalPath -PathValue $repoBacklog
            $samePath = if ($env:OS -eq 'Windows_NT') {
                [string]::Equals($globalCanon, $repoCanon, [System.StringComparison]::OrdinalIgnoreCase)
            } else {
                [string]::Equals($globalCanon, $repoCanon, [System.StringComparison]::Ordinal)
            }
            if (-not $samePath) {
                $repoCount = Get-BacklogEntryCount -FilePath $repoBacklog
            }
        }
    }
    $count = $globalCount + $repoCount

    $gitCommits = 0
    if ($resolvedCadence -gt 0 -and (-not [string]::IsNullOrWhiteSpace($gitRoot)) -and (-not [string]::IsNullOrWhiteSpace($gitExe))) {
        $headSha = Invoke-GitQuiet -GitExe $gitExe -GitArgs @('-C', $gitRoot, 'rev-parse', '--verify', 'HEAD')
        if (-not [string]::IsNullOrWhiteSpace($headSha)) {
            $lastGov = Invoke-GitQuiet -GitExe $gitExe -GitArgs @('-C', $gitRoot, 'log', '--first-parent', '-n', '1', '--format=%H', '--', 'AGENTS.md', 'AUDIT.md', '.agents/rules')
            $rawCommits = if (-not [string]::IsNullOrWhiteSpace($lastGov)) {
                Invoke-GitQuiet -GitExe $gitExe -GitArgs @('-C', $gitRoot, 'rev-list', '--first-parent', '--count', ($lastGov + '..HEAD'))
            } else {
                Invoke-GitQuiet -GitExe $gitExe -GitArgs @('-C', $gitRoot, 'rev-list', '--first-parent', '--count', 'HEAD')
            }
            if (-not [string]::IsNullOrWhiteSpace($rawCommits) -and ($rawCommits -ceq '0' -or $rawCommits -cmatch '^[1-9][0-9]{0,8}$')) {
                $gitCommits = [int]$rawCommits
            }
        }
    }

    $backlogHit = ($count -ge $resolvedThreshold)
    $cadenceHit = ($resolvedCadence -gt 0 -and $gitCommits -ge $resolvedCadence)
    if ((-not $backlogHit) -and (-not $cadenceHit)) {
        exit 0
    }

    if ($backlogHit -and $cadenceHit) {
        $notifyMsg = "[agent-trunk] evolution/backlog.md has $count pending entries (threshold: $resolvedThreshold) and $gitCommits first-parent commits since last governance/Polar Star update (cadence: $resolvedCadence). Run evolve-trunk to review drift and consume pending entries."
        $evolveMsg = "evolution/backlog.md has $count pending entries (threshold: $resolvedThreshold) and $gitCommits first-parent commits since last governance/Polar Star update (cadence: $resolvedCadence). Run the evolve-trunk skill post-process now to review Polar Star drift, propose updates, and consume resolved entries (preserve write-approval gate unless auto-writes are explicitly permitted)."
    } elseif ($backlogHit) {
        $notifyMsg = "[agent-trunk] evolution/backlog.md has $count pending entries (threshold: $resolvedThreshold). Run evolve-trunk to review and consume them."
        $evolveMsg = "evolution/backlog.md has $count pending entries (threshold: $resolvedThreshold). Run the evolve-trunk skill post-process now to review, propose, and consume resolved entries (preserve write-approval gate unless auto-writes are explicitly permitted)."
    } else {
        $notifyMsg = "[agent-trunk] $gitCommits first-parent commits since last governance/Polar Star update (cadence: $resolvedCadence). Run evolve-trunk to review Polar Star drift, hotspots, and subtraction candidates."
        $evolveMsg = "$gitCommits first-parent commits since last governance/Polar Star update (cadence: $resolvedCadence). Run the evolve-trunk skill post-process now to review Polar Star drift, hotspots, and subtraction candidates (preserve write-approval gate unless auto-writes are explicitly permitted)."
    }

    if ($Protocol -ceq 'plain') {
        if ($resolvedTrigger -ceq 'evolve') {
            Write-HookLine "[agent-trunk] $evolveMsg"
        } else {
            Write-HookLine $notifyMsg
        }
    } elseif ($Protocol -ceq 'hook-stop') {
        if ($resolvedTrigger -ceq 'evolve') {
            $outObj = [ordered]@{ decision = 'block'; reason = $evolveMsg }
        } else {
            $outObj = [ordered]@{ systemMessage = $notifyMsg }
        }
        Write-HookLine ($outObj | ConvertTo-Json -Depth 4 -Compress)
    } else {
        if ($resolvedTrigger -ceq 'evolve') {
            $outObj = [ordered]@{ followup_message = $evolveMsg }
            Write-HookLine ($outObj | ConvertTo-Json -Depth 4 -Compress)
        } else {
            [Console]::Error.WriteLine($notifyMsg)
            Write-HookLine '{}'
        }
    }
} catch {
    [Console]::Error.WriteLine('stop-backlog.ps1: ' + $_.Exception.Message)
}
exit 0
