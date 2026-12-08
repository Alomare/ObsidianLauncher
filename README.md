<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="app/src/assets/logo.png">
    <img src="app/src/assets/logo-dark.png" alt="The Obsidian logo: a shield with a wrench on it" width="220">
  </picture>
</p>

<h1 align="center">Obsidian</h1>

<p align="center">Launcher and mod loader for HELLDIVERS (2015).</p>

<p align="center">
  <img alt="Windows 10 and 11, Linux in beta" src="https://img.shields.io/badge/Windows%2010%20%7C%2011-Linux%20beta-2f7bf5?style=flat-square">
  <img alt="Mods for HELLDIVERS (2015)" src="https://img.shields.io/badge/mods%20for-HELLDIVERS%20%282015%29-ffe81f?style=flat-square">
  <img alt="License: Apache 2.0" src="https://img.shields.io/badge/license-Apache%202.0-3a3a3a?style=flat-square">
  <!-- the count of LANGUAGES in app/src/i18n.ts, listed under Supported Languages -->
  <a href="#-supported-languages"><img alt="4 languages" src="https://img.shields.io/badge/languages-4-3a3a3a?style=flat-square"></a>
  <a href="https://github.com/Alomare/ObsidianLauncher/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/Alomare/ObsidianLauncher?style=flat-square&label=release&color=3a3a3a&include_prereleases"></a>
</p>

<p align="center">
  <a href="https://dsc.gg/hd1modding"><img alt="Ask on the official Discord" src="https://img.shields.io/badge/Official%20Discord-5865F2?style=for-the-badge&logo=discord&logoColor=white" height="40"></a>
</p>

<p align="center">
  <a href="https://github.com/Alomare/ObsidianLauncher/releases/latest"><b>Download</b></a> ·
  <a href="#features">Features</a> ·
  <a href="#how-it-works">How It Works</a> ·
  <a href="#how-to-use">How to Use</a> ·
  <a href="#making-mods">Making Mods</a> ·
  <a href="#command-line">Command Line</a> ·
  <a href="#questions-and-feedback">Questions and Feedback</a> ·
  <a href="#contributing">Contributing</a> ·
  <a href="#license">License</a>
</p>

<br>

<p align="center">
  <img src="assets/readme/home.png" alt="The Home tab: the Obsidian logo and the words Helldivers Launcher in the middle, over a picture of a destroyer above a planet, with buttons for the Mod Store, Nexus, the official Discord, sponsoring and the GitHub source below, and the Home, Store, Mods, Saves and Wars tabs at the top" width="100%">
</p>

<br>

## Features

- **Home**: links to the Mod Store, Nexus Mods, the Discord and the source code, over HELLDIVERS art that changes every 30 seconds.
- **Store**: the Obsidian Kit and mods from GitHub, with scope filters, sorting, search and stars. Each mod has a page with the description, the versions, the options and what it requires, and **Install** adds the mods it requires too. **Submit Mod** proposes a GitHub repository for the Store.
- **Mods**: the library. Turn mods on and off, drag them into the load order, sort them into folders and change the options and keys of each mod. Conflicts show which mods change the same thing, profiles keep separate sets of mods and settings, and mods from GitHub update or switch to any release from the **Versions** tab. Older mods that replace whole game files or come as `.patch` files import like any other. **Deploy** and **Purge** are here.
- **Saves**: the Official saves and Sandbox saves of the Steam account. A Sandbox plays on a separate save, in a separate matchmaking pool and with no war reporting. The save editor has the rank ladder of all 50 insignia, an **Arsenal** board of every item and the DLC owned on Steam.
- **Wars**: Obsidian Commander hosts custom Galactic Wars on your PC, with the war screens and a galactic map. Other players join over LAN, or over the internet with an address and an invite code. Nothing reaches the official war.
- **Wiki**: guides for players, mod authors and war hosts, with search, in every language of the app.
- **Account**: sign in with GitHub to star mods, report a problem from the Store page of a mod with the Obsidian report attached, and read the replies. **Sync** carries profiles and appearance settings to another PC.
- **Settings**: the game folder and build check, patches from other tools, language, updates, controller, save backups, the problem report, and colors, size and animations.
- **Play** starts the game through Steam, on the official war or a custom one, with the save you pick. **Guardrails**, beside it, block the session mods of other players in public lobbies, keep Steam achievements from unlocking, freeze the account progression and hide client mods from the lobby list.
- Every screen works with a controller: the left stick moves a cursor, and the button pictures match Xbox, PlayStation, Nintendo and Steam Deck controllers. Keys of mods can be mouse buttons or controller buttons, with tap, double tap, long press and release.

