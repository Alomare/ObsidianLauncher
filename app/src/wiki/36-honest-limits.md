---
title: What the guardrails can't do
group: Playing online
summary: What Obsidian protects against, and what no mod manager can stop.
---

The guardrails stop well-behaved mods from harming other players by accident, and they make the safe setup the default one. They are not anti-cheat.

## What they cover

- Vanilla players in public lobbies never play under session mods: they switch off, and content that can't switch off keeps vanilla players out of that lobby.
- Session mods that use the loader switch off by themselves in public lobbies that didn't allow them.
- Missions played with session content aren't reported to the Galactic War.
- Achievements and account progression stay as they were whenever [Guardrails](wiki:guardrails) asks for it, whatever the mods do.
- Mods that keep failing are switched off, and crashes at startup name the mod that was starting.

## What they can't cover

Everything runs on the PC of the player, so people who want to cheat can write scripts that skip the loader entirely. No mod manager can prevent that. Mods can also break the rules by mistake or on purpose, by calling themselves client mods while they change the shared game, or by changing game code directly, without the hooks of the loader, so the loader can't switch the change off.

When mods start, the loader compares the game before and after and writes one line per mod to the loader log, listing what each mod added or replaced outside the loader. When a mod behaves badly, that line is where to look.

Mods that write the save files directly, from outside the game code, could get past **Freeze account progression**. Obsidian backs up the save before every deploy ([Deploy and purge](wiki:deploy-and-purge#saves)).

> [!TIP]
> Install mods from trusted authors and places, and read what mods say they do. Client mods that change things other players can see belong in a report to the author or on the Discord.
