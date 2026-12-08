---
title: Store
group: Know your tabs
summary: Mods ready to install in one click, and how to get a mod into the Store.
---

The [Store](app:store) lists mods that install with one click, newest first. The **Obsidian Kit** sits in a row at the top: Obsidian API, Obsidian Patches and Obsidian Trainer, the mods Obsidian is built around.

## Finding a mod

The row over the cards filters by [scope](wiki:scopes), sorts the list and keeps only installed mods. In narrow windows, those controls fold into one **Filters** menu. The search box matches names and descriptions.

Each card shows the picture, the name, a short description and the tags:

| Tag | Meaning |
|---|---|
| Silver square | **Obsidian Verified**: the mod is made and kept up by the Obsidian team, or by someone who earned their trust |
| Colored square | The [scope](wiki:scopes) of the mod. With [Hybrid Scopes](wiki:manifest#hybrid-scopes), the square is split corner to corner: the primary scope at the top left, the secondary scope at the bottom right |
| **EA** (early access) | A version under 1.0, still in development, where later versions can change a lot. Mods in private repositories are early access too, and show only to GitHub accounts that can read them ([Account](wiki:tab-account)) |

A green corner marks installed mods. A yellow corner with an up arrow marks mods with a newer version in the Store.

## The page of a mod

A click on a card opens the page of the mod: the description, the versions with what each one changed, the options, the mods it requires or that require it, and the open issues on GitHub. The panels at the right open with a click on the title.

**Install** downloads the newest version from GitHub, with every mod it requires, into the library. The mod arrives switched off: switch it on in the [Mods](app:mods) tab and deploy. **Update** replaces an installed copy with the newest version, and **Uninstall** removes the mod from the library.

With a GitHub sign-in ([Account](wiki:tab-account)), the page of a mod can also:

- star the mod on GitHub;
- **Report an issue**: a form that files an issue in the repository of the mod, under the GitHub account, with the Obsidian problem report attached if wanted. The replies show in the Reports tab of [Account](app:account).

## Adding a mod to the Store

The Store reads a public list, the [Obsidian Store Index](https://github.com/Alomare/ObsidianStoreIndex). A mod gets in when an admin of the Store approves the repository:

1. Publish the mod in a public GitHub repository, with `obsidian.json` at the root (see [The manifest](wiki:manifest)).
2. Make releases tagged `v` and the version, such as `v1.0.0`, with the mod zip attached. The Store installs the newest stable release.
3. Optionally, add `thumbnail.jpg` (16:9) at the root of the repository and an icon named by `image` in the manifest. The README becomes the description on the page of the mod.
4. Click **Submit Mod** in the Store, signed in with a GitHub account that can push to the repository. Obsidian checks the repository, lists any problems, then adds the `obsidian-hd1-mod` topic to it. Adding the topic on GitHub by hand works too, and removing it withdraws a submission still waiting for review.

The index is rebuilt every hour from the releases, so new releases show in the Store within the hour. Obsidian Verified is given by the Store Index to the GitHub accounts it trusts: the tag follows the account that owns the repository, never the authors manifests name.
