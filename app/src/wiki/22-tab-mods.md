---
title: Mods
group: Know your tabs
summary: The library of mods, the load order, the keys of the list and the details of each mod.
---

The [Mods](app:mods) tab is the library: every mod Obsidian knows, in load order, and which ones the active profile has on. Nothing here reaches the game until **Deploy**.

## The top row

| Control | What it does |
|---|---|
| Profile button | Shows the active [profile](wiki:profiles), and switches to another or opens **Manage Profiles** |
| **Sort Mods** | Orders the list by what the mods ask for ([Sort Mods](wiki:load-order#sort-mods)) |
| **Check All for Updates** | Asks GitHub for new versions of every mod that names a repository ([Updating](wiki:adding-mods#updating)) |
| **Create Folder** | Makes a folder in the list ([Folders](wiki:load-order#folders)) |
| **Add** | Imports a `.zip` or a folder, or opens the [Store](app:store) |
| Gold button with a number | Shows when updates were found, and installs all of them |
| Search box | Keeps only the mods whose name, description, id or author contains the words typed |
| **Purge** | Takes every Obsidian file out of the game ([Purge](wiki:deploy-and-purge#purge)) |
| **Deploy** | Puts the enabled mods into the game, and turns green while changes wait ([Deploy](wiki:deploy-and-purge#deploy)) |

In narrow windows, the profile name hides first, and then Sort Mods, Check All for Updates and Create Folder fold into one **Tools** menu.

## The list

Each row has a check box, the place in the load order, a switch, the mod, the size, what the last deploy put in the game, the version and the [scope](wiki:scopes). A right click on the header shows or hides the **#**, **Size**, **Deployed** and **Version** columns.

- The switch turns a mod on or off in the active profile. The switch in the header turns every listed mod on or off, except mods in locked folders, and follows the search.
- When a required mod is missing or off, an orange broken chain shows beside the name; a click opens the Dependencies tab ([Requirements](wiki:adding-mods#dependencies)).
- When a mod changes the same files as other mods, a warning sign shows beside the name; a click shows which ([Conflicts](wiki:load-order#conflicts)).
- When a newer version is found, the version shows in gold; a click installs it.
- Rows drag to a new place in the [load order](wiki:load-order), and folders group them.
- Checked mods get a bar at the foot to turn them on or off, check them for updates or remove them. Shift-click checks a range. When mods are checked, the switch of any checked mod turns all of them on or off.

A right click on a row or a folder opens a menu with everything else. Mods can also be dropped on the list ([Adding mods](wiki:adding-mods)).

Keys on the list, outside the search box and with no dialog or menu open:

| Key | What it does |
|---|---|
| Ctrl+A | Checks every mod the list shows, with the search applied; again, unchecks them |
| Ctrl+C | Copies the checked mods, or the open one, as a list of names and versions |
| Ctrl+V | Checks the mods a pasted list names, by name or id; pasted file paths import those mods |
| Ctrl+F | Goes to the search box |
| Alt+Up, Alt+Down | Move the focused mod or folder |

## The details of a mod

A click on a mod opens the details at the right:

| Tab | What it shows |
|---|---|
| About | The description, the authors and the links |
| Versions | The releases on GitHub, by channel, and a switch to any of them |
| Options | The settings of the mod, saved in the profile. Some mods also show settings in the game, under **Mods** in the pause menu, and once the game is closed, values changed there come back to this tab |
| Keys | The keys and controller inputs of the mod. **Change binds** sets a new key or mouse button, a controller input (one to four buttons held together) and an input mode for each |
| Files | The files of the mod, and the conflicts with other mods |
| Dependencies | The mods this one requires, with the state of each, and the mods that require it |
