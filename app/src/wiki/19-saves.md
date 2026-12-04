---
title: Saves
group: Getting started
summary: Official and Sandbox saves, Steam Cloud, and the Sandbox matchmaking pool.
---

The [Saves](app:saves) tab keeps every save of the Steam account signed in on the PC, in two groups:

- **Official** saves, marked with a star, are the normal game files, the ones the Galactic War and Steam know.
- **Sandbox** saves, marked with a cube, are extra saves Obsidian keeps apart, for modded play, custom wars and the editor. They never reach the Galactic War.

The save marked **Active** is the one the game boots next. Nothing here changes while the game runs.

The tab is laid out like the Mods tab: the saves on the left, with rank, samples and time played, and the details of the selected save on the right, with buttons for what it can do. The right-click menu of a row has the same actions, and a double-click on a Sandbox opens the editor. **New** at the top makes a blank Sandbox or Official save, or imports a Sandbox from a zip.

Sandbox saves have a check box, and **Ctrl+A** checks every one shown. The bar at the foot then exports them, a zip each into one folder, or deletes them; the active save stays.

## Official saves

An Official save is the progress the game and Steam know about. The first time the Saves tab opens, the current game files are added as an Official save named Main. An Official save can:

- **Switch to** an older Official save, or **Restore** a snapshot. Obsidian first keeps the save in use in the library and backs up the game files, then writes the chosen save over them.
- **New** starts a blank Official save, kept in the library until it is switched to.
- **Snapshot** keeps a copy of the save to come back to.
- **Duplicate as Sandbox** copies the progress into a new Sandbox and leaves the Official save as it is.
- **Delete** removes an Official save kept in the library, one at a time, after a backup and after typing the save name. The Official save in the game files can't be deleted: switch to another Official save first.

Official saves can't be renamed, exported or edited.

### Steam Cloud

The game loads the Steam Cloud copy first. So when Official saves are switched with the game closed, Obsidian writes the Cloud files as well as the local ones. Steam uploads the new save at the next sync and shows no dialog. When Steam isn't tracking the files, Obsidian writes only the local ones, and the game makes the Cloud files again at the next save. Switching also clears the results waiting for the game servers, so old saves don't report old missions.

The backups of the game files are in the backups folder ([Where the files are](wiki:how-obsidian-works#where-your-files-are)).

## Sandbox saves

Sandbox saves live only on this PC, so they never touch Steam Cloud or the Official files. Sandbox saves can be created, duplicated (also from an Official save), renamed, deleted, exported to a zip, imported from one, and [edited](#the-save-editor).

Every new Sandbox, blank, duplicated or imported, starts with all the tutorials done: boot camp, the galactic war tutorials, the introduction and hints of the admiral on the ship, and the hellpod arrows.

Sandbox saves need Obsidian Loader in the game. If **Play** is pressed with a Sandbox selected and nothing deployed, Obsidian asks to [deploy](wiki:deploy-and-purge) first, and **Deploy Loader** in the Saves tab puts the loader in the game without any mod. Without the loader the game opens the Official save, untouched.

### The Sandbox matchmaking pool

Sandbox saves can't move the official war. While a Sandbox is active:

- Reporting to the game servers is blocked and waiting results are dropped.
- Achievements are blocked.
- Sandbox players only see and join other Sandbox lobbies, and the multiplayer terminal says **Sandbox Public** above the lobby list. Friends are included: a player on a Sandbox and a friend on an Official save can't join each other, and the refused invite says so.

Official saves can join anything, as always ([Playing online](wiki:multiplayer)). Custom wars from Commander play on Sandbox saves, in a separate pool: any Sandbox, or the one made for the war when none is picked or the host keeps the war to it.

## The save editor {#the-save-editor}

**Edit** on a Sandbox opens the editor, with the game closed. Changes wait for **Save**, which writes them all at once. **Discard**, the arrow beside Save, forgets them all, and the arrow at the end of a row undoes only the change on that row. The tabs are:

- **Overview**: the stats of the save, **Max everything** and **Reset progression**. Both ask first and write at once, so they need no other changes waiting.
- **Character**: the rank (a dropdown tied to the XP field), samples with the research points they make, cosmetics, boss influence and tutorial flags.
- **Arsenal**: weapons, stratagems and perks, one table per category, with a search box. Each row has an owned switch, weapons have named upgrades, and stratagems have a level.
- **Mods**: one section per mod with save data. Mods that are off grey out and keep the data. For mods no longer in the library, the data is listed by name, with a delete button.

Item names and limits come from a list taken from the game. Items in the save that the list doesn't know are kept and shown with their raw names. Items that come with a rank can't be switched off, since the rank gives them back.

### Paid DLC

Obsidian reads which DLC the Steam account owns from the Official saves, where the game records it at each login.

- Owned DLC shows **Owned on Steam**. Steam grants it, so the owned switch stays on, but the upgrades can change, and owned DLC cosmetics can be picked. **Max everything** maxes the upgrades of owned DLC, and **Reset progression** clears them.
- DLC the account doesn't own shows locked, with a lock in place of the switch, and the cosmetics lists leave those cosmetics out. The editor never writes that DLC, and Max everything and Reset progression leave it alone.

The check is only as fresh as the last login. DLC bought since then, or unticked in Steam at that login, counts as not owned until the game opens once with an Official save. The record inside a Sandbox is ignored, since imported Sandbox saves can carry the record of another player.

> [!NOTE]
> Exported and imported saves are always Sandbox saves. Import checks the file, removes the waiting results, and removes paid DLC the account doesn't own from the imported save.
