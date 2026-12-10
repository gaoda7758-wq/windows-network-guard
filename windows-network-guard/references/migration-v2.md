# 首装分流、围栏初始化与托盘升级

安装 Skill 只更新智能体资料。解压[升级资料包](../assets/guard-kit-v2.zip)也不会部署保护。包内 `outputs/GuardTraySetup-v2.exe` 仅升级**已有兼容部署**。随包便携源码重编版需要在隔离环境验证实际升级及回退。不要沿用其他机器的会话、规则、模板、凭据或验收结果。

## 先判定适用路径

RC3 统一从[分阶段工具](tray-stages.md)进入托盘操作。遇到未知散列或定制版时停止，保留现有安装并核对来源。已满足需求的定制 V2 无需为对齐版本号而重装。不要用下方底层示例绕过检查。

仅盘点时止于读取，不触发 Refresh、初始化、安装或联网测试。权限不足记为未知。变更前说明影响、范围、备份及[恢复步骤](recovery-v2.md)，按本次具体授权执行。有断网风险时确认本地控制台或独立救援入口。

| 目标机状态 | 下一步 |
|---|---|
| 裸机、缺少已提交基线或原托盘 | 确认干净或已有健康基线后，转入 RC3 首装或续跑流程。单独的 V2 升级包不能从零创建这些对象。 |
| 已有兼容原托盘，围栏文件与规则组都不存在 | 完成下文预检，单独审阅并初始化围栏，成功后升级。 |
| 围栏和清单均存在且健康 | 跳过初始化。比较目标版本，已一致则只核验。 |
| 文件与规则只存在一方、会话不符、任务或权限异常、清单不可读 | 保持保护，先查明遗漏或部分提交。不要删除清单、伪造签名或重跑初始化。 |

**RC3 操作入口。** 新机按[首装手册](fresh-install.md)执行。已有托盘优先按[分阶段工具](tray-stages.md)检查并继续。下方底层操作供审阅与故障定位，使用阶段工具后不要重复执行同一步。升级包不负责客户端模板或 DNS。

## 兼容性逐项预检

以下路径和格式由随包 `tray-app/Install.ps1` 与 `FenceManager.ps1` 限定。若目标环境不同，先适配源码并重新验证。不要为通过门槛强行改写现有状态。

1. Windows x64、原生 64 位 Windows PowerShell 5.1、任务计划和防火墙服务可用。使用原安装所有者登录，同一账户可完成管理员确认。固定根目录为 `C:\ProgramData\CodexNetworkGuard`。核验父目录、受保护文件、所有者、ACL、无重解析重定向及既有操作锁。核实本地策略允许预期任务和规则。不得临时关闭 Defender 或放宽执行策略来通过检查。
2. 根目录 `state.json` 为 `Committed`。当前代码要求 12 项基线规则名和 12 项签名，分别核实两套存储的实际筛选范围。这个数量是本构建的兼容约束。应用围栏数量按本机计划生成。确认无额外出站 Allow。
3. `TraySwitch/install.json` 的产品为 `CodexNetworkGuard.TraySwitch`、`format=1`，所有者及会话一致。现有托盘、后台及已记录的管理器与清单哈希相符。`control.json` 版本为 1 或 2，状态 `protected`、无待执行请求、无期限。ActiveStore、PersistentStore 的三种配置均已启用且默认出站 Block。核对有效入站 Block、本地规则生效、无意外排除接口。
4. 根目录下的计划任务 `CodexGuardTray-Apply`、`-Refresh`、`-Expiry` 均存在并启用。按安装源码的 Assert-Task 对照任务来源、SYSTEM 身份、操作参数、授权、计划与触发器。Refresh 为本地每日中午、开机及事件补查。本安装器拒绝旧的每分钟计划。若发现该计划，在初始化围栏前停止，按原版本另行评估任务迁移。单独记录任务定义与权限摘要。
5. 将防火墙策略、原始状态、围栏清单、托盘文件与权限、任务定义、恢复工具留在本机受保护备份中。核验完整性及恢复入口。自动增量备份覆盖范围见[恢复指南](recovery-v2.md)。

**升级窗口。** 先退出其他操作界面，确认三项任务没有运行或排队、无待处理切档、无遗留升级标记。升级期间不要提交请求。旧版已启动进程可能不识别新标记。升级结束后先核实最新请求和状态，再决定是否需要重新操作。若 ProgramData 被重定向，盘点发现的目录可能与安装器固定路径不同，停止并核查。

**多用户机器。** 核实父目录与文件的有效读取权限。围栏清单可能允许本地 Users 读取应用路径及会话信息。若超出可接受范围，先解决部署隔离。不要公开本机清单、回执或升级标记。

## 仅无围栏的兼容部署需要初始化

