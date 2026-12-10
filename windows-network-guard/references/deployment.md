> **旧版基线资料**　以下步骤和摘要仅适用于原版 `guard-kit.zip`。新机先读[RC3 首装流程](fresh-install.md)，不要混用下方旧版自动提交步骤。V2 升级包需要已经就绪的基线、任务和围栏。不要在现有部署上重跑旧版初始化。

# 在目标机部署与验收

[部署包](../assets/guard-kit.zip)包含可审阅的托盘源码、安装包、配置参考以及独立的断网测试与恢复助手。用 PowerShell 的 `Get-FileHash -Algorithm SHA256` 核对文件。解压到目标机单独目录，原件留作对照。

| 文件 | SHA-256 |
|---|---|
| `assets/guard-kit.zip` | `9D825306CD4882EF26D7432A8295812A792CB36649D50D6E77EBD0C82C75E8D9` |
| 包内 `outputs/GuardTraySetup.exe` | `B62770DEC5539774A553C16C1C917B576E626C73EFE6C1A77783D360AC3BF1DC` |

包内 `SHA256SUMS.txt` 包含其余文件的校验值，`README.md` 说明配置目标。参考实现均以 `.txt` 结尾，适配时将工作副本放到目标工作区的 `outputs/` 和 `work/`，保留脚本间的相对布局。

## 新机只读预检

- 确认 Windows x64、64 位 Windows PowerShell 5.1、任务计划程序、BFE 和 MpsSvc 服务。检查三类防火墙配置、当前启用规则的来源、接口排除、既有防火墙基线及远程管理、打印、共享等依赖。遇到企业 GPO/MDM 强制策略或业务依赖时，报告差异与可实现范围。
- 只在本机确认 v2rayN、Xray 的真实可执行文件与 Xray 配置文件路径、TUN 接口别名、上行接口、默认路由及回环 HTTP/SOCKS 监听地址。用户在自己的客户端导入节点。Node.js 路径用于包内的 TCP/UDP 验收探针。盘点报告可省略凭证与订阅地址。
- 在工作副本中扫描 `<TARGET_WORKSPACE>`、`<NODE_EXE>`、`<V2RAYN_EXE>`、`<XRAY_EXE>`、`<XRAY_CONFIG>` 和重复出现的示例接口、端口。核对验收脚本、健康检查、停核识别和恢复助手使用的是同一组已验证的本机值。参考脚本按 `v2rayN.exe`、`xray.exe` 及各自路径识别进程，换用其他核心、进程名或多实例部署时先适配识别条件。
- 确认 `C:\ProgramData\CodexNetworkGuard` 是否存在，并核对所有者、写入权限及重解析点。确认工作副本中有这台电脑的原始加固备份，以及本机可用的离线恢复入口。缺项时报告缺少的阶段，取得授权后先完成该阶段，再重新预检。已部署的机器以实际状态判断是否继续，处理未完成的回退前先查现有回执。
- 对照 `reference/outputs/` 中的参考实现列出拟改项目、影响、自动回退条件和恢复步骤。防火墙部署会停用既有允许规则，可能造成远程操作中断；停核测试需能从本机控制台操作或通过已验证的本地任务恢复。按用户明确授权的范围执行。

## 部署次序

1. **准备代理与本机备份。** 验证 v2rayN/Xray 的回环代理、TUN 自动路由和严格路由、DNS 接管以及 UDP/443 策略。保存本机的防火墙导出、现有规则和启用状态、注册表、用户代理变量、时区、浏览器策略及实际配置文件的语言偏好。根据目标机已用的代理和网卡，将浏览器、CLI、主防火墙、健康检查和恢复助手中涉及的端口、别名与路径一起适配。
2. **应用授权的浏览器与隐私设置。** `reference/outputs/network-hardening.ps1.txt` 默认成组写入浏览器、Windows 定位和用户代理变量，传入 `-TimeZoneId` 时还会修改时区。`set-browser-language.ps1.txt` 同时写入 Chrome 和 Edge 语言。按批准的设置项准备工作副本，核对实际写入清单后执行。部分授权时，只备份、应用和回读获准项，并逐项记录恢复入口。涉及当前用户的设置落到实际使用者的账户。验收编排会调用 `network-hardening.ps1 -Resume`，也要核对这一步实际会重新应用哪些设置。
3. **独立初始化和验证回退。** 首次部署时，在批准的初始化步骤中建立受保护目录，按 `reference/outputs/network-kill-switch.ps1.txt` 的目录所有者与 ACL 检查要求确认仅管理员和 SYSTEM 可写。验收编排会先读取 `network-hardening.ps1 -Resume` 所需的本机备份，并检查受保护目录，随后才应用防火墙。准备适配副本时将初始化与 `Apply` 分开，保留防火墙操作本身的授权和回滚门槛。确认程序路径及权限、恢复入口和备份可用后再进入下一步。参见 [Xray 放行路径和离线恢复](xray-trust-and-recovery.md)。
4. 在停用原有允许规则前就绪本机独立 SYSTEM 限时回滚；停核前再验证代理恢复助手已就绪。仅向新会话写入本机生成的规则标识、签名与备份。目标三类配置默认阻止入、出站，保留已有阻止规则，建立核心、TUN 与必要 DHCP/IPv6 控制流量例外。原方案共 12 条专用允许规则，其中 6 条出站。对已有或重建的其他应用放行逐项确认后处理。
5. **验收后才提交。** 用 `reference/work/kill-switch-probe.cjs.txt` 和目标机适配后的验收程序比较代理正常、停核和恢复三个阶段。停核时须确认 TUN 路由退出且有物理 IPv4 默认路由。TCP 拒绝和与探针对应的 WFP 丢弃记录支持结论。只有 UDP 超时时还需匹配的丢弃证据。恢复后核对 Xray 由客户端管理、TUN 运行状态及默认路由，再验证经预期接口的 TCP、HTTPS 和 DNS。报告各 IP 族和协议实际覆盖的测试。符合预设条件才将本机会话提交为 `Committed`，并核对验收报告最终结果和临时审计恢复。失败时核对回滚及代理恢复结果。
6. **安装托盘。** 已提交的本机 `C:\ProgramData\CodexNetworkGuard\state.json` 是安装器前提。以日常使用者账户运行包内 `outputs/GuardTraySetup.exe`，由同一账户确认 UAC。核对开始菜单、登录启动，以及 `CodexGuardTray-Apply`、`CodexGuardTray-Refresh`、`CodexGuardTray-Expiry`。托盘源码位于 `tray-app/`。