### 🎁 Obsidian Kit

Three mods come with Obsidian, in the Obsidian Kit folder. Obsidian Patches starts on, and the other two stay off until you turn them on. They're mods like any other: each has its own repository and updates from GitHub, and you can move or delete them. The **Store** installs them again.

#### [Obsidian Patches](https://github.com/Alomare/ObsidianPatches)

Removes the black bars on wide screens, skips the intro, the login screen and the planet scans, speeds up the mission end, pauses the game in solo missions, and fixes the recoil and sprint animations. Each fix is an option.

#### [Obsidian Trainer](https://github.com/Alomare/ObsidianTrainer)

An in-game menu, opened with F6, for the character, weapons, stratagems, enemies, missions and game data. Missions add nothing to the save while the Trainer is on, it stays out of the Galactic War, and it offers only the base game and owned DLC. It's a session mod, so it follows the same multiplayer rules as any other.

#### [Obsidian API](https://github.com/Alomare/ObsidianAPI)

A library other mods build on. It turns on with any mod that needs it.

### 🌐 Supported Languages

English, Portuguese (Brazil), Russian and Simplified Chinese, for the window, the messages and the Wiki. **App language** in Settings picks one, and until then Obsidian follows the language of the system.

<br>

## How It Works

- Next to each content bundle, the game also loads patch files. Obsidian reads every enabled mod, finds what each one really changes, and writes the patches of each mod, so two mods only clash when they change the same resource. Patches built before are linked back in instead of written again.
- Game files are never edited. **Purge** deletes the patches, and the install is byte for byte vanilla again.
- Mods that run code start through Obsidian Loader, a small script added to the game at every deploy.
- Every mod has a scope. Client mods change only what you see, hear or press, and run in any lobby. Session mods can change the shared game, so they run alone, or in a lobby where every other player has agreed to them. Expansions add content that stands apart from the normal game, such as a new mode, and run as client mods until the host starts that content with every player in the lobby running the same expansion. Mods that don't say, such as older imported ones, run as client mods.
- Missions played with session content or the content of an expansion aren't reported to the Galactic War, and vanilla players don't find modded lobbies in matchmaking. These rules stop well-behaved mods from harming anyone by accident. They aren't anti-cheat.
- Saves are backed up before every deploy, including the ones in Steam Cloud.
- A Rust core does the work, and the window is Tauri 2 with React.

## How to Use

