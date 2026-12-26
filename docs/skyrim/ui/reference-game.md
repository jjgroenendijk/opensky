---
type: Game Behaviour
title: Console, settings, and timing behaviour
description: What the real Skyrim SE does with a few settings, console commands, the batch
  file, the field of view, and the game clock.
tags: [reference, console, settings, camera, fov]
---

# Console, settings, and timing behaviour

## Window and idle settings

Without the `bBorderless`, `bFull Screen`, `iSize W`, and `iSize H` keys in `SkyrimPrefs.ini`,
the game window does not match the capture size.

`bAlwaysActive=1` in `[General]` of `Skyrim.ini` keeps the game running while another app is in
front. Without it the game pauses on alt-tab, and a plugin inside it pauses too. The game ignores
the key in `SkyrimPrefs.ini`.

`fAutoVanityModeDelay=86400` in `[Camera]` of `Skyrim.ini` stops the idle camera. After two idle
minutes the game otherwise turns to a third-person camera that circles the player.
`bDisableAutoVanityMode=1` does not stop it, in either file.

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
it does not say which axis it measures. The console's `fov` is the horizontal angle of a 16:9
window, and the game converts it for other shapes ([field of view](../camera/field-of-view.md)). So
65 degrees vertical is `fov 97.11` in every window. The game starts at 80. Give the number twice,
such as `fov 80 80`, or the arms go to 75 after some menus.

## Playing the opening fast

The game has no mode without drawing. `sgtm <x>` runs its clock faster, and `bAlwaysActive=1` keeps
it running in the background. At `sgtm 4` the opening ride runs as at normal speed. At
`sgtm 8` the gate trigger never sets `MQ101` stage 20, so the ride stops at stage 15.
