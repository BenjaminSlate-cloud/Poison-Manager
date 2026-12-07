# Poison Manager (WoW Forever)

A lightweight rogue addon for **World of Warcraft: Forever** (Interface 16001).

- Choose a poison for your main hand and off hand (default: Instant Poison V / Deadly Poison IV)
- One icon: each click applies the next poison to the next weapon that needs it (main hand first, then off hand)
- A weapon "needs" poison when it has none or less than 5 minutes left (adjustable)
- Out of that poison? The click opens **Poisons**; the next click crafts a batch (5 by default, fewer if you're short on reagents). Missing reagents are listed in chat
- Under the icon: time left on each weapon (red = none, yellow = refresh soon, green = fine). The number on the icon is how many of the next poison you have

## Install

**WowUp (recommended):** *Get Addons → Install from URL* and paste
`https://github.com/BenjaminSlate-cloud/Poison-Manager`.
WowUp installs the `-forever.zip` from the latest release.

**Manual:** download `PoisonManager-vX.Y-forever.zip` from the latest release and copy the
`PoisonManager` folder into:

```
World of Warcraft/_forever_/Interface/AddOns/
```

Releases are built by `.github/workflows/release.yml` whenever the `## Version:` line in
`PoisonManager.toc` changes, after a [luacheck](https://github.com/lunarmodules/luacheck) pass.

## Using the icon

| Action | What it does |
|---|---|
| Click | Apply the next poison, or open Poisons / craft if you're out |
| Shift-click | Refresh the weapon with the least time left, even if it's not low yet |
| Right-click | Settings: poison per weapon, refresh threshold, craft batch size, lock, auto-close Poisons |
| Drag | Move the icon (when unlocked) |

**Keybind:** make a macro containing `/click PoisonManagerButton` and put it on a bound action bar slot.

## Commands

`/poison` and `/pmgr` both work.

| Command | What it does |
|---|---|
| `/poison` | Open settings |
| `/poison mh <poison>` / `/poison oh <poison>` | Set a weapon's poison, e.g. `/poison mh instant 5`, `/poison oh deadly 4`, `/poison oh none` |
| `/poison status` | Show each weapon's poison, time left and bag count |
| `/poison show` / `hide` | Show or hide the icon |
| `/poison lock` / `unlock` | Lock or unlock the icon position |
| `/poison reset` | Move the icon back to the middle of the screen |
| `/poison debug` | Toggle debug messages |

## Notes

- The game doesn't let addons change what a button does during combat. In combat the icon
  does whatever it was set to when combat started; it updates as soon as combat ends.
- If you're replacing a *different* poison that's still on the weapon, the game asks you to
  confirm. Click **Yes**.
- Crafting can't happen in combat.
- Settings are saved per character.
