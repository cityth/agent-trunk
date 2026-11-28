#Requires -Version 7.0
# Thin delegation adapter for Cursor beforeShellExecution hook (PowerShell 7).
# Delegates to templates/generic/hooks/guard-shell.ps1 using -Protocol permission.
# ASCII-only: keeps PowerShell scripts safe across all code pages without BOM.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$templatesDir = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$core = [System.IO.Path]::GetFullPath((Join-Path (Join-Path (Join-Path $templatesDir 'generic') 'hooks') 'guard-shell.ps1'))
if (-not (Test-Path -LiteralPath $core -PathType Leaf)) {
    $msg = 'guard-shell.ps1 core not found: ' + $core
    $json = ([ordered]@{
        permission    = 'deny'
        user_message  = $msg
        agent_message = $msg
    }) | ConvertTo-Json -Compress
    $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($json + "`n")
    $stdout = [Console]::OpenStandardOutput()
    try {
        $stdout.Write($bytes, 0, $bytes.Length)
        $stdout.Flush()
    } finally {
        $stdout.Dispose()
    }
    exit 0
}

& $core -Protocol permission
$lastCodeVar = Get-Variable -Name LASTEXITCODE -ErrorAction SilentlyContinue
if ($null -ne $lastCodeVar -and $null -ne $lastCodeVar.Value) {
    exit [int]$lastCodeVar.Value
}
exit 0
