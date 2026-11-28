#Requires -Version 7.0
# Zero-token Stop hook trigger for <AGENT_TRUNK_HOME>/evolution/backlog.md (PowerShell 7).
# Counts pending entries matching ^## \[[0-9]{4}-[0-9]{2}-[0-9]{2}\]( |$) outside code fences.
# Never blocks session exit on hook errors (fail-safe exit 0).
#
# Protocols:
#   -Protocol plain      (default): 1-line text reminder when count >= threshold
#   -Protocol hook-stop           : {"systemMessage":"..."} (notify) | {"decision":"block","reason":"..."} (evolve)
#   -Protocol followup            : {} on stdout + 1-line reminder on stderr (notify) | {"followup_message":"..."} (evolve)
#
# ASCII-only: keeps PowerShell scripts safe across all code pages without BOM.
param(
    [string]$Protocol = 'plain',
    [string]$Threshold = '',
    [string]$AutoTrigger = '',
    [string]$BacklogPath = ''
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
        if ([string]::IsNullOrWhiteSpace($homeDir)) {
            exit 0
        }
        $trunkHome = Join-Path $homeDir '.agent-trunk'
    }

    $effectiveBacklog = if (-not [string]::IsNullOrWhiteSpace($BacklogPath)) {
        $BacklogPath
    } else {
        [System.IO.Path]::Combine($trunkHome, 'evolution', 'backlog.md')
    }

    if (-not (Test-Path -LiteralPath $effectiveBacklog -PathType Leaf)) {
        exit 0
    }
    $rawBacklog = [System.IO.File]::ReadAllText($effectiveBacklog, [System.Text.Encoding]::UTF8)
    if ($rawBacklog.Length -eq 0) {
        exit 0
    }

    $cfgObj = $null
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

    $inFence = $false
    $fenceChar = ''
    $fenceLen = 0
    $count = 0
    foreach ($rawLine in ($rawBacklog -split "`n")) {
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
                $count++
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

    if ($count -lt $resolvedThreshold) {
        exit 0
    }

    $notifyMsg = "[agent-trunk] evolution/backlog.md has $count pending entries (threshold: $resolvedThreshold). Run evolve-trunk to review and consume them."
    $evolveMsg = "evolution/backlog.md has $count pending entries (threshold: $resolvedThreshold). Run the evolve-trunk skill post-process now to review, propose, and consume resolved entries (preserve write-approval gate unless auto-writes are explicitly permitted)."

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
