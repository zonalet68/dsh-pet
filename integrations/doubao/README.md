# 桌宠管家（doubao-desktop-pet）· 豆包工作版

在豆包工作版里给用户装一只桌面桌宠：常驻桌面的透明小窗、托盘、右键菜单，右键「查询列表」可切余额来源。这是标准协议插件形态，可直接用 `dbx` 上传/分享给其他人安装。

## 用法

装好后在对话里说「给我装个桌宠」「桌宠关了」「看看还剩多少额度」「把桌宠卸了」，豆包会调用本插件里的 `desktop-pet` 技能，用 PowerShell 完成安装、启停、余额查询和卸载。

## 组成

- `plugin.json`：插件清单（名称 `doubao-desktop-pet`，显示名「桌宠管家」）。
- `skills/desktop-pet/SKILL.md`：技能说明与命令表。
- `skills/desktop-pet/scripts/install.ps1`：装 `dsh-pet`（npm 包，0.4.14）到 `%LOCALAPPDATA%\DoubaoDesktopPet`，写配置、打余额补丁、注册开机自启、启动自检。
- `skills/desktop-pet/scripts/petctl.ps1`：`status / start / stop / restart / providers / balance / provider / config / uninstall`。
- `skills/desktop-pet/scripts/patch-providers.mjs`：给构建产物注入可选的 Trae CN、千问云余额路由（本机没有对应桥接或 CLI 时自动跳过）。
- `skills/desktop-pet/scripts/start-pet.ps1`、`uninstall.ps1`：启动器与卸载入口。

## 边界

- 仅 Windows；需要本机 Node.js 20+（建议 22）。
- 安装会写 `%LOCALAPPDATA%` 和 `HKCU\...\Run\DoubaoDesktopPet` 自启项；卸载会清理这两处。
- 首次启动会自动下载 Electron（约 100 MB，npmmirror），之后复用缓存。
- 余额：内置 DeepSeek 官方等通用来源；Trae CN 需要本机有 Trae 桥接且进程在跑，千问云需要本机 `@qianwenai/qianwen-cli` 已登录。缺依赖只是少一家，不影响其他功能。
- 两版不要同时开，3080 端口只能有一只桌宠在跑。

## 图标

`com.doubao/assets/icon.jpg`（512×512 JPEG，约 72 KB）没有随仓库分发，原因：GitHub 文本接口传二进制不便。标准协议插件的主图标是**可选**项，缺省会用客户端默认图标，不影响安装使用。要还原原图标，任选其一：

- 字节级一致的原始文件在已上传的个人版插件包里（资源 ID `557887489282`，或插件分享链接）；
- 或从源地址下载：<https://aka.doubaocdn.com/s/lAdu5jiJKc>，缩放成 512×512 存为 `com.doubao/assets/icon.jpg`（≤500 KB）。

## 发布

本目录就是 `dbx` 工程根：

```powershell
dbx upload --source personal   # 上传到个人版
dbx share                      # 生成分享链接
```

## 来源与许可

本插件只是给 [PC2005-cloud/dsh-pet](https://github.com/PC2005-cloud/dsh-pet)（MIT License，Copyright (c) 2026 PC2005-cloud）的 npm 包 `dsh-pet@0.4.14` 做一层安装/管理外壳，未修改上游源码；桌面宠物本体及其许可归上游作者，沿用 MIT，完整文本见仓库根目录 [LICENSE](../../LICENSE)。
