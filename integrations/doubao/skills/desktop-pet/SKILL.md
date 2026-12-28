---
name: desktop-pet
description: 在用户本机安装、启停和维护桌面桌宠（dsh-pet 独立模式），查看/切换余额来源，卸载清理。用于“给我装个桌宠”“桌宠不见了/关掉了”“看看还剩多少额度”“换一家余额”“把桌宠卸了”等请求；仅支持 Windows。
metadata:
  display_name: 桌面桌宠
  display_description: 装一只常驻桌面的透明小窗桌宠，支持启停、余额查看与供应商切换、一键卸载，数据全部留在本机。
---

# 桌面桌宠

用宿主的终端执行本 Skill `scripts/` 下的 PowerShell 脚本，完成桌宠的安装与日常操作。安装目录固定为 `%LOCALAPPDATA%\DoubaoDesktopPet`（可用环境变量 `DOUBAO_PET_ROOT` 覆盖），程序来自 npm 包 `dsh-pet`，桌面小窗由 Electron 渲染，首次启动会自动下载 Electron（约 100 MB，来自 npmmirror）。

| 用户要做的事 | 执行 |
| --- | --- |
| 装桌宠 | `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/install.ps1`（默认跟随豆包工作启停：豆包在桌宠在，豆包退桌宠退） |
| 只装不启动 | 同上，加 `-NoStart`；不想开机自启再加 `-NoAutoStart` |
| 不跟随豆包启停（保持常驻） | 同上，加 `-NoFollowAgent` |
| 改宠物名字 / 端口 | `install.ps1 -PetName "名字" -Port 3080` |
| 看是否在跑 | `scripts/petctl.ps1 status`（同时显示跟随状态） |
| 启动 / 停止 / 重启 | `scripts/petctl.ps1 start` / `stop` / `restart` |
| 看余额 | `scripts/petctl.ps1 balance`，指定一家用 `scripts/petctl.ps1 balance trae-cn` |
| 列出可用余额来源 | `scripts/petctl.ps1 providers` |
| 固定余额来源 | `scripts/petctl.ps1 provider qianwen-cloud` |
| 卸载 | `scripts/uninstall.ps1 -Yes` |

安装完成后告诉用户三件事：桌宠出现在屏幕右上角、右键菜单可以“查询列表”切余额来源、托盘菜单可以退出；安装目录和卸载方式一并说明。默认模式由 `agent-watch.ps1` 守护：它随开机启动，检测到豆包工作进程（`DoubaoWork.exe`）在跑才拉起桌宠，豆包工作退出后自动关闭桌宠；用户手动 `stop` 会写入暂停标记、`start` 会清除并恢复跟随，`uninstall` 会连同守护进程和自启项一起清掉。

## 余额来源

内置通用来源（DeepSeek 官方、opencode Go 等）由桌宠本身提供；本插件额外补两家可选来源，**本机有对应依赖才生效**，没有就自动跳过：

- `trae-cn`：需要本机有 Trae 桥接（`~/.codex/data/trae-codex-bridge/config.json` 且进程在跑）。
- `qianwen-cloud`：需要本机有千问云 CLI（`npm i -g @qianwenai/qianwen-cli` 且已 `qianwen auth login`），气泡会分两页显示代金券与现金。

安装脚本会自动探测并写入默认来源；用户想改就让他右键“查询列表”，或由本 Skill 用 `provider` 命令改配置。某家余额报错时先看是不是对应依赖没登录/没启动，不要直接改代码。

## 执行边界

- 缺少必需文件或路径不存在时，告知用户并请其补充。不扫描 `~/Downloads`、`~/Desktop` 等目录，不跨设备查找。
- 缺少必需参数时先问用户，不按定位或历史信息猜测；用户没给名字就用默认值，不要编造。
- 未安装 Node.js、npm 安装失败或没有终端权限时，说明原因和解决路径，不改用其他机器或伪造“已安装”。
- 安装、启动、卸载都会改动用户机器（写 `%LOCALAPPDATA%`、注册 `HKCU` 开机自启项）。只在用户明确要求时执行；卸载前确认，不要顺手清理用户其他文件。
- 跟随功能依赖本机存在 `DoubaoWork.exe` 进程；若用户希望桌宠脱离豆包常驻（例如关掉豆包还留着），安装时加 `-NoFollowAgent`。
- 非 Windows 系统直接说明暂不支持，不做替代实现。
