#requires -Version 5.1
# Local observations only. Never execute installed Guard code or refresh tasks.
[CmdletBinding()]
param([switch]$LocalDetails)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$WarningPreference = 'SilentlyContinue'
$VerbosePreference = 'SilentlyContinue'
$root = Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'CodexNetworkGuard'
Set-StrictMode -Off # Optional legacy JSON properties may be absent.

function Observe([scriptblock]$Read) {
    try {
        $value = & $Read
        [ordered]@{read='observed';data=$value}
    } catch {
        # Provider errors may include user names, paths and other private values.
        [ordered]@{read='unknown';reason=[string]$_.CategoryInfo.Category;data=$null}
    }
}
function CountField($v) {
    if (($v -is [int] -or $v -is [long]) -and $v -ge 0) { return $v }
    # In Windows PowerShell 5.1 an empty pipeline in a dictionary can
    # serialize as {}. Emit JSON null consistently for unavailable fields.
    return $null
}
function ChoiceField($v,$choices) {
    if ($v -is [string]) {
        foreach ($choice in $choices) {
            if ([string]::Equals($v,$choice,[StringComparison]::Ordinal)) { return $choice }
        }
    }
    return $null
}
$modes=@('protected','timed','indefinite','fence_timed','fence_indefinite','pause_timed')
function LocalFile($relative) {
    $path=$root
    foreach ($part in @('') + ($relative -split '\\')) {
        if ($part) { $path=Join-Path $path $part }
        $f=Get-Item -LiteralPath $path -Force
        if (!$f -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'UnsafePath'}
    }
    if ($f.PSIsContainer) {throw 'ExpectedFile'}
    $f
}
function ReadStore([string]$Store) {
    [ordered]@{
        profiles = Observe {
            $p = @(Get-NetFirewallProfile -PolicyStore $Store | ForEach-Object {
                $name=ChoiceField ([string]$_.Name) @('Domain','Private','Public')
                $enabled=ChoiceField ([string]$_.Enabled) @('True','False','NotConfigured')
                $action=ChoiceField ([string]$_.DefaultOutboundAction) @('Allow','Block','NotConfigured')
                if (!$name -or !$enabled -or !$action) {throw 'IncompleteProfile'}
                [ordered]@{name=$name;enabled=$enabled;outbound=$action}
            })
            if ($p.Count -ne 3 -or @($p | ForEach-Object {$_.name} | Sort-Object -Unique).Count -ne 3) {throw 'IncompleteProfiles'}
            [ordered]@{items=$p}
        }
        rules = Observe {
            $rules = @(Get-NetFirewallRule -PolicyStore $Store)
            if (!$rules.Count) {throw 'NoRulesReturned'}
            $out = @($rules | Where-Object {
                if ([string]$_.Direction -notin @('Inbound','Outbound') -or [string]$_.Enabled -notin @('True','False')) {throw 'IncompleteRule'}
                $include=([string]$_.Direction -eq 'Outbound' -and [string]$_.Enabled -eq 'True')
                if ($include -and ([string]$_.Action -notin @('Allow','Block') -or
                    ([string]$_.Action -eq 'Block' -and !$_.PSObject.Properties['Group']))) {throw 'IncompleteAction'}
                $include
            })
            [ordered]@{
                enabledOutboundAllow = @($out | Where-Object Action -eq 'Allow').Count
                enabledFenceBlock = @($out | Where-Object { $_.Action -eq 'Block' -and $_.Group -eq 'CodexNetworkGuard-Fence' }).Count
            }
        }
    }
}
$result = [ordered]@{
    scope='inventory-only';localDetails=[bool]$LocalDetails;startedUtc=[DateTime]::UtcNow.ToString('o')
    psVersion=$PSVersionTable.PSVersion.ToString();os64=[Environment]::Is64BitOperatingSystem;process64=[Environment]::Is64BitProcess
    services=Observe {
        $items = @(Get-Service | Where-Object Name -in @('BFE','MpsSvc','Schedule','WinDefend') | ForEach-Object {
            [ordered]@{name=$_.Name;status=[string]$_.Status}
        })
        [ordered]@{items=$items;missing=@('BFE','MpsSvc','Schedule','WinDefend' | Where-Object {$_ -notin @($items | ForEach-Object {$_.name})})}
    }
    winInet=Observe {
        $key=Get-Item -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
        try {
            $opt=[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames
            $enabled=$key.GetValue('ProxyEnable',$null,$opt)
            $server=$key.GetValue('ProxyServer',$null,$opt)
        } finally { $key.Dispose() }
        $ports=@(foreach($part in ([string]$server -split ';')) {
            if ($part.Trim() -match '^(?:(?:http|https|socks|ftp)=)?(?:https?://|socks5h?://)?(?:localhost|127\.0\.0\.1|\[::1\]):([0-9]{1,5})/?$') {
                $n=[int]$Matches[1];if ($n -gt 0 -and $n -le 65535) {$n}
            }
        })
        [ordered]@{manualEnabled=$(if($enabled -is [int] -and $enabled -in @(0,1)){[bool]$enabled}else{$null});recognizedLoopbackPorts=@($ports | Sort-Object -Unique)}
    }
    processes=Observe {
        $items=@(Get-Process | Where-Object ProcessName -in @('v2rayN','xray','GuardTray') | ForEach-Object {
            $p=$_;$path=$null
            try {$path=$p.Path} catch {}
            $item=[ordered]@{name=$p.ProcessName;pathReadable=[bool]$path}
            if ($LocalDetails) {$item.path=$path;$item.pid=$p.Id}
            $item.tcpListeners=Observe {
                $ports=@(Get-NetTCPConnection -State Listen | Where-Object OwningProcess -eq $p.Id | ForEach-Object {
                    $addr=[IPAddress]::Parse($_.LocalAddress)
                    if ($addr.IsIPv4MappedToIPv6) {$addr=$addr.MapToIPv4()}
                    [ordered]@{port=[int]$_.LocalPort;loopback=[IPAddress]::IsLoopback($addr)}
                })
                [ordered]@{items=$ports}
            }
            $item
        })
        [ordered]@{items=$items}
    }
    interfaces=Observe {
        $items=@(Get-NetIPInterface | ForEach-Object {
            $i=[ordered]@{index=$_.InterfaceIndex;family=[string]$_.AddressFamily;state=[string]$_.ConnectionState;metric=$_.InterfaceMetric;standardTunName=($_.InterfaceAlias -eq 'xray_tun')}
            if ($LocalDetails) {$i.alias=$_.InterfaceAlias}
            $i
        })
        [ordered]@{items=$items}
    }
    defaultRoutes=Observe {
        $items=@(Get-NetRoute | Where-Object DestinationPrefix -in @('0.0.0.0/0','::/0') | ForEach-Object {
            [ordered]@{index=$_.InterfaceIndex;family=[string]$_.AddressFamily;routeMetric=$_.RouteMetric}
        })
        [ordered]@{items=$items}
    }
    snapshot=Observe {
        $file=LocalFile 'TraySwitch\status.json'
        $raw=Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8
        if ($raw -notmatch '^\s*\{') {throw 'ExpectedObject'}
        $options=@{}
        if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) {$options.DateKind='String'}
        $s=ConvertFrom-Json -InputObject $raw @options
        if ($s -isnot [pscustomobject] -or !$s.PSObject.Properties['mode']) {throw 'MissingSnapshot'}
        $time=$null
        if ($s.checkedUtc -is [datetime] -and $s.checkedUtc.Kind -ne 'Unspecified') {$time=$s.checkedUtc.ToUniversalTime().ToString('o')}
        elseif ($s.checkedUtc -is [string] -and $s.checkedUtc -match '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,7})?(Z|[+-]\d\d:\d\d)$') {
            $time=[DateTimeOffset]::Parse($s.checkedUtc,[Globalization.CultureInfo]::InvariantCulture).UtcDateTime.ToString('o')
        }
        [ordered]@{
            checkedUtc=$time;version=CountField $s.version;mode=ChoiceField $s.mode ($modes + 'attention');desiredMode=ChoiceField $s.desiredMode $modes
            effectiveOutbound=ChoiceField $s.effectiveOutbound @('Block','Allow','mixed','unknown');extraAllowCount=CountField $s.extraAllowCount
            fenceRuleCount=CountField $s.fenceRuleCount;uncoveredAppCount=CountField $s.uncoveredAppCount
            tunPresent=$(if($s.tunPresent -is [bool]){$s.tunPresent}else{$null})
        }
    }
    files=[ordered]@{}
    activeStore=ReadStore 'ActiveStore'
    persistentStore=ReadStore 'PersistentStore'
}
foreach ($name in @('state.json','fence-state.json','TraySwitch\install.json','TraySwitch\control.json','TraySwitch\GuardTray.exe','TraySwitch\GuardSwitch.ps1','TraySwitch\FenceManager.ps1')) {
    $result.files[$name]=Observe {
        $f=LocalFile $name
        $info=[ordered]@{present=$true}
        if ($f.Extension -in @('.exe','.ps1')) {
            $hash=(Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
            if ($hash -notmatch '^[0-9a-f]{64}$') {throw 'MissingHash'}
            $info.sha256=$hash
        }
        $info
    }
}
$result.finishedUtc=[DateTime]::UtcNow.ToString('o')
$result | ConvertTo-Json -Depth 9
