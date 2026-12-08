---
title: 设置
group: 了解各标签页
summary: 游戏文件夹、语言、更新、Steam、手柄和应用外观。
---

[设置](app:settings)有三个子标签页。应用设置会立即保存，标题旁的 **?** 会打开该部分的指南。

| 子标签页 | 分组 |
|---|---|
| 系统 | **游戏**：游戏文件夹和[版本检查](wiki:deploy-and-purge#the-build-check)。**其他补丁**：其他工具的补丁（如果有）。**常规**：**以原版游玩前询问**、**应用语言**和**有新版本时**。**Steam**：**添加到 Steam**。**手柄**。**数据**：数据文件夹和日志。**已构建的补丁**：游戏旁缓存中保存的内容、保留多少，以及**删除已构建的补丁**。**存档备份**。**问题报告** |
| 更新 | 已安装的版本、新版本以及每个版本的改动（[更新 Obsidian](wiki:how-obsidian-works#updating-obsidian)） |
| 主题 | **外观**：颜色、**模组文件夹色调**、界面缩放（最高 200%）和**文字大小**（会改变窗口中的所有文字）。**动效**：**动画** |

**问题报告**会复制版本、已启用的模组和游戏日志的末尾，用于提交错误报告（[寻求帮助](wiki:troubleshooting#asking-for-help)）。

## Steam {#steam}

**添加到 Steam** 会把 Obsidian 作为非 Steam 游戏加入 Steam 库，带有图标和库图片，这样它就能像游戏一样从 Steam 启动，包括在大屏幕模式和 Steam Deck 游戏模式中。**从 Steam 移除**会把它移出。Steam 只在启动时读取库，所以 Obsidian 会在询问后关闭 Steam、完成修改并重新启动 Steam。在关闭 Steam 会结束会话的地方（例如游戏模式），请先关闭 Steam，再在 Steam 之外启动 Obsidian（[Linux 与掌机](wiki:linux-and-handhelds)）。

## 手柄 {#controller}

Obsidian 既可以用鼠标，也可以用手柄操作。移动左摇杆会显示光标，光标会一直显示到鼠标再次移动。使用手柄时，界面按钮旁会显示对应手柄按键的图标。第一次触碰手柄只会显示光标，以免误点。

| 按键 | 作用 |
|---|---|
| 左摇杆 | 移动光标 |
| 右摇杆 | 滚动光标下的列表或页面 |
| A（Xbox）、Cross（PlayStation）、B（Nintendo） | 点击光标指向的内容 |
| B（Xbox）、Circle（PlayStation）、A（Nintendo） | 返回：关闭菜单或对话框，或离开模组页面或存档 |
| Y（Xbox）、Triangle（PlayStation）、X（Nintendo） | 开始游戏 |
| Start（Xbox）、Options（PlayStation）、+（Nintendo）、Menu（Steam Deck） | 有可选项时，打开战争和存档选择 |
| 扳机键 | 上一个和下一个主标签页 |
| 肩键 | 页面或对话框中的上一个和下一个标签页 |

**按键图标**可选**自动**、**Xbox**、**PlayStation** 或 **Nintendo**。**自动**显示正在使用的手柄的图标，包括 Steam Deck 的按键。手柄可能以另一种类型出现在 Obsidian 中，例如通过 Steam Input 连接的 PlayStation 手柄，此时会显示 Xbox 图标：请手动选择正确的图标组。**光标速度**设置左摇杆移动光标的快慢。

只有窗口位于前台时，并且在第一次按下按键之后，Obsidian 才能识别手柄。按键图标来自 Kenney 的 Input Prompts 素材包（kenney.nl）。
