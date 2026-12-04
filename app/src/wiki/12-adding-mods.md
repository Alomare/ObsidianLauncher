---
title: Adding and updating mods
group: Getting started
summary: The Obsidian Kit, importing a mod, requirements, updates and removing a mod.
---

## Importing

The [Store](app:store) installs mods in one click. For a mod downloaded elsewhere, drag the folder or the `.zip` onto the mod list in the [Mods](app:mods) tab, or click the green **Add** button above the list and choose **Import .zip** or **Import folder**. Several files can go in at once, and a notification says what happened to each.

Obsidian copies the mod into the library, so the download can be deleted afterwards. Nothing reaches the game until the next deploy.

### Mods made for Obsidian

A mod made for Obsidian has an `obsidian.json` file at the top of the folder or archive. Obsidian reads the name, version, options and keys from it and shows them in the details of the mod.

### Older mods {#older-mods}

Most HD1 mods shared today replace whole game bundles, with files named like `9e13b2414b41b842`. Obsidian compares each bundle in such a mod with the one in the game and keeps only the resources the mod really changes, so two older mods that touch different things can run together. Mods that bring `.patch_0` or `.patch_1` files import too, with no renaming by hand.

Older mods come in with the **unspecified** scope, because Obsidian can't tell what they change in a shared game. They run as client mods: they never keep a player out of a lobby, and they can't switch off in the middle of a mission ([Scopes](wiki:scopes)). An older mod that changes only sound banks comes in as a **client** mod, since a sound change stays on one PC.

A patch for another mod doesn't bring that mod with it. Import both and put the patch lower in the list. Check which version the patch was built for: the files the two share come from the patch, so a patch for an older version takes them back to that version.

A mod that is only a ReShade preset (a `ReShadePreset.ini`) isn't a game mod. It needs ReShade in the game folder, and the import says so.

> [!NOTE]
> Comparing bundles needs the original game files, so the import stops when they differ. A mod copied into the game folder by hand causes this: verify the game files in Steam and import again.

## The Obsidian Kit

Three mods come with Obsidian, in the locked **Obsidian Kit** folder at the top of the list:

- **Obsidian Patches**: small fixes, each an option ([F.A.Q](wiki:faq#what-is-obsidian-patches)). On from the start.
- **Obsidian API**: the library that Patches, the Trainer and many other mods build on ([Obsidian API](wiki:obsidian-api)). On from the start.
- **[Obsidian Trainer](wiki:trainer)**: an in-game menu that changes almost anything. Off until switched on.

They are mods like any other: they turn on and off, update from GitHub and can be removed. A click on the padlock unlocks the folder, so the mods can move and the folder can be renamed or deleted. A removed Kit mod installs again from the Obsidian Kit row at the top of the Store.

## Requirements {#dependencies}

Some mods need others to work, such as Obsidian API. Switching mods on and off never changes other mods: a mod that lacks a requirement still deploys and starts, without it. An orange broken chain beside the name marks such a mod, and the tooltip names what is missing or off.

A click on the chain opens the **Dependencies** tab in the details of the mod. It lists each mod this one requires, with the state at the right (**On**, **Off** or **Not installed**), and the mods that require this one. A missing mod the Store lists has a **Store** link beside it.

## Updating

Import the new version the same way. A mod with the same id replaces the one in the library, and the notification shows the old and new version numbers. Option values and keys stay, except for options whose type the author changed.

### From GitHub

A mod can name a GitHub repository. Obsidian asks GitHub for new versions of those mods at startup, unless it asked in the last six hours, and on request:

- **Check All for Updates**, an icon at the top of the Mods tab, asks about every such mod.
- **Check for Updates** in the bar at the foot of the list asks about the checked mods.

A mod with a new version shows it in gold in the Version column, and **Update to** in the details. A click on either shows the new version and a link to the changelog, then asks to confirm. The gold button with a number, at the top of the Mods tab, installs every waiting update at once. Only stable releases with a higher version are offered, and nothing installs without a click. Deploy afterwards to put the new versions in the game.

The Versions tab in the details lists every release, by channel, with what each one changed, and installs any of them, older ones included ([Channels](wiki:sharing#channels)).

## Removing

Right-click a mod and choose **Remove**, or use the bin under the close button in the details. To remove several, check them and use **Remove** in the bar at the foot of the list. The mod leaves the game at the next deploy.

## Pictures

A mod can bring a square picture. To set another one, open the mod in the details panel and click the picture. Profiles take a picture the same way.
