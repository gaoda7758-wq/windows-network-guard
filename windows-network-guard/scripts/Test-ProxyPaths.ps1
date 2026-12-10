#requires -Version 5.1
[CmdletBinding()]
param([switch]$Probe,[ValidateRange(1,65535)][int]$Port=10808)
$ErrorActionPreference='Stop'
# No direct fallback. Do not log the trace body, address or curl diagnostics.
function Read-Trace([string[]]$Lines,[int]$Code) {
    if ($Code -ne 0 -or !$Lines -or $Lines[-1] -cne 'guard_http=200') {return $null}
    $ips=@($Lines | Where-Object {$_ -cmatch '^ip=[0-9a-fA-F:.]+$'})
    if ($ips.Count -ne 1) {return $null}
    $addr=$null
    if (![IPAddress]::TryParse($ips[0].Substring(3),[ref]$addr)) {return $null}
    return $addr.ToString()
}
function Invoke-Trace([string]$Scheme) {
    try {
        $proxy=$Scheme+'://127.0.0.1:'+$Port
        $lines=@(& "$env:SystemRoot\System32\curl.exe" -q --silent --fail --connect-timeout 5 --max-time 15 --max-filesize 16384 --noproxy 'unused.invalid' --proxy $proxy --write-out "\nguard_http=%{http_code}\n" 'https://www.cloudflare.com/cdn-cgi/trace' 2>$null)
        Read-Trace $lines $LASTEXITCODE
    } catch {return $null}
}
if (!$Probe) {
    'No requests sent. With -Probe, send two HTTPS requests to Cloudflare trace via loopback HTTP and SOCKS5h. The service sees network metadata. Only a comparison is returned.'
    return
}
$http=Invoke-Trace 'http'
$socks=Invoke-Trace 'socks5h'
$same=$null
if ($http -and $socks) {$same=($http -ceq $socks)}
[pscustomobject]@{
    timeUtc=[datetime]::UtcNow.ToString('o')
    loopbackPort=$Port
    httpTraceReceived=[bool]$http
    socks5hTraceReceived=[bool]$socks
    sameObservedIP=$same
    scope='Two explicit TCP proxy paths only. No direct, UDP, DNS or firewall verdict.'
}
