---
title: 在手机上托管
group: 托管与分享
summary: 在装有 DroidDeck 的 Android 手机上运行一直开着的战争服务器，通过 Wi-Fi 或 Tailscale 访问。
---

只有主机运行 Obsidian 时战争才会推进，所以托管在游戏电脑上的战争会在那台电脑关机时停止。装有 DroidDeck 的 Android 手机可以代替它做主机：手机运行 Linux 版 Obsidian 和 Commander 软件包，插着充电器时耗电很少，并且在所有玩家电脑关机时仍让战争保持开放。玩家像加入其他主机一样，从 Obsidian 加入它。

> [!NOTE]
> DroidDeck 通过转译在 Android 上运行 Linux x86 应用。Obsidian 和战争服务器在那里运行得比在电脑上慢，所以战争界面的响应会比较慢。战争服务器本身在任务之间几乎不做什么工作。

## 设置手机 {#setting-up-the-phone}

1. 安装 DroidDeck，并在其中安装 Steam 和 HELLDIVERS。战争服务器会从游戏中读取区域名称，手机也能因此游玩这场战争。
2. 在 DroidDeck 中打开 Obsidian 的 AppImage（[Linux 与掌机](wiki:linux-and-handhelds)）。设置中系统标签页的**添加到 Steam** 会把它放进 DroidDeck 的 Steam 库，方便以后启动。
3. 在[战争](app:commander)标签页中点击**安装软件包**。Obsidian 会像在电脑上一样下载已签名的 Linux 版 Commander 软件包。
4. 用**新战争**创建一场战争，或者带来一场：**恢复**在其他电脑上做的[战争备份](wiki:commander-hosting#war-backups)，或**导入**导出的战争文件。
5. 打开战争，然后点击 **Share** 和 **LAN**。

让 Obsidian 保持打开，战争服务器保持运行。把手机接上充电器，并在 Android 的电池设置中允许 DroidDeck 在后台运行，以免系统在屏幕关闭时暂停它。

## 访问手机 {#reaching-the-phone}

| 玩家在哪里 | 可行的方式 |
|---|---|
| 与手机在同一个 Wi-Fi | 在 Share 中开启 **LAN**。如果战争没有出现在**加入战争**中，在**在其他网络上**下输入手机的局域网地址和端口，例如 `192.168.1.30:17494`。地址可以在 Android 的 Wi-Fi 详情中找到 |
| 任何地方 | 手机和每台玩家电脑上都装 [Tailscale](wiki:commander-sharing#vpn)，并在 Share 中开启 **LAN**。玩家输入手机的 Tailscale 地址和端口。不需要邀请码，也不需要设置路由器 |

移动数据几乎总会让手机处在与其他用户共用的地址之后（CGNAT），端口转发无法到达。Tailscale 在移动数据和 Wi-Fi 上都能使用，并且会随手机切换网络，所以玩家输入的地址会一直有效。

手机连接家庭 Wi-Fi 时，使用端口转发或隧道的 **Internet** 也可以，方法与电脑相同（[分享战争](wiki:commander-sharing)）。

## 在手机上游玩 {#playing-on-the-phone}

手机也可以像任何主机一样游玩这场战争。在**开始游戏**旁的菜单中选择战争，然后从 Obsidian 启动游戏。一个 Steam 账号同一时间只能在一台设备上运行游戏，所以手机与电脑登录同一账号时，手机要在 Steam 离线模式下游玩，或者在那台电脑游玩时不玩。

## 把战争移回电脑 {#moving-the-war-back}

在手机上备份战争，然后在电脑上**恢复**，或者使用 **Export War** 和**导入**。两种方式下电脑得到的都是一个单独的副本，玩家需要重新加入这个副本。
