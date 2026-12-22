# G7Pro Bridge

让 **GameSir G7 Pro** 手柄在 macOS 上通过 [PlayCover](https://github.com/PlayCover/PlayCover) 运行的 iPad 游戏里可用。支持蓝牙和 2.4G 接收器，摇杆与扳机均为模拟量。

macOS 会把 G7 Pro 识别成媒体键设备，所以游戏看不到它。G7Pro Bridge 是一个菜单栏 App，它把 PlayCover 使用的 PlayTools 换成改版，由改版在游戏进程内直接读取手柄，再以 Xbox 手柄的形式交给游戏。不需要关闭 SIP，退出 App 时自动还原原版。

**[下载最新版](https://github.com/wing-kai/gamesir-g7pro-macos-bridge/releases/latest)**

## 安装

需要 Apple Silicon Mac、macOS 14 或更高版本，以及至少运行过一次的 PlayCover 3.1.0 或 4.0（prerelease）。

1. 从 [Releases](https://github.com/wing-kai/gamesir-g7pro-macos-bridge/releases/latest) 下载 `G7ProBridge-<版本号>.zip`，解压后把 `G7ProBridge.app` 拖进「应用程序」。
2. 打开 App。它没有经过 Apple 公证，首次打开会被系统拦下，需要到 系统设置 → 隐私与安全性 里点「仍要打开」。

## 使用

1. 打开 PlayCover，关闭目标游戏的键位映射，否则会与手柄冲突。
2. 打开 G7Pro Bridge，伪装会自动启用。
3. 连接手柄，启动游戏。

PlayCover 每次启动都会把 PlayTools 换回原版，所以要先打开它，再启用伪装。如果顺序反了，在菜单栏重新开启伪装即可。伪装开关只对之后启动的游戏生效，已在运行的游戏需要重启。

- **改版版本**：默认按已安装的 PlayCover 自动选择，也可以在 设置 → 状态 里手动指定。
- **控制中心开关**（macOS 26+）：在控制中心的「编辑控制」里搜索「G7 Pro」并添加。
- **URL**：`g7probridge://enable`、`disable`、`toggle`、`settings`，可用于快捷指令。
- **输入监控权限**：只有设置里的「输入测试」页需要，伪装功能本身不需要。
- **界面语言**：按系统的首选语言自动选择。中文（不分简繁）显示简体，日语显示日语，其余显示英语。

## 更新

App 会自动检查更新，也可以在 设置 → 关于 里点「检查更新…」，自动检查可在同一处关闭。

## 已知限制

- 启用伪装后，即使没有连接 G7 Pro，游戏里也会出现一只不响应的手柄。
- 启用伪装时，游戏可能看不到其他手柄。
- 2.4G 模式下 Home 键不可用；Share 键在两种连接下都不可用。
- L5、R5 和两个背键默认不产生信号，需要先在 GameSir 的配置软件里为它们绑定功能。

## 许可

- G7Pro Bridge App 本体：Copyright © 2026 wing-kai，保留所有权利。已发布的 v1.0 仍按 GNU AGPL v3 授权。
- App 内含的改版 PlayTools：[GNU AGPL v3](LICENSE)，补丁与构建脚本在 [playtools/](playtools)。

内含的第三方组件及其许可见 [THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt)。

## 致谢

- [PlayCover](https://github.com/PlayCover/PlayCover)（GPL-3.0）与 [PlayTools](https://github.com/PlayCover/PlayTools)（AGPL-3.0）：改版基于 PlayTools 制作。
- [Sparkle](https://github.com/sparkle-project/Sparkle)（MIT）：检查更新。
- [CCController](https://github.com/slembcke/CCController)：「IOKit 读取 HID + 伪造 GCController」这一思路的先例。
