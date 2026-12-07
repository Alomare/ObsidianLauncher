---
title: Linux and handhelds
group: Know your tabs
summary: Obsidian on Linux, Steam Deck Game Mode and DroidDeck, and what changes on a small touch screen.
---

Obsidian runs on Linux in beta, with every feature of the Windows version: deploys, saves, updates from inside the app, and Commander. HELLDIVERS runs through Proton, and Obsidian finds the game and the Proton prefix in the Steam library, for Steam installed as a system package, a Flatpak or a Snap.

## Installing

| Download | For |
|---|---|
| `Obsidian.Launcher_<version>_amd64.AppImage` | Any distribution, SteamOS and DroidDeck. Allow it to run as a program (`chmod +x`, or the Permissions tab of the file properties) and start it. On Ubuntu 24.04 and later, install FUSE 2 first: `sudo apt install libfuse2t64` |
| `Obsidian.Launcher_<version>_amd64.deb` | Ubuntu, Linux Mint, Pop!_OS and Debian: `sudo apt install ./Obsidian.Launcher_<version>_amd64.deb`. Updates may ask for the system password |
| `Obsidian.Launcher_<version>_aarch64.AppImage` | ARM64 devices: DroidDeck handhelds and phones, Asahi Linux, ARM laptops. On DroidDeck, add it from **Desktop** > **Add app** |
| `Obsidian.Launcher_<version>_arm64.deb` | ARM64 devices running Ubuntu or Debian |

All of them update from inside the app, as on Windows, except apps added in DroidDeck: DroidDeck installs their new versions. The files Obsidian keeps on Linux are listed in [Where the files are](wiki:how-obsidian-works#where-your-files-are).

## Steam Deck and other gamescope sessions

Steam Deck Game Mode, and DroidDeck, run apps under gamescope, a session with no desktop and no window frames. To use Obsidian there:

1. Start the AppImage once: from Desktop Mode on a Steam Deck, or by opening it in DroidDeck.
2. In **Settings** > **System** > **Steam**, click **Add to Steam**. In Desktop Mode, Obsidian restarts Steam after asking. Under gamescope, closing Steam would end the session, so close Steam first and start Obsidian outside it.
3. Obsidian is then in the Steam library, with art, and starts from Game Mode like a game.

Under gamescope Obsidian opens full screen. Since there is no window frame, the **Quit** button in the status bar closes it, and HELLDIVERS stays open. If no UI scale is set in the Theme tab of [Settings](app:settings), Obsidian picks the scale from the screen height, so text stays readable on small screens.

## Touch screens and handhelds

On handhelds and touch screens, the status bar buttons and the close buttons are larger, and sliders jump to the point that is tapped. Swipes scroll lists and pages. To move mods in the **Mods** list, press and hold a mod, then drag it. **Animations** start off there; switch them on in the Theme tab to override.

Controllers work everywhere in the app ([Controller](wiki:tab-settings#controller)). On devices where the window can't see controllers, as under DroidDeck, Obsidian reads them from the system instead, with no setup.

## Commander on Linux

Hosting and joining wars works on Linux. When firewalld or ufw keeps the ports shut, Obsidian offers **Allow LAN Wars**, which opens them after the system password ([Hosting a war](wiki:commander-hosting#share)). DroidDeck phones can host wars that friends join from their PCs ([Hosting on a phone](wiki:commander-phone-host)).
