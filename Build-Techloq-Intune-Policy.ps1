#Requires -Version 5.1
<#
  Techloq tpd.sys App Control (WDAC) policy builder - v1.1.0
  Runs locally (Build.cmd) or on a GitHub-hosted Windows runner (.github/workflows/build-policy.yml).
  Building a policy does NOT require admin; it only needs the inbox ConfigCI module (Windows PowerShell 5.1).
#>
[CmdletBinding()]
param(
    [string]$DriverPath,
    [string]$OutputRoot
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptDirectory = $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($ScriptDirectory)) { $ScriptDirectory = (Get-Location).Path }
if ([string]::IsNullOrWhiteSpace($OutputRoot)) { $OutputRoot = Join-Path $ScriptDirectory 'Output' }
if ([string]::IsNullOrWhiteSpace($DriverPath)) {
    $repoCopy = Join-Path $ScriptDirectory 'input\tpd.sys'
    if (Test-Path -LiteralPath $repoCopy) { $DriverPath = $repoCopy }
    else { $DriverPath = Join-Path $env:windir 'System32\drivers\tpd.sys' }
}

$ExpectedHash = '94FB7DAD9A73FE9312C388D1F2207C05A2EC4BB0FF48CA1F6BA4CB681AB27275'
$PolicyId     = [guid]'7F4B188C-A522-46B9-93B9-FDCC43EC4B67'
$PolicyIdText = '{' + $PolicyId.ToString().ToUpperInvariant() + '}'
$AllowAll     = Join-Path $env:windir 'schemas\CodeIntegrity\ExamplePolicies\AllowAll.xml'
$SiNamespace  = 'urn:schemas-microsoft-com:sipolicy'

function Write-Step([string]$Text) { Write-Host "==> $Text" -ForegroundColor Cyan }

function Import-ConfigCIModule {
    if ($PSVersionTable.PSEdition -eq 'Core') {
        throw 'Run this script in Windows PowerShell 5.1 (powershell.exe), not PowerShell 7 (pwsh). ConfigCI is a Windows PowerShell module.'
    }
    $module = Get-Module -ListAvailable -Name ConfigCI | Sort-Object Version -Descending | Select-Object -First 1
    if (-not $module) {
        throw @'
The Windows ConfigCI module is not installed or discoverable on this machine.
Locally: run Repair-ConfigCI.cmd, or build in GitHub Actions instead (see README.md).
Do not use Install-Module ConfigCI; ConfigCI is a Windows component, not a PowerShell Gallery module.
'@
    }
    Import-Module $module.Path -Force -ErrorAction Stop
    Write-Host "Loaded ConfigCI $($module.Version) from $($module.Path)"
}

function Require([string]$Name) {
    if (-not (Get-Command $Name -Module ConfigCI -ErrorAction SilentlyContinue)) {
        throw "ConfigCI loaded, but required cmdlet is unavailable: $Name"
    }
}

