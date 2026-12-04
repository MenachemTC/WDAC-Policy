#Requires -Version 5.1
# Copies tpd.sys out of System32\drivers (shared read, works while the driver is loaded),
# verifies the tested SHA256, and places it in .\input\tpd.sys ready to upload to GitHub.
[CmdletBinding()]
param([string]$DriverPath = "$env:windir\System32\drivers\tpd.sys")
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ExpectedHash = '94FB7DAD9A73FE9312C388D1F2207C05A2EC4BB0FF48CA1F6BA4CB681AB27275'
try {
    $here = $PSScriptRoot; if (-not $here) { $here = (Get-Location).Path }
    $inputDir = Join-Path $here 'input'
    $dest = Join-Path $inputDir 'tpd.sys'
    if (-not (Test-Path -LiteralPath $DriverPath)) { throw "Not found: $DriverPath (is Techloq installed on this PC?)" }
    New-Item -ItemType Directory -Path $inputDir -Force | Out-Null
    $i = [IO.File]::Open($DriverPath, 'Open', 'Read', ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    try { $o = [IO.File]::Open($dest, 'Create', 'Write', 'None'); try { $i.CopyTo($o) } finally { $o.Dispose() } } finally { $i.Dispose() }
    $hash = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash.ToUpperInvariant()
    Write-Host "Copied:  $DriverPath"
    Write-Host "To:      $dest"
    Write-Host "SHA256:  $hash"
    if ($hash -ne $ExpectedHash) {
        Write-Host "WARNING: hash does not match the tested build ($ExpectedHash). The GitHub build will refuse it." -ForegroundColor Yellow
        exit 2
    }
    Write-Host ''
    Write-Host 'OK - hash matches the tested build.' -ForegroundColor Green
    Write-Host 'Next: on github.com open the repo > Add file > Upload files, drag the whole input folder in (not just the file),' -ForegroundColor Cyan
    Write-Host '      so it lands at input/tpd.sys, then commit. The build starts automatically.' -ForegroundColor Cyan
    exit 0
} catch {
    Write-Host $_.Exception.ToString() -ForegroundColor Red
    exit 1
}
