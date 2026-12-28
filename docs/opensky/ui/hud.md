---
type: Subsystem
title: Gameplay HUD
description: How OpenSky runs the vanilla HUD movie, drives its modes, and hides its placeholder
  clips.
tags: [rendering, ui, swf, hud]
---

# Gameplay HUD

The game's rules are on [the Skyrim page](../../skyrim/ui/hud.md).

The gameplay HUD is the vanilla `Interface\hudmenu.swf`, loaded through the
[virtual file system](../core/vfs.md) and run by the [AS2 runtime](as2-runtime.md) on
the
[SWF layer](swf-layer.md). Before it publishes any state, the engine checks that the
functions it needs exist on `/HUDMovieBaseInstance`. Missing game data, a missing function, or a
renderer failure leaves the HUD off and logs the reason. It never stops the 3D world from starting.

## The movie's functions

The movie's function names and argument shapes are on the Skyrim page. OpenSky keeps headings in 0
up to 360. The player and compass angles get the same camera yaw.

## Activate prompt

The labelling code gives each target its verb, its name, and the third line. `HUDCore.prompt` joins
them by the game's [rules](../../skyrim/ui/activate-prompt.md). The name of the key goes to the
movie when the movie loads, when the binding changes, and when a gamepad is connected or removed.
The movie loads its own exported bitmap of that name, such as `E.png`; OpenSky makes a shape for
each exported bitmap, because a clip can show only shapes.

## Crosshair item stat

OpenSky sends the damage or armour rating after the player's skill and perks, the numbers the
inventory item card shows. Ammunition counts alone, with the Archery skill.

## Automatic door line

The To line goes through `SetLoadDoorInfo`. The movie keeps the line and shows it whenever no
target is under the crosshair. The Activate lock does not hide it.

## Authored placeholder clips

Start-up hides the authored samples, so raw font markup and `Dialogue Line 1Dialogue Line 2` do not
show in play. The item info and its gray bar show only while an item lies under the crosshair.

The subtitle holder is also used for real. Writing a line sets
`/HUDMovieBaseInstance/SubtitleTextHolder/textField` and shows the holder. Clearing the line hides
the
holder, so no empty box is left ([dialogue menu](dialogue-menu.md)).
Hiding a meter hides its clip. Crosshair and compass visibility use the movie's own setters.

## HUD modes

The modes were probed with `openskycli swf movie-probe`. OpenSky drives the six that follow the
player and the scripts, bottom first:

| Mode | When OpenSky puts it on | What it hides of the base mode |
| --- | --- | --- |
| `HorseMode` | The player rides a horse | Stamina meter, crosshair, item info, arrow info, stealth meter |
| `WarHorseMode` | The player rides a horse with a weapon drawn | Item info, stealth meter |
| `Swimming` | The player swims | Stealth meter |
| `StealthMode` | The player sneaks | Crosshair |
| `CartMode` | `Game.SetHudCartMode` | All but messages, subtitles, and tutorial hints |
| `MovementDisabled` | `DisablePlayerControls` turned movement off | As `CartMode`, but quest updates stay |

Only one of the first four is on at a time, in the order of the table. `MovementDisabled` sits above
`CartMode`. `WarHorseMode` follows the game's rule in [HUD under menus](../../skyrim/ui/hud.md#hud-under-menus).

The table's order holds for modes that go on together. After that each new mode goes on top, so
sneaking with a menu open puts `StealthMode` above the menu's mode. The lockpicking menu's mode goes
on when its movie has loaded.

OpenSky takes every shown mode off and puts the new stack on whenever the stack changes, so the
movie's stack always matches. The movie's own setters, such as `SetCompassAngle` and
`SetCrosshairTarget`, do not show a part that a mode hides. OpenSky's own switches write
`_visible` on the meters, the enemy health bar, the item info, and the subtitle holder, the same
property the modes write. So after each mode change OpenSky applies them again, and it never shows
one of them while the top mode hides it. A HUD movie that starts again, such as after a menu, gets
the modes again.

`openskycli game debug cartmode on|off` sets cart mode. `state menu` shows `hud.cartMode` and the
stack as `hud.modes`.

## Sneak eye

[Detection](../ai/detection.md) moves the shown number of the
[sneak eye](../../skyrim/ui/hud.md#the-sneak-eye) once per frame. The HUD compares it with the
number it showed last. A first number plays `FadeIn`, no number plays `FadeOut`, and a change to 0
or 100 sends the text. A movie that starts again gets the present number. `state menu` shows it as
`hud.sneakEye`, which is null while the eye does not show.

## HUD under menus

OpenSky hides the HUD layer while the title menu or the title sequence is shown, and shows it
again when they close; `state menu` shows this as `hud.underTitle`.

## Timing

HUD changes are collected and applied once between frames. A target change only marks the prompt
and marker dirty, and the frame hook changes the renderer.
OpenSky steps the timeline in whole movie frames at the movie's own frame rate, and moves it by at
most 1/24 s of time in one display frame, so a stall does not play seconds of animation at once.

## The HUD layer

The HUD draws on its own SWF layer, under the menu layer
([SWF layer](swf-layer.md#layers)). A menu movie takes the menu layer and leaves the HUD
running under it. The HUD Opacity setting and a loading screen's cover reach only the HUD layer.
OpenSky puts the menu modes on in the order the menus opened, above the modes that follow the
player. `Favor` is on while the player chooses a target in [follower command
mode](../ai/follower-commands.md), and goes below the other player modes, in the order of the
reset above. `Favor` hides the three meters. The menu modes hide every part OpenSky also switches:
the meters, the enemy health bar, and the item info.
