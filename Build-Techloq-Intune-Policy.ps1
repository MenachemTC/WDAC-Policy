#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param([string]$DriverPath="$env:windir\System32\drivers\tpd.sys",[string]$OutputRoot)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$ScriptDirectory=Split-Path -Parent $MyInvocation.MyCommand.Path
if([string]::IsNullOrWhiteSpace($OutputRoot)){$OutputRoot=Join-Path $ScriptDirectory 'Output'}
$ExpectedHash='94FB7DAD9A73FE9312C388D1F2207C05A2EC4BB0FF48CA1F6BA4CB681AB27275'
$PolicyId=[guid]'7F4B188C-A522-46B9-93B9-FDCC43EC4B67'
$AllowAll=Join-Path $env:windir 'schemas\CodeIntegrity\ExamplePolicies\AllowAll.xml'
function Import-ConfigCIModule {
 $module=Get-Module -ListAvailable -Name ConfigCI|Sort-Object Version -Descending|Select-Object -First 1
 if(-not$module){
  throw @'
The Windows ConfigCI module is not installed or discoverable.
Run Repair-ConfigCI.cmd from this package, restart Windows if requested, and then run Build.cmd again.
Do not use Install-Module ConfigCI; ConfigCI is a Windows component, not a PowerShell Gallery module.
'@
 }
 Import-Module $module.Path -Force -ErrorAction Stop
 Write-Host "Loaded ConfigCI $($module.Version) from $($module.Path)" -ForegroundColor Cyan
}
function Require([string]$Name){if(-not(Get-Command $Name -Module ConfigCI -ErrorAction SilentlyContinue)){throw "ConfigCI loaded, but required cmdlet is unavailable: $Name. Module=$((Get-Module ConfigCI).Path)"}}
function Copy-Shared([string]$Source,[string]$Destination){$i=[IO.File]::Open($Source,'Open','Read',([IO.FileShare]::ReadWrite-bor[IO.FileShare]::Delete));try{$o=[IO.File]::Open($Destination,'Create','Write','None');try{$i.CopyTo($o)}finally{$o.Dispose()}}finally{$i.Dispose()}}
try{
 Import-ConfigCIModule
 foreach($name in 'New-CIPolicyRule','New-CIPolicy','Merge-CIPolicy','Set-CIPolicyIdInfo','Set-RuleOption','ConvertFrom-CIPolicy'){Require $name}
 if(-not(Test-Path $AllowAll)){throw "AllowAll.xml missing: $AllowAll"}
 if(-not(Test-Path $DriverPath)){throw "tpd.sys missing: $DriverPath"}
 $hash=(Get-FileHash $DriverPath -Algorithm SHA256).Hash.ToUpperInvariant()
 if($hash-ne$ExpectedHash){throw "Safety stop: found hash $hash; expected $ExpectedHash"}
 New-Item -ItemType Directory -Path $OutputRoot -Force|Out-Null
 $copy=Join-Path $env:TEMP ('tpd-'+[guid]::NewGuid().ToString('N')+'.sys')
 $denyXml=Join-Path $env:TEMP ('deny-'+[guid]::NewGuid().ToString('N')+'.xml')
 try{
  Copy-Shared $DriverPath $copy
  $rules=@(New-CIPolicyRule -Level Hash -DriverFilePath $copy -Deny)
  if($rules.Count-lt 1){throw 'No deny rule was generated.'}
  New-CIPolicy -FilePath $denyXml -Rules $rules -MultiplePolicyFormat|Out-Null
  foreach($mode in 'Audit','Enforced'){
   $dir=Join-Path $OutputRoot $mode;New-Item -ItemType Directory -Path $dir -Force|Out-Null
   $xml=Join-Path $dir ("Techloq-tpd-$mode.xml")
   $cip=Join-Path $dir ('{'+$PolicyId.ToString().ToUpperInvariant()+'}.cip')
   Merge-CIPolicy -PolicyPaths $AllowAll,$denyXml -OutputFilePath $xml|Out-Null
   Set-CIPolicyIdInfo -FilePath $xml -PolicyName "Techloq tpd.sys exact-hash deny - $mode" -PolicyId $PolicyId|Out-Null
   Set-RuleOption -FilePath $xml -Option 6|Out-Null
   Set-RuleOption -FilePath $xml -Option 16|Out-Null
   Set-RuleOption -FilePath $xml -Option 17|Out-Null
   if($mode-eq'Audit'){Set-RuleOption -FilePath $xml -Option 3|Out-Null}else{Set-RuleOption -FilePath $xml -Option 3 -Delete -ErrorAction SilentlyContinue|Out-Null}
   ConvertFrom-CIPolicy -XmlFilePath $xml -BinaryFilePath $cip|Out-Null
   [ordered]@{Mode=$mode;PolicyId=$PolicyId.ToString().ToUpperInvariant();TargetPath=$DriverPath;TargetSHA256=$hash;CipSHA256=(Get-FileHash $cip -Algorithm SHA256).Hash}|ConvertTo-Json|Set-Content (Join-Path $dir 'manifest.json') -Encoding UTF8
   Write-Host "BUILT: $xml" -ForegroundColor Green;Write-Host "BUILT: $cip" -ForegroundColor Green
  }
 }finally{Remove-Item $copy,$denyXml -Force -ErrorAction SilentlyContinue}
 Write-Host "SUCCESS. Open: $OutputRoot" -ForegroundColor Green
 exit 0
}catch{Write-Host $_.Exception.ToString() -ForegroundColor Red;exit 1}
