#requires -Version 5.1
[CmdletBinding()]
param(
 [Parameter(Mandatory)][string]$ExtractedV1,
 [Parameter(Mandatory)][string]$ExtractedV2,
 [ValidateSet('Status','InstallV1','PreviewFence','InitFence','UpgradeV2','Verify')][string]$Stage='Status',
 [switch]$Execute,[string]$ExpectedStageDigest,[string]$ExpectedPlanDigest
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
function Require($condition,[string]$code){if(!$condition){throw $code}}
function Digest([string]$file){(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash}
function Check-SourceVersion($record,[bool]$v2,[bool]$current){
 # Already verified the installed bytes against this record. Compare the
 # complete tuple with known sources before offering any migration.
 if(!$v2){
  Require ($record.exeHash -ceq 'A01905B4AE9870ABEB848E60A9F8E787337E0BC4AF8AE98FE2A1EF4272A0D20E' -and
           $record.workerHash -ceq 'A51E6C37ADE9C3E0EDC3FD81A9BA5FF171EFB38C491346A9AC8CA77F5161C472') 'UnknownLegacyPayloadReviewRequired'
 }elseif(!$current){
  $rc1 = $record.exeHash -ceq '073145E4FD16BD8D26B72BCDE6422BCDEA09FD6E6EDE516647EDFD9FB6A55B26' -and
           $record.workerHash -ceq '91E118E3D545C96E042B6ED8161F98F2E6C1443FDBD44A13F4DDC8EFDE621BD0' -and
           $record.managerHash -ceq '583370396F32F3C5D6E84DDFC8F99259F2C94E20D2075F26489399A938CA1FC2'
  $rc2To4 = $record.exeHash -ceq 'B56D1CEBA9B84D3F8AD31EC6548336FE956E01B9E9266E3AA234B0B04C006AA2' -and
           $record.workerHash -ceq '4565C8A5B1B6650D2DA631F355652968EA006AAFDFEE86E25D0543660BD50B6E' -and
           $record.managerHash -ceq 'D03C9D13E3D3D00B19E1E58849ACCA6C263C611E78CB43FAA8A8D56BFF24CED7'
  Require ($rc1 -or $rc2To4) 'UnknownV2PayloadReviewRequired'
 }
}
function Next-Step([bool]$tray,[bool]$v2,[bool]$fenced,[bool]$current){
 if(!$tray){Require (!$v2 -and !$fenced -and !$current) 'OrphanedState';return 'InstallV1'}
 if(!$fenced){Require (!$v2 -and !$current) 'MissingRequiredFence';return 'PreviewFence'}
 if($current){Require $v2 'MixedVersion';return 'Verify'}
 return 'UpgradeV2'
}
function Check-Intent($requested,$next,[bool]$admin,[bool]$write,$expected,$actual){
 $mutation=$requested -in 'InstallV1','UpgradeV2','InitFence'
 Require ($mutation -eq $write) 'UseExecuteOnlyForAnApprovedWrite'
 if($requested -eq 'Status'){return}
 if($requested -eq 'InitFence'){Require ($next -eq 'PreviewFence' -and $admin) 'NeedUnfencedV1AndElevatedOwner'}
 else{Require ($requested -eq $next) 'StageDoesNotMatchCurrentState'}
 if($requested -in 'InstallV1','UpgradeV2'){Require (!$admin) 'LaunchInstallerFromOrdinaryOwnerDesktop'}
 else{Require $admin 'OpenElevatedOwnerPowerShell'}
 if($mutation){Require ($expected -cmatch '^[A-F0-9]{64}$' -and $expected -ceq $actual) 'MissingOrChangedReviewedDigest'}
}
function Check-Profile($profiles,$effective){
 Require (@($profiles).Count -eq 3 -and ((@($profiles.Name)|Sort-Object) -join ',') -eq 'Domain,Private,Public') 'MissingFirewallProfile'
 foreach($p in $profiles){
  Require ([string]$p.Enabled -eq 'True' -and [string]$p.DefaultOutboundAction -eq 'Block') 'NeedAllProfilesBlock'
  if($effective){
   Require ([string]$p.DefaultInboundAction -eq 'Block' -and [string]$p.AllowLocalFirewallRules -eq 'True' -and @($p.DisabledInterfaceAliases|Where-Object{$_ -and $_ -ne 'NotConfigured'}).Count -eq 0) 'CheckInboundOrPolicyExclusions'
  }
 }
}
function Assert-Receipt($receipt,$owner,$since){
 Require ($receipt.success -is [bool] -and $receipt.success -and $receipt.phase -ceq 'complete' -and $receipt.ownerSid -ceq $owner) 'MissingSuccessReceipt'
 Require ([DateTimeOffset]::Parse($receipt.finishedUtc).UtcDateTime -ge $since) 'OldReceipt'
}
function Check-Plan($catalog,$plan){
 Require ($catalog.Complete -and $plan.Complete -and @($plan.Rows).Count -gt 0 -and $plan.Digest -cmatch '^[A-F0-9]{64}$') 'IncompleteOrEmptyPlan'
}
function Check-AdminState {
 # Task checks use the exact candidate installer functions, including action,
 # source, schedule and ACL validation. No installer entry point is invoked.
 Assert-SafeItem 'C:\' $true -Ancestor
 Assert-SafeItem 'C:\ProgramData' $true -Ancestor
 $scheduler=New-Object -ComObject Schedule.Service
 $scheduler.Connect()
 $taskFolder=$scheduler.GetFolder('\')
 Require ($null -eq (Get-ExistingTask $baseline.RollbackTask)) 'ReviewRemainingRollbackTask'
 foreach($kind in 'Apply','Refresh','Expiry'){
  $task=Get-ExistingTask ('CodexGuardTray-'+$kind)
  if(!$hasTray){Require ($null -eq $task) 'OrphanedTask';continue}
  Require ($null -ne $task -and $task.State -eq 3) 'TaskMissingDisabledOrBusy'
  Assert-Task $task $kind
 }
 $fence=$null
 if($hasFence){$fence=Read-FmState $baseline.SessionId}
 $audit=Get-FmBaselineAudit $baseline $fence
 Require $audit.Complete 'BaselineSignaturesNotVerified'
 if(!$hasFence){$null=New-FmTunAnchor $baseline}
 foreach($store in 'ActiveStore','PersistentStore'){
  Check-Profile @(Get-NetFirewallProfile -PolicyStore $store) ($store -eq 'ActiveStore')
  $rules=@(Get-NetFirewallRule -PolicyStore $store)
  $allowed=@($rules|Where-Object{[string]$_.Enabled -eq 'True' -and [string]$_.Direction -eq 'Outbound' -and [string]$_.Action -eq 'Allow'})
  Require ($allowed.Count -eq 6 -and @($allowed|Where-Object{$_.Name -cnotin $baseline.GuardRuleNames}).Count -eq 0) 'UnexpectedAllowSet'
  if(!$hasFence){Require (@($rules|Where-Object{$_.Group -eq $FM_Group}).Count -eq 0) 'OrphanedFenceRules'}
 }
 $count=0
 if($hasFence){
  $fa=Get-FmFenceAudit $fence $true
  $coverage=Get-FmCoverage $fence
  Require ($fa.Healthy -and $fa.RuleCount -gt 0 -and $coverage.Complete -and $coverage.Uncovered -eq 0) 'ReviewFenceAndCoverage'
  $count=$fa.RuleCount
 }
 if($hasTray){
  $status=Read-ProtectedJson (Join-Path $appDir 'status.json')
  Require ($status.mode -ceq 'protected' -and $status.desiredMode -ceq 'protected' -and $status.effectiveOutbound -ceq 'Block' -and $null -ne $status.extraAllowCount -and $status.extraAllowCount -eq 0) 'ReviewTraySnapshot'
  Assert-Receipt (Read-ProtectedJson $receiptPath) $OwnerSid ([datetime]::MinValue)
  if($isV2){
   Require ($status.version -eq 2 -and $status.fenceRuleCount -eq $count -and $null -ne $status.uncoveredAppCount -and $status.uncoveredAppCount -eq 0) 'ReviewV2Snapshot'
  }
  $script:snapshotTime=[DateTimeOffset]::Parse($status.checkedUtc).UtcDateTime.ToString('o')
 }
 return $count
}

Require ($PSVersionTable.PSEdition -eq 'Desktop' -and [Environment]::Is64BitProcess) 'UseNativeWindowsPowerShell51'
Require ([Environment]::GetFolderPath('CommonApplicationData') -ieq 'C:\ProgramData') 'DifferentProgramDataRequiresReview'
Require (($Stage -in 'InstallV1','UpgradeV2','InitFence') -eq [bool]$Execute) 'UseExecuteOnlyForAnApprovedWrite'
$one=(Get-Item -LiteralPath $ExtractedV1 -Force).FullName
$two=(Get-Item -LiteralPath $ExtractedV2 -Force).FullName
$null=& (Join-Path $PSScriptRoot 'Test-Package.ps1') -ExtractedV1 $one -ExtractedV2 $two
$legacy=Join-Path $one 'outputs\GuardTraySetup.exe'
$upgrade=Join-Path $two 'outputs\GuardTraySetup-v2.exe'
$manager=Join-Path $two 'tray-app\FenceManager.ps1'
$native=Join-Path $two 'outputs\GuardTray.exe'
$nativeArgs=@{NativeAssemblyPath=$native;NativeAssemblyHash=(Digest $native)}
# Dot-sourcing imports the manager's own Execute and ExpectedPlanDigest parameters.
$stageWrite=[bool]$Execute
$reviewedPlan=$ExpectedPlanDigest
. $manager -DefinitionsOnly @nativeArgs
$elevated=Test-FmAdmin
$OwnerSid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$adminSid='S-1-5-32-544';$systemSid='S-1-5-18'
$installerSid='S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464'
$product='CodexNetworkGuard.TraySwitch'
$appDir=Join-Path $FM_Root 'TraySwitch'
$workerPath=Join-Path $appDir 'GuardSwitch.ps1'
$psExe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$receiptPath=Join-Path $appDir 'install-result.json'
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $two 'tray-app\Install.ps1'),[ref]$tokens,[ref]$errors)
Require (!$errors) 'CannotReadInstallerChecks'
foreach($name in 'Get-ItemAttributes','Assert-SafeItem','Read-ProtectedJson','Get-ExistingTask','Get-TaskArguments','Get-TaskSource','Assert-Task'){
 $fn=@($ast.EndBlock.Statements|Where-Object{$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
 Require ($fn.Count -eq 1) 'InstallerChecksChanged'
 . ([scriptblock]::Create($fn[0].Extent.Text))
}
Assert-SafeItem $FM_Root $true
$statePath=Join-Path $FM_Root 'state.json'
$baseline=Read-ProtectedJson $statePath
Require ($baseline.Version -eq 1 -and $baseline.Status -ceq 'Committed' -and $baseline.SessionId -cmatch '^[a-f0-9]{32}$' -and $baseline.RollbackTask -ceq ('CodexNetworkGuardRollback-'+$baseline.SessionId) -and @($baseline.GuardRuleNames).Count -eq 12 -and @($baseline.GuardRuleSignatures).Count -eq 12) 'NeedCommittedLocalBaseline'
Assert-SafeItem (Join-Path $FM_Root 'operation.lock') $false
$hasTray=$null -ne (Get-ItemAttributes $appDir)
$hasFence=$null -ne (Get-ItemAttributes $FM_StatePath)
$isV2=$false;$current=$false;$snapshotTime=$null;$ruleCount=$null
$binding=@($OwnerSid,(Digest $statePath),(Digest $legacy),(Digest $upgrade))
if($hasFence){Assert-SafeItem $FM_StatePath $false;$binding+=Digest $FM_StatePath}
if($hasTray){
 Assert-SafeItem $appDir $true
 foreach($marker in 'upgrade-in-progress.json','upgrade.json'){
  Require ($null -eq (Get-ItemAttributes (Join-Path $appDir $marker))) 'ReviewUnfinishedUpgrade'
 }
 $manifestPath=Join-Path $appDir 'install.json'
 $controlPath=Join-Path $appDir 'control.json'
 $manifest=Read-ProtectedJson $manifestPath
 $control=Read-ProtectedJson $controlPath
 Require ($manifest.format -eq 1 -and $manifest.product -ceq $product -and $manifest.ownerSid -ceq $OwnerSid -and $manifest.guardSession -ceq $baseline.SessionId -and $manifest.installId -cmatch '^[a-f0-9]{32}$') 'WrongInstallationOrOwner'
 Require ($control.guardSession -ceq $baseline.SessionId -and $control.mode -ceq 'protected' -and $control.pending -is [bool] -and !$control.pending -and $null -eq $control.untilUtc) 'ReturnToProtectedAndCheckControl'
 $isV2=$null -ne $manifest.PSObject.Properties['payloadVersion']
 $checks=@(@{Name='GuardTray.exe';Hash=$manifest.exeHash;Target=$native},@{Name='GuardSwitch.ps1';Hash=$manifest.workerHash;Target=(Join-Path $two 'tray-app\GuardSwitch.ps1')})
 if($isV2){
  Require ($manifest.payloadVersion -eq 2 -and $control.version -eq 2) 'MixedV2State'
  $checks+=@{Name='FenceManager.ps1';Hash=$manifest.managerHash;Target=$manager}
 }else{
  Require ($control.version -eq 1 -and !$manifest.PSObject.Properties['managerHash'] -and $null -eq (Get-ItemAttributes (Join-Path $appDir 'FenceManager.ps1'))) 'MixedLegacyState'
 }
 $current=$isV2
 foreach($c in $checks){
  $file=Join-Path $appDir $c.Name
  Assert-SafeItem $file $false
  Require ((Digest $file) -ceq $c.Hash) 'InstalledHashMismatch'
  if($c.Hash -cne (Digest $c.Target)){$current=$false}
 }
 Check-SourceVersion $manifest $isV2 $current
 $binding+=@((Digest $manifestPath),(Digest $controlPath))
}
$next=Next-Step $hasTray $isV2 $hasFence $current
$stageHash=Get-FmHash (($binding+@($next)) -join '|')
$approved=$ExpectedStageDigest;$actual=$stageHash
if($Stage -eq 'InitFence'){$approved=$reviewedPlan;$actual=$reviewedPlan}
Check-Intent $Stage $next $elevated $stageWrite $approved $actual
if($elevated){$ruleCount=Check-AdminState}
if($Stage -in 'Status','Verify'){
 $visibleHash=$null
 if($elevated -and $next -in 'InstallV1','UpgradeV2'){$visibleHash=$stageHash}
 [pscustomobject]@{Next=$next;AdministrativeChecks=$elevated;StageDigest=$visibleHash;FenceRulesPerStore=$ruleCount;LastSnapshotUtc=$snapshotTime;SnapshotFreshness='NotVerified';NetworkTested=$false}
 return
}
if($Stage -in 'PreviewFence','InitFence'){
 $catalog=Get-FmCatalog
 $plan=Get-FmDesiredPlan (Get-FmPresets) $catalog
 Check-Plan $catalog $plan
 if($Stage -eq 'PreviewFence'){
  $plan.Summary | Format-List *
  $plan.Rows | Select-Object TargetId,Kind,Family,Value,Key | Format-List
  [pscustomobject]@{RuleCount=@($plan.Rows).Count;PlanDigest=$plan.Digest}
  return
 }
 Check-Intent $Stage $next $elevated $stageWrite $reviewedPlan $plan.Digest
 $result=& $manager -FenceOperation InitDefault -Execute -ExpectedPlanDigest $reviewedPlan @nativeArgs
 Require ($result.Success -and $result.RefreshVerified) 'ReconcileCommittedFenceBeforeRetry'
 [pscustomobject]@{Initialized=$true;Next='Run elevated Status again';NetworkTested=$false}
 return
}
$setup=if($Stage -eq 'InstallV1'){$legacy}else{$upgrade}
$since=[datetime]::UtcNow
# Wait only for the bootstrapper, never the desktop tray it launches.
$proc=Start-Process -FilePath $setup -WorkingDirectory (Split-Path $setup -Parent) -PassThru
$proc.WaitForExit()
Require ($proc.ExitCode -eq 0) 'InstallerStoppedInspectLocalReceipt'
Assert-Receipt (Read-ProtectedJson $receiptPath) $OwnerSid $since
[pscustomobject]@{InstallerCompleted=$true;Next='Run elevated Status again';NetworkTested=$false}
