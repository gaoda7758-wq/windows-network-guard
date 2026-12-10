# 先生成目标机计划

核对技能来源和包摘要后，在技能根目录用原生 64 位 Windows PowerShell 5.1 运行[规划脚本](../scripts/New-DeploymentPlan.ps1)。默认只向控制台输出 Markdown，不提权、不联网探测、不运行安装器或任务。需要交接记录时，在技能目录之外指定一个尚不存在的本地 Markdown 文件。父目录须已存在且未重定向。以下两种调用任选其一。

```powershell
.\scripts\New-DeploymentPlan.ps1
.\scripts\New-DeploymentPlan.ps1 -OutputPath ..\target-plan.md
```

脚本调用[只读盘点](inventory.md)，另核对可见的任务、双存储规则组、安装文件名和常见应用。报告只列已知程序标签、接口编号、端口及状态线索。若需实际路径，在目标机本地使用盘点脚本的 LocalDetails 选项。不要公开未审阅的报告。输入内容后尤其注意隐藏本地账户、节点、备份位置及应用路径。

| 初步结果 | 处理 |
|---|---|
| new-candidate | 未见已知部署痕迹。补核当前权限是否足以看全任务、目录和策略，确认独立救援、真实代理与备份，再按[基线步骤](baseline.md)预检。 |
| baseline-present | 只说明发现基线。先核实 PendingValidation、Committed 或恢复状态和期限。仅已提交且健康时进入[托盘阶段](tray-stages.md)。 |
| tray-present、fence-present、v2-possible | 分别提示可能已有旧托盘、已建围栏或新版管理器。按[迁移说明](migration-v2.md)核实版本、签名及覆盖后续接。不要重复初始化。 |
| unknown、nonstandard、partial、interrupted | 缺权限、非标准目录、任务忙、状态不完整或升级未结束。停止写入，补查实际状态及[恢复记录](recovery-v2.md)。 |

分流只看可见线索，不能证明目录可信、配置已经提交、网络安全或具备部署资格。即使脚本成功退出，也须核实权限、ACL、会话、任务定义、双存储完整签名、有效路由和真实监听归属。查询按顺序完成，切换中应重新盘点。未发现预设应用可能只是安装路径不同。不要把候选程序直接作为围栏授权清单。

交付时在生成的表内逐项填写[验收证据](acceptance.md)，分别记录备份、恢复条件及实际结果。若无法运行脚本，按盘点指南手工收集相同证据并保留未验证项。
