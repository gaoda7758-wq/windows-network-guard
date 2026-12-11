#requires -Version 5.1
[CmdletBinding()]
param([string]$ExtractedV2,[string]$ExtractedV1)
$ErrorActionPreference = 'Stop'
function Read-Tree([string]$Directory, [string]$Prefix, [hashtable]$Files) {
    foreach ($item in Get-ChildItem -LiteralPath $Directory -Force) {
        $key = $Prefix + $item.Name
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Redirected: $key" }
        if ($item.PSIsContainer) { Read-Tree $item.FullName ($key + '/') $Files }
        elseif ($Files.ContainsKey($key)) { throw "Duplicate: $key" }
        else { $Files[$key] = $item.FullName }
    }
}
function Test-Tree([string]$Directory, [string[]]$Required, [string]$ExpectedManifest) {
    $item = Get-Item -LiteralPath $Directory -Force
    if (!$item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Expected an ordinary directory' }
    $files = @{}
    Read-Tree $item.FullName '' $files
    $manifest = $files['SHA256SUMS.txt']
    if (!$manifest) { throw 'Missing manifest' }
    if ($ExpectedManifest -and (Get-FileHash -LiteralPath $manifest).Hash -ne $ExpectedManifest) { throw 'Extracted manifest differs from bundled ZIP' }
    $files.Remove('SHA256SUMS.txt')
    $seen = @{}
    foreach ($line in Get-Content -LiteralPath $manifest -Encoding UTF8) {
        if ($line -cnotmatch '^([0-9A-Fa-f]{64})  ([A-Za-z0-9_./-]+)$') { throw 'Invalid manifest record' }
        $hash = $Matches[1]
        $name = $Matches[2]
        if ($seen.ContainsKey($name) -or !$files.ContainsKey($name)) { throw "Missing or duplicate entry: $name" }
        if ((Get-FileHash -LiteralPath $files[$name] -Algorithm SHA256).Hash -ne $hash) { throw "Mismatch: $name" }
        $seen[$name] = $true
    }
    foreach ($name in $Required) {
        if (!$seen.ContainsKey($name)) { throw "Required entry absent: $name" }
    }
    foreach ($name in $files.Keys) {
        if (!$seen.ContainsKey($name)) { throw "Unlisted file: $name" }
    }
    "OK: $($seen.Count) files match the manifest. Origin and installed state require separate checks."
}
$root = Split-Path -Parent $PSScriptRoot
$required = @('SKILL.md','agents/openai.yaml','assets/guard-kit.zip','assets/guard-kit-v2.zip','scripts/Inspect-Guard.ps1','scripts/Test-Package.ps1')
$required += @('acceptance','deployment','dns-and-upstream-audit','inventory','migration-v2','modes','optional-consent','post-update-audit','recovery-v2','release','xray-trust-and-recovery') | ForEach-Object { "references/$_.md" }
$required += @('fresh-install','baseline','plan','tray-stages','client-settings') | ForEach-Object { "references/$_.md" }
$required += @('New-DeploymentPlan','Initialize-Baseline','Install-GuardStages','Prepare-Guard','Test-ProxyPaths') | ForEach-Object { "scripts/$_.ps1" }
Test-Tree $root $required ''
function Test-Kit([string]$Archive,[string]$Directory,[string[]]$Files) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead((Join-Path $root $Archive))
    try {
        $entries = @($zip.Entries | Where-Object FullName -ceq 'SHA256SUMS.txt')
        if ($entries.Count -ne 1) { throw 'Missing or duplicate kit manifest' }
        $stream = $entries[0].Open()
        try { $expected = (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash } finally { $stream.Dispose() }
    } finally { $zip.Dispose() }
    Test-Tree $Directory $Files $expected
}
if ($PSBoundParameters.ContainsKey('ExtractedV1')) {
    Test-Kit 'assets/guard-kit.zip' $ExtractedV1 @('outputs/GuardTraySetup.exe','tray-app/Install.ps1','reference/outputs/network-kill-switch.ps1.txt')
}
if ($PSBoundParameters.ContainsKey('ExtractedV2')) {
    Test-Kit 'assets/guard-kit-v2.zip' $ExtractedV2 @('outputs/GuardTray.exe','outputs/GuardTraySetup-v2.exe','tray-app/FenceManager.ps1','tray-app/Install.ps1','tray-app/GuardSwitch.ps1','tray-app/Configure-NodeSync.ps1','tray-app/NodeSync.cs','tray-app/NodeSyncWorker.cs','tray-app/NodeSyncCaller.cs','tray-app/NodeDatabase.cs')
}
