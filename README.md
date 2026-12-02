# Windows 断网保护 Skill

这个 skill 帮助智能体在 Windows x64 电脑上复现或排查 v2rayN/Xray TUN 断网保护。它附有托盘安装程序、源码和脱敏部署范例，支持自定义定时暂停、无限期暂停、立即恢复、每日复查及额外出站规则提醒。

## 从 GitHub 安装

本仓库已公开，可以匿名读取和下载。技能实际位于 `windows-network-guard/` 子目录，入口是该目录的 `SKILL.md`；仓库根目录不是技能目录。

- 仓库：https://github.com/gaoda7758-wq/windows-network-guard
- 技能目录：https://github.com/gaoda7758-wq/windows-network-guard/tree/main/windows-network-guard
- 入口文件：[SKILL.md](windows-network-guard/SKILL.md)

1. 克隆仓库，或通过 GitHub 的 **Code → Download ZIP** 下载并解压。
2. 将仓库里的整个 `windows-network-guard` 子目录放入目标智能体实际使用的 profile 技能目录，保留内部资源的相对布局。Codex 默认入口为 `%USERPROFILE%\.codex\skills\windows-network-guard\SKILL.md`；自定义 `CODEX_HOME` 时使用其下的 `skills` 目录。其他智能体使用其产品支持的实际目录，不套用 Codex 路径。
3. 按目标产品要求刷新技能、开启新会话或重新启动，并核实它能够发现技能名称。如果已有同名技能，先比较和备份再按明确范围更新，不静默覆盖。
4. 在对话里发送：

   > 使用 $windows-network-guard 只读盘点这台机器。请列出适用条件、将要修改的项目、可能中断的连接和回滚方案，等我明确同意再部署。

使用现有 `skill-installer` 的 `install-skill-from-github.py` 时，选择以下参数，脚本位置取目标环境中实际安装的位置：

```text
--repo gaoda7758-wq/windows-network-guard --path windows-network-guard --ref main
```

也可将上面的技能目录 URL 交给支持 GitHub 技能安装的智能体。仅支持文件式技能的智能体可直接读取入口及其引用资源；不支持该技能格式时应如实说明限制。

## 安装与部署的边界

安装 skill 只提供操作指导和资料，不等于授权运行部署脚本或托盘安装程序，不写入全局授权文件，也不修改电脑的网络、安全和计划任务配置。新机部署前仍须只读盘点，取得本人对具体变更的同意，生成并验收该机自己的防火墙基线后再安装托盘。

## 如果仍然返回 404

仓库公开之前，无读取权限的网页请求、API 或智能体可能返回 404。公开后仍遇到错误时，先核对仓库地址、`main` 分支和 `windows-network-guard/` 子目录，再检查目标环境是否能够正常访问 GitHub；不要仅凭一次 404 认定仓库不存在。

公开读取本仓库不需要访问令牌。不要将令牌粘贴到聊天或安装命令里，也不要为了排查自行改变仓库可见性或本机网络、安全配置。

## 离线安装到其他智能体

1. 下载完整仓库 ZIP 或取得独立技能 ZIP，将附件交给目标智能体。独立技能包顶层应为 `windows-network-guard/`；GitHub 的整个仓库 ZIP 还会多一层仓库目录。
2. 让目标智能体读取 `SKILL.md`，确认自己的 profile 与技能目录。保留 `SKILL.md`、`references/`、`assets/` 和 `agents/` 的相对布局，将整个技能文件夹安装进去，避免重复嵌套同名文件夹。
3. 按产品实际加载方式刷新或开启新会话，并报告最终安装路径和技能识别结果。安装文件成功与技能已经加载是两项不同的验证。
4. 只安装技能资料，不运行 `guard-kit.zip` 中的部署或托盘安装程序，不合并技能内的可选全局授权规则；真正部署仍按上一节取得具体同意。
