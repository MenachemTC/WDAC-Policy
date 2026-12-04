#Requires -Version 5.1
<#
  Techloq tpd.sys App Control (WDAC) policy builder - v1.3.1
  Runs locally (Build.cmd) or on a GitHub-hosted Windows runner (.github/workflows/build-policy.yml).
  Building a policy does NOT require admin; it only needs the inbox ConfigCI module (Windows PowerShell 5.1).

  -SelfTest       Builds the whole pipeline against a built-in Windows driver (null.sys) and skips the
                  tpd.sys hash check. Proves the build works without uploading tpd.sys. Output is NOT for deployment.
  -ExpectedSha256 Override the tested tpd.sys SHA256 (only if Techloq updated the driver and you re-tested it).
  -BuildNumber    Goes into the policy version (10.0.<BuildNumber>.1 Audit / .2 Enforced). Defaults to GITHUB_RUN_NUMBER or 0.
#>
[CmdletBinding()]
param(
    [string]$DriverPath,
    [string]$OutputRoot,
    [switch]$SelfTest,
    [string]$ExpectedSha256,
    [int]$BuildNumber = -1
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptDirectory = $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($ScriptDirectory)) { $ScriptDirectory = (Get-Location).Path }
if ([string]::IsNullOrWhiteSpace($OutputRoot)) { $OutputRoot = Join-Path $ScriptDirectory 'Output' }
if ($BuildNumber -lt 0) {
    $BuildNumber = 0
    if ($env:GITHUB_RUN_NUMBER) { [void][int]::TryParse($env:GITHUB_RUN_NUMBER, [ref]$BuildNumber) }
}
if ($BuildNumber -gt 65535) { $BuildNumber = $BuildNumber % 65536 }   # each version part is 16-bit
if ($SelfTest -and [string]::IsNullOrWhiteSpace($DriverPath)) { $DriverPath = Join-Path $env:windir 'System32\drivers\null.sys' }
if ([string]::IsNullOrWhiteSpace($DriverPath)) {
    $repoCopy = Join-Path $ScriptDirectory 'input\tpd.sys'
    if (Test-Path -LiteralPath $repoCopy) { $DriverPath = $repoCopy }
    else { $DriverPath = Join-Path $env:windir 'System32\drivers\tpd.sys' }
}

$ExpectedHash = '94FB7DAD9A73FE9312C388D1F2207C05A2EC4BB0FF48CA1F6BA4CB681AB27275'
$Label = 'Techloq tpd.sys exact-hash deny'
if ($SelfTest) { $Label = 'SELFTEST null.sys - DO NOT DEPLOY' }
$PolicyId     = [guid]'7F4B188C-A522-46B9-93B9-FDCC43EC4B67'
$PolicyIdText = '{' + $PolicyId.ToString().ToUpperInvariant() + '}'
$AllowAll     = Join-Path $env:windir 'schemas\CodeIntegrity\ExamplePolicies\AllowAll.xml'
$SiNamespace  = 'urn:schemas-microsoft-com:sipolicy'

# Windows PowerShell 5.1 'Out-File -Encoding utf8' writes a BOM; write GitHub command files as UTF-8 without BOM.
function Add-GitHubFile([string]$Path, [string[]]$Lines) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    [IO.File]::AppendAllText($Path, (($Lines -join "`n") + "`n"), (New-Object Text.UTF8Encoding($false)))
}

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

