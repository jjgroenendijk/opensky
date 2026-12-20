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

A `DOOR` with `FNAM` bit 0x02 ("Automatic") opens when the player walks near it, not with the
use key. In `Skyrim.esm` the automatic doors are the `AutoLoadDoor01` family (DOOR 00031897,
model `AutoLoadMarker01.nif`), invisible load doors at the mouth of some caves and in front of
some entrances.

When the door's model loads, the game starts a distance check. Each frame it measures the 3D
distance from the player's position to the door's position. It uses no box. Two game settings
in `Skyrim.esm` set the distances: `fAutoDoorActivateDistance` (350) and
`fAutoDoorDisplayDistance` (700). An event fires only when the distance crosses one of them:

- "enter" when the last distance was above the threshold and the new one is at or below it;
- "leave" when the last distance was at or below it and the new one is above it.

Nothing fires on the first frame after the model loads, so a player who arrives already within
350 units is not sent back. The player must go out past 350 and come back in.

```mermaid
flowchart TD
    A[Distance crosses a threshold] --> B{Door, not Inaccessible?}
    B -- no --> X[Nothing]
    B -- yes --> M{Player mounted?}
    M -- yes --> N[Show sNotAllowedToUseAutoDoorsWhileonHorse]
    M -- no --> C{Already fading to a door, or moving between cells?}
    C -- yes --> X
    C -- no --> L{Activate free, or fighting locked?}
    L -- no --> X
    L -- yes --> E{Which crossing}
    E -- in past 700 --> F[HUD shows To and the destination]
    E -- in past 350 --> G[Mist screen, fade out over 0.5 s, use the door, clear the To line]
    E -- out past 700 or 350 --> H[Clear the To line]
```

- The door must not carry the Inaccessible flag (record flag 0x100).
- The player's model must be loaded.
- While Activate is locked, an automatic door still works if the fighting group is locked too.
  This is the only exemption from the Activate lock
  ([player controls](papyrus-script-state.md#player-controls)).
- The "To" line is built from `sTo` ("To") and the destination name, such as "To Skyrim". One
  language setting puts the name first. It is a HUD line of its own: the crosshair plays no part.
- The fade is an INI value, 0.5 s. After it the door is used, and the move is queued at once,
  with no second fade.
- `fTeleportDoorActivateDelayTimer` (0.6 s in `Skyrim.esm`) does nothing in the game. The game
  program never reads its value, so it times no teleport, fade, or second use of a door. OpenSky
  does not read it either.

In MQ101 the player enters Helgen Keep through two automatic doors, 00025FAE and 00025FB2, in
front of the visible keep doors. The quest locks Activate and fighting until the player is inside,
so the visible doors cannot be used. Both automatic doors have the enable parent 000F8214
(`dunCGPostMajorClutterMarker`) with the opposite flag, so they go away when the marker is enabled
after the quest.

An NPC uses an automatic door at 250 units and fades out within 150 units of it, on its own path
([NPC door travel](npc-door-travel.md#at-the-door)). A loaded NPC that goes through any door
fades its body out over 0.5 s, then moves. An NPC that is not loaded moves at once. A door with
the `FNAM` "Minimal Use" flag (0x08) is left out of an NPC's path when another way exists. The
open sound of a normal load door starts as it is used and plays over the fade, so most of an
open animation is hidden by the black. Most automatic doors have no model and so no animation.

OpenSky shows the "To" line in the activation prompt, after the crosshair target: a target under
the crosshair hides it. The game shows both.

The game refuses a door to a rider with `sNotAllowedToUseAutoDoorsWhileonHorse`. OpenSky refuses
every door while the player sits on a mount, and posts that message ([riding](riding.md)).
