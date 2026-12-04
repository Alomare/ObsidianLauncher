---
title: Scopes
group: Playing online
summary: Client, session, expansion, library and unspecified mods, Hybrid Scopes, and what each one may do.
---

HELLDIVERS is a co-op game. Mods that change enemies, weapons or missions change the game for everyone in the lobby, not only for the players who installed them. Obsidian sorts every mod into a scope, so players who never installed a mod are never affected by it.

## Client mods

Client mods change only what one player sees, hears or presses: the camera, the HUD, input, menus, local visuals and sound. Nothing they do reaches the other players, so client mods run everywhere, in any lobby, with anyone. Obsidian Patches is a client mod.

## Session mods

Session mods can change the shared game: balance, enemies, spawns, missions, physics, anything other players would notice. In a public lobby, session mods only run when every other player allows them. Alone, and in a friends-only or private lobby, they always run ([Playing online](wiki:multiplayer)).

Deployed session mods affect every mission, whether they run or are switched off: Galactic War and leaderboard results aren't sent, and Proving Grounds is closed ([The Galactic War](wiki:galactic-war)). Matchmaking stays the same as for vanilla players ([Matchmaking](wiki:multiplayer#matchmaking)).

## Expansions

Expansions extend the main game and leave vanilla unaffected. They add content that stands apart from the normal game, such as an arcade mode reached from a separate mission screen on the ship, and change nothing outside that content.

Outside the content, expansions count as client mods. Matchmaking stays normal, Galactic War results are sent, and Proving Grounds stays open. The screens and menu pages that lead to the content show in any lobby, and nothing else the expansion does runs.

The host starts the content. Obsidian first checks that every player in the lobby runs the same expansion, at the same version and with the same option values. If someone doesn't, the start is refused and the host learns who. Otherwise every game in the lobby follows the host into the content, and while it runs:

- the expansion can change the shared game, as a session mod does;
- the Galactic War and leaderboard results of that mission aren't sent, and Proving Grounds is closed;
- the lobby moves to a matchmaking pool for that expansion, where players who run it at the same version find the lobby;
- players who try to join without the expansion are turned away before reaching the mission.

When the content ends, or when the player leaves the lobby, the expansion is a client mod again.

## Libraries

Libraries are code other mods build on, such as Obsidian API. They take the scope of the mods using them: session while an enabled session or hybrid mod requires them, and client the rest of the time. Libraries that no mod uses, or that only client mods and expansions use, keep the normal matchmaking pool and the Galactic War results. Expansions get full use of the libraries they require while the content runs.

## Hybrid Scopes

Mods can run with more than one scope. The scope the author declares in `scope` is the primary scope: older versions of Obsidian read only that one, and run the whole mod with it. Secondary scopes hold the code, options and files of the mod that behave differently from the primary scope.

Session mods with a client secondary scope keep that code running in any lobby. A camera mod, for example, has session as the primary scope, keeps the camera in a client secondary scope and puts a longer weapon range in a session secondary scope. In lobbies that aren't cleared, the session secondary scopes switch off, the client ones keep running, and the game says which ones went off.

Expansions with a session secondary scope also run that code outside the content in cleared lobbies, and switch it off in lobbies that aren't cleared. Inside the content of the expansion, everything runs as before.

Secondary scopes can have an option in the details of the mod that switches them on and off. While a session secondary scope is on, the mod counts as a session mod for the deploy: Galactic War results aren't sent and Proving Grounds is closed. With every session secondary scope off, session mods deploy as client mods and expansions as expansions, and the Galactic War and Proving Grounds are back after the next deploy.

Session mods with a client and a session secondary scope both on are **hybrid**.

## Unspecified mods

Mods that don't declare a scope are unspecified, and so are older mods imported from whole bundles, because Obsidian can't know what they change. Unspecified mods run as client mods in any lobby, since keeping a player out of multiplayer on a guess would be worse. When unspecified mods do change the shared game, the other players may notice, so play them with people who have them too.

Mods that ask to run only while every player runs them (`every_player`) are session mods, whatever scope they declare.

## In the app

Every row of the mod list has a diamond for the scope: black for unspecified, green for client, red for session, white for libraries (grey on the light theme) and yellow for expansions. Hybrid mods have a diamond split in two, green on the left and red on the right. Hovering over it shows the name of the scope and what it means, with a WIKI tag: a click opens this page at that scope. The details of each mod name the scope too, and for mods with more than one scope, the About tab ends with the list of scopes, marking those that are off.

## Who decides the scope

The author of the mod declares it in the `obsidian.json` file, and Obsidian enforces it. When the lobby isn't cleared, the hooks of session mods switch off by themselves, and the hooks of expansions stay off until the content starts, so the author writes none of that ([Writing session mods](wiki:session-mods)).

> [!WARNING]
> Scopes are promises from the authors. Mods that call themselves client but change the shared game break the rules, and Obsidian can't always tell. [What the guardrails can't do](wiki:honest-limits) covers this.
