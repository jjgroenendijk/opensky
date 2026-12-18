---
type: Subsystem
title: Doors
description: How a load door names its destination, how it fades the screen before the move,
  and how an automatic door opens.
tags: [engine, doors, interaction, loading]
---

# Doors

A door with the "Open" action and an `XTEL` teleport moves the player to its linked door. The
use key reaches it through the shared [interaction](interaction.md#activation) path.

## Load doors

A door with `XTEL` names where it leads instead of its own `FULL`, as observed in the game:
the crosshair over Breezehome's front door reads "Open Breezehome". The name is the far
door's interior cell `FULL`, or for an exterior the `FULL` of the worldspace that holds it,
such as "Whiterun". A door whose destination has no name keeps its own name.

## The load door fade

A normal load door, one without the Automatic flag, fades the screen before the move:

1. The use key starts the door's open animation and its open sound.
2. The fade starts at the door's "Open" event. A door with an animation graph sends it when its
   graph reports "Open". A door with no graph, or with no loaded model, sends it at once.
3. The fade overlay opens. It stays clear for 0.01 s, then turns black, linearly, over 0.4 s,
   and stays black.
4. At the end of the fade the game queues the player's move. The load follows
   ([loading screens](loading-screens.md#timing)).

The 0.01 s and the 0.4 s are INI values, not game settings in `Skyrim.esm`. The fade never looks
at the destination, so a door into the same interior fades the same way. If the player's own
fade already runs, the move is queued at once with no screen fade. While the overlay is open,
player input is dropped, so the player cannot use the door again during the fade
([fades and input](vehicle-camera.md#looking-around-while-seated)). There is no other wait
before a door can be used again.

When during the open animation a door's graph reports "Open" is not known. OpenSky starts the
fade at the use key.

## Automatic doors

A `DOOR` with `FNAM` bit 0x02 ("Automatic") opens when the player walks into it, not with the
use key. The Creation Kit wiki page "Door" (<https://ck.uesp.net/wiki/Door>) says it is
activated when the player enters its space. OpenSky takes that space as the base's `OBND` box
at the reference's position, rotation, and scale. A door without bounds is left out. The door
fires once when the feet enter the box, and again only after they leave it. In `Skyrim.esm` the
automatic doors are the `AutoLoadDoor01` family, invisible load doors at the mouth of some caves.

Three game settings from the install tune them. No source says how the game applies them, so
each use is OpenSky's reading:

- `fAutoDoorActivateDistance`: the door opens only while the feet are inside its box and within
  this distance of the door's reference.
- `fAutoDoorDisplayDistance`: when the crosshair is on nothing else, the HUD names the nearest
  automatic door within this distance, as `sTo` ("To") and the destination, such as
  "To Skyrim". The crosshair never picks one directly.
- `fTeleportDoorActivateDelayTimer` (0.6 s in `Skyrim.esm`) does nothing in the game. The
  game program never reads its value, so it times no teleport, fade, or second use of a door.
  OpenSky does not read it either.

The game starts the fade of an automatic door at once, over 0.5 s, and the player sets it off
by distance, at 350 units from the door. After that fade the door is used, and the move is
queued at once, with no second fade. An NPC uses an automatic door at 250 units and fades
out within 150 units of it. A loaded NPC that goes through any door fades its body out over
0.5 s, then moves. An NPC that is not loaded moves at once. A door with
the `FNAM` "Minimal Use" flag (0x08) is left out of an NPC's path when another way exists. The
open sound of a normal load door starts as it is used and plays over the fade, so most of an
open animation is hidden by the black. Most automatic doors have no model and so no animation.

The game refuses a door to a rider with `sNotAllowedToUseAutoDoorsWhileonHorse`. OpenSky refuses
every door while the player sits on a mount, and posts that message ([riding](riding.md)).
