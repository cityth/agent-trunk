#Requires -Version 7.0
# Thin delegation adapter for Claude Code Stop hook (PowerShell 7).
# Delegates to templates/generic/hooks/stop-backlog.ps1 using -Protocol hook-stop.
# ASCII-only: keeps PowerShell scripts safe across all code pages without BOM.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$templatesDir = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$core = [System.IO.Path]::GetFullPath((Join-Path (Join-Path (Join-Path $templatesDir 'generic') 'hooks') 'stop-backlog.ps1'))
if (-not (Test-Path -LiteralPath $core -PathType Leaf)) {
    [Console]::Error.WriteLine('stop-backlog.ps1 core not found: ' + $core)
    exit 0
}

& $core -Protocol hook-stop @args
$lastCodeVar = Get-Variable -Name LASTEXITCODE -ErrorAction SilentlyContinue
if ($null -ne $lastCodeVar -and $null -ne $lastCodeVar.Value) {
    exit [int]$lastCodeVar.Value
}
exit 0
