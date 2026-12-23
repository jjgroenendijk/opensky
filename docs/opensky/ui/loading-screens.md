---
type: Subsystem
title: Loading screens
description: How OpenSky covers a door transition, a fast travel, or a load with a loading screen, when it is
  picked, how long it holds, and how it is drawn.
tags: [engine, ui, streaming]
---

# Loading screens

The game's timeline and scene are on [the Skyrim page](../../skyrim/ui/loading-screens.md).

## Timeline

1. A door transition starts, and the world pauses. When the player uses a door, the view first
   fades to black as the game does. The new scene replaces the old
   one only once the view is black. OpenSky counts that wait in real time, not in world time,
   because the world is paused under the fade. A teleport that is not the player using a door
   goes dark at once: the loading screen opens the fade overlay fully black. No screen is picked
   yet, because the destination's location is not known until its cell record is read.
2. The destination scene is ready. OpenSky picks a screen for the destination's `XLCN`
   location and shows it.
3. The screen holds for at least 1.5 seconds from that point, a minimum OpenSky chose. Then it
   closes, and the black fade overlay stays: it holds black for 1.5 seconds after the load
   ends, then fades in over 1.0 second, and closes. So the view is clear 2.5 seconds after the
   load ends. Player input is dropped until the overlay closes. The world stays paused only
   while the screen shows. The black hold and the fade in are the fade overlay, not the
   Loading Menu, so the world and its scripts run again under them. A script fade that starts
   there, such as the opening ride's `Game.FadeOutGame` from black, keeps the view black,
   because both covers draw and the view is at least as dark as either.
4. A transition that fails keeps the old scene and shows no loading screen. The black still
   holds for 1.5 seconds and then fades in over 1.0 second. A random door with no target fails
   before the fade, so it shows only its message: OpenSky starts the fade of a random door when
   its search has found a target. A cell build that
   has not finished 60 seconds after the transition started counts as failed, a limit OpenSky
   chose. A result that still arrives later is dropped, and the next door or teleport works.

A fast travel works like a door. The view goes dark at once, because the destination's
location is known only when its cell is built. Then the screen is picked for that location,
and it holds until the near grid around the marker and its first distant ring are in, or
for at most 60 seconds.

Loading a save, Continue, a launcher start, and a script's `MoveTo` of the player over a
[long way](../../skyrim/scripting/papyrus-moveto.md#the-player) also show a screen. It is picked at
once, because the save's place is not read yet. It holds until the player stands there, and then
until the near grid around the player and its distant ring are in, as at a session start, or for at
most 90 seconds, a limit OpenSky chose. A new game's first move works the same way, so the cart
ride never starts with only the player's own cell in full detail. Before that first move, from the
moment the player confirms New, the view is black and player input is dropped, but the world runs,
because the opening quest must run to move the player.

A session that starts in the world, not at the title screen, also starts behind a loading
screen. It is picked at once and holds until the near grid and the first ring of
[distant LOD](../world/distant-lod.md) are in, or for at most 60 seconds. So the world never opens
with bare sky past the grid edge. Then the same minimum and fade apply.

OpenSky builds a cell much faster than the game,
so without a minimum the screen would flash for one frame and the tip could not be read. So
OpenSky shows the screen for at least 1.5 seconds; the game has no such minimum.

A session start picks only from the screens marked for the main menu, because no game is
loaded yet. Every other cover picks from the screens whose conditions pass.

## Drawing

OpenSky draws the game's scene, described on [the Skyrim
page](../../skyrim/ui/loading-screens.md#the-games-scene).

- The cover is its own render layer with its own camera. While it shows, the renderer draws
  only the cover: the screen's `STAT` model and the mist, seen from the scene's camera with the
  scene's field of view. The world, the player body, and the first-person arms are not drawn.
- The cover is lit only by the scene's three lights, and only its own models cast shadows. The
  world's lights, fog, and terrain do not reach it.
- The mist is built once when the screen shows, so its particles and its sequences keep running
  while the screen holds. They run on the scene's own time, because the world is paused. The mist
  plays `AutoPlay`, then `AutoLoop`. `AutoFadeOut` is left out, because the scene closes at once
  and nobody sees it.
- The HUD is hidden while the cover shows, and returns when the cover is gone.
- During the fade, the world draws again under a black panel whose opacity falls to zero.
- A screen with no model, and the dark frame before a screen is picked, show black with no mist.
- The arrow keys stand in for the game's stick while they are held: left and right turn the
  model, and up and down change the field of view. A click and drag works as the game's mouse.

OpenSky also leaves out the world's image space modifiers and the screen fade while the scene shows.
When no plugin names an image space that decodes, the scene keeps the world's image space.

## The loading movie

It draws on the SWF overlay layer, and the HUD movie under it is
hidden. These facts were measured with `openskycli swf action-list --movie loadingmenu` and
`swf movie-probe`. OpenSky answers `RequestLoadingText` with the screen's `DESC` text and calls
`SetLevelProgress` with the player's level after `FadeInMenu`. It calls `FadeOutMenu` when the
cover starts its fade. Until the movie is decoded, the tip shows in the UI overlay in the
system font.

## Checking it in the game

`openskycli game debug loadscreen <editor ID>` holds one screen, and
`debug loadscreen` with no ID releases it.
`openskycli game debug fasttravel <marker name>` travels as the map does. `state menu` shows
`loading`: whether the cover is up, the screen, its camera path, the player's turn in degrees,
the field of view, and whether the loading movie is up.

## Commands

- `openskycli nif 'meshes\Cameras\<name>.nif' --sequences` reads the keys of a loading camera mesh.
