---
title: Hosting a war
group: Hosting and sharing
summary: What the host PC does, what stops when Obsidian closes, war backups, and where the wars are kept.
wiki: commander
---

## The host PC

The PC with the Commander package hosts every war created on it. The war server runs inside Obsidian there, answers the games of every player in the war and keeps the war clock. The host can play in the same war from the same PC like any other player.

Every war needs that PC on and Obsidian open on it. When Obsidian closes, the war server stops with it: the war clock freezes, the games of the other players show the war as offline, and the war closes to the network. After the next start, open **Share** and switch **LAN** and **Internet** back on. The invite code stays the same, so players don't need a new one.

A host that stays on all day, such as a spare PC or a phone with DroidDeck, keeps the war reachable while the gaming PC is off ([Hosting on a phone](wiki:commander-phone-host)).

## Share

**Share** on the war screen opens the sharing options of that war: **LAN** for players on the same network, **Internet** for players elsewhere, and the invite code that Internet needs. [Sharing a war](wiki:commander-sharing) covers each one. A chip beside the season shows when a war is open to LAN or to the internet.

The first time a war opens to the network, Windows asks whether the war server may get through the firewall. Allow it on private networks, or the PCs on the network can't reach the war. When Windows lists the home network as public, set the network profile to private in the Windows network settings first. Obsidian never creates firewall rules on Windows by itself, and **Remove All Commander Data** can remove the rule again.

On Linux, when firewalld or ufw keeps the ports shut, Obsidian offers **Allow LAN Wars**: it opens TCP ports 17494 to 17499 and UDP port 17493 after the system asks for the password. **Remove All Commander Data** closes them again.

## War backups {#war-backups}

**Backups**, in the row under the war list, keeps a copy of every war hosted on this PC in the secret gist that [sync](wiki:tab-account#sync) uses on the GitHub account, so it needs a GitHub sign-in with gist access.

- **Back up automatically**, on by default, uploads every 10 minutes the wars that changed since the last backup.
- **Back Up Now** uploads at once.
- **Restore** imports a backup as a new war, on this PC or any other signed in to the same account. Players join the new war again, as after an import.
- The bin removes a backup from the gist.

A backup holds the war, the feed and the history, as **Export War** does. The invite code stays out of it.

## Where wars are kept

The wars of the host, with history and statistics, live in `commander/server` in the app data folder: `%LOCALAPPDATA%\ObsidianLauncher\commander\server` on Windows and `~/.local/share/ObsidianLauncher/commander/server` on Linux. **Export War** on the war screen saves one war as a single file.

A war has one host at a time. Two PCs can't share the hosting, and a war imported or restored on another PC is a separate copy that players join again.
