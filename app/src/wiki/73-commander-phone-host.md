---
title: Hosting on a phone
group: Hosting and sharing
summary: A war server that stays on, from an Android phone with DroidDeck, reached over Wi-Fi or Tailscale.
wiki: commander
---

Wars only move while the host runs Obsidian, so wars hosted on a gaming PC stop whenever that PC is off. Android phones with DroidDeck can be the host instead: they run the Linux version of Obsidian and the Commander package, draw little power on a charger, and keep the war open while every player PC is off. Players join it from Obsidian as they would join any other host.

> [!NOTE]
> DroidDeck runs Linux x86 apps on Android through translation. Obsidian and the war server run there, more slowly than on a PC, so expect the war screens to respond slowly. The war server itself does little work between missions.

## Setting up the phone

1. Install DroidDeck, and in it Steam and HELLDIVERS. The war server reads the region names from the game, and the phone can then play the war too.
2. Open the Obsidian AppImage in DroidDeck ([Linux and handhelds](wiki:linux-and-handhelds)). **Add to Steam** in the System tab of Settings puts it in the DroidDeck Steam library for later starts.
3. On the [Wars](app:commander) tab, **Install Package**. Obsidian downloads the signed Linux package of Commander, as on a PC.
4. Create a war with **New War**, or bring one over: **Restore** a [war backup](wiki:commander-hosting#war-backups) made on another PC, or **Import** an exported war file.
5. Open the war, then **Share** and **LAN**.

Leave Obsidian open with the war server running. Keep the phone on a charger, and let DroidDeck run in the background in the battery settings of Android, so the system doesn't pause it while the screen is off.

## Reaching the phone

| Where the players are | What works |
|---|---|
| The same Wi-Fi as the phone | **LAN** in Share. When the war doesn't show under **Join War**, type the local address of the phone and the port under **On another network**, such as `192.168.1.30:17494`. The address is in the Wi-Fi details of Android |
| Anywhere | [Tailscale](wiki:commander-sharing#vpn) on the phone and on every player PC, with **LAN** in Share. Players type the Tailscale address of the phone and the port. No invite code and no router setup |

Mobile data almost always puts the phone behind an address shared with other customers (CGNAT), where no port forward reaches it. Tailscale works on mobile data and on Wi-Fi alike, and it follows the phone between networks, so the address players typed keeps working.

When the phone is on home Wi-Fi, **Internet** with a port forward or a tunnel also works, the same way as on a PC ([Sharing a war](wiki:commander-sharing)).

## Playing on the phone

The phone can also play the war, like any host. Pick the war with the menu beside **Play** and start the game from Obsidian. Steam accounts can run the game on one device at a time. So when the phone is signed in to the same account as a PC, it plays in Steam offline mode, or not while that PC plays.

## Moving the war back

Back up the war on the phone and **Restore** it on a PC, or **Export War** and **Import**. Either way the PC gets a separate copy, and players join that copy again.