function Get-PolicyVersion([string]$Mode) {
    # Enforced is always higher than Audit, and later builds are higher than earlier ones,
    # so replacing the XML in the same Intune profile is never treated as a downgrade.
    $part = 1; if ($Mode -eq 'Enforced') { $part = 2 }
    return "10.0.$BuildNumber.$part"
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

function Test-BuiltPolicy([string]$XmlPath, [string]$CipPath, [string]$Mode, [string]$Version) {
    $x = Get-PolicyXml $XmlPath
    $ver = $x.Doc.SelectSingleNode('/si:SiPolicy/si:VersionEx', $x.Ns).InnerText
    if ($ver -ne $Version) { throw "Verify failed ($Mode): VersionEx is $ver, expected $Version" }
    $pid1 = $x.Doc.SelectSingleNode('/si:SiPolicy/si:PolicyID', $x.Ns).InnerText
    if ($pid1 -ne $PolicyIdText) { throw "Verify failed ($Mode): PolicyID is $pid1, expected $PolicyIdText" }
    $denies = @($x.Doc.SelectNodes('/si:SiPolicy/si:FileRules/si:Deny', $x.Ns))
    if ($denies.Count -lt 1) { throw "Verify failed ($Mode): no Deny file rules in policy." }
    # A Deny rule only takes effect if a signing scenario references it. Drivers are checked by the
    # kernel-mode scenario (Value 131), so at least one Deny must be referenced there.
    $kmRefs = @($x.Doc.SelectNodes("/si:SiPolicy/si:SigningScenarios/si:SigningScenario[@Value='131']//si:FileRuleRef/@RuleID", $x.Ns) | ForEach-Object { $_.Value })
    $denyIds = @($denies | ForEach-Object { $_.GetAttribute('ID') })
    $kmDenies = @($denyIds | Where-Object { $kmRefs -contains $_ })
    if ($kmDenies.Count -lt 1) { throw "Verify failed ($Mode): no Deny rule is referenced by the kernel-mode (131) signing scenario, so the driver would NOT be blocked." }
    # Validate against the inbox App Control schema (what Windows/Intune expect).
    $xsd = Join-Path $env:windir 'schemas\CodeIntegrity\cipolicy.xsd'
    if (Test-Path -LiteralPath $xsd) {
        $settings = New-Object Xml.XmlReaderSettings
        $settings.ValidationType = [Xml.ValidationType]::Schema
        [void]$settings.Schemas.Add($SiNamespace, $xsd)
        $schemaErrors = New-Object Collections.Generic.List[string]
        $settings.add_ValidationEventHandler({ param($s, $e) $schemaErrors.Add("line $($e.Exception.LineNumber): $($e.Message)") })
        $reader = [Xml.XmlReader]::Create($XmlPath, $settings)
        try { while ($reader.Read()) { } } finally { $reader.Dispose() }
        if ($schemaErrors.Count) { throw "Verify failed ($Mode): XML does not match cipolicy.xsd: $($schemaErrors -join ' | ')" }
        Write-Host "Schema OK ($Mode): $xsd"
    } else {
        Write-Host "cipolicy.xsd not found; schema check skipped." -ForegroundColor Yellow
    }
    $audit = @($x.Doc.SelectNodes("/si:SiPolicy/si:Rules/si:Rule/si:Option[text()='Enabled:Audit Mode']", $x.Ns)).Count -gt 0
    if ($Mode -eq 'Audit' -and -not $audit) { throw 'Verify failed (Audit): Audit Mode option missing.' }
    if ($Mode -eq 'Enforced' -and $audit) { throw 'Verify failed (Enforced): Audit Mode option still present.' }
    if (-not (Test-Path -LiteralPath $CipPath) -or (Get-Item -LiteralPath $CipPath).Length -lt 1) { throw "Verify failed ($Mode): CIP missing or empty." }
    Write-Host "VERIFIED ($Mode): Version=$ver, PolicyID=$pid1, DenyRules=$($denies.Count) (kernel-mode: $($kmDenies.Count)), AuditMode=$audit" -ForegroundColor Green
    return $kmDenies.Count
}

try {
    Write-Step 'Loading ConfigCI'
    Import-ConfigCIModule
    foreach ($name in 'New-CIPolicyRule','New-CIPolicy','Merge-CIPolicy','Set-CIPolicyIdInfo','Set-RuleOption','Set-CIPolicyVersion','ConvertFrom-CIPolicy') { Require $name }

    Write-Step 'Checking inputs'
    if (-not [string]::IsNullOrWhiteSpace($ExpectedSha256)) {
        $ExpectedHash = $ExpectedSha256.Trim().ToUpperInvariant()
        if ($ExpectedHash -notmatch '^[0-9A-F]{64}$') { throw "ExpectedSha256 is not a 64-character hex SHA256: $ExpectedSha256" }
        Write-Host "Using overridden expected SHA256: $ExpectedHash" -ForegroundColor Yellow
    }
    if (-not (Test-Path -LiteralPath $AllowAll)) { throw "AllowAll.xml missing: $AllowAll" }
    if (-not (Test-Path -LiteralPath $DriverPath)) { throw "tpd.sys missing: $DriverPath" }
    Write-Host "Driver: $DriverPath"
    $hash = (Get-FileHash -LiteralPath $DriverPath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($SelfTest) {
        Write-Host "SELF-TEST: hash check skipped (SHA256 $hash). Output is for pipeline testing only." -ForegroundColor Yellow
    } elseif ($hash -ne $ExpectedHash) {
        throw "Safety stop: found SHA256 $hash; expected $ExpectedHash. If Techloq updated the driver and you re-tested it, pass -ExpectedSha256 (or the workflow input)."
    } else {
        Write-Host "SHA256 matches the tested build: $hash" -ForegroundColor Green
    }

    New-Item -ItemType Directory -Path $OutputRoot -Force | Out-Null
    $work = Join-Path ([IO.Path]::GetTempPath()) ('wdacbuild-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $work -Force | Out-Null
    $copy    = Join-Path $work 'tpd.sys'
    $denyXml = Join-Path $work 'deny.xml'
    $summary = @()
    try {
        Copy-Shared $DriverPath $copy
        $copyHash = (Get-FileHash -LiteralPath $copy -Algorithm SHA256).Hash.ToUpperInvariant()
        if ($copyHash -ne $hash) { throw "Working copy hash $copyHash differs from source $hash (file changed during build?)" }

        Write-Step 'Generating hash deny rules'
        # New-CIPolicyRule returns ONE List[Rule] object (not 8 separate Rule objects), so @(...) gave a
        # 1-element array holding the whole list, which -Rules cannot bind. Flatten to real Rule objects.
        $raw = New-CIPolicyRule -Level Hash -DriverFilePath $copy -Deny
        $rules = New-Object System.Collections.ArrayList
        foreach ($item in @($raw)) {
            if ($null -eq $item) { continue }
            if ($item.GetType().FullName -eq 'Microsoft.SecureBoot.UserConfig.Rule') { [void]$rules.Add($item) }
            elseif ($item -is [System.Collections.IEnumerable]) {
                foreach ($r in $item) { if ($null -ne $r) { [void]$rules.Add($r) } }
            }
            else { throw "Unexpected object from New-CIPolicyRule: $($item.GetType().FullName)" }
        }
        if ($rules.Count -lt 1) { throw 'No deny rule was generated.' }
        $badTypes = @($rules | Where-Object { $_.GetType().FullName -ne 'Microsoft.SecureBoot.UserConfig.Rule' } | ForEach-Object { $_.GetType().FullName } | Select-Object -Unique)
        if ($badTypes.Count) { throw "New-CIPolicyRule returned non-Rule objects: $($badTypes -join ', ')" }
        Write-Host "Generated $($rules.Count) rule(s)."
        New-CIPolicy -FilePath $denyXml -Rules $rules.ToArray() -MultiplePolicyFormat | Out-Null

        foreach ($mode in 'Audit','Enforced') {
            Write-Step "Building $mode policy"
            $dir = Join-Path $OutputRoot $mode
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
            $xml = Join-Path $dir "Techloq-tpd-$mode.xml"
            $cip = Join-Path $dir ($PolicyIdText + '.cip')
            $version = Get-PolicyVersion $mode

            Merge-CIPolicy -PolicyPaths $AllowAll, $denyXml -OutputFilePath $xml | Out-Null
            Set-FixedPolicyGuid $xml
            Set-CIPolicyIdInfo -FilePath $xml -PolicyName "$Label - $mode" | Out-Null
            Set-CIPolicyVersion -FilePath $xml -Version $version | Out-Null
            Set-RuleOption -FilePath $xml -Option 6  | Out-Null   # Unsigned System Integrity Policy
            Set-RuleOption -FilePath $xml -Option 16 | Out-Null   # Update Policy No Reboot
            Set-RuleOption -FilePath $xml -Option 17 | Out-Null   # Allow Supplemental Policies
            if ($mode -eq 'Audit') { Set-RuleOption -FilePath $xml -Option 3 | Out-Null }
            else { Set-RuleOption -FilePath $xml -Option 3 -Delete -ErrorAction SilentlyContinue | Out-Null }   # verified below
            ConvertFrom-CIPolicy -XmlFilePath $xml -BinaryFilePath $cip | Out-Null

            $denyCount = Test-BuiltPolicy $xml $cip $mode $version
            $cipHash = (Get-FileHash -LiteralPath $cip -Algorithm SHA256).Hash
            [ordered]@{
                Mode = $mode; Version = $version; SelfTest = [bool]$SelfTest; PolicyId = $PolicyIdText; TargetFile = (Split-Path -Leaf $DriverPath)
                TargetSHA256 = $hash; KernelDenyRules = $denyCount; CipSHA256 = $cipHash
                BuiltOn = $env:COMPUTERNAME; BuiltUtc = (Get-Date).ToUniversalTime().ToString('o')
            } | ConvertTo-Json | Set-Content (Join-Path $dir 'manifest.json') -Encoding UTF8
            Write-Host "BUILT: $xml" -ForegroundColor Green
            Write-Host "BUILT: $cip" -ForegroundColor Green
            $summary += "| $mode | ``Techloq-tpd-$mode.xml`` | ``$version`` | $denyCount | ``$cipHash`` |"
        }
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }

    if (-not $SelfTest) {
        @(
            'Techloq App Control policy - build output', '',
            "Driver SHA256 : $hash", "PolicyID      : $PolicyIdText", "Built (UTC)   : $((Get-Date).ToUniversalTime().ToString('u'))", '',
            '1. Intune > Endpoint security > App Control for Business > create ONE policy,',
            '   upload Audit\Techloq-tpd-Audit.xml, assign to a single pilot device.',
            '2. On that device check Event Viewer > Applications and Services Logs > Microsoft >',
            '   Windows > CodeIntegrity > Operational for event 3076 naming tpd.sys.',
            '3. Edit the SAME Intune policy, replace the XML with Enforced\Techloq-tpd-Enforced.xml.',
            '4. Reboot, then look for event 3077 and confirm: sc.exe query tpd  (should not be RUNNING).',
            '', 'Rollback: unassign/delete the Intune policy, then reboot (a loaded base policy stays active until reboot).'
        ) | Set-Content -LiteralPath (Join-Path $OutputRoot 'DEPLOY.txt') -Encoding ASCII
    }

    if ($env:GITHUB_STEP_SUMMARY) {
        $title = '## App Control policy build succeeded'
        $tail  = 'Download the **Techloq-AppControl-Policy** artifact below. Import the **Audit** XML into Intune first.'
        if ($SelfTest) { $title = '## Self-test build succeeded (null.sys - not for deployment)'; $tail = 'The ConfigCI pipeline works on this runner. Upload input/tpd.sys to build the real policy.' }
        $lines = @($title, '', "Driver SHA256: ``$hash``", "PolicyID: ``$PolicyIdText``", '',
                   '| Mode | XML | Version | Kernel deny rules | CIP SHA256 |', '|---|---|---|---|---|') + $summary + @('', $tail)
        Add-GitHubFile $env:GITHUB_STEP_SUMMARY $lines
    }
    Write-Host "SUCCESS. Output: $OutputRoot" -ForegroundColor Green
    exit 0
} catch {
    Write-Host $_.Exception.ToString() -ForegroundColor Red
    if ($env:GITHUB_ACTIONS -eq 'true') { Write-Host "::error::$($_.Exception.Message -replace '\r?\n',' ')" }
    exit 1
}
