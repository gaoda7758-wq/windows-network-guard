# Windows Network Guard Skill 2.0.0-rc.5

RC5 更新 V2 安装载荷，将参考机 R2 的两个节点 DNS 引导同步按钮移植到公开托盘。安装器内嵌新托盘，V2 包附完整源码和目标机登记脚本。登记的客户端目录决定托盘读取哪一份 v2rayN 数据。旧版参考包沿用原摘要。[托盘升级及节点登记](tray-stages.md)

## RC4 更新

- [应用更新排查](post-update-audit.md)给出额外允许与路径缺口同时出现时的核对顺序。同步后逐项回读新增与失效路径，并按当前用户重新计算覆盖。
- [验收矩阵](acceptance.md)增加从实际受围栏组件发起无凭据代理请求的记录方法。分别记录 CONNECT、TLS、HTTP 响应及实际业务范围。
- RC4 记录参考机 R2 托盘的权限链、双模板提交和恢复验证，当时的公开托盘仍沿用 RC3。[RC4 版本记录](https://github.com/gaoda7758-wq/windows-network-guard/tree/3db073edb78c480786cb9e8dbfa5e7e859a67e5f)

## 获取与核对

从可信位置取得外层 ZIP 的 SHA-256，与 `Get-FileHash -Algorithm SHA256` 比对。解压到空目录，在技能根目录运行 `.\scripts\Test-Package.ps1` 核对[逐文件清单](../SHA256SUMS.txt)。若策略限制脚本，逐项使用 Get-FileHash。内层包也有独立清单。自带摘要可以查出意外变化，来源可信度需另核。

| 文件 | SHA-256 |
|---|---|
| [旧版参考包](../assets/guard-kit.zip) | `9D825306CD4882EF26D7432A8295812A792CB36649D50D6E77EBD0C82C75E8D9` |
| [V2 候选包](../assets/guard-kit-v2.zip) | `69675890C01A99ED121FCBB3B8EB6B31491CA9BADD6DA485DB2211F9E43D3CBF` |
| V2 内 outputs/GuardTraySetup-v2.exe | `D8456C19364F1BF89FF4102A7CBA32B5AA7A4FD0BEDCBA111AA34597B20FFBF6` |
| V2 内 outputs/GuardTray.exe | `FA953569CCA7AF29BD16A7B72DD8EFC3E12117F1D15BF0B8443732BA883437EE` |

要安装技能，将解压出的单层 windows-network-guard 放入目标智能体实际读取的技能目录。Codex 通常使用用户目录下的 .codex/skills，若设置 CODEX_HOME 则以它为准。已有同名技能先备份并比较，避免混合旧文件。在新会话调用 `$windows-network-guard`，确认读取本版本并先做只读盘点。退回技能时恢复上一完整目录。此操作不会回退托盘、任务或网络。

## RC3 新机部署

新增首装脚本和分阶段引导，内层两份 ZIP 与 RC2 相同。先看[新机手册](fresh-install.md)。核对外层摘要后，从新目录开始。若已有部署，按实际状态选取阶段。准备脚本会分别核对 v1、v2 和各自的解压结果。检查过程不等同于批准安装。

[目标机规划](../scripts/New-DeploymentPlan.ps1)生成脱敏交接记录。[基线工具](../scripts/Initialize-Baseline.ps1)负责新机防火墙计划、限时应用、提交及恢复。[托盘阶段工具](../scripts/Install-GuardStages.ps1)串联独立安装器和围栏管理器。节点、DNS 和应用参数由目标机适配，安装顺序不能替代联网验收。新机实装、真实到期回退和升级中断仍待隔离环境验证。

## RC2 变化

升级器在等待 Refresh 后重新持锁，复查保护、任务、覆盖与载荷。新版后台在升级标记存在时拒绝 Apply 和围栏变更。失败时核对备份摘要、恢复文件及权限，并单独记录保护复核结果。中断后先看[恢复说明](recovery-v2.md)。盘点脚本加强了未知值处理，校验脚本拒绝多余文件。

把 V2 内层 ZIP 解压到技能目录之外的空目录。在技能根目录执行 `.\scripts\Test-Package.ps1 -ExtractedV2 '解压后的资料包目录'`，将路径替换为实际位置。它会比对内外清单、文件及未列出项。仅对干净解压副本运行，若出现多余文件请另取空目录验证，勿删除用户资料。若策略不允许启动脚本，保留限制，逐项核对可信摘要。

## 候选程序的边界

V2 内含独立重编程序和 tray-app 源码。已移除参考机器工作区路径及其专用微信目录限制，预览文件位置有限制。重新检查预设和实际应用覆盖。安装根目录、托盘格式、任务、TUN 和监听识别仍有兼容条件。见[升级前检查](migration-v2.md)。不要用本包覆盖已经正常工作的参考机来追求哈希相同。

如需复建，在解压副本中使用原生 x64 Windows PowerShell 5.1 运行 `.\tray-app\Build.ps1`，需要 .NET Framework 编译器和 WPF。结果位于 rebuilt 下的新目录。编译可能改变二进制摘要，重新核对四项内嵌载荷并单独登记。不要把自行重编的程序与随包清单混用。

对本版成品托盘执行了 10 个合成 SQLite 场景和 3 项恢复检查，覆盖两种同步、双模板提交及拒绝写入等分支。另用回环 DNS 验证 G/T 分流，核对两按钮布局、同会话普通用户的模拟令牌和安装器内嵌资源。本版尚待独立 Windows 电脑验证完整首装、同账户 UAC 升级及真实回退。[目标机验收矩阵](acceptance.md)
