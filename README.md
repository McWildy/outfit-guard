# Outfit Guard (VISE script only)

Changing clothes at a car trunk can write what you are wearing, such as body armor, into your saved outfit and hide its jacket. This script undoes that.

- **Protects saved outfits:** a change to an existing saved outfit is put back.
- **Restores your jacket:** when body armor comes off, the jacket it covered goes back on, also for the partner while Jason and Lucia are together.

This branch is for Windows and other ports that run [VISE](https://github.com/letilav0/VISE) scripts. **On PengVIn, use the [normal version](https://github.com/McWildy/outfit-guard) instead**, it has switches in the menu. Don't run both at once.

> **Not tested outside PengVIn yet.** Back up your saves first: the script changes saved outfits.

## Install

1. You need title build 1.0.2.1 and VISE 0.5.0 or newer with its Luau plugin.
2. Download `outfit_guard.luau` from the [release](https://github.com/McWildy/outfit-guard/releases/tag/v0.1.3) and put it in VISE's `scripts` folder.
3. Start the game. VISE's log should say `[guard] loaded`.

To turn a part off, change `true` to `false` at the top of the file.

## Good to know

- After loading a save, only added body armor counts as damage. Any other difference is taken as that save's own outfit and kept.
- Mods that edit saved outfits on purpose will have their changes undone while `PROTECT_SAVED_OUTFITS` is on.

## Test

`lua tests/simulate.lua outfit_guard.luau` (Lua 5.4)

## Credits

By McWildy, MIT License. The body armor list comes from VISE's wardrobe catalog, derived from [Kerosene](https://github.com/ACDevkit/Kerosene) by ACDevkit (MIT). See `THIRD-PARTY.txt`.
