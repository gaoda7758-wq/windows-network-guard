#requires -Version 5.1
[CmdletBinding()]
param([string]$OutputPath)
$ErrorActionPreference='Stop'
$WarningPreference='SilentlyContinue'
$ProgressPreference='SilentlyContinue'
$VerbosePreference='SilentlyContinue'
Set-StrictMode -Off

# Emit only known labels, bounded numeric observations and fixed guidance.
# Never include provider messages, paths, task arguments or configuration bodies.
function Read-Inventory {
    try {
        $data=& (Join-Path $PSScriptRoot 'Inspect-Guard.ps1') | ConvertFrom-Json
        if ($data.scope -ne 'inventory-only' -or $data.localDetails -ne $false) { throw 'Invalid inventory' }
        $data
    } catch { throw 'Cannot obtain inventory. Keep settings unchanged and follow references/inventory.md.' }
}
function Get-DirectoryNames($Dir) {
    $d=Get-Item -LiteralPath $Dir -Force
    if (!$d.PSIsContainer -or ($d.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Unknown directory'}
    @(Get-ChildItem -LiteralPath $Dir -Force | ForEach-Object {$_.Name})
}
function Get-Footprint {
    try {
        $base=[Environment]::GetFolderPath('CommonApplicationData')
        if ($base -ine 'C:\ProgramData') {return 'nonstandard'}
        $top=@(Get-DirectoryNames $base)
        $allTasks=@(Get-ScheduledTask -TaskPath '\')
        if (!$allTasks.Count) {throw 'No task visibility'}
        $tasks=@($allTasks | Where-Object {$_.TaskName -match '^Codex(GuardTray-|NetworkGuard)'})
        $counts=@(foreach ($store in 'ActiveStore','PersistentStore') {
            $rules=@(Get-NetFirewallRule -PolicyStore $store)
            if (!$rules.Count) {throw 'No rule visibility'}
            foreach ($rule in $rules) {
                if (!$rule.Name -or !$rule.PSObject.Properties['Group']) {throw 'Insufficient rule details'}
            }
            [pscustomobject]@{
                baseline=@($rules | Where-Object {$_.Group -eq 'CodexNetworkGuard' -or $_.Name -like 'CodexNetworkGuard-*'}).Count
                fence=@($rules | Where-Object Group -eq 'CodexNetworkGuard-Fence').Count
            }
        })
        $bothBase=$counts[0].baseline -gt 0 -and $counts[1].baseline -gt 0
        $anyBase=$counts[0].baseline -gt 0 -or $counts[1].baseline -gt 0
        $bothFence=$counts[0].fence -gt 0 -and $counts[1].fence -gt 0
        $anyFence=$counts[0].fence -gt 0 -or $counts[1].fence -gt 0
        if ($top -notcontains 'CodexNetworkGuard') {
            if ($tasks.Count -or $anyBase -or $anyFence) {return 'partial'}
            return 'new-candidate'
        }
        $dir=Join-Path $base 'CodexNetworkGuard'
        $files=@(Get-DirectoryNames $dir)
        if (!$bothBase -or $files -notcontains 'state.json') {return 'partial'}
        if ($files -notcontains 'TraySwitch') {
            if ($tasks.Count -or $anyFence -or $files -contains 'fence-state.json') {return 'partial'}
            return 'baseline-present'
        }
        $tray=@(Get-DirectoryNames (Join-Path $dir 'TraySwitch'))
        if ($tray -contains 'upgrade-in-progress.json') {return 'interrupted'}
        if ($tasks.Count -ne 3) {return 'partial'}
        foreach ($kind in 'Apply','Refresh','Expiry') {
            $match=@($tasks | Where-Object TaskName -eq "CodexGuardTray-$kind")
            if ($match.Count -ne 1 -or [string]$match[0].State -ne 'Ready') {return 'partial'}
        }
        foreach ($name in 'install.json','control.json','GuardTray.exe','GuardSwitch.ps1') {
            if ($tray -notcontains $name) {return 'partial'}
        }
        if (!$anyFence -and $files -notcontains 'fence-state.json' -and $tray -notcontains 'FenceManager.ps1') {return 'tray-present'}
        if (!$bothFence -or $files -notcontains 'fence-state.json') {return 'partial'}
        if ($tray -contains 'FenceManager.ps1') {return 'v2-possible'}
        return 'fence-present'
    } catch {return 'unknown'}
}
function App-Hints {
    $found=@()
    $miss=@()
    try {
        $names=@(Get-Process | ForEach-Object {$_.ProcessName})
        foreach ($name in 'chrome','msedge','msedgewebview2','Antigravity','Codex','ChatGPT','Copilot','Claude','Weixin','WeChat') {
            if ($names -contains $name) {$found+=$name}
        }
    } catch {$miss+='进程'}
    try {
        $packages=@(Get-AppxPackage | ForEach-Object {$_.Name})
        foreach ($n in 'OpenAI.Codex','OpenAI.CodexPrimaryRuntime','Microsoft.MicrosoftOfficeHub','Microsoft.Copilot','Microsoft.Windows.Ai.Copilot') {
            if ($packages -like "$n*") {$found+=$n}
        }
    } catch {$miss+='当前用户商店包'}
    foreach ($entry in @(
        @('Chrome','ProgramFiles','Google\Chrome\Application\chrome.exe'),
        @('Edge','ProgramFiles(x86)','Microsoft\Edge\Application\msedge.exe'),
        @('WebView2','ProgramFiles(x86)','Microsoft\EdgeWebView\Application'),
        @('Antigravity','LOCALAPPDATA','Programs\antigravity'),
        @('Claude','LOCALAPPDATA','AnthropicClaude')
    )) {
        try {
            $base=[Environment]::GetEnvironmentVariable($entry[1])
            if (!$base -or $base -notmatch '^[A-Za-z]:\\' -or [IO.DriveInfo]::new($base.Substring(0,1)).DriveType -ne 'Fixed') {throw 'Skip redirected profile'}
            $itemPath=$base.Substring(0,3)
            foreach ($part in (($base.Substring(3)+'\'+$entry[2]) -split '\\')) {
                if (!$part) {continue}
                $itemPath=Join-Path $itemPath $part
                if ((Get-Item -LiteralPath $itemPath -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Redirect'}
            }
            $found+=$entry[0]
        } catch [System.Management.Automation.ItemNotFoundException] {
            # An absent default location proves nothing about custom installations.
        } catch {$miss+=$entry[0]}
    }
    $hint=if ($found.Count) {($found | Sort-Object -Unique) -join '、'} else {'未识别到预设目标'}
    "应用线索为 $hint。只覆盖常见目录、运行进程和当前用户的部分包。核对实际路径、辅助进程及自定义安装，逐项决定是否加入围栏。"
    if ($miss.Count) {"以下来源至少一项查询受限或跳过：$($miss -join '、')。"}
}
function Number-List($Values) {
    $numbers=@($Values | Where-Object {$_ -is [int] -or $_ -is [long]} | Sort-Object -Unique)
    if (!$numbers.Count) {return '未知或未见'}
    $numbers -join ', '
}
function New-Report($data,$route) {
    $next=@{
        'new-candidate'='未见已知安装痕迹。仅列为新机候选。普通权限可能看不到全部任务和文件，另查遗留项，按 references/baseline.md 预检。'
        'baseline-present'='存在基线痕迹。先核对状态、会话和回退期限。待验收时不要重复部署，确认 Committed 后按 references/tray-stages.md 核查托盘。'
        'tray-present'='已有托盘痕迹，未见围栏。先核实原版兼容性，再审阅初始化计划。'
        'fence-present'='托盘与围栏已存在，未见新版管理器。核对是否处于初始化后、升级前。不要重复建围栏。'
        'v2-possible'='疑似已有 V2。先核对版本、覆盖、有效策略和摘要，已匹配时只验收。'
        'partial'='状态不完整、任务非就绪或出现其他部署痕迹。停止写入，排查进行中操作、旧任务及遗留文件。'
        'interrupted'='存在升级标记。核实安装是否仍在运行，按 references/recovery-v2.md 处理，不直接移除标记。'
        'nonstandard'='ProgramData 与当前托盘固定根目录不一致。停止并评估适配。'
        'unknown'='部署痕迹无法完整读取。停止写入，按 references/inventory.md 补查权限、任务和规则。'
    }
    $gaps=@()
    if (!$data.os64 -or !$data.process64 -or $PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64') {
        $gaps+='在 Windows x64 的原生 64 位 Windows PowerShell 5.1 中复核。'
    }
    foreach ($service in 'BFE','MpsSvc','Schedule','WinDefend') {
        if ($data.services.read -ne 'observed' -or @($data.services.data.items | Where-Object {$_.name -eq $service -and $_.status -eq 'Running'}).Count -ne 1) {
            $gaps+="核实 $service 的状态及依赖。"
        }
    }
    $cores=@($data.processes.data.items | Where-Object name -eq 'xray')
    $clients=@($data.processes.data.items | Where-Object name -eq 'v2rayN')
    if ($data.processes.read -ne 'observed' -or $cores.Count -ne 1 -or $clients.Count -ne 1 -or !$cores[0].pathReadable -or !$clients[0].pathReadable) {
        $gaps+='核实单个受管 Xray、客户端和真实映像路径。进程名不能证明归属。'
    }
    $listeners=@($cores | ForEach-Object {$_.tcpListeners.data.items} | Where-Object {$_})
    $ports=@($listeners | Where-Object {$_.loopback -eq $true} | ForEach-Object {$_.port})
    if ($cores.Count -ne 1 -or $cores[0].tcpListeners.read -ne 'observed' -or $ports -notcontains 10808) {$gaps+='未确认标准回环监听。核对 127.0.0.1:10808、HTTP/SOCKS 和 UDP。其他端口先评估兼容性。'}
    if (@($listeners | Where-Object {$_.loopback -ne $true}).Count) {$gaps+='存在非回环或范围未确认的监听，检查局域网暴露。'}
    $proxy=@($data.winInet.data.recognizedLoopbackPorts)
    if ($data.winInet.read -ne 'observed' -or $data.winInet.data.manualEnabled -ne $true -or $proxy -notcontains 10808) {$gaps+='核实系统代理开关、端口、PAC 和绕过清单。'}
    $tun=@($data.interfaces.data.items | Where-Object {$_.standardTunName -eq $true -and $_.state -eq 'Connected'} | ForEach-Object {$_.index} | Sort-Object -Unique)
    if ($data.interfaces.read -ne 'observed' -or $tun.Count -ne 1) {$gaps+='首建基线或围栏需核实 xray_tun 在线。已装 G 模式下离线可属正常，另核对离线锚点。'}
    if ($data.defaultRoutes.read -ne 'observed' -or !@($data.defaultRoutes.data.items | Where-Object {$_}).Count) {$gaps+='补查默认路由、物理上行与分段接管。'}
    '# Windows Network Guard 目标机计划与交接记录'
    ''
    "生成于 $([datetime]::UtcNow.ToString('u'))。仅作分流，未执行部署、联网验收或恢复。"
    ''
    "## 初步分流 · $route"
    $next[$route]
    ''
    $count=if ($data.processes.read -eq 'observed') {$cores.Count} else {'未知'}
    "Xray 进程数为 $count，可见回环 TCP 端口为 $(Number-List $ports)。WinINET 记录的回环端口为 $(Number-List $proxy)。端口记录可能过期。"
    try {
        $indexes=@(Get-NetAdapter -Physical | Where-Object Status -eq 'Up' | ForEach-Object {$_.ifIndex})
        "活动物理网卡候选编号为 $(Number-List $indexes)。虚拟机内还需核对虚拟上行。"
    } catch {$gaps+='物理网卡查询受限，按接口编号核实上行。'}
    "在线标准 TUN 接口编号为 $(Number-List $tun)。"
    foreach ($af in 'IPv4','IPv6') {
        $indexes=@($data.defaultRoutes.data.items | Where-Object family -eq $af | ForEach-Object {$_.index})
        "$af 默认路由接口编号为 $(Number-List $indexes)。"
    }
    foreach ($store in 'activeStore','persistentStore') {
        $view=$data.$store
        if ($view.profiles.read -ne 'observed' -or $view.rules.read -ne 'observed') {
            $gaps+="补查 $store 的三类配置和规则。"
            continue
        }
        $n=@($view.profiles.data.items | Where-Object {$_.enabled -eq 'True' -and $_.outbound -eq 'Block'}).Count
        "$store 中启用且出站 Block 的配置为 $n/3，启用出站允许总数为 $(Number-List $view.rules.data.enabledOutboundAllow)，启用围栏阻断数为 $(Number-List $view.rules.data.enabledFenceBlock)。"
        if ($n -ne 3) {$gaps+="核实 $store 当前默认动作和拟变更影响。"}
    }
    ''
    App-Hints
    ''
    '## 适配与待核实项'
    foreach ($g in $gaps) {"- $g"}
    '- 核对物理网卡、选路、程序路径及写权限，确认组策略、VPN、RDP、共享、打印和虚拟化依赖。'
    '- 准备本地控制台、独立恢复入口、目标机备份及限时回退。仅靠远程连接时先解决断线救援。'
    '- 按 references/modes.md 适配 G/T、WinHTTP、终端和浏览器。明确节点引导例外及局域网名称需求。'
    '- 对照 references/tray-stages.md 和 references/migration-v2.md 核实任务、签名与覆盖。未经本次授权不要执行改动。'
    ''
    '## 交付时填写'
    '记录时间、系统与组件版本、授权范围、应保留业务、已接受例外和负责人。敏感值只记受保护的本地索引。'
    ''
    '| 项目 | 结论 | 证据索引、时间与缺口 |'
    '|---|---|---|'
    foreach ($name in '代理和 DNS 模板','备份完整性及救援入口','基线及自动回退','托盘任务、权限及围栏覆盖','G/T 正常代理与物理口旁路','停核、恢复及模式往返','浏览器、UDP、DNS 和双栈','应急到期、重启及人工操作','故障回退演练','最终保护状态及临时项清理') {
        "| $name | 未验证 | 待填 |"
    }
    ''
    '按 references/acceptance.md 逐场景补充测试条件、预期、实测和判定。分别填写防火墙、托盘、围栏与代理的备份标识、恢复顺序、触发条件、核验方式、残留风险和下次复查时间。恢复路径参见 references/recovery-v2.md。'
}
function Save-Report([string]$Path,[string]$Text) {
    $file=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    if ($file -notmatch '^[A-Za-z]:\\[^:]+\.md$' -or [IO.DriveInfo]::new($file.Substring(0,1)).DriveType -ne 'Fixed') {throw 'Choose a new local .md file on a fixed volume.'}
    $parent=[IO.DirectoryInfo]::new([IO.Path]::GetDirectoryName($file))
    while ($parent) {
        if (!$parent.Exists -or ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Choose an existing ordinary local folder.'}
        $parent=$parent.Parent
    }
    $stream=[IO.File]::Open($file,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {
        $bytes=[Text.UTF8Encoding]::new($false).GetBytes($Text)
        $stream.Write($bytes,0,$bytes.Length)
    } finally {$stream.Dispose()}
}
$data=Read-Inventory
$route=Get-Footprint
if ($route -eq 'new-candidate') {
    $evidence=@($data.files.PSObject.Properties | Where-Object {$_.Value.read -eq 'observed'})
    if ($evidence.Count -or $data.snapshot.read -eq 'observed' -or @($data.processes.data.items | Where-Object name -eq 'GuardTray').Count) {$route='partial'}
    elseif ($data.activeStore.rules.read -ne 'observed' -or $data.persistentStore.rules.read -ne 'observed') {$route='unknown'}
}
$text=(New-Report $data $route) -join [Environment]::NewLine
if ($PSBoundParameters.ContainsKey('OutputPath')) {Save-Report $OutputPath $text}
$text
