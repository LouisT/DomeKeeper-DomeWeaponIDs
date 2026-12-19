# Dome Weapon IDs

In solo and co-op, each Keeper wears the same color as the dome weapon they control. Solo weapons show only the color. In multiplayer, occupied weapons also show a matching portrait or a short player name if there’s no portrait.

![Dome Weapon IDs gameplay preview showing cyan and amber lasers with keeper tags](workshop/preview.png)

[View Dome Weapon IDs on Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3851600925)

## Play

Enable Dome Weapon IDs in a mod-enabled build of Dome Keeper. Enter a weapon station to see your matching color. Unoccupied weapons keep their usual appearance. The mod doesn’t unlock a second weapon or change controls, damage, or upgrades.

Open **Pause → Dome Weapon IDs** at any point during a run and select the swatch beside your name. Your color follows you between stations.

- **Presets** are the default. Pick from 24 colors, including Black, Cyan and Amber. The first column shows the eight slot defaults, starting with **Hot Pink** for Player 1 and **Blue** for Player 2. Use the arrow keys or D-pad to move, confirm to apply, or press Back to cancel. A check mark and outline show the selected preset.
- **Use full color picker** opens the original editor when you select a swatch. This preference is saved locally. Switching modes keeps your color, even if it doesn't match a preset.

**Solo play** uses the same saved color for your player slot as hosting co-op. **Reset my color** restores just your slot and leaves the other saved colors intact.

**In co-op**, your choice is shared when you select a preset or release the full picker. Players who join later receive the current palette.

Each active Keeper has a unique RGB color. Dimmed presets show the name of the player using that color. Hover over a shortened name to see it in full. The color becomes available when that player changes color or leaves. The full picker also rejects duplicates. If a saved color is taken when someone joins, the host assigns an unused default to the joining Keeper. A personal reset is available when the player's default is free.

- **The host** can change any player’s color or use **Reset all colors** to restore the default palette.
- **Other players** can change their own color or use **Reset my color**. In split-screen, the player who opened the pause menu controls their own swatch. The host’s primary local Keeper can edit all swatches.

The host saves the shared colors by player slot, including changes guests make. Joining another host leaves your own saved palette intact. Everyone should use the same mod version.

**Match Keeper colors to weapons** is on by default. Turn it off to keep the original suits and portraits. **Show player tags in multiplayer** controls the portraits and name tags described below. Playing solo leaves this preference unchanged. These switches and **Enable Dome Weapon IDs** affect only your screen.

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
make preview MOD=DomeKeeper-DomeWeaponIDs COUNT=1
make preview MOD=DomeKeeper-DomeWeaponIDs COUNT=2 -- WEAPON=tesla
make smoke MOD=DomeKeeper-DomeWeaponIDs SMOKE=solo
make smoke MOD=DomeKeeper-DomeWeaponIDs -- WEAPON=artillery
make smoke MOD=DomeKeeper-DomeWeaponIDs MOD_ARGS="--rendered --keepers infiltrator beastmaster"
make smoke MOD=DomeKeeper-DomeWeaponIDs SMOKE=lan MOD_ARGS="--players 4"
make test MOD=DomeKeeper-DomeWeaponIDs
make package MOD=DomeKeeper-DomeWeaponIDs
```

Use `COUNT=1` for a solo preview or `COUNT=2`, `3` or `4` for split-screen. The default is two players. Solo starts with one weapon. Split-screen equips both stations so you can swap operators and check their colors.

Choose `WEAPON=laser` (default), `sword`, `tesla`, `artillery`, or `turrets`. You can also pass a specific Keeper and weapon together, for example `make preview COUNT=1 MOD_ARGS="--keepers assessor --weapon tesla"` from the mod checkout.

The solo test checks preset navigation, cancellation, selection marks and saved picker preferences. The rendered test samples both Keeper suits and captures the settings panel and preset grid. The LAN test starts a host and a guest on the same machine and checks mixed picker modes, initial colors, edit permissions, host overrides and resets. With four players, each peer gets a second local controller.

## Steam Workshop

`make prepare MOD=DomeKeeper-DomeWeaponIDs` stages the ZIP, preview image and listing in `dist/workshop/`. Inspect those files before publishing. The 512 × 512 preview is in `workshop/preview.png`. The Workshop configuration targets item `3851600925`.
