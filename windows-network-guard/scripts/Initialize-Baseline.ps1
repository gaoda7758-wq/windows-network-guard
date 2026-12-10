#requires -Version 5.1
# Derived from the original network-kill-switch.ps1 and tray installer.
# Trusted local copy only. The default plan makes no changes or Internet requests.
[CmdletBinding()]
param(
 [ValidateSet('Plan','Apply','Status','Commit','Restore')][string]$Mode='Plan',
 [ValidateRange(120,900)][int]$RollbackSeconds=900,
 [string]$ExpectedPlanDigest='', [string]$ExpectedSession='',
 [switch]$RecoveryReady,[switch]$ValidationPassed,[switch]$Automatic
)
$ErrorActionPreference='Stop'
Set-StrictMode -Off
$GuardRoot='C:\ProgramData\CodexNetworkGuard'
$StatePath=Join-Path $GuardRoot 'state.json'
$ProtectedScript=Join-Path $GuardRoot 'network-kill-switch.ps1'
$GroupName='CodexNetworkGuard'
$TunAlias='xray_tun'
$ProxyUrl='http://127.0.0.1:10808'
$script:GuardState=$null
$script:LockHandle=$null
$script:SourceFile=$PSCommandPath
$adminSid = 'S-1-5-32-544'
$systemSid = 'S-1-5-18'
$installerSid = 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464'
$fileSd = 'O:BAG:BAD:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;0x1200a9;;;BU)'
$dirSd = 'O:BAG:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;OICI;0x1200a9;;;BU)'
function Get-ItemAttributes([string]$Path) {
    try { return [IO.File]::GetAttributes($Path) }
    catch [IO.FileNotFoundException] { return $null }
    catch [IO.DirectoryNotFoundException] { return $null }
}

function Assert-SafeItem([string]$Path, [bool]$Directory, [switch]$Ancestor) {
    $attributes = Get-ItemAttributes $Path
    if ($null -eq $attributes -or ($attributes -band [IO.FileAttributes]::ReparsePoint) -or
        [bool]($attributes -band [IO.FileAttributes]::Directory) -ne $Directory) {
        throw "Missing, redirected, or unexpected object type at $Path"
    }
    $acl = Get-Acl -LiteralPath $Path
    $sidType = [Security.Principal.SecurityIdentifier]
    $trusted = @($adminSid, $systemSid)
    if ($Ancestor) { $trusted += $installerSid }
    if ($acl.GetOwner($sidType).Value -notin $trusted) { throw "Untrusted owner at $Path" }
    $raw = New-Object Security.AccessControl.RawSecurityDescriptor -ArgumentList $acl.Sddl
    if ($null -eq $raw.DiscretionaryAcl) { throw "Missing DACL at $Path" }

    # Windows allows creation of siblings in ProgramData. Protect the existing
    # ancestry from deletion, replacement, or ownership/DACL changes. Objects
    # inside the guard must additionally reject all untrusted write grants.
    $mask = 0x500D0040 # GENERIC_ALL/WRITE, DELETE/WRITE_DAC/WRITE_OWNER, DELETE_CHILD
    if (-not $Ancestor) { $mask = $mask -bor 0x116 } # data, append, EA, attributes
    foreach ($ace in $raw.DiscretionaryAcl) {
        if ($ace.AceType -eq [Security.AccessControl.AceType]::AccessDenied) { continue }
        if ($ace.AceType -ne [Security.AccessControl.AceType]::AccessAllowed) {
            throw "Unexpected ACL entry at $Path"
        }
        if ($ace.SecurityIdentifier.Value -in $trusted) { continue }
        if ($Ancestor -and ([int]$ace.AceFlags -band 8)) { continue }
        if ($ace.AccessMask -band $mask) { throw "Untrusted write permission at $Path" }
    }
}