You need Windows 10 or 11, or Linux ([beta](#linux-beta)), and HELLDIVERS installed through Steam.

1. Download Obsidian from [Releases](https://github.com/Alomare/ObsidianLauncher/releases/latest) and run it. The installer isn't code-signed yet, so Windows may say it protected your PC: choose **More info**, then **Run anyway**.
2. Start Obsidian. It finds the game through Steam. If it can't, pick the game folder in Settings.
3. Install mods from the **Store** tab. For a mod from somewhere else, such as [Nexus Mods](https://www.nexusmods.com/games/helldivers), press **Add** on the Mods tab, or drop a `.zip` or a folder on the list.
4. Turn on the mods you want. When two change the same thing, the later one in the list wins.
5. Press **Deploy** at the top right of the Mods tab, then **Play**, which starts the game through Steam.

To go back to vanilla, close the game and press **Purge**, beside **Deploy**. Your library and profiles stay as they are. Do this before you uninstall Obsidian too, as the patches stay in the game folder until something removes them.

| Download | What it is |
|---|---|
| The `x64-setup.exe` file | The installer. It checks for new versions at startup and installs them when you say so. **Updates** in Settings changes that. |
| `ObsidianLauncher-<version>-portable.zip` | The portable copy, with your library in a `data` folder beside the app. Unzip it anywhere and start `Obsidian.exe`. New versions are downloaded by hand. |

The window needs the Microsoft Edge WebView2 Runtime. The installer adds it when it's missing. For the portable copy, Windows 11 has it, nearly every Windows 10 PC has it too, and the rest can get [Microsoft's free download](https://developer.microsoft.com/microsoft-edge/webview2/).

### Linux (beta)

Linux support is new and still being tested, on desktop distributions and on SteamOS. HELLDIVERS runs through Proton, and Obsidian finds the game and the Proton prefix in the Steam library, for Steam installed as a system package, a Flatpak or a Snap.

| Download | What it is |
|---|---|
| `Obsidian.Launcher_<version>_amd64.AppImage` | Runs on any distribution and on SteamOS (in Desktop Mode). Allow it to run as a program (`chmod +x`, or the Permissions tab of the file properties) and start it. New versions install from inside the app, as with the Windows installer. |
| `Obsidian.Launcher_<version>_amd64.deb` | For Ubuntu, Linux Mint, Pop!_OS and Debian: `sudo apt install ./Obsidian.Launcher_<version>_amd64.deb`. New versions install from inside the app, which may ask for the system password. |
| `Obsidian.Launcher_<version>_aarch64.AppImage` | The same AppImage for ARM64 devices: DroidDeck handhelds and phones, Asahi Linux, ARM laptops. On DroidDeck, add it from **Desktop** > **Add app**; DroidDeck then installs new versions. |
| `Obsidian.Launcher_<version>_arm64.deb` | The same package for ARM64 devices running Ubuntu or Debian. |

On Ubuntu 24.04 and later, the AppImage needs FUSE 2 first: `sudo apt install libfuse2t64`.

## Making Mods

A mod is a folder with an `obsidian.json` file that describes it, plus the files it uses. A script mod needs one Lua file. Obsidian compiles the Lua when it deploys, so there's no compiler to install.

The Making Mods guides in the Wiki start with [Your First Mod](app/src/wiki/40-first-mod.md), then cover [the manifest](app/src/wiki/42-manifest.md), [options and keys](app/src/wiki/44-options-and-keys.md), the [Loader API](app/src/wiki/46-loader-api.md), [Obsidian API](app/src/wiki/47-obsidian-api.md), [session mods](app/src/wiki/48-session-mods.md), [replacing game files](app/src/wiki/50-resources.md) and [sharing a mod](app/src/wiki/52-sharing.md). A GitHub repository in the `source` field lets players update the mod from inside Obsidian.

## Command Line

`obsidian-cli` does the same work from a terminal, on the same data. It isn't in the downloads: build it with `cargo build --release -p obsidian-core`, and run `tools\build-luajit.cmd` once for the LuaJIT 2.0 compiler that turns mod scripts into code the game can run. Run it with the game closed.

<details>
<summary>Commands</summary>

```
obsidian-cli import <mod folder or .zip>     add a mod to the library (old whole-file mods work too)
obsidian-cli list                            mods in load order, on or off
obsidian-cli enable <id> / disable <id>      choose what to play with
obsidian-cli order <id>...                   put these mods first; later mods win conflicts
obsidian-cli conflicts                       show which mods change the same thing
obsidian-cli deploy                          put the enabled mods into the game
obsidian-cli purge                           take them out again
obsidian-cli status                          game build, what is deployed
obsidian-cli game                            the game folder, save folder and build check
obsidian-cli block-public on|off             block session mods from other players in public lobbies
obsidian-cli block-achievements on|off       keep Steam achievements from unlocking
obsidian-cli freeze-progress on|off          keep the account progression as it is
obsidian-cli set <id> <option> <value>       change a mod option
obsidian-cli key <id> <keybind> <key>        change a mod key
obsidian-cli remove <id>                     delete a mod from the library
obsidian-cli restore-starter                 put the Obsidian Kit back as it came
obsidian-cli updates                         ask GitHub for new versions of the mods that name a repository
obsidian-cli update [<id>...]                install new versions from GitHub
obsidian-cli profile list|use|new <name>     switch between named sets of mods and settings
obsidian-cli saves ...                       list and manage Official and Sandbox saves
obsidian-cli commander ...                   the Commander package, hosting, and the war the next launch plays
```

</details>

`--game <folder>` points at another install, when Steam can't find it.

## Questions and Feedback

Ask on the [Discord](https://dsc.gg/hd1modding) how to do something, or show what you made. Refer to the in-app Wiki before doing so.

To report a bug or suggest an idea, open an [issue](https://github.com/Alomare/ObsidianLauncher/issues/new), or press **Report Issue** in the status bar of Obsidian. For a bug, say what you did and what happened. **Copy report** in Settings, under Problem report, gives you the versions, the mods that were on and the end of the game log, without your Windows account name.

Obsidian is 100% free, no caveats. If you'd like to support it, buy me a [Ko-fi](https://ko-fi.com/alomare)!

## Contributing

Bug reports and help on the Discord count as much as code. The Wiki pages are Markdown files in [`app/src/wiki/`](app/src/wiki/), so a clearer sentence or a missing step is a good first pull request.

[CONTRIBUTING.md](CONTRIBUTING.md) has how to build and test Obsidian.

## License

Copyright (C) 2026 Alomare. Licensed under the [Apache License 2.0](LICENSE). The Obsidian Kit mods are under the MIT License, in their own repositories. The in-game menu uses Barlow and Saira, under the SIL Open Font License: see [loader/fonts](loader/fonts).

Only builds from this repository's GitHub releases are official Obsidian. The license gives no right to use the Obsidian name for other builds.
