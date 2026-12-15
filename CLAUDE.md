# CLAUDE.md

本仓库的统一工程规范在 [AGENTS.md](AGENTS.md)。Claude Code 开始任何任务前必须显式读取并遵守它；本文件只补充 Claude Code 的工具差异，不复制规则。

- Claude Code 会自动加载 `CLAUDE.md`，但不会自动加载 `AGENTS.md`，因此每次任务开始时先读取同目录的 `AGENTS.md`。
- 遵循 `AGENTS.md` 的 Git 分支、worktree、验证与 CI 生命周期、公共 API、验证和交付状态规则；不要自行启动其他 Agent，也不要绕过审批或沙箱边界。
- 如果有其他工具专属文件（如 `.codex/`、本地未跟踪指引）与本文件不同，以本仓库 `AGENTS.md` 和用户当前指令为准。
