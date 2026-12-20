---
type: Game Behaviour
title: Console, settings, and timing behaviour seen in the reference game
description: What the real Skyrim SE does with a few settings, console commands, the batch
  file, the field of view, and the game clock, as observed in the reference game under Wine.
tags: [reference, console, settings, camera, fov]
---

# Console, settings, and timing behaviour seen in the reference game

## Window and idle settings

Without the `bBorderless`, `bFull Screen`, `iSize W`, and `iSize H` keys in `SkyrimPrefs.ini`,
the game window does not match the capture size.

`bAlwaysActive=1` in `[General]` of `Skyrim.ini` keeps the game running while another app is in
front. Without it the game pauses on alt-tab, and a plugin inside it pauses too. The game ignores
the key in `SkyrimPrefs.ini` (observed 2026-10-29).

`fAutoVanityModeDelay=86400` in `[Camera]` of `Skyrim.ini` stops the idle camera. After two idle
minutes the game otherwise turns to a third-person camera that circles the player.
`bDisableAutoVanityMode=1` does not stop it, in either file (observed 2026-11-03).

## Console commands and toggles

Some console commands are toggles that nothing reports. `tgm` turns god mode off
when the save has it on, and the next long fall kills the player and reloads the save.
`tcl` flips collision. `cow` and `coc` can leave the game in third person. Many renderer settings
are read once at startup, so a live change to one may not show.

A seated player, such as one in the opening's cart, cannot be turned with `player.setangle z`:
the seated first-person view ignores the player's heading, and a teleport takes the player out
of the seat.

## The batch file

The game reads a batch file in its game folder only without an extension
(<https://en.uesp.net/wiki/Skyrim:Console#Using_Batch_Files_with_the_bat_Command>). The command
`bat <name>` runs it.

A batch file holds standard console commands:

| Command | Sets |
| --- | --- |
| `cow <worldspace> <x> <y>` or `coc <cell>` | The worldspace cell, or the interior by editor ID |
| `player.setpos x/y/z` | The player's feet |
| `player.setangle x` | Pitch; the console's positive pitch looks down |
| `player.setangle z` | Heading; 0 is north (+Y) and it turns clockwise |
| `set gamehour to` | The hour |
| `fw <FormID>` | The weather, without a transition |
| `fov <angle>` | The field of view |
| `tm` | Hides the HUD. It toggles, so a second run shows it again |
| `tfc 1` | Frees the camera and freezes the world. It toggles too |

## Field of view

The UESP console page says the console's default is "about 65" in one place and 75 in another, and
it does not say which axis it measures. The console's `fov` is the horizontal angle across the whole
window. In a 1280 x 720 capture pair on 2026-11-06 (`.logs/reference/20261106T180846/` and
`20261106T180916/`), `fov 80.69`, the 4:3 reading, drew distant buildings 1.33 times larger than a
65 degree vertical view, which is 16:9 over 4:3. `fov 97.11` put them at the same place within a few
pixels as that view. So a conversion at the window's 16:9 shape is right: 65 degrees vertical
becomes `fov 97.11`. A window of another shape needs the conversion at its own shape.

## Playing the opening fast

The game has no mode without drawing. `sgtm <x>` runs its clock faster, and `bAlwaysActive=1` keeps
it running in the background. Measured on 2026-12-18 at 1280 x 720, Low preset, with the quest
`MQ101` watched: at `sgtm 4` the ride went from stage 15 to stage 54, after the carts stop in
Helgen, in 62 s of wall time. At `sgtm 8` it stayed at stage 15 for 15 minutes: the gate box never
set stage 20. Use `sgtm 4` or less.
