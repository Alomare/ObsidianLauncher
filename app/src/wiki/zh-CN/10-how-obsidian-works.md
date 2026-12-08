---
title: Obsidian 的工作原理
group: 入门
summary: Obsidian 对游戏做了什么、各个标签页、更新，以及文件的位置。
---

Obsidian 是 HELLDIVERS（2015）的启动器和模组管理器。模组放在库中，配置决定启用哪些模组，**部署**把它们放进游戏。Obsidian 从不修改任何游戏文件，所以改动不同内容的模组可以同时运行，**清除**随时可以让游戏恢复原版。

## 用补丁代替替换文件 {#patches-instead-of-replaced-files}

游戏把内容保存在资源包中，位于安装目录的 `contents` 文件夹。引擎还会加载每个资源包旁边名为 `<资源包>.patch_0`、`.patch_1` 等的文件，补丁中的资源会取代资源包中的同名资源。

手工制作的模组通常替换整个资源包，因此两个这样的模组即使改动不同的内容也会互相覆盖。Obsidian 会读取每个已启用的模组，只保留每个模组真正改动的资源，并把每个模组胜出的资源写入该模组自己的补丁。每个资源只在一个补丁中，因此无论补丁顺序如何，游戏得到的结果都相同，改动一个模组也不会影响其他模组的补丁。原始资源包保持原样，[清除](wiki:deploy-and-purge#purge)之后，安装目录与原版游戏逐字节相同。

## Obsidian Loader {#obsidian-loader}

运行代码的模组（例如镜头模组）需要一种在游戏内部启动的方式。每次部署都会在游戏中加入一个小脚本，即 Obsidian Loader。游戏启动时，加载器读取已部署模组的列表，逐个启动，并执行多人游戏规则：在公开房间中，改动共享游戏的模组会等到所有玩家都允许后才运行，带模组的任务不计入银河战争（[作用范围](wiki:scopes)）。

## 窗口 {#the-window}

顶部栏依次是**主页**、**商店**、**模组**、**存档**和**战争**标签页，然后是[防护](wiki:guardrails)盾牌、**开始游戏**，以及三个图标：百科（一本书）、账号（一个人）和设置（一个齿轮）。**开始游戏**会通过 Steam 启动游戏，使用上次部署的模组。有战争或存档可选时，**开始游戏**旁的菜单按钮决定它启动哪一个。Obsidian 有新版本时，齿轮上会出现圆点。

| 标签页 | 用途 |
|---|---|
| 主页 | 商店、Nexus Mods、Discord 服务器、赞助项目和源代码的链接 |
| [商店](app:store) | 一键安装的模组（[商店](wiki:tab-store)） |
| [模组](app:mods) | 模组库：启用和停用模组、加载顺序、选项、按键、**部署**和**清除**（[模组](wiki:tab-mods)） |
| [存档](app:saves) | 官方存档和沙盒存档，以及存档编辑器（[存档](wiki:saves)） |
| [战争](app:commander) | 使用 Obsidian Commander 的自定义银河战争，详见本百科的 **Commander** 子标签页（[Commander 是什么](wiki:commander)） |
| 百科 | 这些指南。搜索框会找出含有某个词的所有页面，**Ctrl+F** 在当前页面中查找，应用中任何带 **WIKI** 标记的提示都会打开相关主题的页面 |
| [账号](app:account) | GitHub 登录、问题报告和多台电脑之间的同步（[账号](wiki:tab-account)） |
| [设置](app:settings) | 游戏文件夹、语言、更新、手柄和外观（[设置](wiki:tab-settings)） |

底部的状态栏显示 Obsidian 正在做什么、版本、通知和关于窗口。

## 更新 Obsidian {#updating-obsidian}

[设置](app:settings)中的**更新**标签页显示已安装的版本，检查新版本，并列出每个版本的改动。系统标签页中的**有新版本时**决定启动时的行为：**在此显示**、**启动时询问**或**直接安装**。

更新下载时，应用前方会显示进度窗口。随后 Obsidian 关闭，安装程序运行片刻，新版本随即打开。便携版不会自行更新：请从发布页面下载新版本，并解压覆盖旧的副本。

## 文件位置 {#where-your-files-are}

| 内容 | Windows | Linux |
|---|---|---|
| 模组库、配置、应用设置 | `%LOCALAPPDATA%\ObsidianLauncher`。便携版为应用旁边的 `data` 文件夹 | `~/.local/share/ObsidianLauncher` |
| 游戏读取的选项和按键、日志、模组存储 | 游戏文件夹中的 `ObsidianLauncher`。无法写入游戏文件夹时，为 `%APPDATA%\Arrowhead\Helldivers\ObsidianLauncher` | 游戏文件夹中的 `ObsidianLauncher` |
| 存档，以及模组保存在存档中的数值 | `%APPDATA%\Arrowhead\Helldivers\saves` | 游戏 Proton 前缀中的 `drive_c/users/steamuser/AppData/Roaming/Arrowhead/Helldivers/saves` |
| 存档备份 | 应用数据文件夹中的 `backups` | 相同 |

[设置](app:settings)系统标签页中的**数据文件夹**会打开应用数据文件夹，**打开日志**会打开日志。便携版还会把窗口大小和浏览器缓存保存在 `data` 文件夹中。

如果 Obsidian 因错误而停止，它会在消息框中显示错误，并把详细信息写入应用数据文件夹中的 `crash.log`。提交错误报告时请附上该文件。

游戏文件夹带有已部署的模组及其选项、按键和存储，因此把它复制到另一台电脑上，无需 Obsidian 也能运行这些模组。同时复制 `saves` 文件夹即可保留进度。