function Assert-Administrator {
    $principal=New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if(-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Run this operation from an elevated PowerShell process.' }
}

function Enter-GuardLock {
    $deadline=[DateTime]::UtcNow.AddSeconds(110)
    do {
        try {
            $script:LockHandle=[IO.File]::Open((Join-Path $GuardRoot 'operation.lock'),[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
            return
        } catch [IO.IOException] {
            if([DateTime]::UtcNow -ge $deadline) { throw 'Another guard operation still holds the lock.' }
            Start-Sleep -Milliseconds 200
        }
    } while($true)
}


function New-GuardDirectory([string]$Path,[string]$Sddl){
 $acl=New-Object Security.AccessControl.DirectorySecurity
 $acl.SetSecurityDescriptorSddlForm($Sddl)
 [void][IO.Directory]::CreateDirectory($Path,$acl)
 Assert-SafeItem $Path $true
}
function New-GuardFile([string]$Path,[byte[]]$Bytes) {
 $acl=New-Object Security.AccessControl.FileSecurity
 $acl.SetSecurityDescriptorSddlForm($fileSd)
 $f=[IO.FileStream]::new($Path,[IO.FileMode]::CreateNew,[Security.AccessControl.FileSystemRights]::Write,[IO.FileShare]::None,65536,[IO.FileOptions]::None,$acl)
 try{$f.Write($Bytes,0,$Bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
 Assert-SafeItem $Path $false
}
function Save-GuardState {
 $script:GuardState.UpdatedUTC=[DateTime]::UtcNow.ToString('o')
 $temp=Join-Path $GuardRoot ([guid]::NewGuid().ToString('N')+'.tmp')
 $bytes=(New-Object Text.UTF8Encoding($true)).GetBytes(($script:GuardState|ConvertTo-Json -Depth 12))
 if($bytes.Length -gt 4MB){throw 'State exceeds tray reader limit.'}
 if($script:GuardState.Status -eq 'Prepared' -and $bytes.Length -gt 2MB){throw 'Initial state too large for bounded tray and recovery records.'}
 New-GuardFile $temp $bytes
 if([IO.File]::Exists($StatePath)){[IO.File]::Replace($temp,$StatePath,[NullString]::Value)}
 else{[IO.File]::Move($temp,$StatePath)}
}
function Save-GuardStateBestEffort {
    try { Save-GuardState; return $true }
    catch { Write-Warning "Could not save guard status; recovery will continue: $($_.Exception.Message)"; return $false }
}

function Read-GuardState {
    if(-not (Test-Path -LiteralPath $StatePath)) { throw 'No guard state exists.' }
    $script:GuardState=Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
    if($script:GuardState.SessionId -notmatch '^[0-9a-f]{32}$') { throw 'Invalid saved session identifier.' }
    if($script:GuardState.RollbackTask -ne ('CodexNetworkGuardRollback-'+$script:GuardState.SessionId)) { throw 'Unexpected saved task name.' }
    $allowedKeys='Core-Out|Tun-Out|Tun-In|Loopback-Out|Loopback-In|DHCP4-Out|DHCP4-In|DHCP6-Out|DHCP6-In|IPv6-RS-Out|IPv6-RA-In|IPv6-ND-Out|IPv6-ND-In|IPv6-PTB-In'
    foreach($name in @($script:GuardState.GuardRuleNames)) {
        if($name -notmatch ('^CodexNetworkGuard-'+$script:GuardState.SessionId+'-('+ $allowedKeys +')$')) { throw 'Unexpected saved guard rule name.' }
    }
    if(@($script:GuardState.OriginalProfiles | Where-Object {$_.Name -notin @('Domain','Private','Public')}).Count) { throw 'Unexpected saved firewall profile.' }
    if(!$ExpectedSession -or $script:GuardState.SessionId -ne $ExpectedSession) { throw 'Session does not match; refusing to affect a different deployment.' }
}

function Test-ProxyHealth {
    $oldNoProxy=$env:NO_PROXY
    try {
        $env:NO_PROXY=$null
        $output=@(& "$env:SystemRoot\System32\curl.exe" -q -sS --connect-timeout 5 --max-time 15 --proxy $ProxyUrl 'https://www.cloudflare.com/cdn-cgi/trace' 2>&1)
        $code=$LASTEXITCODE
        $ipLine=@($output | Where-Object { [string]$_ -match '^ip=' })
        if($code -ne 0 -or $ipLine.Count -ne 1) { throw "Proxy health check failed (curl exit $code)." }
        return [pscustomobject]@{TimestampUTC=[DateTime]::UtcNow.ToString('o');ExitCode=$code;TraceReturned=$true}
    } finally { $env:NO_PROXY=$oldNoProxy }
}

function Get-GuardRuleSignature($Rule) {
    $port=$Rule | Get-NetFirewallPortFilter
    $application=$Rule | Get-NetFirewallApplicationFilter
    $service=$Rule | Get-NetFirewallServiceFilter
    $address=$Rule | Get-NetFirewallAddressFilter
    $interface=$Rule | Get-NetFirewallInterfaceFilter
    $interfaceType=$Rule | Get-NetFirewallInterfaceTypeFilter
    $security=$Rule | Get-NetFirewallSecurityFilter
    $canonical=[ordered]@{
        Name=[string]$Rule.Name;Group=[string]$Rule.Group;Enabled=[string]$Rule.Enabled;Direction=[string]$Rule.Direction;Action=[string]$Rule.Action;Profile=[string]$Rule.Profile;EdgeTraversalPolicy=[string]$Rule.EdgeTraversalPolicy
        Protocol=[string]$port.Protocol;LocalPort=@($port.LocalPort | ForEach-Object {[string]$_} | Sort-Object);RemotePort=@($port.RemotePort | ForEach-Object {[string]$_} | Sort-Object);IcmpType=@($port.IcmpType | ForEach-Object {[string]$_} | Sort-Object)
        Program=[string]$application.Program;Package=[string]$application.Package;Service=[string]$service.Service
        LocalAddress=@($address.LocalAddress | ForEach-Object {[string]$_} | Sort-Object);RemoteAddress=@($address.RemoteAddress | ForEach-Object {[string]$_} | Sort-Object)
        InterfaceAlias=@($interface.InterfaceAlias | ForEach-Object {[string]$_} | Sort-Object);InterfaceType=@($interfaceType.InterfaceType | ForEach-Object {[string]$_} | Sort-Object)
        Authentication=[string]$security.Authentication;Encryption=[string]$security.Encryption;OverrideBlockRules=[string]$security.OverrideBlockRules;LocalUser=[string]$security.LocalUser;RemoteUser=[string]$security.RemoteUser;RemoteMachine=[string]$security.RemoteMachine
    }
    $sha=[Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($canonical | ConvertTo-Json -Depth 5 -Compress))))).Replace('-','') }
    finally { $sha.Dispose() }
}


function Get-GuardHash($Value){
 $sha=[Security.Cryptography.SHA256]::Create()
 try{return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Value -Depth 10 -Compress)))).Replace('-','')}
 finally{$sha.Dispose()}
}
function Get-CoreIdentity {
 $proc=@(Get-Process -Name xray -ErrorAction Stop)
 if($proc.Count -ne 1 -or !$proc[0].Path){throw 'Require one identifiable Xray process.'}
 $image=[IO.Path]::GetFullPath($proc[0].Path)
 if($image -notmatch '^[A-Za-z]:\\' -or [IO.Path]::GetFileName($image) -ine 'xray.exe'){throw 'Expected local xray.exe.'}
 for($p=$image;$p;$p=Split-Path -Parent $p){
  if((Get-Item -LiteralPath $p -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected Xray path requires review.'}
 }
 $listen=@(Get-NetTCPConnection -State Listen -LocalPort 10808)
 if(!@($listen|Where-Object LocalAddress -eq '127.0.0.1').Count -or
   @($listen|Where-Object{$_.OwningProcess -ne $proc[0].Id -or $_.LocalAddress -notin @('127.0.0.1','::1')}).Count){throw 'Require private loopback 10808 owned by the single Xray.'}
 $tun=@(Get-NetAdapter -Name $TunAlias)
 if($tun.Count -ne 1 -or $tun[0].Status -ne 'Up' -or !$tun[0].InterfaceGuid){throw 'Need one online xray_tun.'}
 [ordered]@{Path=$image;SHA256=(Get-FileHash -LiteralPath $image).Hash;TunGuid=[string]$tun[0].InterfaceGuid}
}
function Assert-Three($Profiles) {
 if((@($Profiles|ForEach-Object{[string]$_.Name}|Sort-Object) -join ',') -cne 'Domain,Private,Public'){throw 'Incomplete profile set.'}
}
function Get-OriginalSignatures([string]$Store,$Rules) {
 # Keep original rule identities separate from the tray's exact 12-rule format.
 # Enabled changes during deployment. Effective status/diagnostic strings can
 # also change without changing the rule. Never match by display name.
 $byId=@{};$rows=@{};$components=@{}
 foreach($rule in $Rules){
  $id=[string]$rule.InstanceID;$name=[string]$rule.Name
  if(!$id -or !$name -or $rows.ContainsKey($name) -or $byId.ContainsKey($id)){throw 'Ambiguous original rule identity.'}
  $byId[$id]=$rule
  $rows[$name]=$rule
  $components[$id]=[ordered]@{}
 }
 if(!$rows.Count){return @{}}
 $fields=[ordered]@{
  Port='Protocol LocalPort RemotePort IcmpType DynamicTarget'
  Application='Program Package PolicyAppId'
  Service='Service'
  Address='LocalAddress RemoteAddress RemoteDynamicKeywordAddresses'
  Interface='InterfaceAlias'
  InterfaceType='InterfaceType'
  Security='Authentication Encryption OverrideBlockRules LocalUser RemoteUser RemoteMachine'
 }
 foreach($kind in $fields.Keys){
  $cmd='Get-NetFirewall'+$kind+'Filter'
  $seen=@{}
  foreach($filter in @(& $cmd -PolicyStore $Store -ErrorAction Stop)){
   $id=[string]$filter.InstanceID
   if(!$byId.ContainsKey($id)){continue}
   if($seen.ContainsKey($id)){throw 'Ambiguous original rule filter.'}
   $seen[$id]=$filter
  }
  foreach($id in $byId.Keys){
   if(!$seen.ContainsKey($id)){
    # Some providers omit wildcard filters from bulk enumeration.
    $one=@($byId[$id] | & $cmd -ErrorAction Stop)
    if($one.Count -ne 1 -or [string]$one[0].InstanceID -ine $id){throw 'Missing or ambiguous original rule filter.'}
    $seen[$id]=$one[0]
   }
   $values=[ordered]@{}
   foreach($key in $fields[$kind].Split(' ')){
    $values[$key]=@($seen[$id].$key|ForEach-Object{[string]$_}|Sort-Object)
   }
   $components[$id][$kind]=$values
  }
 }
 $result=@{}
 foreach($id in $byId.Keys){
  $r=$byId[$id]
  foreach($key in 'Name InstanceID Group Direction Action Profile EdgeTraversalPolicy PackageFamilyName PolicyAppId LooseSourceMapping LocalOnlyMapping Platform Owner SecurityRealmId RemoteDynamicKeywordAddresses PolicyStoreSourceType'.Split(' ')){
   $components[$id][$key]=@($r.$key|ForEach-Object{[string]$_}|Sort-Object)
  }
  $result[[string]$r.Name]=Get-GuardHash $components[$id]
 }
 return $result
}
function Get-OriginalReadback([string]$Store,$Saved,[switch]$RequireEnabled) {
 $query=@{PolicyStore=$Store}
 if($Store -eq 'ActiveStore'){$query.TracePolicyStore=$true}
 $all=@(Get-NetFirewallRule @query)
 $wanted=@{}
 foreach($r in $Saved){
  if(!$r.Name -or $wanted.ContainsKey($r.Name)){throw 'Duplicate or empty saved identity.'}
  $wanted[$r.Name]=$r
 }
 $current=@($all|Where-Object{$wanted.ContainsKey($_.Name)})
 $sig=Get-OriginalSignatures $Store $current
 $ok=@();$bad=0
 foreach($rule in $current){
  $expected=$wanted[$rule.Name].$Store
  if($expected -cnotmatch '^[0-9A-F]{64}$' -or $sig[$rule.Name] -cne $expected -or
     [string]$rule.Action -ne 'Allow' -or [string]$rule.Enabled -notin 'True','False' -or
     ($RequireEnabled -and [string]$rule.Enabled -ne 'True')){$bad++;continue}
  $ok+=$rule
 }
 [pscustomobject]@{Matched=$ok;Errors=($bad+$wanted.Count-$current.Count);All=$all}
}
function Get-Plan {
 if($null -ne (Get-ItemAttributes $GuardRoot)){throw 'Existing Guard directory. Inspect and route to recovery or migration.'}
 if(@(Get-ScheduledTask|Where-Object TaskName -Match '^Codex(GuardTray-|NetworkGuardRollback-)').Count){throw 'Existing guard task.'}
 foreach($service in 'BFE','MpsSvc','Schedule'){if((Get-Service $service).Status -ne 'Running'){throw 'Required service unavailable.'}}
 $identity=Get-CoreIdentity
 $activeProfiles=@(Get-NetFirewallProfile -PolicyStore ActiveStore|Sort-Object Name)
 $persistentProfiles=@(Get-NetFirewallProfile -PolicyStore PersistentStore|Sort-Object Name)
 Assert-Three $activeProfiles
 Assert-Three $persistentProfiles
 foreach($p in $activeProfiles){
  if([string]$p.Enabled -ne 'True' -or [string]$p.DefaultInboundAction -ne 'Block' -or [string]$p.AllowLocalFirewallRules -ne 'True' -or @($p.DisabledInterfaceAliases|Where-Object{$_ -and $_ -ne 'NotConfigured'}).Count){throw 'Effective firewall settings are incompatible.'}
 }
 if(@($persistentProfiles|Where-Object{[string]$_.Enabled -ne 'True'}).Count){throw 'Persistent profiles must be enabled.'}
 $activeRules=@(Get-NetFirewallRule -PolicyStore ActiveStore -TracePolicyStore)
 $persistentRules=@(Get-NetFirewallRule -PolicyStore PersistentStore)
 if(@(($activeRules+$persistentRules)|Where-Object{$_.Group -in @($GroupName,'CodexNetworkGuard-Fence') -or $_.Name -like 'CodexNetworkGuard-*'}).Count){throw 'Existing guard rules.'}
 $originalAllows=@($activeRules|Where-Object{[string]$_.Enabled -eq 'True' -and [string]$_.Action -eq 'Allow'}|Sort-Object Name)
 $persistentAllows=@($persistentRules|Where-Object{[string]$_.Enabled -eq 'True' -and [string]$_.Action -eq 'Allow'}|Sort-Object Name)
 if(@($originalAllows|Where-Object{[string]$_.PolicyStoreSourceType -ne 'Local'}).Count -or
   ($originalAllows.Count -ne $persistentAllows.Count) -or
   ((Get-GuardHash @($originalAllows|Select-Object Name,Direction)) -cne (Get-GuardHash @($persistentAllows|Select-Object Name,Direction)))){throw 'Nonlocal or mismatched enabled Allow rules.'}
 $profiles=@(foreach($p in $persistentProfiles){
  $effective=$activeProfiles|Where-Object Name -eq $p.Name
  [pscustomobject]@{Name=[string]$p.Name;Enabled=[string]$p.Enabled;DefaultInboundAction=[string]$p.DefaultInboundAction;DefaultOutboundAction=[string]$p.DefaultOutboundAction;EffectiveDefaultInboundAction=[string]$effective.DefaultInboundAction;EffectiveDefaultOutboundAction=[string]$effective.DefaultOutboundAction}
 })
 $a=Get-OriginalSignatures 'ActiveStore' $originalAllows
 $p=Get-OriginalSignatures 'PersistentStore' $persistentAllows
 $disable=@(foreach($r in $persistentAllows){
   [pscustomobject]@{Name=$r.Name;DisplayName=$r.DisplayName;Direction=[string]$r.Direction;Profile=[string]$r.Profile;ActiveStore=$a[$r.Name];PersistentStore=$p[$r.Name]}
 })
 $summary=[ordered]@{
  Computer=$env:COMPUTERNAME;Owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
  ScriptHash=(Get-FileHash -LiteralPath $script:SourceFile).Hash;Core=$identity;RollbackSeconds=$RollbackSeconds
  Profiles=$profiles;Disable=$disable
  ExistingBlocks=@($activeRules|Where-Object{[string]$_.Enabled -eq 'True' -and [string]$_.Action -eq 'Block'}|Sort-Object Name|ForEach-Object{$_.Name})
 }
 [pscustomobject]@{Digest=Get-GuardHash $summary;Summary=$summary;PersistentAllows=$persistentAllows}
}
function Get-RulePlans([string]$CorePath){
    $svchost=Join-Path $env:SystemRoot 'System32\svchost.exe'
    @(
        @{Key='Core-Out';Direction='Outbound';Program=$CorePath;Protocol='Any'},
        @{Key='Tun-Out';Direction='Outbound';InterfaceAlias=$TunAlias;Protocol='Any'},
        @{Key='Tun-In';Direction='Inbound';InterfaceAlias=$TunAlias;Protocol='Any'},
        @{Key='DHCP4-Out';Direction='Outbound';Program=$svchost;Service='Dhcp';Protocol='UDP';LocalPort=68;RemotePort=67},
        @{Key='DHCP4-In';Direction='Inbound';Program=$svchost;Service='Dhcp';Protocol='UDP';LocalPort=68;RemotePort=67},
        @{Key='DHCP6-Out';Direction='Outbound';Program=$svchost;Service='Dhcp';Protocol='UDP';LocalPort=546;RemotePort=547},
        @{Key='DHCP6-In';Direction='Inbound';Program=$svchost;Service='Dhcp';Protocol='UDP';LocalPort=546;RemotePort=547},
        # Windows Firewall rejects explicit special IPv6 addresses such as ::,
        # ::1 and ff02::2. Loopback uses Windows' built-in local handling. NDP
        # exceptions are restricted to System and the exact ICMPv6 message types.
        @{Key='IPv6-RS-Out';Direction='Outbound';Program='System';Protocol='ICMPv6';IcmpType=133},
        @{Key='IPv6-RA-In';Direction='Inbound';Program='System';Protocol='ICMPv6';IcmpType=134;RemoteAddress='fe80::/10'},
        @{Key='IPv6-ND-Out';Direction='Outbound';Program='System';Protocol='ICMPv6';IcmpType=@(135,136)},
        @{Key='IPv6-ND-In';Direction='Inbound';Program='System';Protocol='ICMPv6';IcmpType=@(135,136)},
        @{Key='IPv6-PTB-In';Direction='Inbound';Program='System';Protocol='ICMPv6';IcmpType=2}
    )
}
function Assert-GuardEffective {
    $profiles=@(Get-NetFirewallProfile -PolicyStore ActiveStore)
    Assert-Three $profiles
    if(@($profiles | Where-Object { [string]$_.Enabled -ne 'True' -or [string]$_.DefaultOutboundAction -ne 'Block' -or [string]$_.DefaultInboundAction -ne 'Block' -or [string]$_.AllowLocalFirewallRules -ne 'True' }).Count) { throw 'Effective firewall profiles are not enabled with local rules and inbound/outbound defaults Block.' }
    foreach($profileRecord in $profiles) { if(@($profileRecord.DisabledInterfaceAliases | Where-Object {$_ -and $_ -ne 'NotConfigured'}).Count) { throw 'An interface is excluded from Windows Firewall.' } }
    $rules=@(Get-NetFirewallRule -PolicyStore ActiveStore -TracePolicyStore)
    $unexpected=@($rules | Where-Object { [string]$_.Enabled -eq 'True' -and [string]$_.Action -eq 'Allow' -and $_.Name -notin @($script:GuardState.GuardRuleNames) })
    if($unexpected.Count) { throw "Found $($unexpected.Count) enabled Allow rules outside this deployment. Commit refused." }
    foreach($name in @($script:GuardState.GuardRuleNames)) {
        $found=@($rules | Where-Object {$_.Name -eq $name -and [string]$_.Enabled -eq 'True' -and [string]$_.Action -eq 'Allow'})
        if($found.Count -ne 1) { throw "Guard rule missing or altered: $name" }
        $expectedSignature=@($script:GuardState.GuardRuleSignatures | Where-Object Name -eq $name)
        if($expectedSignature.Count -ne 1 -or (Get-GuardRuleSignature $found[0]) -ne $expectedSignature[0].Signature) { throw "Guard rule filters have changed: $name" }
    }
    $persistent=@(Get-NetFirewallProfile -PolicyStore PersistentStore)
    Assert-Three $persistent
    if(@($persistent|Where-Object{[string]$_.Enabled -ne 'True' -or [string]$_.DefaultOutboundAction -ne 'Block'}).Count){throw 'Persistent protection mismatch.'}
    $allowed=@(Get-NetFirewallRule -PolicyStore PersistentStore|Where-Object{[string]$_.Enabled -eq 'True' -and [string]$_.Action -eq 'Allow'})
    if($allowed.Count -ne 12 -or @($script:GuardState.GuardRuleSignatures).Count -ne 12){throw 'Expected exactly twelve signed rules.'}
    foreach($entry in $script:GuardState.GuardRuleSignatures){
        $match=@($allowed|Where-Object Name -eq $entry.Name)
        if($match.Count -ne 1 -or (Get-GuardRuleSignature $match[0]) -cne $entry.Signature){throw 'Persistent signature mismatch.'}
    }
    foreach($name in @($script:GuardState.OriginalBlockRuleNames)) {
        if(-not @($rules | Where-Object {$_.Name -eq $name -and [string]$_.Enabled -eq 'True' -and [string]$_.Action -eq 'Block'}).Count) { throw "An original blocking rule is no longer effective: $name" }
    }
}

function Restore-Guard {
    if($Automatic -and $script:GuardState.Status -eq 'Committed') {
        [pscustomobject]@{Status='Automatic rollback skipped: committed';SessionId=$script:GuardState.SessionId} | ConvertTo-Json
        return
    }
    if($script:GuardState.Status -eq 'Restored') {
        [pscustomobject]@{Status='Already restored';SessionId=$script:GuardState.SessionId} | ConvertTo-Json
        return
    }
    $script:GuardState.Status='Restoring'
    $null=Save-GuardStateBestEffort
    $results=New-Object Collections.Generic.List[object]
    # Restore defaults first so a partial recovery does not leave the machine stranded.
    foreach($profileRecord in $script:GuardState.OriginalProfiles) {
        try {
            $current=Get-NetFirewallProfile -PolicyStore PersistentStore -Name $profileRecord.Name
            if([string]$current.DefaultOutboundAction -eq [string]$profileRecord.DefaultOutboundAction) {
                $results.Add([pscustomobject]@{Item=$profileRecord.Name;Status='Restored';Method='Already at original persistent value'})
                continue
            }
            if($profileRecord.DefaultOutboundAction -eq 'NotConfigured' -and [string]$current.DefaultOutboundAction -eq [string]$profileRecord.EffectiveDefaultOutboundAction) {
                $results.Add([pscustomobject]@{Item=$profileRecord.Name;Status='Restored';Method='Already at original effective value'})
                continue
            }
            if([string]$current.DefaultOutboundAction -ne 'Block') {
                throw 'Default outbound action was changed independently; refusing to overwrite it.'
            }
            $method='Exact persistent value'
            try { Set-NetFirewallProfile -PolicyStore PersistentStore -Name $profileRecord.Name -DefaultOutboundAction $profileRecord.DefaultOutboundAction }
            catch {
                if($profileRecord.DefaultOutboundAction -ne 'NotConfigured') { throw }
                Set-NetFirewallProfile -PolicyStore PersistentStore -Name $profileRecord.Name -DefaultOutboundAction $profileRecord.EffectiveDefaultOutboundAction
                $method='Equivalent effective value (provider rejected NotConfigured)'
            }
            $results.Add([pscustomobject]@{Item=$profileRecord.Name;Status='Restored';Method=$method})
        } catch { $results.Add([pscustomobject]@{Item=$profileRecord.Name;Status='Error';Error=$_.Exception.Message}) }
    }
    try {
        $review=Get-OriginalReadback 'PersistentStore' $script:GuardState.OriginalAllowRules
        $eligible=@($review.Matched|Where-Object{[string]$_.Enabled -eq 'False'})
        if($eligible.Count){$eligible|Enable-NetFirewallRule|Out-Null}
        if($review.Errors){throw 'Original rule missing or changed. Only unambiguous signature matches were eligible.'}
        $results.Add([pscustomobject]@{Item='Original Allow rule enablement';Status='Restored';Count=$eligible.Count})
    }catch{$results.Add([pscustomobject]@{Item='Original Allow rule enablement';Status='Error';Error=$_.Exception.Message})}
    foreach($name in @($script:GuardState.GuardRuleNames)) {
        try {
            $managedRule=Get-NetFirewallRule -PolicyStore PersistentStore | Where-Object Name -eq $name
            if($managedRule) {
                if(@($managedRule).Count -ne 1 -or $managedRule.Group -ne $GroupName -or [string]$managedRule.Action -ne 'Allow') { throw 'Saved rule was replaced or changed; refusing to delete it.' }
                $signed=@($script:GuardState.GuardRuleSignatures | Where-Object Name -eq $name)
                if($signed.Count -ne 1 -or (Get-GuardRuleSignature $managedRule) -cne $signed[0].Signature){throw 'Managed signature missing or changed. Review manually.'}
                $managedRule | Remove-NetFirewallRule | Out-Null
            }
        }
        catch { $results.Add([pscustomobject]@{Item=$name;Status='Error';Error=$_.Exception.Message}) }
    }
    try {
        foreach($store in 'PersistentStore','ActiveStore'){
            $review=Get-OriginalReadback $store $script:GuardState.OriginalAllowRules -RequireEnabled
            if($review.Errors -or @($review.All|Where-Object{$_.Name -in $script:GuardState.GuardRuleNames}).Count){throw 'Rule recovery incomplete.'}
        }
        foreach($p in $script:GuardState.OriginalProfiles){
            $effective=Get-NetFirewallProfile -PolicyStore ActiveStore -Name $p.Name
            if([string]$effective.DefaultOutboundAction -ne $p.EffectiveDefaultOutboundAction){throw 'Effective outbound recovery incomplete.'}
        }
    }catch{$results.Add([pscustomobject]@{Item='Readback';Status='Error';Error=$_.Exception.Message})}
    $script:GuardState.RestoreResults=@($results.ToArray())
    $script:GuardState.Status=if(@($results | Where-Object Status -eq 'Error').Count){'RestoreNeedsAttention'}else{'Restored'}
    $stateSaved=Save-GuardStateBestEffort
    if($script:GuardState.Status -eq 'Restored' -and $stateSaved) {
        Get-ScheduledTask -TaskPath '\' -TaskName $script:GuardState.RollbackTask -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$false
    }
    Show-GuardState
    if(-not $stateSaved) { throw 'Firewall restore ran, but writing its final state failed. Inspect current firewall state before retrying.' }
    if($script:GuardState.Status -ne 'Restored') { throw 'Restore needs attention. Inspect the protected state file and emergency .wfw backup.' }
}


function Show-GuardState {
 $script:GuardState | Select-Object Status,SessionId,RollbackAtUTC,LastOperation,BackupSHA256
}
function Assert-CommitReady {
 if(!$ValidationPassed -or $script:GuardState.Status -cne 'PendingValidation'){throw 'Require pending session and explicit completed validation.'}
 if([DateTimeOffset]::UtcNow -ge [DateTimeOffset]::Parse($script:GuardState.RollbackAtUTC).AddSeconds(-15)){throw 'Too close to rollback or expired. Let rollback finish.'}
 if((Get-FileHash -LiteralPath $script:GuardState.EmergencyBackup).Hash -cne $script:GuardState.BackupSHA256){throw 'Backup mismatch.'}
 $core=Get-CoreIdentity
 if(!$script:GuardState.TunGuid -or $core.TunGuid -ine $script:GuardState.TunGuid){throw 'TUN identity changed.'}
 if($core.Path -ine $script:GuardState.CorePath -or $core.SHA256 -cne $script:GuardState.CoreSHA256){throw 'Core path or binary changed.'}
}
function Assert-RollbackArmed([string]$TaskName,[datetime]$Deadline,[string]$Program,[string]$Arguments) {
 $task=Get-ScheduledTask -TaskPath '\' -TaskName $TaskName
 $next=(Get-ScheduledTaskInfo -TaskPath '\' -TaskName $TaskName).NextRunTime
 if($task.State -ne 'Ready' -or @($task.Actions).Count -ne 1 -or $task.Actions[0].Execute -ine $Program -or
    $task.Actions[0].Arguments -cne $Arguments -or $task.Principal.UserId -notin 'SYSTEM','S-1-5-18','NT AUTHORITY\SYSTEM' -or
    !$next -or [math]::Abs(($next.ToUniversalTime()-$Deadline).TotalSeconds) -gt 2 -or
    [datetime]::UtcNow.AddSeconds(45) -ge $Deadline){throw 'Rollback task is not armed for the reviewed deadline.'}
}
function Assert-ReviewedPlan($Plan) {
 if(!$RecoveryReady -or $ExpectedPlanDigest -cnotmatch '^[0-9A-F]{64}$' -or $ExpectedPlanDigest -cne $Plan.Digest){throw 'Require local recovery, explicit approval and an unchanged reviewed digest.'}
}
if($PSVersionTable.PSEdition -ne 'Desktop' -or ![Environment]::Is64BitProcess){throw 'Use native x64 Windows PowerShell 5.1.'}
if($Automatic -and $Mode -ne 'Restore'){throw 'Automatic is reserved for the rollback task.'}
if($Mode -eq 'Status'){
 $script:GuardState=Get-Content -LiteralPath $StatePath -Raw -Encoding UTF8|ConvertFrom-Json
 Show-GuardState
 return
}
Assert-Administrator
$oldModulePath=$env:PSModulePath
try {
$env:PSModulePath=Join-Path $PSHOME 'Modules'
if([Environment]::GetFolderPath('CommonApplicationData') -ine 'C:\ProgramData'){throw 'Unsupported ProgramData location.'}
Assert-SafeItem 'C:\' $true -Ancestor
Assert-SafeItem 'C:\ProgramData' $true -Ancestor
if($Mode -in 'Plan','Apply'){
 $plan=Get-Plan
 if($Mode -eq 'Plan'){
  [pscustomobject]@{PlanDigest=$plan.Digest;CorePath=$plan.Summary.Core.Path;CoreSHA256=$plan.Summary.Core.SHA256;TunGuid=$plan.Summary.Core.TunGuid;RollbackSeconds=$RollbackSeconds;AllowToDisable=$plan.Summary.Disable.Count;Disable=$plan.Summary.Disable;Profiles=$plan.Summary.Profiles;NewRules=@(Get-RulePlans $plan.Summary.Core.Path)}
  return
 }
 Assert-ReviewedPlan $plan
 $initialHealth=Test-ProxyHealth
 $plan=Get-Plan
 Assert-ReviewedPlan $plan
 New-GuardDirectory $GuardRoot $dirSd
 New-GuardFile (Join-Path $GuardRoot 'operation.lock') ([byte[]]@())
}else{
 if($ExpectedSession -cnotmatch '^[0-9a-f]{32}$'){throw 'Require the exact session ID.'}
 Assert-SafeItem $GuardRoot $true
 foreach($file in 'operation.lock','state.json','network-kill-switch.ps1'){Assert-SafeItem (Join-Path $GuardRoot $file) $false}
 if((Get-FileHash -LiteralPath $ProtectedScript).Hash -cne (Get-FileHash -LiteralPath $script:SourceFile).Hash){throw 'Use the matching protected recovery script.'}
 if($Automatic){
  if([Security.Principal.WindowsIdentity]::GetCurrent().User.Value -ne 'S-1-5-18'){throw 'Scheduled task only.'}
  # Challenge the actual scheduled action before modifying any firewall rule.
  Read-GuardState
  if($script:GuardState.Status -eq 'Prepared'){
   if([DateTimeOffset]::UtcNow.AddSeconds(30) -lt [DateTimeOffset]::Parse($script:GuardState.RollbackAtUTC)){
    New-GuardFile (Join-Path $GuardRoot ($ExpectedSession+'.ready')) ([Text.Encoding]::UTF8.GetBytes($ExpectedSession))
   }
   return
  }
 }
}
Enter-GuardLock
try {
 if($Mode -in 'Commit','Restore'){
  Read-GuardState
  if($Automatic -and $script:GuardState.Status -eq 'Committed'){return}
  foreach($child in 'TraySwitch','fence-state.json'){
   if($null -ne (Get-ItemAttributes (Join-Path $GuardRoot $child))){throw 'Tray or fence exists. Use coordinated recovery.'}
  }
  if($Mode -eq 'Restore'){Restore-Guard;return}
  Assert-CommitReady
  Assert-GuardEffective
  $script:GuardState.CommitHealth=Test-ProxyHealth
  Assert-CommitReady
  $script:GuardState.Status='Committed'
  $script:GuardState.LastOperation='ValidationConfirmedByOperator'
  Save-GuardState
  Get-ScheduledTask -TaskPath '\' -TaskName $script:GuardState.RollbackTask | Unregister-ScheduledTask -Confirm:$false
  Show-GuardState
  return
 }
 if(@(Get-ChildItem -LiteralPath $GuardRoot -Force|Where-Object Name -ne 'operation.lock').Count){throw 'Unexpected existing deployment.'}
 $CorePath=$plan.Summary.Core.Path
 $profiles=$plan.Summary.Profiles
 $persistentAllows=$plan.PersistentAllows
 $originalAllows=$persistentAllows
 $sessionId=[guid]::NewGuid().ToString('N')
 $sessionDir=Join-Path $GuardRoot $sessionId
 New-GuardDirectory $sessionDir 'O:BAG:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)'
 $firewallBackup=Join-Path $sessionDir 'firewall-before.wfw'
 $null=& "$env:SystemRoot\System32\netsh.exe" advfirewall export $firewallBackup
 if($LASTEXITCODE -ne 0 -or (Get-Item -LiteralPath $firewallBackup).Length -lt 1){throw 'Emergency export failed.'}
 $backupHash=(Get-FileHash -LiteralPath $firewallBackup).Hash
 $rulePlans=Get-RulePlans $CorePath
    $rollbackAt=[DateTime]::UtcNow.AddSeconds($RollbackSeconds)
    $taskName='CodexNetworkGuardRollback-'+$sessionId
    $script:GuardState=[pscustomobject]@{
        Version=1;SessionId=$sessionId;Status='Prepared';CreatedUTC=[DateTime]::UtcNow.ToString('o');UpdatedUTC='';RollbackAtUTC=$rollbackAt.ToString('o');RollbackTask=$taskName
        CorePath=$CorePath;TunAlias=$TunAlias;TunGuid=$plan.Summary.Core.TunGuid;EmergencyBackup=$firewallBackup;OriginalProfiles=@($profiles)
        OriginalAllowRules=$plan.Summary.Disable
        OriginalBlockRuleNames=$plan.Summary.ExistingBlocks;BackupSHA256=$backupHash;CoreSHA256=$plan.Summary.Core.SHA256
        GuardRuleNames=@($rulePlans | ForEach-Object {'CodexNetworkGuard-'+$sessionId+'-'+$_.Key})
        GuardRuleSignatures=@()
        InitialHealth=$initialHealth;ApplyHealth=$null;CommitHealth=$null;RestoreResults=@();Failure=$null;LastOperation='Prepared'
    }

 New-GuardFile $ProtectedScript ([IO.File]::ReadAllBytes($script:SourceFile))
 if((Get-FileHash -LiteralPath $ProtectedScript).Hash -cne $plan.Summary.ScriptHash){throw 'Recovery script identity changed.'}
 Save-GuardState
    $taskExe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $taskArgs='-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "'+$ProtectedScript+'" -Mode Restore -ExpectedSession "'+$sessionId+'" -Automatic'
    $action=New-ScheduledTaskAction -Execute $taskExe -Argument $taskArgs
    $trigger=New-ScheduledTaskTrigger -Once -At $rollbackAt.ToLocalTime()
    $principal=New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings=New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 15) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings | Out-Null

 $task=Get-ScheduledTask -TaskPath '\' -TaskName $taskName
 if($task.State -ne 'Ready' -or @($task.Actions).Count -ne 1 -or $task.Actions[0].Arguments -cne $taskArgs){throw 'Rollback task registration failed.'}
 $next=(Get-ScheduledTaskInfo -TaskPath '\' -TaskName $taskName).NextRunTime
 if([math]::Abs(($next.ToUniversalTime()-$rollbackAt).TotalSeconds) -gt 2){throw 'Rollback time mismatch.'}
 Start-ScheduledTask -TaskPath '\' -TaskName $taskName
 $proof=Join-Path $GuardRoot ($sessionId+'.ready')
 $stop=[datetime]::UtcNow.AddSeconds(40)
 do{
  Start-Sleep -Milliseconds 400
  $verified=([IO.File]::Exists($proof) -and [IO.File]::ReadAllText($proof) -ceq $sessionId -and
   (Get-ScheduledTask -TaskPath '\' -TaskName $taskName).State -eq 'Ready' -and
   (Get-ScheduledTaskInfo -TaskPath '\' -TaskName $taskName).LastTaskResult -eq 0)
 }until($verified -or [datetime]::UtcNow -ge $stop)
 if(!$verified -or [datetime]::UtcNow.AddSeconds(45) -ge $rollbackAt){throw 'SYSTEM rehearsal failed or insufficient time left. No firewall edits started.'}
    try {
        $script:GuardState.Status='Deploying';Save-GuardState
        Assert-RollbackArmed $taskName $rollbackAt $taskExe $taskArgs
        foreach($rulePlan in $rulePlans) {
            $script:GuardState.LastOperation='CreateRule:'+$rulePlan.Key
            $ruleParameters=@{PolicyStore='PersistentStore';Name=('CodexNetworkGuard-'+$sessionId+'-'+$rulePlan.Key);DisplayName=('Codex Network Guard '+$rulePlan.Key);Group=$GroupName;Enabled='True';Action='Allow';Profile='Any'}
            foreach($key in $rulePlan.Keys) { if($key -ne 'Key') { $ruleParameters[$key]=$rulePlan[$key] } }
            New-NetFirewallRule @ruleParameters | Out-Null
            $createdRule=Get-NetFirewallRule -PolicyStore ActiveStore -Name $ruleParameters.Name
            if(@($createdRule).Count -ne 1){throw 'Cannot identify new rule uniquely.'}
            $script:GuardState.GuardRuleSignatures+=@([pscustomobject]@{Name=$ruleParameters.Name;Signature=(Get-GuardRuleSignature $createdRule)})
            Save-GuardState
        }
        $review=Get-OriginalReadback 'PersistentStore' $script:GuardState.OriginalAllowRules -RequireEnabled
        if($review.Errors){throw 'Original allow rules changed after review.'}
        $persistentAllows=$review.Matched
        Assert-RollbackArmed $taskName $rollbackAt $taskExe $taskArgs
        $script:GuardState.LastOperation='DisableOriginalAllowRules'
        if($persistentAllows.Count) {
            $persistentAllows | Disable-NetFirewallRule | Out-Null
        }
        $script:GuardState.LastOperation='SetDefaultOutboundBlock'
        Set-NetFirewallProfile -PolicyStore PersistentStore -Name Domain,Private,Public -DefaultOutboundAction Block
        $script:GuardState.LastOperation='VerifyEffectivePolicy'
        Assert-GuardEffective
        $script:GuardState.LastOperation='CheckProxyHealth'
        $script:GuardState.ApplyHealth=Test-ProxyHealth
        $script:GuardState.Status='PendingValidation';$script:GuardState.LastOperation='AwaitingValidation';Save-GuardState
        if([datetime]::UtcNow.AddSeconds(30) -ge $rollbackAt){throw 'Too little validation time.'}
        Show-GuardState
    } catch {
        $failure='['+$script:GuardState.LastOperation+'] '+$_.Exception.Message
        $script:GuardState.Failure=$failure;$null=Save-GuardStateBestEffort
        try { Restore-Guard } catch { Write-Warning "Immediate restore needs attention: $($_.Exception.Message)" }
        throw "Guard deployment failed: $failure"
    }
} finally {
    if($null -ne $script:LockHandle) { $script:LockHandle.Dispose() }
}

} finally { $env:PSModulePath=$oldModulePath }
