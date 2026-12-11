---
name: windows-network-guard
description: 在 Windows x64 上只读盘点、迁移或排查 v2rayN/Xray 的系统代理与 TUN 双模式断网保护、Defender 防火墙、应用围栏和 GuardTray。适用于新机分阶段部署、旧版升级、额外放行告警、代理故障、DNS 与浏览器泄漏核查、停核验收和离线恢复。
metadata:
  version: "2.0.0-rc.5"
---

# Windows 双模式网络保护

先确定用户要盘点、修复、迁移还是实测。默认只读。安装技能只提供资料和工具。新机按[首装流程](references/fresh-install.md)建立基线、安装兼容托盘、初始化围栏并升级。单独的 V2 安装器仍要求已有兼容部署。全链路尚未在独立机器实测。不要把参考机器的通过结果转移到目标机。

## 新机和已有机器共用入口

从经过可信外层摘要验证的技能目录运行 [Prepare-Guard.ps1](scripts/Prepare-Guard.ps1)。无参仅核对技能并输出[目标机计划](references/plan.md)。需准备材料时按[首装手册](references/fresh-install.md)另指定全新的本地目录。先按[客户端设置](references/client-settings.md)核对代理、恢复入口及业务依赖。只读请求不要传写入参数。

对确认干净的目标，按[基线](references/baseline.md)审阅实际影响、限时应用、独立验收后提交。接着按[托盘阶段](references/tray-stages.md)完成所缺阶段。已有系统按实际状态续跑。出现回退、遗留标记、未核实权限或证据矛盾时停止写入，先排查。不要直接执行旧资料包中的自动提交样例。

## 从当前机器出发

1. 按[盘点指南](references/inventory.md)使用[只读脚本](scripts/Inspect-Guard.ps1)或等效查询。记录权限缺口、时间、代理入口、物理接口、默认路由、任务和两套策略。只读阶段不启动 Refresh，它可能执行待处理请求。不要在聊天、日志或发布包披露节点、订阅、账户标识、原始抓包或完整配置。
2. 分开报告代理模式、保护档位和证据时间。G 关闭 TUN 并使用系统代理，T 开启 TUN。任一模式都可以保持默认出站 Block。若监听、接口、路由与快照矛盾，标为待核实。托盘实时模式、后台上次核验和实际流量分别取证。
3. 对会改动系统、账户指令、代理、任务、规则或产生对外流量的测试，核对本次授权、影响、退出条件及恢复办法。已有明确授权就在范围内执行。中断网络前保证有本地或独立恢复途径。仅靠远程桌面时，提交前另验外部新连接。不要为了连通临时放宽整机策略。
4. 输出已确认事实、未知项、建议变更和恢复点。发生变化后回读实际配置并复测受影响路径。清理本次临时项，逐项说明残留。只读请求到此结束。

## 按任务选读

| 任务 | 操作入口 |
|---|---|
| 首装、旧版迁移、围栏初始化、托盘升级 | 新机按上述顺序操作。已有部署核对[兼容条件](references/migration-v2.md)，再从已确认的阶段继续。 |
| 双模式切换、Codex 重连、节点同步和私网 DNS | RC5 随包 V2 托盘支持选中节点和全部节点离线同步。先按[托盘阶段](references/tray-stages.md)登记本机目录、模板与校验资产，再按[运行与排障](references/modes.md)核对两份模板。解析策略见 [DNS 和首跳加密](references/dns-and-upstream-audit.md)。 |
| 应用更新后额外 Allow、围栏路径缺口、Tun-Out 告警 | 按[定点排查](references/post-update-audit.md)核实包族、所有者和当前程序路径，分别签收规则签名与应用覆盖。G 下核实离线锚点，T 下核实活跃绑定。程序信任见[路径权限](references/xray-trust-and-recovery.md)。 |
| 停核、恢复、双栈或浏览器验收 | [验收矩阵及记录格式](references/acceptance.md)。按获准范围执行并标注缺测项。 |
| 断网、配置或版本回退 | [分层恢复](references/recovery-v2.md) |
| 用户明确希望长期约束其他会话 | [可选账户规则](references/optional-consent.md)。仅提供审阅，单独确认目标及差异后才写入。 |

## 选择版本

先核对[来源、版本与摘要](references/release.md)。从可信副本运行[离线校验](scripts/Test-Package.ps1)。校验通过只说明与清单一致。核实独立取得的外层摘要后，再按任务选择[旧版参考包](assets/guard-kit.zip)或[候选升级包](assets/guard-kit-v2.zip)。不要混用两个版本的程序、控制文件或回退资料。技能更新、托盘更新、代理模板部署分别记录。
