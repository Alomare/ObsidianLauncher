---
title: 托管战争
group: 托管与分享
summary: 主机电脑做什么、Obsidian 关闭时什么会停止、战争备份，以及战争的保存位置。
---

## 主机电脑 {#the-host-pc}

装有 Commander 软件包的电脑会托管在其上创建的所有战争。战争服务器在那里的 Obsidian 中运行，响应战争中所有玩家的游戏，并维护战争时钟。主机也可以像其他玩家一样，在同一台电脑上加入同一场战争。

每场战争都需要那台电脑开机并打开 Obsidian。Obsidian 关闭时，战争服务器随之停止：战争时钟冻结，其他玩家的游戏会显示战争离线，战争也不再对网络开放。下次启动后，打开 **Share** 并重新开启 **LAN** 和 **Internet**。邀请码保持不变，所以玩家不需要新的邀请码。

一台整天开着的主机，例如一台闲置电脑或装有 DroidDeck 的手机，可以在游戏电脑关机时让战争保持可访问（[在手机上托管](wiki:commander-phone-host)）。

## Share {#share}

战争界面上的 **Share** 打开该战争的分享选项：**LAN** 面向同一网络中的玩家，**Internet** 面向其他地方的玩家，以及 Internet 所需的邀请码。[分享战争](wiki:commander-sharing)介绍了每一种方式。战争对局域网或互联网开放时，赛季旁边会显示一个标签。

战争第一次对网络开放时，Windows 会询问是否允许战争服务器通过防火墙。请在专用网络上允许，否则网络中的电脑无法访问战争。如果 Windows 把家庭网络列为公用网络，请先在 Windows 网络设置中把网络配置文件改为专用。Obsidian 在 Windows 上从不自行创建防火墙规则，**删除所有 Commander 数据**可以再次移除该规则。

在 Linux 上，当 firewalld 或 ufw 关闭了端口时，Obsidian 会提供**允许局域网战争**：在系统要求输入密码后，它会打开 TCP 端口 17494 到 17499 以及 UDP 端口 17493。**删除所有 Commander 数据**会再次关闭它们。

## 战争备份 {#war-backups}

战争列表下方一行中的**备份**会把在这台电脑上托管的每场战争复制一份，保存在[同步](wiki:tab-account#sync)在 GitHub 账号中使用的私密 Gist 里，因此需要登录 GitHub 并授予 Gist 权限。

- **自动备份**默认开启，每 10 分钟上传一次自上次备份以来有变化的战争。
- **立即备份**会马上上传。
- **恢复**会把备份导入为新的战争，可以在这台电脑上，也可以在登录同一账号的任何电脑上。玩家需要重新加入新的战争，就像导入之后一样。
- 垃圾桶会从 Gist 中删除备份。

备份包含战争、动态和历史，与 **Export War** 相同。邀请码不包含在内。

## 战争的保存位置 {#where-wars-are-kept}

主机的战争及其历史和统计数据保存在应用数据文件夹中的 `commander/server`：Windows 上为 `%LOCALAPPDATA%\ObsidianLauncher\commander\server`，Linux 上为 `~/.local/share/ObsidianLauncher/commander/server`。战争界面上的 **Export War** 会把一场战争保存为单个文件。

一场战争同一时间只有一个主机。两台电脑无法共同托管，在另一台电脑上导入或恢复的战争是一个单独的副本，玩家需要重新加入。
