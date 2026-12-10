# Windows 本地只读盘点

## 补查任务、控制状态和签名

脚本不启动任务，也不自动判断升级资格。以下查询仅在本机查看，缺项或拒绝访问须注明。任务动作、主体、参数和旧版 status.detail 可能包含路径、账户或错误原文，勿原样外发。mixed 或 unknown 均需核实各配置实际状态。若部署目录或文件被重定向，先核实实际位置和权限，再决定是否手工读取。

```powershell
$dir = Join-Path $env:ProgramData 'CodexNetworkGuard\TraySwitch'
Get-Content -LiteralPath (Join-Path $dir 'control.json') -Raw -Encoding UTF8 |
    ConvertFrom-Json | Select-Object version,mode,pending,untilUtc
Get-ScheduledTask -TaskPath '\' -TaskName 'CodexGuardTray-*' |
    Select-Object TaskName,State,Actions,Principal,Triggers
```

对照 [升级条件](migration-v2.md)和包内 Assert-Task 核验动作及权限。按[更新排查](post-update-audit.md)逐一比对受保护基线和实际规则筛选器，包括程序、包、服务、地址、端口、协议和接口。没有完整签名证据时保留未知。

## 盘点脚本

从解压后的技能根目录在 64 位 Windows PowerShell 5.1 运行。脚本按当前权限查询，输出 JSON 到控制台。它不发起联网探针、不执行已安装的程序、不启动任务，也不写入配置。无需先安装托盘。若本机策略限制脚本，保留该限制并报告缺项，可按下表逐项手工查看。

```powershell
.\scripts\Inspect-Guard.ps1
```

需要确定实际程序路径或接口名时，仅在本机使用 `-LocalDetails`。该选项会显示可读的运行路径、PID 和网卡别名，可能含个人信息。默认输出也有组件哈希、端口、时间及接口编号，外发前请审阅并只摘录必要结论。脚本不读取节点、订阅、凭据、浏览记录或命令行参数。

| 字段 | 解释及下一步 |
|---|---|
| `read` | `observed` 表示该查询返回了数据结构，个别字段仍可能为空。`unknown` 附粗略错误类别。新机缺文件、权限不足、服务不可用及解析异常都可能造成缺项。空值和缺项不得当成零或通过。 |
| `services` | 查 BFE、MpsSvc、Schedule、WinDefend。`missing` 仅表示查询结果中未见该项。服务状态不能替代 Defender 实时保护和管理策略核查。 |
| `winInet`、`processes` | 当前用户的 ProxyEnable 仅接受整数 0 或 1，其他值为 null。回环端口来自 ProxyServer 中可识别的条目，关闭代理后也可能残留，空数组不能排除其他代理。核对正在运行的 v2rayN、Xray、GuardTray 的 TCP 监听和进程身份，留意非回环监听。未运行的程序需从本机安装记录确认路径。另查 WinHTTP、PAC、终端和应用自身代理。 |
| `interfaces`、`defaultRoutes` | 按接口编号与地址族关联。标准 TUN 名只是提示，接口名可改，TUN 还可能使用分段路由。检查实际目标的路由和物理口。 |
| `snapshot` | 读取默认 ProgramData 部署位置下的托盘快照。先比较带时区的 `checkedUtc` 和最近启动、切档时间。`mode` 是快照状态，`desiredMode` 是目标档位，`effectiveOutbound` 是后台报告的出站动作。未识别的字段值置 null。未覆盖组件、额外放行和规则数只代表该次检查。旧版可能没有版本或围栏字段。 |
| `files` | 检查默认位置的基线、围栏、安装清单和控制文件是否可见，列出可读的托盘与两个后台脚本的 SHA-256。脚本发现从部署根目录到目标文件间有重解析点时跳过该项，快照同样处理。此检查无法排除并发替换。对照目标版本清单，另查安装清单内容、所有者、ACL、任务及升级条件。 |
| `activeStore`、`persistentStore` | 各自应完整返回 Domain、Private、Public，否则 profiles 标为 unknown。规则查询独立记录，空结果或缺失计数字段时保留未知。启用的出站允许总数包含基线，不能据此推算额外允许。围栏数只统计指定组中启用的出站阻断规则。另核对完整签名、程序路径、包身份、接口范围和目标应用更新情况。 |

各查询按顺序执行，期间可能发生切换。只有盘点数据时，报告观察时间、缺项、风险及下一步。不要根据退出码、快照绿灯或规则数量直接宣告可升级或无泄漏。刷新任务可能提交待处理请求，不能用来代替只读核查。
