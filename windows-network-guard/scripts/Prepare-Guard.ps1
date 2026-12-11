#requires -Version 5.1
[CmdletBinding()]
param([ValidateNotNullOrEmpty()][string]$Destination)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$verify=Join-Path $PSScriptRoot 'Test-Package.ps1'
$plan=Join-Path $PSScriptRoot 'New-DeploymentPlan.ps1'
& $verify
if (!$PSBoundParameters.ContainsKey('Destination')) {
    & $plan
    return
}
# The caller chooses an existing trusted local parent and a fresh child.
$dest=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
if ($dest -notmatch '^[A-Za-z]:\\' -or $dest -match '[\[\]*?]' -or $dest.TrimEnd('\').EndsWith('.') -or $dest.EndsWith(' ')) { throw 'Choose a simple local path' }
$dest=[IO.Path]::GetFullPath($dest).TrimEnd('\')
if ($dest.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase) -or (Test-Path -LiteralPath $dest)) { throw 'Choose a new directory outside the skill' }
if ([IO.DriveInfo]::new($dest.Substring(0,1)).DriveType -ne 'Fixed') {throw 'Use a local fixed disk'}
$parent=Get-Item -LiteralPath (Split-Path -Parent $dest) -Force
while ($null -ne $parent) {
    if ($parent -isnot [IO.DirectoryInfo] -or !$parent.Exists -or ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Unsafe staging parent'}
    $parent=$parent.Parent
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$kits=@(
    @('v1','guard-kit.zip','9D825306CD4882EF26D7432A8295812A792CB36649D50D6E77EBD0C82C75E8D9'),
    @('v2','guard-kit-v2.zip','69675890C01A99ED121FCBB3B8EB6B31491CA9BADD6DA485DB2211F9E43D3CBF')
)
foreach ($k in $kits) {
    $file=Join-Path $root ('assets/'+$k[1])
    if ((Get-FileHash -LiteralPath $file).Hash -ne $k[2]) {throw 'Unexpected bundled kit'}
}
$null=New-Item -ItemType Directory -Path $dest
try {
    foreach ($k in $kits) {
        [IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $root ('assets/'+$k[1])),(Join-Path $dest $k[0]))
    }
    & $verify -ExtractedV1 (Join-Path $dest 'v1') -ExtractedV2 (Join-Path $dest 'v2')
    & $plan -OutputPath (Join-Path $dest 'target-plan.md')
    if (!(Test-Path -LiteralPath (Join-Path $dest 'target-plan.md') -PathType Leaf)) { throw 'No plan written' }
    'Preparation complete. Review target-plan.md and references/fresh-install.md. No installer was started.'
} catch {
    throw "Preparation incomplete. Do not use this directory for deployment. $($_.Exception.Message)"
}
