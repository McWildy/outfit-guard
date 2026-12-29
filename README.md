# Outfit Guard

Changing clothes at a car trunk can write what you are wearing, such as body armor, into your saved outfit and hide its jacket. This mod undoes that.

- **Protect saved outfits:** a change to an existing saved outfit is put back. New outfits are protected as soon as you save them, deleted ones are forgotten.
- **Restore jacket after armor:** when body armor comes off, the jacket it covered goes back on. This also works for the partner while Jason and Lucia are together.

Both switches are under **Settings > PengVIn > Mods**. There are no hotkeys.

## Good to know

- Needs [VISE](https://github.com/letilav0/VISE). Made for title build 1.0.2.1, single player.
- **Back up your saves first.** The mod changes saved outfits.
- After loading a save, only added body armor counts as damage. Any other difference is taken as that save's own outfit and kept.
- Mods that edit saved outfits on purpose will have their changes undone while **Protect saved outfits** is on.

## Build and test

```sh
cargo build --release --locked
lua tests/simulate.lua scripts/outfit_guard.luau   # Lua 5.4
```

## Credits

By McWildy, MIT License. The body armor list comes from VISE's wardrobe catalog, derived from [Kerosene](https://github.com/ACDevkit/Kerosene) by ACDevkit (MIT). See `THIRD-PARTY.txt`.
