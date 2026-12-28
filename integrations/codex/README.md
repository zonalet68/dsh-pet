# Codex / DeepSeek Harness 版（独立模式 + 三家余额 + 签到守护 + 跟随 Codex 启停）

Codex 侧原本在用的那套脚本，原样放这里。宠物本体仍是 npm 包 `dsh-pet@0.4.14`，装在 `%USERPROFILE%\.codex\integrations\codex-pet`（`.codex` 自带解包目录），用它的独立模式 `lib/standalone.js` 跑成桌面透明小窗。

## 文件

| 文件 | 作用 |
| --- | --- |
| `patch-standalone-providers.mjs` | 给 `lib/standalone.js` 注入三条能力：`trae-cn` 余额路由、`qianwen-cloud` 余额路由（走本机 qianwen CLI 的 OAuth 登录态）、`codexFollowProvider()`（读 `~/.codex-session-delete/codex-plus.log` 最近一次 `protocol_proxy.upstream_request` 的 relayId，映射到在用那家）。幂等，带 marker，打过直接 `already-patched`。 |
| `start-pet.ps1` | 启动器（幂等，先探 `/health`，已跑就退出；支持 `-Port` 指定端口，优先于 runtime 文件里的端口）。 |
| `start-checkin-daemon.ps1` | 启动签到守护（幂等，按命令行里的 `pet-checkin-daemon` 判重）。 |
| `pet-checkin-daemon.mjs` | 用桌宠公开的第三方菜单 API（`POST /menu/item` 注册 + `GET /menu/events` 长轮询）在右键菜单加一项「Trae 签到」，点了就去桥接 `POST /v1/checkin` 领奖励，再 `POST /broadcast` 弹气泡；桌宠重启会重新注册。 |
| `agent-watch.ps1` | 通用跟随守护：轮询宿主进程名，宿主在跑就拉起桌宠（+ 可选伴随进程），宿主退出就优雅停掉桌宠与伴随进程；支持暂停标记。 |
| `enable-agent-watch.ps1` | 一键启用跟随 Codex 启停：写 `CodexPetWatch` 自启项并立即启动守护，移除旧的 `CodexPet` / `CodexPetCheckin`。 |
| `disable-agent-watch.ps1` | 关闭跟随：停掉守护并删除 `CodexPetWatch` 自启项（不删桌宠本体与数据）。 |

## 安装步骤

1. 拿到包体：`dsh-pet@0.4.14` 装到 `%USERPROFILE%\.codex\integrations\codex-pet`（或直接用 Codex 侧已有的 `codex-pet` 目录），确认 `lib\standalone.js` 在。
2. 打补丁：`node patch-standalone-providers.mjs`。脚本里 `root` 写死为 `%USERPROFILE%\.codex\integrations\codex-pet`，备份写到 `%USERPROFILE%\Desktop\ALL\DeepSeek harness\存档备份`（目录不存在时跳过备份，仍会打补丁）。
3. 配置：`data\main-config.jsonc`（`balanceProvider` 主页留空即“跟随”，或写成 `trae-cn` / `qianwen-cloud` / `deepseek-official`），同目录建空文件 `.enabled`。
4. 启动：`powershell -NoProfile -ExecutionPolicy Bypass -File start-pet.ps1`；需要签到菜单再运行 `powershell -NoProfile -ExecutionPolicy Bypass -File start-checkin-daemon.ps1`（启用下面的跟随守护后会自动管理签到守护，无需手动）。
5. 跟随 Codex 启停（推荐）：把本目录脚本放到你的启动器目录（例如 `%USERPROFILE%\Desktop\ALL\DeepSeek harness\扩展\codex-pet\`），在该目录运行：
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File enable-agent-watch.ps1
   ```
   脚本会写入自启项 `CodexPetWatch` 并立即启动守护（当前没开 Codex 时只空转，不会提前启动桌宠）。

## 跟随 Codex 启停

- 默认目标进程：`Codex.exe,codex-plus-plus.exe`；任一在跑就拉起桌宠，全部退出后静默停掉桌宠与 `pet-checkin-daemon`。
- 自启项 `CodexPetWatch`（`HKCU\Software\Microsoft\Windows\CurrentVersion\Run`）内容等价于：
  ```
  powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "<启动器目录>\agent-watch.ps1" -AppRoot "%USERPROFILE%\.codex\integrations\codex-pet" -StartScript "<启动器目录>\start-pet.ps1" -Targets "Codex.exe,codex-plus-plus.exe" -PauseFile "%USERPROFILE%\.codex\integrations\codex-pet\data\agent-paused" -LogFile "%USERPROFILE%\.codex\integrations\codex-pet\data\agent-watch.log" -ExtraProcessPattern "pet-checkin-daemon" -ExtraStartScript "<启动器目录>\start-checkin-daemon.ps1"
  ```
- 手动暂停跟随：创建空文件 `data\agent-paused`（守护会停掉桌宠并保持停止）；删除该文件即可恢复。彻底关闭运行 `disable-agent-watch.ps1`。
- 自定义进程名：`enable-agent-watch.ps1 -Targets "Codex.exe,你的进程.exe"`。
- 日志：`%USERPROFILE%\.codex\integrations\codex-pet\data\agent-watch.log`；排查时先看日志里的 `watch start` / `agent up, starting pet` / `agent down`。
- 旧的两条自启项 `CodexPet`（无脑开机启动桌宠）和 `CodexPetCheckin` 会被移除，避免与跟随守护抢生命周期。

## 三家余额（实测值仅供参考）

| provider id | shape | 来源 |
| --- | --- | --- |
| `trae-cn` | points | `~/.codex/data/trae-codex-bridge/config.json` 的 port/token，请求 `/v1/credits`，示例：剩余 0 / 共 5100 Credits |
| `qianwen-cloud` | custom | 本机 `qianwen` CLI：`billing balance summary`（现金）+ `benefit coupon --status active`（同学生代金券）；第 1 页代金券，第 2 页现金 |
| `deepseek-official` | money | 包内置，读 DeepSeek 官方余额（需先经 `/standalone-ai/settings` 写入 Key） |

另外包自带的 `opencode-go`、`commandcode`、`deepseek-account` 等也在 `providers` 列表里。

## 注意

- 升级或重装 `codex-pet` 后补丁会被覆盖，重跑 `patch-standalone-providers.mjs` 即可恢复全部改动（幂等）。
- `pet-checkin-daemon.mjs` 读的 runtime 路径也写死在 `%USERPROFILE%\.codex\integrations\codex-pet\data\standalone-runtime.json`，搬目录要同步改。
- 和豆包版不要同时开：同一个 3080 端口只能有一只桌宠。
- 这套是直接改构建产物的应对方案（包内缺 `tsconfig.json`，`tsdown` 装不起来，无法重新编译）；上游若后续把 `trae-cn` 路由和千问云路由编进 `lib`，可自行简化补丁。

## 来源与许可

基于 [PC2005-cloud/dsh-pet](https://github.com/PC2005-cloud/dsh-pet)（MIT License，Copyright (c) 2026 PC2005-cloud），遵循其 MIT 许可，完整文本见仓库根目录 [LICENSE](../../LICENSE)。本目录只是运行时脚本，不修改上游源码。