## 交付检查

- **浏览器与代理。** 核对实际浏览器配置文件的策略和网页行为。按获准范围重新加载或重启后核对时区、语言、日期与数字格式、站点定位权限及 WebRTC ICE。Edge 的语言检查见下节。分别记录 TUN、HTTP、SOCKS、CLI、DNS 与 STUN 探针结果，区分应用出口和 DNS 递归出口。若目标机有容器或虚拟机，应单独报告其覆盖情况。
- **托盘。** 先测试短时定时暂停的自动恢复，再测试无限期暂停和手动恢复。暂停只改变三个配置文件的默认出站动作。核实退出托盘后独立到期任务仍可执行，例行核对为当地时间每天 12:00，并保留开机、唤醒及错过计划后的检查。
- **提醒。** 获准后仅新增一条独立命名的回环出站规则，核对窗口显示额外 1 条，随后删除该测试规则。回读三类配置、规则签名和额外出站数，最终恢复为开启。出现唤醒后 `Tun-Out` 告警时，应对照后台检查时间、隧道重新上线时间和生效规则签名再判断。
- **恢复交接。** 交付目标机的防火墙、系统和浏览器备份位置及断网状态下可用的本地恢复步骤。区分托盘立即恢复保护与撤销整套部署；后者还需处置任务、自启以及独立的浏览器语言备份。持续生效的同意规则可参考包内 `rules/consent-rule.txt`，在目标智能体支持的全局位置按授权合并并用新会话验证。

## Edge 实际语言验收

1. 使用日常 Windows 账户及实际 Edge 配置文件，记录版本、配置文件和 `edge://policy` 中 `ApplicationLocaleValue`、`DefinePreferredLanguages` 的值、范围、来源和状态。只读记录保存的首选语言顺序。Microsoft 账户登录的配置文件需查当前策略适用性。[Edge 首选语言策略](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/definepreferredlanguages)
2. 在获准的测试范围内使用仅监听 `127.0.0.1` 的临时 HTTP 页面，用该配置文件访问。服务端仅记录实际请求的 `Accept-Language`。页面显示 `navigator.language`、`navigator.languages` 和 `Intl.DateTimeFormat().resolvedOptions().locale`，逐项对照本机已批准的目标语言。需要验收菜单语言时，另外看实际菜单。日常配置文件无法使用时，标记未验证并注明实际使用的配置文件。
3. 关闭本轮测试页面和监听器，回读保存的偏好。有效策略、保存的偏好、网页语言与格式可以有差异，以各项实测分别报告。这个回环测试覆盖语言请求头和页面行为，浏览器外网出口、定位、WebRTC 和代理链路各需自己的证据。

## 部署失败时从哪一步查

| 报错位置 | 优先查证据 |
|---|---|
| 安装技能 | 核对安装目标选择的是含 `SKILL.md` 的 `windows-network-guard/`，并确认智能体实际读取的技能目录。 |
| 应用设置或运行验收 | 记录第一条完整报错和所在脚本。浏览器或系统加固看 `network-hardening-result.json`，完整验收看 `network-protection-acceptance.json` 的 `Status`、`Failure`、`Recovery` 与 `AuditRestore`。`CleanupNeedsAttention` 表示仍有清理项需核实，即使防火墙已经 `Committed`。 |
| 安装托盘 | 确认本机的 `state.json` 已 `Committed`，并由启动安装器的同一账户确认 UAC。查看本轮 `C:\ProgramData\CodexNetworkGuard\tray-setup-result.txt` 或 `TraySwitch\install-result.json` 的时间与阶段。若安装器在前置检查阶段退出，可能没有本轮回执。 |

报告错误片段和阶段，只引用定位问题所需字段。用最新回执和只读状态确认保护与回退进度，再决定是否重试。公司策略发生冲突时，报告冲突对象和限制，由该设备的管理员确认支持范围。
