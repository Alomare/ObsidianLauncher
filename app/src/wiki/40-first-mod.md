---
title: A first mod
group: Making mods
summary: A working mod from two files, with no compiler or other tools to install.
---

Obsidian mods are folders with an `obsidian.json` file that describes the mod, plus the files it uses. Script mods need one Lua file. Obsidian compiles the Lua when it deploys, so mods are plain text, and the game tools are never needed.

## 1. Make the folder

Make a folder anywhere, for example `hello-helldiver`, with two files in it:

```
hello-helldiver/
  obsidian.json
  main.lua
```

## 2. Describe the mod

`obsidian.json`:

```json
{
  "obsidian": 1,
  "id": "author.hello-helldiver",
  "version": "1.0.0",
  "name": { "en": "Hello Helldiver" },
  "description": { "en": "Writes a line to the log when the game starts." },
  "authors": ["Author Name"],
  "scope": "client",
  "entry": "main.lua",
  "loader_api": 1
}
```

- `id` is permanent and must be unique. Start it with the author name, so two authors never pick the same one.
- `scope` is `client` because this mod changes nothing other players could notice ([Scopes](wiki:scopes)).
- `entry` is the script the loader starts.

## 3. Write the script

`main.lua`:

```lua
obsidian.log("Hello from a first mod")

obsidian.after_startup(function()
  obsidian.log("Every mod has started")
end)
```

The loader gives every mod a global table named `obsidian` with the functions of the [Loader API](wiki:loader-api).

## 4. Try it

1. Drag the folder onto the mod list in the [Mods](app:mods) tab.
2. Turn the mod on and click **Deploy**.
3. Start the game, then close it.
4. Open the logs with **Open logs** in the System tab of [Settings](app:settings) (`ObsidianLauncher\logs` in the game folder). `authorhello-helldiver.log` has the two lines, and `loader.log` shows the mod starting. Mod logs are named after the mod id, keeping only letters, digits, `_` and `-`.

To change the mod, edit the files and import the folder again. Since the id is the same, the new copy replaces the old one. Raise `version` for every new release shared.

> [!TIP]
> The mods that come with Obsidian are normal mods too. Obsidian Patches is a good example of a client mod with options, and the files are in [the ObsidianPatches repository](https://github.com/Alomare/ObsidianPatches).

## Next steps

- [The obsidian.json file](wiki:manifest) lists every field.
- [Options and keys](wiki:options-and-keys) lets players set up the mod in the app.
- [Hooks](wiki:loader-api#hooks) are how mods change what the game does.
- [Writing session mods](wiki:session-mods) matters as soon as the mod changes the shared game.
