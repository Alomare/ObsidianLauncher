---
title: Linux 与掌机
group: 了解各标签页
summary: Linux、Steam Deck 游戏模式和 DroidDeck 上的 Obsidian，以及在小触摸屏上有哪些变化。
---

Obsidian 可以在 Linux 上运行（测试阶段），功能与 Windows 版相同：部署、存档、应用内更新和 Commander。HELLDIVERS 通过 Proton 运行，Obsidian 会在 Steam 库中找到游戏和 Proton 前缀，无论 Steam 是作为系统软件包、Flatpak 还是 Snap 安装。

## 安装 {#installing}

| 下载 | 适用于 |
|---|---|
| `Obsidian.Launcher_<version>_amd64.AppImage` | 任何发行版、SteamOS 和 DroidDeck。允许它作为程序运行（`chmod +x`，或文件属性中的权限标签页），然后启动。在 Ubuntu 24.04 及更高版本上，请先安装 FUSE 2：`sudo apt install libfuse2t64` |
| `Obsidian.Launcher_<version>_amd64.deb` | Ubuntu、Linux Mint、Pop!_OS 和 Debian：`sudo apt install ./Obsidian.Launcher_<version>_amd64.deb`。更新时可能要求输入系统密码 |

两者都和 Windows 版一样在应用内更新。Obsidian 在 Linux 上保存的文件见[文件位置](wiki:how-obsidian-works#where-your-files-are)。

## Steam Deck 和其他 gamescope 会话 {#steam-deck-and-other-gamescope-sessions}

Steam Deck 游戏模式和 DroidDeck 在 gamescope 中运行应用，这是一种没有桌面、也没有窗口边框的会话。要在那里使用 Obsidian：

1. 先启动一次 AppImage：在 Steam Deck 上从桌面模式启动，或在 DroidDeck 中打开它。
2. 在**设置** > **系统** > **Steam** 中点击**添加到 Steam**。在桌面模式中，Obsidian 会在询问后重启 Steam。在 gamescope 中关闭 Steam 会结束会话，所以请先关闭 Steam，再在 Steam 之外启动 Obsidian。
3. 之后 Obsidian 就会出现在 Steam 库中，带有图片，可以像游戏一样从游戏模式启动。

在 gamescope 中，Obsidian 会以屏幕大小全屏打开。由于没有窗口边框，状态栏中的**退出**按钮用于关闭它；Obsidian 关闭时 HELLDIVERS 会继续运行。在[设置](app:settings)的主题标签页中选择界面缩放之前，缩放会跟随屏幕高度，让应用在小屏幕上也清晰可读。

## 触摸屏和掌机 {#touch-screens-and-handhelds}

在掌机或触摸屏上，状态栏按钮和关闭按钮会更大，滑块会跳到点按的位置。那里的**动画**默认关闭；可在主题标签页中开启以覆盖。

手柄可以在整个应用中使用（[手柄](wiki:tab-settings#controller)）。在窗口无法识别手柄的设备上（例如 DroidDeck），Obsidian 会直接从系统读取手柄，无需设置。

## Linux 上的 Commander {#commander-on-linux}

在 Linux 上可以托管和加入战争。当 firewalld 或 ufw 关闭了端口时，Obsidian 会提供**允许局域网战争**，在输入系统密码后打开这些端口（[托管战争](wiki:commander-hosting#share)）。装有 DroidDeck 的手机可以托管一场战争，供朋友从电脑加入（[在手机上托管](wiki:commander-phone-host)）。