function Copy-Shared([string]$Source, [string]$Destination) {
    $i = [IO.File]::Open($Source, 'Open', 'Read', ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    try {
        $o = [IO.File]::Open($Destination, 'Create', 'Write', 'None')
        try { $i.CopyTo($o) } finally { $o.Dispose() }
    } finally { $i.Dispose() }
}

function Get-PolicyXml([string]$Path) {
    $doc = New-Object Xml.XmlDocument
    $doc.PreserveWhitespace = $true
    $doc.Load($Path)
    $ns = New-Object Xml.XmlNamespaceManager $doc.NameTable
    $ns.AddNamespace('si', $SiNamespace)
    return @{ Doc = $doc; Ns = $ns }
}

# Set-CIPolicyIdInfo -PolicyId only sets a friendly text ID; it does NOT set the policy GUID.
# -ResetPolicyID converts the policy to multiple-policy format with random GUIDs; we then pin our fixed GUID.
function Set-FixedPolicyGuid([string]$Path) {
    Set-CIPolicyIdInfo -FilePath $Path -ResetPolicyID | Out-Null
    $x = Get-PolicyXml $Path
    $p = $x.Doc.SelectSingleNode('/si:SiPolicy/si:PolicyID', $x.Ns)
    $b = $x.Doc.SelectSingleNode('/si:SiPolicy/si:BasePolicyID', $x.Ns)
    if (-not $p -or -not $b) { throw "PolicyID/BasePolicyID not found in $Path after ResetPolicyID (not multiple-policy format)." }
    $p.InnerText = $PolicyIdText
    $b.InnerText = $PolicyIdText
    $x.Doc.Save($Path)
}

function Test-BuiltPolicy([string]$XmlPath, [string]$CipPath, [string]$Mode) {
    $x = Get-PolicyXml $XmlPath
    $pid1 = $x.Doc.SelectSingleNode('/si:SiPolicy/si:PolicyID', $x.Ns).InnerText
    if ($pid1 -ne $PolicyIdText) { throw "Verify failed ($Mode): PolicyID is $pid1, expected $PolicyIdText" }
    $denies = @($x.Doc.SelectNodes('/si:SiPolicy/si:FileRules/si:Deny', $x.Ns))
    if ($denies.Count -lt 1) { throw "Verify failed ($Mode): no Deny file rules in policy." }
    $audit = @($x.Doc.SelectNodes("/si:SiPolicy/si:Rules/si:Rule/si:Option[text()='Enabled:Audit Mode']", $x.Ns)).Count -gt 0
    if ($Mode -eq 'Audit' -and -not $audit) { throw 'Verify failed (Audit): Audit Mode option missing.' }
    if ($Mode -eq 'Enforced' -and $audit) { throw 'Verify failed (Enforced): Audit Mode option still present.' }
    if (-not (Test-Path -LiteralPath $CipPath) -or (Get-Item -LiteralPath $CipPath).Length -lt 1) { throw "Verify failed ($Mode): CIP missing or empty." }
    Write-Host "VERIFIED ($Mode): PolicyID=$pid1, DenyRules=$($denies.Count), AuditMode=$audit" -ForegroundColor Green
    return $denies.Count
}

try {
    Write-Step 'Loading ConfigCI'
    Import-ConfigCIModule
    foreach ($name in 'New-CIPolicyRule','New-CIPolicy','Merge-CIPolicy','Set-CIPolicyIdInfo','Set-RuleOption','ConvertFrom-CIPolicy') { Require $name }

    Write-Step 'Checking inputs'
    if (-not (Test-Path -LiteralPath $AllowAll)) { throw "AllowAll.xml missing: $AllowAll" }
    if (-not (Test-Path -LiteralPath $DriverPath)) { throw "tpd.sys missing: $DriverPath" }
    Write-Host "Driver: $DriverPath"
    $hash = (Get-FileHash -LiteralPath $DriverPath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($hash -ne $ExpectedHash) { throw "Safety stop: found SHA256 $hash; expected $ExpectedHash" }
    Write-Host "SHA256 matches the tested build: $hash" -ForegroundColor Green

    New-Item -ItemType Directory -Path $OutputRoot -Force | Out-Null
    $work = Join-Path ([IO.Path]::GetTempPath()) ('wdacbuild-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $work -Force | Out-Null
    $copy    = Join-Path $work 'tpd.sys'
    $denyXml = Join-Path $work 'deny.xml'
    $summary = @()
    try {
        Copy-Shared $DriverPath $copy

        Write-Step 'Generating hash deny rules'
        $rules = @(New-CIPolicyRule -Level Hash -DriverFilePath $copy -Deny)
        if ($rules.Count -lt 1) { throw 'No deny rule was generated.' }
        Write-Host "Generated $($rules.Count) rule object(s)."
        New-CIPolicy -FilePath $denyXml -Rules $rules -MultiplePolicyFormat | Out-Null

        foreach ($mode in 'Audit','Enforced') {
            Write-Step "Building $mode policy"
            $dir = Join-Path $OutputRoot $mode
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
            $xml = Join-Path $dir "Techloq-tpd-$mode.xml"
            $cip = Join-Path $dir ($PolicyIdText + '.cip')

            Merge-CIPolicy -PolicyPaths $AllowAll, $denyXml -OutputFilePath $xml | Out-Null
            Set-FixedPolicyGuid $xml
            Set-CIPolicyIdInfo -FilePath $xml -PolicyName "Techloq tpd.sys exact-hash deny - $mode" | Out-Null
            Set-RuleOption -FilePath $xml -Option 6  | Out-Null   # Unsigned System Integrity Policy
            Set-RuleOption -FilePath $xml -Option 16 | Out-Null   # Update Policy No Reboot
            Set-RuleOption -FilePath $xml -Option 17 | Out-Null   # Allow Supplemental Policies
            if ($mode -eq 'Audit') { Set-RuleOption -FilePath $xml -Option 3 | Out-Null }
            else { Set-RuleOption -FilePath $xml -Option 3 -Delete -ErrorAction SilentlyContinue | Out-Null }   # verified below
            ConvertFrom-CIPolicy -XmlFilePath $xml -BinaryFilePath $cip | Out-Null

            $denyCount = Test-BuiltPolicy $xml $cip $mode
            $cipHash = (Get-FileHash -LiteralPath $cip -Algorithm SHA256).Hash
            [ordered]@{
                Mode = $mode; PolicyId = $PolicyIdText; TargetFile = 'tpd.sys'
                TargetSHA256 = $hash; DenyRules = $denyCount; CipSHA256 = $cipHash
                BuiltOn = $env:COMPUTERNAME; BuiltUtc = (Get-Date).ToUniversalTime().ToString('o')
            } | ConvertTo-Json | Set-Content (Join-Path $dir 'manifest.json') -Encoding UTF8
            Write-Host "BUILT: $xml" -ForegroundColor Green
            Write-Host "BUILT: $cip" -ForegroundColor Green
            $summary += "| $mode | ``Techloq-tpd-$mode.xml`` | $denyCount | ``$cipHash`` |"
        }
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }

    if ($env:GITHUB_STEP_SUMMARY) {
        $lines = @('## App Control policy build succeeded', '', "Driver SHA256: ``$hash``", "PolicyID: ``$PolicyIdText``", '',
                   '| Mode | XML for Intune | Deny rules | CIP SHA256 |', '|---|---|---|---|') + $summary +
                 @('', 'Download the **Techloq-AppControl-Policy** artifact below. Import the **Audit** XML into Intune first.')
        $lines | Out-File -FilePath $env:GITHUB_STEP_SUMMARY -Append -Encoding utf8
    }
    Write-Host "SUCCESS. Output: $OutputRoot" -ForegroundColor Green
    exit 0
} catch {
    Write-Host $_.Exception.ToString() -ForegroundColor Red
    if ($env:GITHUB_ACTIONS -eq 'true') { Write-Host "::error::$($_.Exception.Message -replace '\r?\n',' ')" }
    exit 1
}
