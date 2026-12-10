# Windows 双模式断网保护 Skill

**2.0.0-rc.3 · 预发布版**　适用于 Windows x64 上的 v2rayN、Xray 和 Windows Defender 防火墙。独立电脑的完整安装、断网和自动回退仍待实测。建议先在可以恢复的测试机试用。

[下载独立 Skill 包](https://github.com/gaoda7758-wq/windows-network-guard/raw/main/dist/windows-network-guard-2.0.0-rc.3.zip) · [SHA-256](dist/windows-network-guard-2.0.0-rc.3.zip.sha256) · [新机部署](windows-network-guard/references/fresh-install.md) · [原版存档](https://github.com/gaoda7758-wq/windows-network-guard/tree/8047500d2c160f6ffefa3b0a222dfdfc53b804b5)

## 先只读检查

将下面这段话交给支持 GitHub 技能安装的智能体。

> 从 https://github.com/gaoda7758-wq/windows-network-guard 的 main 分支安装 windows-network-guard 子目录中的 Skill。已有同名技能时先备份，避免混装。确认读取到 2.0.0-rc.3 后，只读盘点这台电脑。列出兼容条件、未知项、断网风险和恢复方法。不要提权、联网探测或部署网络配置。

也可以手动安装。

1. 下载上方独立 ZIP。用 PowerShell 的 `Get-FileHash -Algorithm SHA256` 核对压缩包。RC3 摘要为 `473735D8F8D9BB7B7B544C9EDE7D864BA599C3A7B4A6F3136B68C7A96F71E3F6`。
2. 解压后将完整的 `windows-network-guard` 目录放入智能体的技能目录。Codex 默认使用 `%USERPROFILE%\.codex\skills`。设置过 `CODEX_HOME` 时使用其下的 `skills`。若下载整个仓库，只取含 [SKILL.md](windows-network-guard/SKILL.md) 的子目录。
3. 新建会话，输入“使用 $windows-network-guard 只读检查本机”。也可以在技能目录用普通权限的 64 位 Windows PowerShell 5.1 运行 `.\scripts\Prepare-Guard.ps1`。无参数时只校验文件并输出计划。

安装 Skill 不会启用断网保护，也不会自动升级已有托盘。更新技能前请备份旧目录。恢复旧技能只影响智能体资料，已应用的网络策略需要[单独恢复](windows-network-guard/references/recovery-v2.md)。

## RC3 新增与改进

| 使用场景 | 操作与文档 |
|---|---|
| 换电脑 | [识别目标机状态](windows-network-guard/references/plan.md)，分别核对程序路径、网卡和缺少的组件 |
| 从零部署 | [预览防火墙基线](windows-network-guard/references/baseline.md)，限时应用，实测通过后再提交 |
| 已有托盘 | [按阶段检查和升级](windows-network-guard/references/tray-stages.md)，预览应用围栏，遇到未知版本停止写入 |
| 日常使用 | [区分系统代理 G 和 TUN 模式 T](windows-network-guard/references/modes.md)，分别检查实际流量和保护状态 |
| 客户端适配 | [核对节点、DNS、浏览器和 AI 应用](windows-network-guard/references/client-settings.md)，保留目标机自己的凭据 |
| 验收与排障 | [测试停核、恢复、重启和应用分流](windows-network-guard/references/acceptance.md)，排查[更新后的额外放行](windows-network-guard/references/post-update-audit.md) |

## 实际部署前必读

**应用首装基线可能立即断网。** 它会停用现有已启用的本地入站和出站允许规则，并将三个防火墙配置文件的默认出站设为阻止。远程桌面、共享、更新和在线助手都可能中断。先准备本地控制台、可恢复镜像和离线恢复说明。默认 15 分钟回退可能需要人工处理，提交后该回退窗口结束。

当前首装脚本要求原生 Windows PowerShell 5.1、默认 `C:\ProgramData`、单个 Xray、在线 `xray_tun` 和 `127.0.0.1:10808`。先配置客户端，再建立基线、安装兼容托盘、初始化围栏并升级。已有部署按[迁移说明](windows-network-guard/references/migration-v2.md)继续。不要直接双击内层升级器做首装。

## 验证范围

Windows PowerShell 5.1 和 PowerShell 7 均通过打包校验、只读准备及模拟检查。每个环境完成 98 项规划、基线与阶段检查，另测 11 种文件异常。未验证独立机器上的完整部署和真实回退。请按目标机的实测结果判断保护范围。

[版本与组件摘要](windows-network-guard/references/release.md)中的“本地候选版”指打包时的验证状态。公开包保留原始测试字节。Skill 版本与托盘版本独立。反馈问题时请隐去订阅、节点、密钥、个人路径和原始网络记录。
