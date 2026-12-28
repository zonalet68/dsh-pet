# dsh-pet 的两个版本：豆包版 · Codex 版

> **来源与许可**：上游仓库是 [PC2005-cloud/dsh-pet](https://github.com/PC2005-cloud/dsh-pet)（MIT License，Copyright (c) 2026 PC2005-cloud）。本分支 `doubao-codex` 是它的 fork，只新增本 `integrations/` 目录（豆包版与 Codex 版的接入脚本、插件清单及文档），未修改上游源码；沿用上游 MIT 许可，完整许可文本见仓库根目录 [LICENSE](../LICENSE)。

本分支（`doubao-codex`）在 dsh-pet 0.4.14 之上同时放了两套接入方式。两边跑的是同一只桌宠（独立模式 `node lib/standalone.js --port <端口>`，Electron 透明置顶窗，默认端口 3080），区别只在「谁装、谁管、装到哪」。

| 版本 | 目录 | 适用 | 入口 |
| --- | --- | --- | --- |
| 豆包工作版（桌宠管家） | [`doubao/`](doubao/) | 豆包工作版用户：一句话装 / 停 / 查余额 / 换供应商 / 卸载 | 豆包插件 `doubao-desktop-pet`，技能 `desktop-pet`，脚本全在 `skills/desktop-pet/scripts/` |
| Codex / DeepSeek Harness 版 | [`codex/`](codex/) | 本机已在跑 Codex++、Trae 桥接、千问云 CLI 的开发者 | `start-pet.ps1` + `patch-standalone-providers.mjs` + `start-checkin-daemon.ps1` + `enable-agent-watch.ps1` |

## 随 Agent 启停（两个发布版本都内置）

两个版本默认都带通用守护脚本 `agent-watch.ps1`：它随 Windows 登录启动，每 2 秒检查一次宿主 Agent 进程——Agent 在跑就拉起桌宠，Agent 退出就优雅停掉桌宠；下次 Agent 再启动会重新拉起，并记住上次端口。同一个桌宠目录只会有一个守护进程。

### 豆包版（全自动，装完即生效）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File skills\desktop-pet\scripts\install.ps1
```

- 默认注册自启项 `DoubaoDesktopPetWatch`（`HKCU\...\Run`），目标是 `DoubaoWork.exe`；安装脚本自检完成后立刻启动守护。
- 关掉豆包工作 → 2 秒内桌宠退出；重新打开豆包工作 → 桌宠自动回来。
- 用户手动 `petctl.ps1 stop` 会写暂停标记 `data\agent-paused` 并停桌宠（守护不会立刻拉回）；`petctl.ps1 start` 删除标记并恢复跟随。`petctl.ps1 status` 会显示「跟随 Agent 启停：已启用/未启用/已手动暂停」。
- 卸载 `petctl.ps1 uninstall -Yes` 会先杀守护，再停桌宠，并删掉 `DoubaoDesktopPetWatch` 与 `DoubaoDesktopPet` 两个自启项。
- 不想跟随（保留旧的开机常驻行为）：`install.ps1 -NoFollowAgent`；想改成别的进程名：`install.ps1 -WatchTargets "DoubaoWork.exe"`。
- 日志：`%LOCALAPPDATA%\DoubaoDesktopPet\node_modules\dsh-pet\data\agent-watch.log`。

### Codex 版（一条命令启用）

在 Codex 启动器目录（如 `%USERPROFILE%\Desktop\ALL\DeepSeek harness\扩展\codex-pet\`，需含 `agent-watch.ps1`、`start-pet.ps1`、`start-checkin-daemon.ps1`）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File enable-agent-watch.ps1
```

- 脚本会写自启项 `CodexPetWatch`，目标默认 `Codex.exe,codex-plus-plus.exe`（Codex 主程序或 Codex++ 任一在跑就拉起桌宠），并移除旧的 `CodexPet`、`CodexPetCheckin`。
- 同时把 `pet-checkin-daemon`（Trae 签到守护）纳入同一生命周期：桌宠在它才在，桌宠停它也停，桌宠重新拉起后自动补起。
- 立即生效，不需要重启：Codex 当前没开时守护只空转（不启动桌宠），打开 Codex 后自动拉起。
- 手动暂停/恢复跟随：写/删 `%USERPROFILE%\.codex\integrations\codex-pet\data\agent-paused`，或运行 `disable-agent-watch.ps1` 彻底关闭跟随（移除 `CodexPetWatch`，保留桌宠本体与数据）。
- 日志：`%USERPROFILE%\.codex\integrations\codex-pet\data\agent-watch.log`。

### 给其他 Agent 的实现约定

- 守护脚本统一为 `agent-watch.ps1`，参数：`-AppRoot <桌宠程序根>`、`-StartScript <启动器.ps1>`、`-Targets <进程名逗号分隔>`、`-PauseFile <暂停标记文件>`、`-LogFile <日志>`、`-ExtraProcessPattern <额外伴随进程正则>`、`-ExtraStartScript <额外启动器>`；支持 `-Once`、`-MaxSeconds` 便于验证。
- 启动子进程必须用 `Start-Process -WindowStyle Hidden` 异步拉起，不要用 `& powershell.exe ... | Out-Null`（子进程里的桌宠会继承管道句柄导致守护卡住）。
- 判断进程用不带 `.exe` 的名字（`Get-Process -Name 'Codex'`），`Get-Process -Name 'Codex.exe'` 会返回空。
- 桌宠 `/shutdown` 后会删除 `data\standalone-runtime.json`，重新拉起时守护需显式传 `-Port`（启动器都支持 `-Port`）。
- 验证方法：把 `-Targets` 临时指到一个假进程（例如复制 `ping.exe` 为 `pet-dummy-agent.exe` 并运行），确认假进程在时 `/health` 可达、退出后端口释放；验证完把 Run 项改回真实目标。

## 共同点

- 都基于 npm 包 `dsh-pet@0.4.14` 的独立模式（`lib/standalone.js`），桌面透明置顶小窗，托盘 + 右键菜单，右键「查询列表」可切余额来源。
- 都不改上游源码，只给构建产物 `lib/standalone.js` 打补丁，注入两家可选余额路由，**本机有对应依赖才注册，缺了不报错**：
  - `trae-cn`：读 `~/.codex/data/trae-codex-bridge/config.json` 取端口与 token，请求 `/v1/credits`。
  - `qianwen-cloud`：起子进程跑本机 `qianwen` CLI（复用其 OAuth 登录态，不碰 API Key），`billing balance summary` 取现金 + `benefit coupon --status active` 取代金券，拼成两页气泡（第 1 页代金券，第 2 页现金）。
- 原包自带的通用余额来源（DeepSeek 官方、opencode Go、commandcode、DSH 账号等）照常可用。

## 区别

- 豆包版：装到 `%LOCALAPPDATA%\DoubaoDesktopPet`，自启项 `DoubaoDesktopPetWatch`（默认跟随豆包；`-NoFollowAgent` 时为旧自启项 `DoubaoDesktopPet`），由豆包对话里的技能脚本管理，面向普通用户，一条命令安装/卸载。
- Codex 版：沿用 `~/.codex/integrations/codex-pet`，自启项 `CodexPetWatch`（跟随 Codex/Codex++，兼容旧 `CodexPet` / `CodexPetCheckin` 会被替换），额外带 `codexFollowProvider()`（余额跟随 Codex++ 网关当前在用的那一家）和右键「更多 → Trae 签到」守护。

## 注意

- 两版不要同时开：同一个 3080 端口只能有一只桌宠在跑（可用 `-Port` 改端口）。
- 升级或重装 `dsh-pet` 后，构建产物会被覆盖，重跑对应版本的补丁脚本即可恢复（幂等，自动备份）。
- 桌面小窗的渲染层（Electron 助手）由 `standalone.js` 首次启动时自动下载，默认版本 45.5.0，走 npmmirror 镜像；本机已有 `~/.dsh/electron/electron.exe` 时会复用。
