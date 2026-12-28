# dsh-pet 的两个版本：豆包版 · Codex 版

> **来源与许可**：上游仓库是 [PC2005-cloud/dsh-pet](https://github.com/PC2005-cloud/dsh-pet)（MIT License，Copyright (c) 2026 PC2005-cloud）。本分支 `doubao-codex` 是它的 fork，只新增本 `integrations/` 目录（豆包版与 Codex 版的接入脚本、插件清单及文档），未修改上游源码；沿用上游 MIT 许可，完整许可文本见仓库根目录 [LICENSE](../LICENSE)。

本分支（`doubao-codex`）在 dsh-pet 0.4.14 之上同时放了两套接入方式。两边跑的是同一只桌宠（独立模式 `node lib/standalone.js --port <端口>`，Electron 透明置顶窗，默认端口 3080），区别只在「谁装、谁管、装到哪」。

| 版本 | 目录 | 适用 | 入口 |
| --- | --- | --- | --- |
| 豆包工作版（桌宠管家） | [`doubao/`](doubao/) | 豆包工作版用户：一句话装 / 停 / 查余额 / 换供应商 / 卸载 | 豆包插件 `doubao-desktop-pet`，技能 `desktop-pet`，脚本全在 `skills/desktop-pet/scripts/` |
| Codex / DeepSeek Harness 版 | [`codex/`](codex/) | 本机已在跑 Codex++、Trae 桥接、千问云 CLI 的开发者 | `start-pet.ps1` + `patch-standalone-providers.mjs` + `start-checkin-daemon.ps1` |

## 共同点

- 都基于 npm 包 `dsh-pet@0.4.14` 的独立模式（`lib/standalone.js`），桌面透明置顶小窗，托盘 + 右键菜单，右键「查询列表」可切余额来源。
- 都不改上游源码，只给构建产物 `lib/standalone.js` 打补丁，注入两家可选余额路由，**本机有对应依赖才注册，缺了不报错**：
  - `trae-cn`：读 `~/.codex/data/trae-codex-bridge/config.json` 取端口与 token，请求 `/v1/credits`。
  - `qianwen-cloud`：起子进程跑本机 `qianwen` CLI（复用其 OAuth 登录态，不碰 API Key），`billing balance summary` 取现金 + `benefit coupon --status active` 取代金券，拼成两页气泡（第 1 页代金券，第 2 页现金）。
- 原包自带的通用余额来源（DeepSeek 官方、opencode Go、commandcode、DSH 账号等）照常可用。

## 区别

- 豆包版：装到 `%LOCALAPPDATA%\DoubaoDesktopPet`，自启项 `DoubaoDesktopPet`，由豆包对话里的技能脚本管理，面向普通用户，一条命令安装/卸载。
- Codex 版：沿用 `~/.codex/integrations/codex-pet`，自启项 `CodexPet` / `CodexPetCheckin`，额外带 `codexFollowProvider()`（余额跟随 Codex++ 网关当前在用的那一家）和右键「更多 → Trae 签到」守护。

## 注意

- 两版不要同时开：同一个 3080 端口只能有一只桌宠在跑（可用 `-Port` 改端口）。
- 升级或重装 `dsh-pet` 后，构建产物会被覆盖，重跑对应版本的补丁脚本即可恢复（幂等，自动备份）。
- 桌面小窗的渲染层（Electron 助手）由 `standalone.js` 首次启动时自动下载，默认版本 45.5.0，走 npmmirror 镜像；本机已有 `~/.dsh/electron/electron.exe` 时会复用。
