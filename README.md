# Windows 断网保护 Skill

这个 skill 帮助智能体在 Windows x64 电脑上复现或排查 v2rayN/Xray TUN 断网保护。它附有托盘安装程序、源码和脱敏部署范例，支持自定义定时暂停、无限期暂停、立即恢复、每日复查及额外出站规则提醒。

## 在另一台电脑上使用

1. 使用有权访问本私有仓库的 GitHub 账户，克隆仓库或下载并解压 ZIP。
2. 将仓库里的整个 `windows-network-guard` 子目录放入智能体的技能目录。Codex 的默认位置是 `%USERPROFILE%\.codex\skills\windows-network-guard\SKILL.md`；如自定义了 `CODEX_HOME`，使用其下的 `skills` 目录。重新启动会话，使新技能可被发现。
3. 在对话里发送：

   > 使用 $windows-network-guard 只读盘点这台机器。请列出适用条件、将要修改的项目、可能中断的连接和回滚方案，等我明确同意再部署。

其他支持文件式技能的智能体可使用自己的技能目录；也可以让智能体直接读取 [SKILL.md](windows-network-guard/SKILL.md)。安装 skill 只提供操作指导和资料。新机部署时须先生成并验收该机自己的防火墙基线，然后安装托盘。
