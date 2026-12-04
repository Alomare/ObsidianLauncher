---
title: Load order, conflicts and folders
group: Getting started
summary: Which mod wins when two change the same thing, and how to keep a long list tidy.
---

## Load order

When two enabled mods change the same game resource, the one lower in the list wins. The number beside each mod is the place in the load order. Drag a mod up or down to change it, or select it and use Alt+Up and Alt+Down.

## Conflicts

A warning sign on a row means the mod shares resources with another enabled mod. A yellow sign means this mod overrides files of another, and a grey sign means another mod overrides some files of this one. Hover over the sign to see which mods and how many files, or click it for the full list in the details.

A conflict is often fine. Two mods may change the same script on purpose, and the order decides which version reaches the game. When the result looks wrong in game, try the other order first.

Conflicts count only the resources a mod would deploy with the options chosen, so an option that is off never causes one. The lists that tell the game which units exist are an exception: mods that add a new weapon or unit each change them, and Obsidian merges those lists, so such mods work together in any order.

## Sort Mods

A mod can ask for a place in the load order: first, last, before or after other mods, or before or after every mod that replaces game files. A new mod takes the place it asks for when it joins a profile. After that the order belongs to the player, until **Sort Mods**, the button right after the profile at the top of the Mods tab, puts the whole list back in line with the requests.

Nothing moves before **Apply**. The window lists the new order with each moved mod marked, the old and new place, and the reason; hovering over a reason that mentions files shows them. After Apply, **Undo** in the bar at the foot of the list puts the old order back.

- Mods that ask for nothing keep their order, and as few mods move as possible.
- When two orders move as many mods, the one that loses fewer files wins. The later mod takes a shared file whole, so the mod with fewer files goes later and overwrites a smaller part of the other.
- Requests that can't all hold, such as two mods that both ask to load last, aren't guessed at. Those mods stay in place, listed under **Not moved** for ordering by hand.
- Mods in a locked folder don't move, and no mod goes inside a locked folder. A mod that lands inside another folder joins it.

## Folders

Folders group mods in the list and change nothing in the game: the load order runs from the top of the list to the bottom, through every folder.

- **Create Folder** at the top of the Mods tab makes one, and right-clicking checked mods puts them in a new folder.
- Drag mods onto a folder name to move them in, and drag the folder to move the mods in it together.
- Click the arrow to fold a folder away.
- Right-click a folder to rename it, change the color or delete it. Deleting asks whether the mods go too or stay in the list.
- The padlock before the name locks the folder: the name, color, place and mods stay as they are until it is unlocked.

**Mod folder tint**, in the Theme tab of [Settings](app:settings), sets how strongly the folder color shows on the rows.
