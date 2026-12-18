#Requires -Version 7.0
# Shell execution guard hook supporting decision (default), permission, and hook-specific protocols.
# Reads hook JSON from UTF-8 stdin and prints:
#   -Protocol decision      (default): {"decision":"deny"|"ask",...}
#   -Protocol permission             : {"permission":"deny"|"allow","user_message":"...","agent_message":"..."}
#   -Protocol hook-specific          : {"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"..."}} on deny; empty stdout on non-deny
# Non-denied commands in decision mode return "ask" (respecting Always-Allow cache
# without escalating permissions to auto-allow).
# ASCII-only: keeps PowerShell scripts safe across all code pages without BOM.
# Simple param block (no [Parameter] attributes) captures any unexpected arguments
# in the automatic $args variable for fail-closed handling.
# Threat Model: Best-effort accidental-command guardrail for normal agent shell calls
#   (blocks force/mirror/protected-ref-delete git pushes, git reset --hard, direct merges
#   into main/master, plaintext .env access, and out-of-repo recursive force deletes).
# Non-Goals: Not an adversarial shell sandbox or security isolation boundary; true OS,
#   process, network, and credential isolation belongs to the host sandbox, container/VM, and branch protections.
param(
    [string]$Protocol = 'decision'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function U([string]$Escaped) {
    return [regex]::Unescape($Escaped)
}

# [Console]::SetIn / SetOut wrap StringReader / StringWriter in SyncTextReader / SyncTextWriter.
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

function Emit([string]$Decision, [string]$Reason) {
    if ($Protocol -eq 'permission') {
        if ($Decision -eq 'deny') {
            $obj = [ordered]@{
                permission    = 'deny'
                user_message  = $Reason
                agent_message = $Reason
            }
        } else {
            $obj = [ordered]@{
                permission    = 'allow'
                user_message  = ''
                agent_message = ''
            }
        }
    } elseif ($Protocol -eq 'hook-specific') {
        if ($Decision -ne 'deny') {
            return
        }
        $obj = [ordered]@{
            hookSpecificOutput = [ordered]@{
                hookEventName            = 'PreToolUse'
                permissionDecision       = 'deny'
                permissionDecisionReason = $Reason
            }
        }
    } else {
        $obj = [ordered]@{ decision = $Decision }
        if ($Reason) {
            $obj['reason'] = $Reason
        }
    }
    $json = $obj | ConvertTo-Json -Depth 4 -Compress
    if (Test-IsInProcessStringWriter ([Console]::Out)) {
        [Console]::Out.WriteLine($json)
    } else {
        $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($json + "`n")
        $stdout = [Console]::OpenStandardOutput()
        try {
            $stdout.Write($bytes, 0, $bytes.Length)
            $stdout.Flush()
        } finally {
            $stdout.Dispose()
        }
    }
}

if (($null -ne $args) -and ($args.Count -gt 0)) {
    if ($Protocol -cnotin @('decision', 'permission', 'hook-specific')) {
        $Protocol = 'decision'
    }
    Emit 'deny' 'guard-shell.ps1 invalid CLI arguments.'
    exit 0
}

if ($Protocol -cnotin @('decision', 'permission', 'hook-specific')) {
    $Protocol = 'decision'
    Emit 'deny' 'guard-shell.ps1 invalid -Protocol value (expected decision, permission, or hook-specific).'
    exit 0
}

function Get-HookInput {
    if (Test-IsInProcessStringReader ([Console]::In)) {
        $text = [Console]::In.ReadToEnd()
    } else {
        $stdin = [Console]::OpenStandardInput()
        try {
            $reader = [System.IO.StreamReader]::new($stdin, [System.Text.UTF8Encoding]::new($false), $true)
            try {
                $text = $reader.ReadToEnd()
            } finally {
                $reader.Dispose()
            }
        } finally {
            $stdin.Dispose()
        }
    }
    if ([string]::IsNullOrWhiteSpace($text)) {
        throw 'Empty hook input'
    }
    $parsed = $text | ConvertFrom-Json
    if (-not ($parsed -is [System.Management.Automation.PSCustomObject])) {
        throw 'Hook payload must be a JSON object'
    }
    return $parsed
}

function Split-Segments([string]$Text) {
    $segments = New-Object System.Collections.Generic.List[string]
    $sb = New-Object System.Text.StringBuilder
    $inS = $false
    $inD = $false
    $n = $Text.Length
    $i = 0
    while ($i -lt $n) {
        $ch = [string]$Text[$i]
        if ($inS) {
            [void]$sb.Append($ch)
            if ($ch -eq "'") { $inS = $false }
            $i++
            continue
        }
        if ($inD) {
            [void]$sb.Append($ch)
            if ($ch -eq '"') { $inD = $false }
            $i++
            continue
        }
        if ($ch -eq "'") { $inS = $true; [void]$sb.Append($ch); $i++; continue }
        if ($ch -eq '"') { $inD = $true; [void]$sb.Append($ch); $i++; continue }
        if ($ch -eq '{' -and ($i + 1) -lt $n -and [string]$Text[$i + 1] -eq '}') {
            [void]$sb.Append('{}')
            $i += 2
            continue
        }
        if ($ch -in @(';', "`n", "`r", '(', ')', '{', '}')) {
            $seg = $sb.ToString().Trim()
            if ($seg) { $segments.Add($seg) }
            $sb.Length = 0
            $i++
            continue
        }
        if ($ch -eq '|') {
            $seg = $sb.ToString().Trim()
            if ($seg) { $segments.Add($seg) }
            $sb.Length = 0
            $i += if (($i + 1) -lt $n -and [string]$Text[$i + 1] -eq '|') { 2 } else { 1 }
            continue
        }
        if ($ch -eq '&') {
            $prevCh = if ($i -gt 0) { [string]$Text[$i - 1] } else { '' }
            $nextCh = if (($i + 1) -lt $n) { [string]$Text[$i + 1] } else { '' }
            if ($prevCh -in @('>', '<') -or $nextCh -eq '>') {
                [void]$sb.Append($ch)
                $i++
                continue
            }
            $seg = $sb.ToString().Trim()
            if ($seg) { $segments.Add($seg) }
            $sb.Length = 0
            $i += if ($nextCh -eq '&') { 2 } else { 1 }
            continue
        }
        [void]$sb.Append($ch)
        $i++
    }
    $tail = $sb.ToString().Trim()
    if ($tail) { $segments.Add($tail) }
    return ,([string[]]$segments.ToArray())
}

function Get-Tokens([string]$Part) {
    $tokens = New-Object System.Collections.Generic.List[string]
    $sb = New-Object System.Text.StringBuilder
    $hasToken = $false
    $inS = $false
    $inD = $false
    $n = $Part.Length
    $i = 0
    while ($i -lt $n) {
        $ch = $Part[$i]
        if ($inS) {
            if ($ch -eq "'") { $inS = $false } else { [void]$sb.Append($ch) }
            $i++
            continue
        }
        if ($inD) {
            if ($ch -eq '"') { $inD = $false } else { [void]$sb.Append($ch) }
            $i++
            continue
        }
        if ($ch -eq "'") { $inS = $true; $hasToken = $true; $i++; continue }
        if ($ch -eq '"') { $inD = $true; $hasToken = $true; $i++; continue }
        if ([char]::IsWhiteSpace($ch)) {
            if ($hasToken) {
                $tokens.Add($sb.ToString())
                $sb.Length = 0
                $hasToken = $false
            }
            $i++
            continue
        }
        [void]$sb.Append($ch)
        $hasToken = $true
        $i++
    }
    if ($hasToken) { $tokens.Add($sb.ToString()) }
    return ,([string[]]$tokens.ToArray())
}

function Remove-EnvPrefix([string[]]$Tokens) {
    $i = 0
    while ($i -lt $Tokens.Length -and $Tokens[$i] -match '^[A-Za-z_][A-Za-z0-9_]*=') {
        $i++
    }
    if ($i -ge $Tokens.Length) { return ,([string[]]@()) }
    return ,([string[]]@($Tokens[$i..($Tokens.Length - 1)]))
}

$GitGlobalValueOpts = @('-C', '-c', '--git-dir', '--work-tree', '--namespace', '--super-prefix', '--config-env', '--exec-path')
$PushValueOpts = @('-o', '--push-option', '--repo', '--receive-pack', '--exec')
$CheckoutBranchOpts = @('-b', '-B', '-c', '-C', '--orphan')
$CheckoutSkipValueOpts = @('--conflict', '--pathspec-from-file')
$ShellWrappers = @('sh', 'bash', 'zsh', 'dash', 'ksh', 'cmd', 'cmd.exe', 'powershell', 'powershell.exe', 'pwsh')
$RtkValueOpts = @('--config', '-c', '--format', '--output', '--max-lines', '--tee-file', '--mode', '--filter')
$RtkPassthroughSubcmds = @('proxy', 'bypass', 'exec', 'err', 'test', 'summary')
$RmCmds = @('rm', 'rm.exe', 'remove-item', 'ri', 'del', 'erase', 'rd', 'rmdir')
$CdCmds = @('cd', 'pushd', 'set-location', 'sl')

function Parse-Find([string[]]$Rest) {
    $searchPaths = New-Object System.Collections.Generic.List[string]
    $i = 0
    while ($i -lt $Rest.Length) {
        $tok = $Rest[$i]
        if ($tok -eq '-f' -and ($i + 1) -lt $Rest.Length) {
            $searchPaths.Add($Rest[$i + 1])
            $i += 2
            continue
        }
        if ($tok -cin @('-H', '-L', '-P', '-E', '-X', '-d', '-s', '-x')) {
            $i++
            continue
        }
        if ($tok.StartsWith('-') -or $tok -in @('!', '(', ')', ',')) {
            break
        }
        $searchPaths.Add($tok)
        $i++
    }
    if ($searchPaths.Count -eq 0) { $searchPaths.Add('.') }
    $hasDelete = $false
    $execCmds = New-Object System.Collections.Generic.List[object]
    while ($i -lt $Rest.Length) {
        $tok = $Rest[$i]
        if ($tok -eq '-delete') {
            $hasDelete = $true
            $i++
            continue
        }
        if ($tok -in @('-exec', '-execdir', '-ok', '-okdir')) {
            $i++
            $emb = New-Object System.Collections.Generic.List[string]
            while ($i -lt $Rest.Length -and $Rest[$i] -notin @(';', '+')) {
                $emb.Add($Rest[$i])
                $i++
            }
            if ($emb.Count -gt 0) { $execCmds.Add([string[]]$emb.ToArray()) }
            $i++
            continue
        }
        $i++
    }
    return [pscustomobject]@{
        SearchPaths = [string[]]$searchPaths.ToArray()
        ExecCmds    = [object[]]$execCmds.ToArray()
        HasDelete   = $hasDelete
    }
}

function Unwrap-Wrappers([string[]]$Tokens) {
    $fromXargs = $false
    $cur = $Tokens
    for ($step = 0; $step -lt 10; $step++) {
        $cur = Remove-EnvPrefix $cur
        if ($cur.Length -eq 0) { break }
        $base = [System.IO.Path]::GetFileName(($cur[0] -replace '\\', '/')).ToLowerInvariant()
        if ($base -eq 'sudo') {
            $i = 1
            while ($i -lt $cur.Length -and $cur[$i].StartsWith('-')) {
                if (($cur[$i] -in @('-u', '-g', '-h', '-p', '-r', '-t', '-C', '-T')) -and ($i + 1) -lt $cur.Length) { $i += 2 } else { $i++ }
            }
            $cur = [string[]]@(if ($i -lt $cur.Length) { $cur[$i..($cur.Length - 1)] })
            continue
        }
        if ($base -eq 'env') {
            $i = 1
            while ($i -lt $cur.Length) {
                if (($cur[$i] -in @('-u', '-C', '-S')) -and ($i + 1) -lt $cur.Length) { $i += 2 }
                elseif ($cur[$i].StartsWith('-') -or $cur[$i] -match '^[A-Za-z_][A-Za-z0-9_]*=') { $i++ }
                else { break }
            }
            $cur = [string[]]@(if ($i -lt $cur.Length) { $cur[$i..($cur.Length - 1)] })
            continue
        }
        if ($base -in @('command', 'nohup', 'exec', 'time')) {
            $i = 1
            while ($i -lt $cur.Length -and $cur[$i].StartsWith('-')) { $i++ }
            $cur = [string[]]@(if ($i -lt $cur.Length) { $cur[$i..($cur.Length - 1)] })
            continue
        }
        if ($base -eq 'nice') {
            $i = 1
            while ($i -lt $cur.Length -and $cur[$i].StartsWith('-')) {
                if ($cur[$i] -eq '-n' -and ($i + 1) -lt $cur.Length) { $i += 2 } else { $i++ }
            }
            $cur = [string[]]@(if ($i -lt $cur.Length) { $cur[$i..($cur.Length - 1)] })
            continue
        }
        if ($base -eq 'timeout') {
            $i = 1
            while ($i -lt $cur.Length -and $cur[$i].StartsWith('-')) {
                if (($cur[$i] -in @('-k', '-s', '--kill-after', '--signal')) -and ($i + 1) -lt $cur.Length) { $i += 2 } else { $i++ }
            }
            if ($i -lt $cur.Length) { $i++ }
            $cur = [string[]]@(if ($i -lt $cur.Length) { $cur[$i..($cur.Length - 1)] })
            continue
        }
        if ($base -eq 'xargs') {
            $fromXargs = $true
            $i = 1
            while ($i -lt $cur.Length -and $cur[$i].StartsWith('-')) {
                if (($cur[$i] -in @('-n', '-L', '-I', '-J', '-P', '-d', '-E', '-s', '-a')) -and ($i + 1) -lt $cur.Length) { $i += 2 } else { $i++ }
            }
            $cur = [string[]]@(if ($i -lt $cur.Length) { $cur[$i..($cur.Length - 1)] })
            continue
        }
        if ($base -in @('rtk', 'rtk.exe')) {
            $i = 1
            $sawDd = $false
            while ($i -lt $cur.Length -and $cur[$i].StartsWith('-')) {
                $tok = $cur[$i]
                if ($tok -eq '--') {
                    $i++
                    $sawDd = $true
                    break
                }
                if (($RtkValueOpts -ccontains $tok) -and ($i + 1) -lt $cur.Length) {
                    $i += 2
                } else {
                    $i++
                }
            }
            if (-not $sawDd -and $i -lt $cur.Length -and ($RtkPassthroughSubcmds -contains $cur[$i].ToLowerInvariant())) {
                $subcmd = $cur[$i].ToLowerInvariant()
                $i++
                while ($i -lt $cur.Length -and $cur[$i].StartsWith('-')) {
                    if ($cur[$i] -eq '--') {
                        $i++
                        break
                    }
                    $i++
                }
                $rest = [string[]]@(if ($i -lt $cur.Length) { $cur[$i..($cur.Length - 1)] })
                if (($subcmd -in @('proxy', 'bypass')) -and $rest.Length -eq 1 -and ($rest[0] -match '\s')) {
                    $rest = Get-Tokens $rest[0]
                }
                $cur = $rest
            } else {
                $cur = [string[]]@(if ($i -lt $cur.Length) { $cur[$i..($cur.Length - 1)] })
            }
            continue
        }
        break
    }
    return [pscustomobject]@{ Tokens = $cur; FromXargs = $fromXargs }
}

function Expand-AllCommands([string]$Text, [int]$Depth = 0) {
    $out = New-Object System.Collections.Generic.List[object]
    if ($Depth -gt 4) { return ,([object[]]$out.ToArray()) }
    foreach ($seg in (Split-Segments $Text)) {
        $unwrapped = Unwrap-Wrappers (Get-Tokens $seg)
        $tokens = [string[]]@($unwrapped.Tokens)
        if ($tokens.Length -eq 0) { continue }
        $base = [System.IO.Path]::GetFileName(($tokens[0] -replace '\\', '/')).ToLowerInvariant()
        if ($ShellWrappers -contains $base) {
            $nested = $null
            $i = 1
            while ($i -lt $tokens.Length) {
                $low = $tokens[$i].ToLowerInvariant()
                if (($low -in @('-c', '-lc', '/c', '-command')) -and ($i + 1) -lt $tokens.Length) {
                    $nested = if ($low -eq '-command') { ($tokens[($i + 1)..($tokens.Length - 1)] -join ' ') } else { $tokens[$i + 1] }
                    break
                }
                if ($low -match '^-[a-z]*c$' -and ($i + 1) -lt $tokens.Length) {
                    $nested = $tokens[$i + 1]
                    break
                }
                $i++
            }
            if ($nested) {
                foreach ($subItem in (Expand-AllCommands $nested ($Depth + 1))) { $out.Add($subItem) }
                continue
            }
        }
        $out.Add($unwrapped)
        if ($base -in @('git', 'git.exe')) {
            $i = 1
            while ($i -lt $tokens.Length) {
                $tok = $tokens[$i]
                if ($tok -eq '--') { break }
                if ($tok -ceq '-c' -and ($i + 1) -lt $tokens.Length) {
                    $kv = $tokens[$i + 1]
                    if ($kv -imatch '^alias\.[^=]+=(.+)$') {
                        $rhs = $Matches[1].Trim()
                        $expandedAlias = if ($rhs.StartsWith('!')) { $rhs.Substring(1) } else { 'git ' + $rhs }
                        foreach ($subItem in (Expand-AllCommands $expandedAlias ($Depth + 1))) { $out.Add($subItem) }
                    }
                    $i += 2
                    continue
                }
                if ($tok.StartsWith('-')) {
                    $i += if ($GitGlobalValueOpts -ccontains $tok) { 2 } else { 1 }
                    continue
                }
                break
            }
        }
        if ($base -in @('find', 'find.exe')) {
            $findRest = [string[]]@(if ($tokens.Length -gt 1) { $tokens[1..($tokens.Length - 1)] })
            $parsedFind = Parse-Find $findRest
            foreach ($emb in @($parsedFind.ExecCmds)) {
                $expandedEmb = New-Object System.Collections.Generic.List[string]
                foreach ($etok in @($emb)) {
                    if ($etok -eq '{}') {
                        foreach ($sp in @($parsedFind.SearchPaths)) { $expandedEmb.Add($sp) }
                    } else {
                        $expandedEmb.Add($etok)
                    }
                }
                $u = Unwrap-Wrappers ([string[]]$expandedEmb.ToArray())
                if (@($u.Tokens).Length -gt 0) { $out.Add($u) }
            }
        }
    }
    return ,([object[]]$out.ToArray())
}

function Get-GitSubcommand([string[]]$Tokens) {
    if ($Tokens.Length -eq 0) { return $null }
    $base = [System.IO.Path]::GetFileName(($Tokens[0] -replace '\\', '/')).ToLowerInvariant()
    if ($base -notin @('git', 'git.exe')) { return $null }
    $gitCwd = $null
    $i = 1
    while ($i -lt $Tokens.Length) {
        $tok = $Tokens[$i]
        if ($tok -eq '--') { break }
        if ($GitGlobalValueOpts -ccontains $tok) {
            if ($tok -ceq '-C' -and ($i + 1) -lt $Tokens.Length) {
                $gitCwd = $Tokens[$i + 1]
            }
            $i += 2
            continue
        }
        if ($tok.StartsWith('-')) {
            $i++
            continue
        }
        $rest = [string[]]@(if (($i + 1) -lt $Tokens.Length) { $Tokens[($i + 1)..($Tokens.Length - 1)] })
        return [pscustomobject]@{ Sub = $tok; Rest = $rest; GitCwd = $gitCwd }
    }
    return $null
}

$PushForceLongRe  = '^--fo(?:r(?:c(?:e(?:-w[a-z-]*(?:=.*)?)?)?)?)?$'
$PushMirrorLongRe = '^--mi(?:r(?:r(?:o(?:r)?)?)?)?$'
$PushDeleteLongRe = '^--de(?:l(?:e(?:t(?:e)?)?)?)?$'
$ResetHardLongRe  = '^--ha(?:r(?:d)?)?$'
$ProtectedRefs    = @('main', 'master', 'refs/heads/main', 'refs/heads/master')

function Test-ForcePush([object[]]$Commands) {
    foreach ($entry in $Commands) {
        $g = Get-GitSubcommand ([string[]]@($entry.Tokens))
        if ($null -eq $g -or $g.Sub -ne 'push') { continue }
        $rest = [string[]]@($g.Rest)
        $afterDd = $false
        $isDelete = $false
        $positionals = New-Object System.Collections.Generic.List[string]
        $i = 0
        while ($i -lt $rest.Length) {
            $tok = $rest[$i]
            if (-not $afterDd) {
                if ($tok -eq '--') { $afterDd = $true; $i++; continue }
                if ($tok -cmatch $PushForceLongRe -or $tok -cmatch $PushMirrorLongRe) { return $true }
                if ($tok -cmatch '^-[A-Za-z]*f[A-Za-z]*$') { return $true }
                if ($tok -cmatch $PushDeleteLongRe -or $tok -cmatch '^-[A-Za-z]*d[A-Za-z]*$') { $isDelete = $true; $i++; continue }
                if ($PushValueOpts -contains $tok) { $i += 2; continue }
                if ($tok.StartsWith('-')) { $i++; continue }
            }
            if ($tok.StartsWith('+') -and $tok.Length -gt 1) { return $true }
            if ($tok.StartsWith(':') -and ($ProtectedRefs -contains $tok.Substring(1))) { return $true }
            $positionals.Add($tok)
            $i++
        }
        if ($isDelete) {
            foreach ($p in $positionals) {
                if ($ProtectedRefs -contains $p) { return $true }
            }
        }
    }
    return $false
}

function Test-ResetHard([object[]]$Commands) {
    foreach ($entry in $Commands) {
        $g = Get-GitSubcommand ([string[]]@($entry.Tokens))
        if ($null -eq $g -or $g.Sub -ne 'reset') { continue }
        foreach ($tok in @($g.Rest)) {
            if ($tok -eq '--') { break }
            if ($tok -cmatch $ResetHardLongRe) { return $true }
        }
    }
    return $false
}

# Runs a native command with explicit UTF-8 stdout decoding, independent of [Console]::OutputEncoding.
function Invoke-Utf8Command([string]$FileName, [string[]]$ArgList) {
    try {
        $exe = $FileName
        if (-not [System.IO.Path]::IsPathRooted($exe)) {
            $cmd = Get-Command $exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($null -eq $cmd) { return '' }
            $exe = $cmd.Source
        }
        $psi = [System.Diagnostics.ProcessStartInfo]::new($exe)
        foreach ($a in $ArgList) { $psi.ArgumentList.Add($a) }
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
        $proc = [System.Diagnostics.Process]::Start($psi)
        if ($null -eq $proc) { return '' }
        try {
            $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
            $stderrTask = $proc.StandardError.ReadToEndAsync()
            $proc.WaitForExit()
            $stdout = $stdoutTask.GetAwaiter().GetResult()
            [void]$stderrTask.GetAwaiter().GetResult()
            if ($proc.ExitCode -ne 0) { return '' }
            return $stdout.Trim()
        } finally {
            $proc.Dispose()
        }
    } catch {
        return ''
    }
}

function Get-CurrentBranch([string]$Cwd) {
    return Invoke-Utf8Command 'git' @('-C', $Cwd, 'rev-parse', '--abbrev-ref', 'HEAD')
}

function Test-SafePull([string[]]$Rest) {
    foreach ($tok in $Rest) {
        if ($tok -eq '--') { break }
        if ($tok -in @('-r', '--rebase', '--ff-only') -or ($tok.StartsWith('--rebase=') -and $tok -ne '--rebase=false')) {
            return $true
        }
    }
    return $false
}

function Test-MergeToProtected([object[]]$Commands, [string]$Cwd) {
    $effectiveCwd = Resolve-RealPath $Cwd
    $simulatedBranch = $null
    foreach ($entry in $Commands) {
        $tokens = [string[]]@($entry.Tokens)
        if ($tokens.Length -eq 0) { continue }
        $cmdBase = [System.IO.Path]::GetFileName(($tokens[0] -replace '\\', '/')).ToLowerInvariant()
        if ($CdCmds -contains $cmdBase) {
            $effectiveCwd = Resolve-CdTarget $tokens $effectiveCwd
            $simulatedBranch = $null
            continue
        }
        $g = Get-GitSubcommand $tokens
        if ($null -eq $g) { continue }
        $baseCwd = if ($effectiveCwd) { $effectiveCwd } else { $Cwd }
        $cmdCwd = $baseCwd
        if ($g.GitCwd) {
            if ([System.IO.Path]::IsPathRooted($g.GitCwd)) {
                $cmdCwd = $g.GitCwd
            } else {
                $cmdCwd = Join-Path $baseCwd $g.GitCwd
            }
        }
        $rest = [string[]]@($g.Rest)
        if ($g.Sub -in @('checkout', 'switch')) {
            $ddIdx = [Array]::IndexOf($rest, '--')
            $hasDd = $ddIdx -ge 0
            $scan = [string[]]@(if ($hasDd) { if ($ddIdx -gt 0) { $rest[0..($ddIdx - 1)] } } else { $rest })
            $target = $null
            $i = 0
            while ($i -lt $scan.Length) {
                $tok = $scan[$i]
                if (($CheckoutBranchOpts -ccontains $tok) -and ($i + 1) -lt $scan.Length) {
                    $target = $scan[$i + 1]
                    break
                }
                if (($CheckoutSkipValueOpts -ccontains $tok) -and ($i + 1) -lt $scan.Length) {
                    $i += 2
                    continue
                }
                if ($tok.StartsWith('-')) { $i++; continue }
                $target = $tok
                break
            }
            if ($null -ne $target -and -not $hasDd) {
                $simulatedBranch = $target
            }
        } elseif ($g.Sub -eq 'merge' -or ($g.Sub -eq 'pull' -and -not (Test-SafePull $rest))) {
            $branch = if ($null -ne $simulatedBranch -and -not $g.GitCwd) { $simulatedBranch } else { Get-CurrentBranch $cmdCwd }
            if ($branch -eq 'main' -or $branch -eq 'master') { return $true }
        }
    }
    return $false
}

function Test-DotEnvToken([string]$RawTok) {
    $token = $RawTok.Trim().TrimEnd('\')
    if (-not $token) { return $false }
    $base = ($token -replace '\\', '/').Split('/')[-1]
    if ($base -eq '.env.example') { return $false }
    if ($base -eq '.env' -or $base.StartsWith('.env.')) { return $true }
    if ($base.IndexOfAny([char[]]@('*', '?', '[')) -ge 0) {
        try {
            $wc = New-Object System.Management.Automation.WildcardPattern($base, [System.Management.Automation.WildcardOptions]::None)
            $matchesEnv = $wc.IsMatch('.env') -or $wc.IsMatch('.env.local')
            $matchesUnrelated = $wc.IsMatch('.gitignore') -or $wc.IsMatch('README.md')
            if ($matchesEnv -and -not $matchesUnrelated) { return $true }
        } catch [System.Management.Automation.WildcardPatternException] {
        }
    }
    return $false
}

$RedirOpRe       = '^(?:\d*&?>>?|\d*<)$'
$RedirAttachedRe = '^(?:\d*&?>>?|\d*<)(.+)$'
$EchoCmds        = @('echo', 'printf', 'write-output')

function Test-DotEnv([object[]]$Commands) {
    foreach ($entry in $Commands) {
        $tokens = [string[]]@($entry.Tokens)
        if ($tokens.Length -eq 0) { continue }
        $cmdBase = [System.IO.Path]::GetFileName(($tokens[0] -replace '\\', '/')).ToLowerInvariant()
        $g = Get-GitSubcommand $tokens
        if ($null -ne $g) {
            $rest = [string[]]@($g.Rest)
            if ($g.Sub -in @('check-ignore', 'status', 'log', 'reset')) { continue }
            if ($g.Sub -eq 'rm' -and ($rest -contains '--cached')) { continue }
            if ($g.Sub -eq 'restore' -and (($rest -contains '--staged') -or ($rest -ccontains '-S'))) { continue }
            if ($g.Sub -eq 'commit') {
                $i = 0
                while ($i -lt $rest.Length) {
                    $tok = $rest[$i]
                    if (($tok -in @('-m', '--message', '-F', '--file')) -and ($i + 1) -lt $rest.Length) {
                        if (($tok -in @('-F', '--file')) -and (Test-DotEnvToken $rest[$i + 1])) { return $true }
                        $i += 2
                        continue
                    }
                    if ($tok.StartsWith('--message=') -or $tok.StartsWith('-m')) { $i++; continue }
                    foreach ($piece in ($tok -split '[=:<>]')) {
                        if (Test-DotEnvToken $piece) { return $true }
                    }
                    $i++
                }
                continue
            }
        }
        if ($EchoCmds -contains $cmdBase) {
            $i = 1
            while ($i -lt $tokens.Length) {
                $tok = $tokens[$i]
                if ($tok -match $RedirOpRe -and ($i + 1) -lt $tokens.Length) {
                    if (Test-DotEnvToken $tokens[$i + 1]) { return $true }
                    $i += 2
                    continue
                }
                if ($tok -match $RedirAttachedRe -and (Test-DotEnvToken $Matches[1])) { return $true }
                $i++
            }
            continue
        }
        for ($j = 1; $j -lt $tokens.Length; $j++) {
            foreach ($piece in ($tokens[$j] -split '[=:<>]')) {
                if (Test-DotEnvToken $piece) { return $true }
            }
        }
    }
    return $false
}

function Resolve-RealPath([string]$Path) {
    $full = [System.IO.Path]::GetFullPath($Path)
    $sep = [System.IO.Path]::DirectorySeparatorChar
    $tail = New-Object System.Collections.Generic.List[string]
    $probe = $full
    while ($probe -and -not (Test-Path -LiteralPath $probe)) {
        $leaf = Split-Path -Leaf $probe
        $parent = Split-Path -Parent $probe
        if (-not $parent -or $parent -eq $probe) { break }
        $tail.Add($leaf)
        $probe = $parent
    }
    $resolvedBase = $probe
    if ($probe -and (Test-Path -LiteralPath $probe)) {
        try {
            $item = Get-Item -LiteralPath $probe -Force
            if ($item.PSObject.Properties['ResolvedTarget'] -and $item.ResolvedTarget) {
                $resolvedBase = [string]$item.ResolvedTarget
            } else {
                $resolvedBase = $item.FullName
            }
        } catch {
            $resolvedBase = $probe
        }
        if ($sep -eq '/' -and (Test-Path -LiteralPath $resolvedBase -PathType Container)) {
            $p = Invoke-Utf8Command '/bin/sh' @('-c', 'cd "$1" 2>/dev/null && pwd -P', '--', $resolvedBase)
            if ($p) { $resolvedBase = $p }
        }
    }
    $result = $resolvedBase
    for ($idx = $tail.Count - 1; $idx -ge 0; $idx--) {
        $result = Join-Path $result $tail[$idx]
    }
    return [System.IO.Path]::GetFullPath($result)
}

function Get-RepoRoot([string]$Cwd) {
    $root = Invoke-Utf8Command 'git' @('-C', $Cwd, 'rev-parse', '--show-toplevel')
    if ($root) { return Resolve-RealPath $root }
    return Resolve-RealPath $Cwd
}

function Test-OutsideRoot([string]$Raw, [string]$CurrentCwd, [string]$BaseCwd) {
    $raw = $Raw.Trim().Trim('"').Trim("'").TrimEnd('\')
    if (-not $raw -or $raw -eq '--') { return $false }
    $cwdReal = if ($CurrentCwd) { Resolve-RealPath $CurrentCwd } else { $null }
    $expanded = $raw.Replace('${HOME}', $HOME).Replace('$HOME', $HOME).Replace('%USERPROFILE%', $HOME)
    if ($null -ne $cwdReal) {
        $expanded = $expanded.Replace('${PWD}', $cwdReal).Replace('$PWD', $cwdReal)
    }
    if ($expanded -match '[\$`]|%[^%]+%') { return $true }
    $blocked = @('/', '/*', '~', '~/', '~/*')
    if ($blocked -contains $expanded -or $expanded.StartsWith('~/')) { return $true }
    if ($expanded -match '^[A-Za-z]:[\\/]?$' -or $expanded -match '^[A-Za-z]:[\\/]\*$') { return $true }
    $sep = [System.IO.Path]::DirectorySeparatorChar
    if ($sep -eq '/' -and $expanded -match '^[A-Za-z]:[\\/]') { return $true }
    if ($expanded.StartsWith('~')) { $expanded = $HOME + $expanded.Substring(1) }
    if (-not [System.IO.Path]::IsPathRooted($expanded)) {
        if ($null -eq $cwdReal) { return $true }
        $expanded = Join-Path $cwdReal $expanded
    }
    try { $full = Resolve-RealPath $expanded } catch { return $true }
    $root = Get-RepoRoot $BaseCwd
    if ($full.TrimEnd('\', '/').Equals($root.TrimEnd('\', '/'), [System.StringComparison]::OrdinalIgnoreCase)) {
        return $false
    }
    $prefix = $root.TrimEnd('\', '/') + $sep
    if ($full.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
    return $true
}

function Resolve-CdTarget([string[]]$Tokens, [string]$CurrentCwd) {
    $rest = [string[]]@(if ($Tokens.Length -gt 1) { $Tokens[1..($Tokens.Length - 1)] })
    $dest = $null
    $i = 0
    while ($i -lt $rest.Length) {
        $tok = $rest[$i]
        $low = $tok.ToLowerInvariant()
        if (($low -in @('-path', '-literalpath')) -and ($i + 1) -lt $rest.Length) {
            $dest = $rest[$i + 1]
            break
        }
        if ($tok -eq '--' -and ($i + 1) -lt $rest.Length) {
            $dest = $rest[$i + 1]
            break
        }
        if ($tok -cin @('-L', '-P', '-e', '-@')) { $i++; continue }
        $dest = $tok
        break
    }
    $homeReal = Resolve-RealPath $HOME
    if ($null -eq $dest -or $dest -eq '') { return $homeReal }
    if ($dest -eq '-') { return $null }
    $expanded = $dest.Replace('${HOME}', $homeReal).Replace('$HOME', $homeReal).Replace('%USERPROFILE%', $homeReal)
    if ($CurrentCwd) {
        $expanded = $expanded.Replace('${PWD}', $CurrentCwd).Replace('$PWD', $CurrentCwd)
    }
    if ($expanded -match '[\$`]|%[^%]+%') { return $null }
    if ($expanded.StartsWith('~')) { $expanded = $homeReal + $expanded.Substring(1) }
    if (-not [System.IO.Path]::IsPathRooted($expanded)) {
        if (-not $CurrentCwd) { return $null }
        $expanded = Join-Path $CurrentCwd $expanded
    }
    try { return Resolve-RealPath $expanded } catch { return $null }
}

$PsRecurseRe    = '^-r(?:e(?:c(?:u(?:r(?:s(?:e)?)?)?)?)?)?(?::(?:\$?true|1))?$'
$PsForceRe      = '^-f(?:o(?:r(?:c(?:e)?)?)?)?(?::(?:\$?true|1))?$'
$PsPathRe       = '^-(?:p(?:a(?:t(?:h)?)?)?|l(?:p|i(?:t(?:e(?:r(?:a(?:l(?:p(?:a(?:t(?:h)?)?)?)?)?)?)?)?)?)?)$'
$PsSkipValOpts  = @('-filter', '-include', '-exclude', '-credential', '-stream', '-erroraction', '-warningaction', '-informationaction', '-outvariable', '-errorvariable', '-ea', '-wa')
$PosixRmShortRe = '^-[rRfivdIPWx]+$'

function Test-BadRm([object[]]$Commands, [string]$Cwd) {
    $effectiveCwd = Resolve-RealPath $Cwd
    foreach ($entry in $Commands) {
        $tokens = [string[]]@($entry.Tokens)
        if ($tokens.Length -eq 0) { continue }
        $cmdBase = [System.IO.Path]::GetFileName(($tokens[0] -replace '\\', '/')).ToLowerInvariant()
        if ($CdCmds -contains $cmdBase) {
            $effectiveCwd = Resolve-CdTarget $tokens $effectiveCwd
            continue
        }
        if ($cmdBase -in @('find', 'find.exe')) {
            $findRest = [string[]]@(if ($tokens.Length -gt 1) { $tokens[1..($tokens.Length - 1)] })
            $parsedFind = Parse-Find $findRest
            if ($parsedFind.HasDelete) {
                foreach ($sp in @($parsedFind.SearchPaths)) {
                    if (Test-OutsideRoot $sp $effectiveCwd $Cwd) { return $true }
                }
            }
            continue
        }
        if ($RmCmds -notcontains $cmdBase) { continue }
        $isPosixRm = $cmdBase -in @('rm', 'rm.exe')
        $rest = [string[]]@(if ($tokens.Length -gt 1) { $tokens[1..($tokens.Length - 1)] })
        $hasR = $false
        $hasF = $false
        $targets = New-Object System.Collections.Generic.List[string]
        $afterDd = $false
        $i = 0
        while ($i -lt $rest.Length) {
            $tok = $rest[$i]
            $low = $tok.ToLowerInvariant()
            if (-not $afterDd) {
                if ($tok -eq '--') { $afterDd = $true; $i++; continue }
                if ($tok -imatch $PsPathRe -and ($i + 1) -lt $rest.Length) {
                    $targets.Add($rest[$i + 1])
                    $i += 2
                    continue
                }
                if (($PsSkipValOpts -contains $low) -and ($i + 1) -lt $rest.Length) {
                    $i += 2
                    continue
                }
                if ($isPosixRm -and ($tok -cmatch $PosixRmShortRe)) {
                    if ($tok.Contains('r') -or $tok.Contains('R')) { $hasR = $true }
                    if ($tok.Contains('f')) { $hasF = $true }
                    $i++
                    continue
                }
                if ($tok -eq '--recursive' -or $tok -imatch $PsRecurseRe -or $low -eq '/s') {
                    $hasR = $true
                    $i++
                    continue
                }
                if ($tok -eq '--force' -or $tok -imatch $PsForceRe -or $low -eq '/q') {
                    $hasF = $true
                    $i++
                    continue
                }
                if ($tok.StartsWith('-') -or (($cmdBase -in @('rd', 'rmdir', 'del', 'erase')) -and $low -match '^/[a-z]$')) {
                    $i++
                    continue
                }
            }
            $targets.Add($tok)
            $i++
        }
        if ($hasR -and $hasF) {
            if ($entry.FromXargs -and $targets.Count -eq 0) { return $true }
            foreach ($t in $targets) {
                if (Test-OutsideRoot $t $effectiveCwd $Cwd) { return $true }
            }
        }
    }
    return $false
}

try {
    $payload = Get-HookInput
    $command = ''
    if ($payload.PSObject.Properties['toolCall'] -and $payload.toolCall -and
        $payload.toolCall.PSObject.Properties['args'] -and $payload.toolCall.args) {
        $toolArgs = $payload.toolCall.args
        if ($toolArgs.PSObject.Properties['CommandLine'] -and $toolArgs.CommandLine) {
            $command = [string]$toolArgs.CommandLine
        } elseif ($toolArgs.PSObject.Properties['commandLine'] -and $toolArgs.commandLine) {
            $command = [string]$toolArgs.commandLine
        }
    }
    if (-not $command -and $payload.PSObject.Properties['tool_input'] -and $payload.tool_input -and
        $payload.tool_input.PSObject.Properties['command'] -and $payload.tool_input.command) {
        $command = [string]$payload.tool_input.command
    }
    if (-not $command -and $payload.PSObject.Properties['command'] -and $payload.command) {
        $command = [string]$payload.command
    }

    $cwd = ''
    if ($payload.PSObject.Properties['cwd'] -and $payload.cwd) {
        $cwd = [string]$payload.cwd
    } elseif ($payload.PSObject.Properties['workspacePaths'] -and $payload.workspacePaths) {
        $ws = @($payload.workspacePaths)
        if ($ws.Count -gt 0 -and $ws[0]) { $cwd = [string]$ws[0] }
    }
    if (-not $cwd) { $cwd = (Get-Location).Path }

    $allCommands = Expand-AllCommands $command

    if (Test-ForcePush $allCommands) {
        Emit 'deny' (U 'git push --force \u306f\u906e\u65ad\u3057\u307e\u3057\u305f\u3002\u901a\u5e38\u306e git push \u3092\u4f7f\u3044\u3001\u5c65\u6b74\u306e\u66f8\u304d\u63db\u3048\u306f\u4eba\u9593\u304c\u884c\u3063\u3066\u304f\u3060\u3055\u3044\u3002')
    } elseif (Test-ResetHard $allCommands) {
        Emit 'deny' (U 'git reset --hard \u306f\u906e\u65ad\u3057\u307e\u3057\u305f\u3002git restore \u307e\u305f\u306f git stash \u3092\u4f7f\u7528\u3057\u3066\u304f\u3060\u3055\u3044\u3002')
    } elseif (Test-MergeToProtected $allCommands $cwd) {
        Emit 'deny' (U 'main/master \u3078\u306e\u76f4\u63a5\u30de\u30fc\u30b8\u306f\u906e\u65ad\u3057\u307e\u3057\u305f\u3002\u4f5c\u696d\u30d6\u30e9\u30f3\u30c1\u3067\u5909\u66f4\u3057\u3001\u30d7\u30eb\u30ea\u30af\u30a8\u30b9\u30c8\u3067\u30de\u30fc\u30b8\u3057\u3066\u304f\u3060\u3055\u3044\u3002')
    } elseif (Test-DotEnv $allCommands) {
        Emit 'deny' (U '\u5e73\u6587\u306e .env \u306e\u8aad\u307f\u66f8\u304d\u306f\u906e\u65ad\u3057\u307e\u3057\u305f\u3002.env.example \u306e\u307f\u53c2\u7167\u3057\u3001\u79d8\u5bc6\u5024\u306f\u74b0\u5883\u5909\u6570\u304b\u3089\u6ce8\u5165\u3057\u3066\u304f\u3060\u3055\u3044\u3002')
    } elseif (Test-BadRm $allCommands $cwd) {
        Emit 'deny' (U '\u30ea\u30dd\u30b8\u30c8\u30ea\u5916\u3078\u306e\u7834\u58ca\u7684\u524a\u9664\uff08rm -rf / Remove-Item -Recurse -Force \u7b49\uff09\u306f\u906e\u65ad\u3057\u307e\u3057\u305f\u3002\u30ea\u30dd\u30b8\u30c8\u30ea\u5185\u306e\u76f8\u5bfe\u30d1\u30b9\u306e\u307f\u6307\u5b9a\u3057\u3066\u304f\u3060\u3055\u3044\u3002')
    } else {
        Emit 'ask' ''
    }
} catch {
    Emit 'deny' ('guard-shell.ps1 failed to parse hook input: ' + $_.Exception.Message)
}
exit 0
