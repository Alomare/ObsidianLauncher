---
title: Playing online
group: Playing online
summary: Matchmaking, public lobbies, and when session mods run in a lobby.
---

## Public lobbies {#the-multiplayer-switch}

Client mods run in every lobby. Session mods are held back only in public lobbies, where strangers can join, and only while a player there doesn't allow them. In a lobby set to friends only or private, everyone chose who to play with, so session mods run there with anyone, vanilla players included.

Players allow the session mods of others by running Obsidian with **Block session mods from other players in public lobbies** off, as it is by default ([Guardrails](wiki:guardrails)).

## Matchmaking

Session mods don't change who players find or who can join. Vanilla players see modded lobbies and can join them, and the other way round. In public lobbies, while vanilla players are there, session mods switch off (see below).

| Setup | Who matchmaking finds |
|---|---|
| No session mods, or session mods that switch off live | Everyone. The lobby shows for everyone, and expansions don't change this |
| Session mods that can't switch off live | Everyone. While the lobby is public, only Obsidian players can join it, and joining other public lobbies works only when the host there runs such content too |
| Hosting the content of an expansion | The lobby shows only for players who run that expansion, at the same version |

With an expansion deployed, the lobbies of players running the content of that same expansion show too, wherever matchmaking puts the player otherwise.

The first load into the ship shows a message that says which case applies: the mods don't affect other players, the session mods switch off in some public lobbies, some content keeps players without Obsidian out of a public lobby, or an expansion may keep the player apart from players who don't have it while the content runs.

## When session mods run

Alone, and in a friends-only or private lobby, session mods always run. In a public lobby they run only when every other player either:

1. runs the same set of session mods, with the same versions and the same option values, or
2. runs Obsidian and doesn't block session mods from other players.

Client mods always run. A few examples, from the point of view of player A with session mods, in a public lobby:

| Other players | Session mods of A |
|---|---|
| B runs the same set | On |
| B runs other session mods, not blocking | On |
| B runs other session mods, blocking | Off |
| B runs only client mods, not blocking | On |
| B has vanilla HELLDIVERS | Off |
| B not blocking, C blocking with a different set | Off: everyone has to allow them |

In friends-only and private lobbies, every row is On. The check runs again whenever someone joins, leaves or changes setup, and when the host changes who can join. Mods switch on and off live, and when that happens, session mods can undo what they changed.

## Hybrid Scopes

Mods with [Hybrid Scopes](wiki:scopes#hybrid-scopes) follow the same rules, one secondary scope at a time. The session secondary scopes run where session mods run, and the client ones run in any lobby. When the session secondary scopes switch off in public lobbies, the game names them and says the rest keeps working.

| Other players | Camera of A (client secondary scope) | Weapon range of A (session secondary scope) |
|---|---|---|
| B runs the same set | On | On |
| B has vanilla HELLDIVERS | On | Off |

The options of client secondary scopes don't count when Obsidian compares sets, and secondary scopes switched off in the mod options count for nothing.

## Mods every player needs

Some mods only work when everyone has them, such as mods that let more players into a lobby. The authors mark those, and they follow a stricter rule: these mods run only when every other player runs them too, at the same version and with the same option values, in any lobby, friends only included. Not blocking doesn't count for them. While a player without one of them is in the lobby, that mod switches off and the game says so, and the other session mods follow the usual rules.

> [!TIP]
> Option values the author marks as personal, such as a camera distance, don't count when Obsidian compares sets. Friends with a different camera distance still match.

## Expansions

[Expansions](wiki:scopes#expansions) run as client mods until the host starts the content. The start checks every player in the lobby: each has to run the same expansion, at the same version and with the same option values. If someone doesn't, nothing starts and the host learns who. The Guardrails switch doesn't count here.

Once the content starts, every game in the lobby follows the host. Players who try to join without the expansion are turned away, and the host sees their names. Nobody joining or leaving switches the content off for the players already in it. When the host stops the content, or a player leaves the lobby, the expansion is a client mod again for that player.

## Mods that can't switch off live

Game files that session mods replace, listed under `resources` in the manifest, can't switch off in the middle of a game. While a player with such mods hosts a public lobby, vanilla players can't join it, and the game tells them the version doesn't match. That player also can't take the content into a public lobby whose host doesn't run such content. Friends-only and private lobbies are open to everyone.

When a player who blocks session mods ends up in such a public lobby, the loader records a warning in `loader.log`, and the session mods that can switch off stay off. Leave the lobby, or play in a friends-only lobby.

## The Modded tab {#the-modded-tab}

The multiplayer terminal on the ship has three tabs with Obsidian: **Public**, **Modded** and **Friends**. Hosts running Obsidian publish a list of mods with the lobby: the name and version of each session mod and expansion that runs, and of each client mod unless the host hides them with the [Guardrails](wiki:guardrails#the-lobby-list). **Modded** lists only the public lobbies with such a list, and the other tabs mark those lobbies **MODDED**. Selecting one shows the list under **Mods in this lobby**. The list is only information: which mods run once a player is in the lobby follows the rules above.

On a Sandbox save the **Public** tab reads **Sandbox Public**, and lists only lobbies of other Sandbox players ([Saves](wiki:saves#the-sandbox-matchmaking-pool)).

## Invites

Steam invites and joining friends may cross matchmaking pools. The rules above still decide which mods run once the player is in the lobby.
