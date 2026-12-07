# Poison Manager (WoW Forever)

A lightweight rogue addon for **World of Warcraft: Forever** (Interface 16001).

Choose a poison for each weapon, then press one action bar macro to keep them on:

- A weapon with no poison is done first (main hand, then off hand)
- If both weapons are poisoned, a press refreshes the one with the least time left, as long as that poison is in your bags
- Out of a poison a weapon needs? The press opens **Poisons**, the next press crafts one, and the next applies it. If a craft can't happen (missing reagents, unknown recipe), hover the minimap button to see why
- Defaults: Main Hand = Instant Poison V, Off Hand = Deadly Poison IV
- Settings are saved per character

## Install

**WowUp (recommended):** *Get Addons → Install from URL* and paste
`https://github.com/BenjaminSlate-cloud/Poison-Manager`. WowUp installs the `-forever.zip`
from the latest release.

**Manual:** download `PoisonManager-vX.Y-forever.zip` from the latest release and copy the
`PoisonManager` folder into:

```
World of Warcraft/_forever_/Interface/AddOns/
```

Releases are built by `.github/workflows/release.yml` whenever the `## Version:` line in
`PoisonManager.toc` changes, after a [luacheck](https://github.com/lunarmodules/luacheck) pass.

## Setup

1. Type `/poison macro` (or click **Get Action Bar Macro** in settings). A character macro
   called `PoisonMgr` lands on your cursor.
2. Drop it on an action bar slot and bind a key to that slot if you like.
3. Left-click the minimap button (or type `/poison`) to choose each weapon's poison.

The addon rewrites the macro's text out of combat so it always does the next step.

## Minimap button

| Action | What it does |
|---|---|
| Hover | Each weapon's poison, time left and bag count, and what the macro will do next |
| Left-click | Settings: poison per weapon, close the Poisons window after crafting, minimap button, get the macro |
| Drag | Move the button around the minimap |

## Commands

`/poison` and `/pmgr` both work.

| Command | What it does |
|---|---|
| `/poison` | Open settings |
| `/poison mh <poison>` / `/poison oh <poison>` | Set a weapon's poison, e.g. `/poison mh instant 5`, `/poison oh deadly 4`, `/poison oh none` |
| `/poison status` | Show each weapon's poison, time left and bag count |
| `/poison macro` | Put the `PoisonMgr` macro on your cursor |
| `/poison minimap` | Show or hide the minimap button |
| `/poison debug` | Turn troubleshooting messages on or off (off by default; the addon is silent otherwise) |

## Notes

- The game doesn't let addons change macros during combat. In combat the macro keeps the
  step it had when combat started; it updates as soon as combat ends. Crafting can't happen in combat.
- If you're replacing a *different* poison that's still on the weapon, the game asks you to
  confirm. Click **Yes**.
