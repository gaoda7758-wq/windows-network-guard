# 已提交基线后的托盘部署

只适用于 [基线](baseline.md) 已在本机提交的 Windows x64 环境。使用同一所有者的两个 64 位 Windows PowerShell 5.1 窗口，一个普通桌面窗口和一个管理员窗口。两者均从技能根目录开始。将两个资源包分别完整解压到技能目录外，路径仅当前所有者及受信任管理员可改写。来源和外层摘要先独立确认。

本流程分阶段操作。每次写入前确认本次授权、影响、备份和本地恢复入口。不要循环重试。只读分流不启动安装器或计划任务，也不证明代理联网。新机全流程仍待独立 Windows 实测。

## 1　管理员只读分流

两个窗口分别设置实际路径。以下两个目录名仅作示例。

```powershell
$run = '.\scripts\Install-GuardStages.ps1'
$kits = @{ ExtractedV1='C:\GuardLab\run01\v1'; ExtractedV2='C:\GuardLab\run01\v2' }
& $run @kits
```

默认 Status 检查外层及两份解压内容、基线和现存文件。普通窗口仅显示按可读文件推断的 Next，AdministrativeChecks 为 false 时不要据此决定升级。管理员还核查双存储、基线签名、额外允许、任务、现有围栏及快照。无围栏时必须保持唯一的 xray_tun 在线且原始接口绑定可验证。出现错误或未知先查证。

| 管理员检查后的 Next | 本次可评估的下一步 |
|---|---|
| InstallV1 | 仅有已提交基线且无托盘、无围栏、无遗留托盘任务。转第 2 步。 |
| PreviewFence | 兼容原托盘就绪、无围栏。转第 3 步。 |
| UpgradeV2 | 围栏就绪，载荷和目标版本不同。先确认版本方向和来源。差异也可能表示本机版本更新，不自动降级。转第 4 步。 |
| Verify | 与候选载荷匹配。直接转第 5 步。 |

安装阶段的 StageDigest 将阶段、当前账户、本机状态文件和安装器摘要绑定，方便发现两个窗口之间的变化。只使用本轮管理员检查显示并已审核的摘要。它不能代替授权、独立验证文件来源、实时任务核查或本机备份。升级前核对控制状态、最近回执时间、原始基线和恢复能力。停止其他切档或升级操作。

**已知版本。** 脚本先比对安装清单与实际文件，再校验整组来源。原托盘须与随包 V1 安装器内嵌的托盘和后台摘要一致。V2 已与随包目标一致时只复核。其他 V2 仅识别原 RC1 的完整载荷组合。自编译、单独热修、更新版本或来源不明时停止，保留原安装并单独核对差异，不要修改清单来强行升级。

**权限边界。** 按随包基线和托盘默认权限，本机 Users 对普通状态文件和程序有读取及读取权限描述符的权限，因此普通桌面窗口可核对文件和读取安装回执。它无需管理任务或读取受限备份。不同 ACL、组织策略或重定向可能使读取失败。此时保留现场，用管理员窗口核实原因，勿放宽权限或用管理员窗口启动托盘。普通用户不能单凭文件确定任务和实际策略正常。

## 2　原托盘首装

先核对当前用户开始菜单、登录启动项和 Software\CodexNetworkGuard\TraySwitch 下是否有需要保留的数据。旧安装器在无清单时可能在 UAC 前清除该用户的 Request 值。备份现有相关项。确认本机代理、TUN、整机 Block、恢复任务及账户权限均符合预期。

获得本次安装授权后，在普通窗口执行。脚本不会自行切换管理员身份。显式启动安装器后由安装器请求同账户 UAC。原包会创建受保护清单、托盘、后台、Apply／Refresh／Expiry 三项任务、控制状态和开始菜单及登录快捷方式，并打开界面。

```powershell
& $run @kits -Stage InstallV1 -Execute -ExpectedStageDigest (Read-Host 'Reviewed StageDigest')
```

回管理员窗口再次运行 Status。核对新鲜回执、普通账户的快捷方式、托盘状态和默认出站。此阶段不得暂停整机保护。若取消、失败或部分安装，先按本机备份盘点旧请求、任务、目录、回执及快捷方式。不要把残留目录当作安装成功，不要手工伪造清单。

## 3　预览并初始化围栏

继续使用管理员窗口。仅在本机查看下列预览，含应用路径与包 SID。对照实际软件、关联组件、救援入口与必要直连需求。即使默认目录不存在，预设扫描也可能完整。逐项核实缺失目标和误拦风险。缺应用、零规则、路径异常或摘要变化时先停止。不要把代理核心或远程救援程序纳入围栏。

```powershell
& $run @kits -Stage PreviewFence
```

确认计划并另获写入授权后才执行下条命令。输入先前逐项审核的 PlanDigest。它与安装阶段使用的 StageDigest 不同。此步骤会创建备份、持久出站阻断规则、围栏清单并触发 Refresh。若刷新超时，规则可能已经提交，应重新只读盘点。

```powershell
& $run @kits -Stage InitFence -Execute -ExpectedPlanDigest (Read-Host 'Reviewed PlanDigest')
```

再运行管理员 Status。确认两套存储的签名、覆盖和基线，以及没有额外放行。保留本次恢复点。此时旧托盘仍不能管理围栏，不得暂停保护。

## 4　升级为 V2

按[兼容条件](migration-v2.md)核对任务、旧版回退材料和当前版本。确认无遗留升级标记，无任务在途或排队。核对代理入口、控制状态、目标应用及用户是否接受版本变化。经授权后，普通窗口执行。接受同账户 UAC。此过程可能关闭旧托盘，替换载荷、迁移控制文件并触发后台复核。

```powershell
& $run @kits -Stage UpgradeV2 -Execute -ExpectedStageDigest (Read-Host 'Reviewed StageDigest')
```

失败时停止，查看本轮回执与日志。若目录已改变，不要重复提交旧摘要。按[恢复指南](recovery-v2.md)区分文件回退、实际保护和重新启动托盘。退回原托盘并不自动撤销新围栏或恢复代理配置。若要完整撤回首装，依据目标机备份倒序处置升级、围栏、原版托盘及其任务与快捷方式，再单独评估基线和客户端恢复。没有可靠恢复材料时使用事先验证过的测试机快照。

## 5　只读复核

管理员窗口执行。Verify 仅在与目标版本匹配时继续。SnapshotFreshness 固定为 NotVerified。将 LastSnapshotUtc 与实际 Windows 启动、代理启动、最近切档和升级完成时间统一换算后比较。若后台检查早于这些变化，保留过期提示。可能写状态的 Refresh 需要另行授权。另查任务历史、安装回执、用户登录快捷方式、监听归属和程序能否从普通桌面启动。权限不足时单列缺口。NetworkTested 固定为 false，另走[联网验收](acceptance.md)。

~~~powershell
& $run @kits -Stage Verify
(Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToUniversalTime()
Get-Process -Name xray,v2rayN,GuardTray | Select-Object ProcessName,@{n='StartedUtc';e={$_.StartTime.ToUniversalTime()}}
~~~