首建时保持唯一的 `xray_tun` 在线，核对 Tun-In/Out 实际绑定。初始化会保存该接口 GUID 及持久策略摘要供离线比对。已有围栏须独立确认版本 1、会话相符、规则签名和启用状态正常、目标枚举完整且无缺口。G 模式下不能仅凭接口消失忽略签名差异。

在可信、其他用户不可改写的目录解压，先将外层摘要与可信分发记录比较，再核验包内文件。用同一所有者的原生管理员 PowerShell，工作目录为解压后的资料包根目录。以下预览不写策略，不传文件输出参数。它加载托盘程序集，故须先核实来源。预览结果只在本地审阅。

```powershell
$ErrorActionPreference = 'Stop'
$manager = (Resolve-Path '.\tray-app\FenceManager.ps1').Path
$native = (Resolve-Path '.\outputs\GuardTray.exe').Path
$argsForNative = @{
    NativeAssemblyPath = $native
    NativeAssemblyHash = (Get-FileHash -LiteralPath $native -Algorithm SHA256).Hash
}
$plan = & $manager -FenceOperation Preview @argsForNative
$plan | Select-Object Elevated, Complete, PackageCatalogComplete, RuleCount, PlanDigest, Issues
$plan.Targets | Format-List *

# 仅在本机显示路径和包 SID。限定在首次初始化且不存在旧围栏的场景。
& {
    . $manager -DefinitionsOnly @argsForNative
    $catalog = Get-FmCatalog
    $detail = Get-FmDesiredPlan (Get-FmPresets) $catalog
    if (!$catalog.Complete -or !$detail.Complete -or $detail.Digest -cne $plan.PlanDigest) {
        throw 'Plan changed or incomplete. Stop and repeat review.'
    }
    $detail.Rows | Select-Object TargetId,Kind,Family,Value,Key | Format-List
}
```

对照每行 Value 的实际路径或包 SID 和对应 Key。Key 对应预览 Rules 中的 MatcherHash。无法核清、摘要有变化或工作会话记录会外传时停止。不要将完整清单发到聊天。

确认提权、目录与包目录枚举完整、目标和数量合理。查看 `Get-FmPresets`、真实安装路径及包身份，核对预置浏览器、WebView2、AI 组件和未启用模板。路径不存在时仍可能返回完整。零规则或遗漏目标要先调查。确认未覆盖代理核心、救援入口和必须直连的应用。确认 Wired、Wireless、RemoteAccess 类型限制适合实际接口，另测 VPN、虚拟网卡和回环。记录本次审核通过的 64 个大写十六进制字符组成的 PlanDigest。预览未核验全部安装条件。

以下步骤会持续写入出站阻断规则、创建 `fence-state.json` 和备份、触发一次 Refresh。**仅在已获该计划的变更授权后**，在同一会话重新核对脚本与程序摘要未变，再输入事先审阅的摘要。不要自动批准实时生成的新摘要。

```powershell
$reviewed = Read-Host 'Approved PlanDigest'
if (!$plan.Elevated -or !$plan.Complete -or !$plan.PackageCatalogComplete -or
    $plan.RuleCount -lt 1 -or $reviewed -cnotmatch '^[A-F0-9]{64}$' -or
    $reviewed -cne $plan.PlanDigest) { throw 'Review required' }
& $manager -FenceOperation InitDefault -Execute -ExpectedPlanDigest $reviewed @argsForNative
```

核实同会话的清单、接口锚点、`CodexNetworkGuard-Fence` 组在两套存储中的实际签名、启用状态及覆盖，确认原基线未改。若超时，先查清单是否已经提交。旧托盘在升级完成前不会管理新增围栏，期间保持整机保护。

## 原位升级和交付

1. 确认同意此次替换及 UAC。由原所有者从普通桌面运行已校验的 `outputs/GuardTraySetup-v2.exe`，用同一账户确认。即使取消 UAC 或升级失败，旧托盘也可能已经关闭。先核实版本完整再手动打开。程序可能关闭旧托盘界面，创建受保护备份，替换托盘与后台、迁移控制文件并运行 Refresh。不要直接执行内部安装脚本或混用不同包的文件。
2. 对照本次时间读取 `TraySwitch/install-result.json` 和根目录 `tray-setup-result.txt`。确认回执成功、任务定义及权限未变、原基线和围栏摘要未变。安装清单仍为 `format=1`，`payloadVersion=2`，控制版本为 2。托盘、后台、管理器三个文件分别与包和清单相符。检查已有自启入口，升级不会重建快捷方式。
3. 核对新鲜快照、无待处理请求、六项 Block、基线签名、围栏覆盖、零额外放行、零待同步和代理连通性。若任一不符，停止扩大变更。分开报告组件升级结果与网络实测结果。换机、切档、停核、重启或联网测试按对应授权及实际条件另验。
