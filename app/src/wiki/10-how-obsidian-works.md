---
title: How Obsidian works
group: Getting started
summary: What Obsidian does to the game, the tabs, updates, and where the files are.
---

Obsidian is a launcher and mod manager for HELLDIVERS (2015). Mods live in a library, a profile picks which ones play, and **Deploy** puts them into the game. Obsidian never edits a game file, so mods that touch different things run side by side, and **Purge** takes the game back to vanilla at any time.

## Patches instead of replaced files

The game keeps content in bundles, in the `contents` folder of the install. Beside each bundle, the engine also loads files named `<bundle>.patch_0`, `.patch_1` and so on, and a resource in a patch takes the place of the one in the bundle.

Mods made by hand usually replace whole bundles, so two of them overwrite each other even when they change different things. Obsidian reads every enabled mod, keeps only the resources each one really changes, and writes the ones each mod wins into patches of that mod. Each resource is in one patch only, so the game gets the same result in any patch order, and a change to one mod leaves the patches of the others as they are. The original bundles stay as they were, and after a [purge](wiki:deploy-and-purge#purge) the install is the vanilla game, byte for byte.

## Obsidian Loader

Mods that run code, such as camera mods, need a way to start inside the game. Each deploy adds one small script to the game, Obsidian Loader. At boot the loader reads the list of deployed mods, starts each one, and enforces the multiplayer rules: in a public lobby, mods that change the shared game hold back until every player allows them, and modded missions stay out of the Galactic War ([Scopes](wiki:scopes)).

## The window

The bar at the top holds the tabs **Home**, **Store**, **Mods**, **Saves** and **Wars**, then the [Guardrails](wiki:guardrails) shield, **Play**, and three icons: the Wiki (a book), the Account (a person) and Settings (a cog). **Play** starts the game through Steam with the mods of the last deploy. When there is a choice of war or save, the menu button beside **Play** picks which ones it starts. When a new version of Obsidian is out, a dot shows on the cog.

| Tab | What it is for |
|---|---|
| Home | Links to the Store, Nexus Mods, the Discord server, sponsoring and the source code |
| [Store](app:store) | Mods that install in one click ([Store](wiki:tab-store)) |
| [Mods](app:mods) | The library: mods on and off, load order, options, keys, **Deploy** and **Purge** ([Mods](wiki:tab-mods)) |
| [Saves](app:saves) | Official and Sandbox saves, and the save editor ([Saves](wiki:saves)) |
| [Wars](app:commander) | Custom Galactic Wars with Obsidian Commander, covered in the **Commander** subtab of this Wiki ([What Commander is](wiki:commander)) |
| Wiki | These guides. The search box finds every page with a word, **Ctrl+F** searches the open page, and tooltips with a **WIKI** tag open the page on that subject |
| [Account](app:account) | The GitHub sign-in, issue reports, and sync between PCs ([Account](wiki:tab-account)) |
| [Settings](app:settings) | The game folder, language, updates, controller and appearance ([Settings](wiki:tab-settings)) |

The status bar at the bottom shows what Obsidian is doing, the version, the notifications and the About box.

## Updating Obsidian

The **Updates** tab in [Settings](app:settings) shows the installed version, checks for a new one and lists what each version changed. **When a new version is out**, in the System tab, picks what happens at startup: **Show it here**, **Ask at startup** or **Install it**.

An update downloads with a progress window in front of the app. Obsidian then closes, the installer runs for a moment, and the new version opens. Portable copies don't update themselves: download the new version from the releases page and unzip it over the old copy.

## Where the files are {#where-your-files-are}

| What | Windows | Linux |
|---|---|---|
| Mod library, profiles, app settings | `%LOCALAPPDATA%\ObsidianLauncher`. In portable copies, the `data` folder beside the app | `~/.local/share/ObsidianLauncher` |
| Options and keys the game reads, logs, mod storage | `ObsidianLauncher` in the game folder. If the game folder can't be written, `%APPDATA%\Arrowhead\Helldivers\ObsidianLauncher` | `ObsidianLauncher` in the game folder |
| Saves, with the values mods keep in a save | `%APPDATA%\Arrowhead\Helldivers\saves` | `drive_c/users/steamuser/AppData/Roaming/Arrowhead/Helldivers/saves` in the Proton prefix of the game |
| Save backups | `backups` in the app data folder | The same |

**Data folder** in the System tab of [Settings](app:settings) opens the app data folder, and **Open logs** opens the logs. Portable copies also keep the window size and the browser cache in the `data` folder.

If Obsidian stops because of an error, it shows the error in a message box and adds the details to `crash.log` in the app data folder. Attach that file to bug reports.

The game folder carries the deployed mods with their options, keys and storage, so copies of it run them on other PCs without Obsidian. Copy the `saves` folder as well to keep the progress.
