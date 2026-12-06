# Dome Weapon IDs

See who’s controlling the dome weapons in co-op. Every occupied weapon shows a compact keeper portrait, or a short player name if there’s no portrait.

![Dome Weapon IDs gameplay preview showing cyan and amber lasers with keeper tags](workshop/preview.png)

[View Dome Weapon IDs on Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3851600925)

## Play

Enable Dome Weapon IDs in a mod-enabled build of Dome Keeper. In co-op, enter a weapon station to see its operator cue. Unoccupied weapons keep their usual appearance. The mod doesn’t unlock a second weapon or change controls, damage, or upgrades.

When another keeper is playing with you, open **Pause → Dome Weapon IDs** to turn the mod visuals on or off for your game. The menu item is hidden when you play alone. Uncheck **Show player tags** to hide portraits and name tags without turning off colors. The panel lists each connected player’s name and weapon color. Click a swatch to change that player slot’s color; **Reset colors** restores the original palette. Tag visibility and color choices are saved on your client and don’t affect anyone else.

| Dome weapon | What to look for |
| --- | --- |
| **Laser** | The beam, aiming line, and beam effects take the operator’s color. A compact keeper tag sits beside the muzzle. |
| **Sword** | The blade and mount take the operator’s color, and a keeper tag sits beside the hilt. |
| **Tesla** | The front and back rings and the active aiming reticle take the operator’s color. A keeper tag sits in the center of the aiming circle, or rests at the crystal when idle. When both stations are occupied, the rings separate slightly so you can see both. |
| **Artillery** | The gun guide and mortar trajectory take the operator’s color. The keeper tag follows the barrel as it moves. |
| **Turrets** | A compact badge identifies the operator of the bank, not the aim of individual automatic turrets. |

For a manual install, run `make package` and place the ZIP from `dist/` in your game project’s `mods/` folder. If you installed a LaserColors test ZIP before the rename, remove or disable that old copy first. For co-op testing, use the same mod-enabled build and the same mod version on both players’ machines. [Mod testing guide](https://github.com/DomeKeeperMods/Docs/wiki/Testing-your-Mod)

## Development

Place this checkout at `DomeKeeper-ModTools/mods/DomeKeeper-DomeWeaponIDs/`. Run `make setup` from the [ModTools](https://github.com/LouisT/DomeKeeper-ModTools) root to prepare the editor and recover your installed game. Use `GAME_PROJECT` if you already have a recovered project in a different directory.

Run these commands from the ModTools root:

```sh
make preview MOD=DomeKeeper-DomeWeaponIDs COUNT=2 -- WEAPON=tesla
make smoke MOD=DomeKeeper-DomeWeaponIDs -- WEAPON=artillery
make test MOD=DomeKeeper-DomeWeaponIDs
make package MOD=DomeKeeper-DomeWeaponIDs
```

Use `WEAPON=laser` (default), `sword`, `tesla`, `artillery`, or `turrets`. Preview equips both stations without affecting normal gameplay. Put one keeper at each station, then swap and check that the cues follow the operators. Use `MOD_ARGS='--weapon tesla'` if you prefer a flag.

## Steam Workshop

`make prepare MOD=DomeKeeper-DomeWeaponIDs` stages the ZIP, preview image and listing in `dist/workshop/`. Inspect those files before publishing. The 512 × 512 preview is in `workshop/preview.png`. The Workshop configuration targets item `3851600925`.
