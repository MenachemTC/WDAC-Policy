#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The module can be present but missing cmdlets (seen on this PC: "Missing ConfigCI cmdlet: New-CIPolicyRule"),
# so "usable" means the module imports AND the cmdlets the builder needs exist.
$Needed = 'New-CIPolicyRule','New-CIPolicy','Merge-CIPolicy','Set-CIPolicyIdInfo','Set-RuleOption','Set-CIPolicyVersion','ConvertFrom-CIPolicy'

function Test-ConfigCIUsable {
    Write-Host "Windows edition: $((Get-CimInstance Win32_OperatingSystem).Caption)" -ForegroundColor Cyan
    $modules = @(Get-Module -ListAvailable -Name ConfigCI | Sort-Object Version -Descending)
    if (-not $modules.Count) { Write-Warning 'ConfigCI module is not discoverable.'; return $false }
    $modules | Select-Object Name, Version, Path | Format-Table -AutoSize | Out-String | Write-Host
    try { Import-Module $modules[0].Path -Force -ErrorAction Stop } catch { Write-Warning "ConfigCI failed to import: $($_.Exception.Message)"; return $false }
    $missing = @($Needed | Where-Object { -not (Get-Command $_ -Module ConfigCI -ErrorAction SilentlyContinue) })
    if ($missing.Count) { Write-Warning "ConfigCI is present but missing cmdlets: $($missing -join ', ')"; return $false }
    Write-Host 'All required ConfigCI cmdlets are available.' -ForegroundColor Green
    return $true
}

try {
    if (Test-ConfigCIUsable) { Write-Host 'ConfigCI is usable. Run Build.cmd again.' -ForegroundColor Green; exit 0 }
    $feature = Get-WindowsOptionalFeature -Online -FeatureName 'Microsoft-Windows-DeviceGuard-Tools' -ErrorAction SilentlyContinue
    if ($feature) {
        Write-Host "Device Guard Tools feature state: $($feature.State)" -ForegroundColor Cyan
        if ($feature.State -ne 'Enabled') {
            Write-Host 'Enabling Microsoft-Windows-DeviceGuard-Tools...' -ForegroundColor Yellow
            $result = Enable-WindowsOptionalFeature -Online -FeatureName 'Microsoft-Windows-DeviceGuard-Tools' -All -NoRestart -ErrorAction Stop
            Write-Host "Feature result: $($result.State); RestartNeeded=$($result.RestartNeeded)" -ForegroundColor Cyan
        }
    } else {
        Write-Warning 'Microsoft-Windows-DeviceGuard-Tools is not exposed as an optional feature on this Windows edition/build.'
    }
    if (Test-ConfigCIUsable) { Write-Host 'Repair succeeded. Run Build.cmd again.' -ForegroundColor Green; exit 0 }
    Write-Host ''
    Write-Host 'ConfigCI is still not usable on this PC.' -ForegroundColor Red
    Write-Host 'Easiest fix: build in GitHub Actions instead (see README.md) - the runner has full ConfigCI.' -ForegroundColor Yellow
    Write-Host 'If a feature was just enabled, restart Windows and run Repair-ConfigCI.cmd once more.' -ForegroundColor Yellow
    exit 2
} catch {
    Write-Host $_.Exception.ToString() -ForegroundColor Red
    exit 1
}
