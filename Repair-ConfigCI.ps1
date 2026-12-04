#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
function Show-Status {
    Write-Host "Windows edition: $((Get-ComputerInfo).WindowsProductName)" -ForegroundColor Cyan
    $modules=@(Get-Module -ListAvailable -Name ConfigCI|Sort-Object Version -Descending)
    if($modules.Count){$modules|Select-Object Name,Version,Path|Format-Table -AutoSize;return $true}
    Write-Warning 'ConfigCI module is not currently discoverable.'
    return $false
}
try{
    if(Show-Status){Write-Host 'ConfigCI is already available. Run Build.cmd again.' -ForegroundColor Green;exit 0}
    $feature=Get-WindowsOptionalFeature -Online -FeatureName 'Microsoft-Windows-DeviceGuard-Tools' -ErrorAction SilentlyContinue
    if($feature){
        Write-Host "Device Guard Tools feature state: $($feature.State)" -ForegroundColor Cyan
        if($feature.State-ne'Enabled'){
            Write-Host 'Enabling Microsoft-Windows-DeviceGuard-Tools...' -ForegroundColor Yellow
            $result=Enable-WindowsOptionalFeature -Online -FeatureName 'Microsoft-Windows-DeviceGuard-Tools' -All -NoRestart -ErrorAction Stop
            Write-Host "Feature result: $($result.State); RestartNeeded=$($result.RestartNeeded)" -ForegroundColor Cyan
        }
    }else{
        Write-Warning 'Microsoft-Windows-DeviceGuard-Tools is not exposed as an optional feature on this Windows edition/build.'
    }
    $paths=@(
      "$env:windir\System32\WindowsPowerShell\v1.0\Modules\ConfigCI\ConfigCI.psd1",
      "$env:windir\SysWOW64\WindowsPowerShell\v1.0\Modules\ConfigCI\ConfigCI.psd1"
    )
    foreach($path in $paths){if(Test-Path $path){Write-Host "Found ConfigCI manifest: $path" -ForegroundColor Green}}
    if(Show-Status){Write-Host 'Repair succeeded. Run Build.cmd again.' -ForegroundColor Green;exit 0}
    Write-Host ''
    Write-Host 'ConfigCI is still unavailable.' -ForegroundColor Red
    Write-Host 'Restart Windows if the feature was enabled, then run Repair-ConfigCI.cmd once more.' -ForegroundColor Yellow
    Write-Host 'If it remains unavailable, build the policy on a supported Windows Pro/Enterprise/Education VM with ConfigCI, or install the Microsoft App Control Wizard and generate it there.' -ForegroundColor Yellow
    exit 2
}catch{Write-Host $_.Exception.ToString() -ForegroundColor Red;exit 1}
