# 在干净测试机建立断网保护基线

本阶段仅建立原托盘所需的 12 条基线规则和本机状态。Windows x64、原生管理员 Windows PowerShell 5.1、固定 C:\ProgramData、单个 Xray、在线 xray_tun、127.0.0.1:10808 是当前兼容范围。只在可从快照或整机镜像还原的测试机使用。未完成跨机实装验证。已有目录、会话、规则组或任务时停止首装，查[迁移指南](migration-v2.md)。不要删除现有目录绕过检查，也不要同时运行旧版部署脚本。

**影响很大。** 该阶段停用已有启用的本地入站和出站允许规则，将域、专用、公用的默认出站改为 Block。新允许仅覆盖 Xray 程序、TUN 接口及必要 DHCP 和 IPv6 控制通信。共享、打印、VPN、远程桌面、更新和远程助手均可能中断。无独立本机控制台、必须保留例外、组织策略不兼容或无法接受回退时恢复原有直连能力时，不执行。保持供电、禁止在窗口内睡眠、换网、升级程序或并行改策略。

## 1　确认预备条件

先完成目标机备份。核对可信技能摘要，使用其他非可信账户不可改写的本地目录。核实 Xray 受目标客户端管理、[程序与父目录权限](xray-trust-and-recovery.md)、路由、代理可用、系统时间、独立恢复方式和业务依赖。可写替换 Xray 的账户可能利用通用 Core-Out 放行。脚本核验进程、监听、文件摘要及路径重定向，程序来源和 ACL 需另审。代理设置、浏览器、DNS 和托盘由其他阶段处理。

在技能根目录执行只读计划。运行中的核心和管理员读取是生成具体计划的前提。输出含本地路径、接口标识及软件名称，留在本机。

```powershell
$ErrorActionPreference = 'Stop'
$entry = (Resolve-Path '.\scripts\Initialize-Baseline.ps1').Path
$p = & $entry -Mode Plan -RollbackSeconds 900
$p | Format-List PlanDigest,CorePath,CoreSHA256,TunGuid,AllowToDisable,RollbackSeconds
$p.Profiles | Format-Table
$p.Disable | Format-Table -AutoSize
$p.NewRules | ConvertTo-Json -Depth 5
```

在本机复核要停用的每一类规则及源筛选条件，特别是仍需使用的服务。摘要绑定机器、账户、脚本、核心、接口、时间窗、配置和原允许规则在两套存储中的筛选器签名。按 InstanceID 批量读取程序、包、端口、服务、地址、接口及安全属性，缺项单独查询，无法唯一关联时停止。为识别本次停用，签名忽略 Enabled 并另外核对启用状态。签名只覆盖脚本列出的字段。大型规则集可能耗时较长。初始状态超过 2 MiB 或后续超过 4 MiB 将拒绝保存，以免超出托盘读取限制。维护期间若有其他写入或计划变化，重新盘点。无权查询、策略不允许脚本、路径不可信或条件不符时保留现状。

## 2　单独批准并应用限时方案

Apply 与 Commit 会通过回环代理访问 Cloudflare 的 HTTPS trace，外部服务能看到访问元数据。返回一条地址仅作健康探针。确认用户接受该请求及以下变更，并事先在本地保存本页和恢复命令。让用户审阅本次摘要、备份、期限和影响后输入批准的摘要，不自动传递实时摘要。

```powershell
$approved = Read-Host 'Reviewed PlanDigest'
$r = & $entry -Mode Apply -ExpectedPlanDigest $approved -RecoveryReady -RollbackSeconds 900
$r
```

脚本在 C:\ProgramData\CodexNetworkGuard 下写入 state.json、受保护恢复脚本和操作锁，在会话子目录导出 firewall-before.wfw 并记录摘要。状态含应用名称、路径和原配置，本机 Users 可能可读。完整防火墙备份目录仅供管理员和 SYSTEM。按本机隐私要求核对权限。

限时为 120 至 900 秒，默认 900 秒，从准备阶段起算。脚本建立一次性 SYSTEM 任务，按该进程 RemoteSigned 策略调用本地恢复脚本。变更规则前先实际唤起同一任务，要求返回本次挑战凭据。首次写规则前再次检查下一次触发时间、任务动作和剩余时间。这只验证任务可启动，不能保证故障时一定恢复。若未进入 PendingValidation，停止并读取实际状态。预备阶段失败可能留下目录、备份或任务，不能直接重跑。改规则后失败会尝试恢复，仍需检查。

## 3　先验证，再提交

新开本地管理员窗口也可以从受保护副本读取状态。保留本次 SessionId 和 UTC 截止时间。状态只代表写入时的记录，需对照实际任务与策略。

```powershell
$guard = 'C:\ProgramData\CodexNetworkGuard\network-kill-switch.ps1'
& $guard -Mode Status
$session = Read-Host 'Reviewed SessionId'
```

在本次授权内按[验收矩阵](acceptance.md)验证正常联网、停止核心后的直连阻断及客户端管理下的恢复。另验必须保留的业务和远程入口。需要 RDP 时由外部新建连接。缺测、失败、时间不足或恢复把握不足时不提交。完整双模式、托盘和重启测试放到后续阶段。若无法在期限内完成最低验收，本流程不适用。不要取消到期任务抢时间。

**仅在上述条件均满足且获准保留基线时执行下段。** ValidationPassed 是操作员的明确确认。脚本另查备份、核心、原 TUN GUID、双存储签名与代理健康，不能代替人工故障测试。

```powershell
& $guard -Mode Commit -ExpectedSession $session -ValidationPassed
& $guard -Mode Status
```

确认 Committed、到期任务已清理、实际策略正常，才可继续原托盘安装。提交已写入但注销任务失败时先核实会话与当前规则，已提交会话拒绝自动回退。不要将提交视为整套 RC3 已验收。

## 4　未提交或退回

到期仍未提交时，SYSTEM 会尝试恢复原出站默认值、重新启用原允许项并移除本会话规则。暂停、任务失败和权限问题可能延迟或阻止恢复。回退会恢复原有网络暴露范围。已确认本会话须立即撤销时，在本机管理员窗口单独执行下段。不要把它当作恢复 Block 的按钮。

```powershell
& $guard -Mode Restore -ExpectedSession $session
& $guard -Mode Status
```

确认 Restored、各默认动作、原允许项、临时规则与任务清理、实际联网。原值 NotConfigured 若被提供程序拒绝，可能恢复为等效有效值。回退只重新启用持久存储中与旧名称、动作及已记录筛选器签名一致的原规则，再逐项核对两套存储。规则消失、重名、筛选范围变化或读取不全时不能认定恢复完成。禁止宽松匹配或批量强行启用。仍需排除并发修改。若停核导致 TUN 消失，接口别名变化会触发签名拒绝。先在本机通过原客户端恢复原 TUN，核对接口身份及规则，确认仍是同一会话且原回退已结束后，按原 SessionId 重试 Restore。若网卡已重建或差异仍在，保留证据并转入人工恢复。遇 RestoreNeedsAttention、文件缺失或部分提交时保留现场，核实会话、备份和实际差异。整机镜像或核实后的本机防火墙导出才是最后救援选项，导入将覆盖后续策略，须单独批准。恢复后记录仍保留，重试宜恢复干净快照。已建托盘或围栏时脚本拒绝单独撤销，按[分层恢复](recovery-v2.md)先协调相关组件。
如果在创建规则和保存其签名之间中断，回退会保留无法核实的规则并报告 RestoreNeedsAttention。按会话逐项核对备份及两处策略存储，确认归属后再人工处理。不要按组批量删除。

