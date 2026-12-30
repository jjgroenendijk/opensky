---
type: Game Behaviour
title: Doors
description: How a load door names its destination, how it fades the screen before the move,
  and how an automatic door opens.
tags: [game, doors, interaction, loading]
---

# Doors

A door with the "Open" action and an `XTEL` teleport moves the player to its linked door. The
use key reaches it through the shared [interaction](interaction.md#activation) path.

## Load doors

A door with `XTEL` names where it leads instead of its own `FULL`: for example, the crosshair over
Breezehome's front door reads "Open Breezehome". The crosshair text, the "To" line of an automatic
door, and the [local map](../ui/local-map.md#door-markers) use the same steps:

1. A door reference with `XTNM` shows the title (`FULL`) of that message, never its body (`DESC`). With
   an empty title the next step follows.
2. When the far door stands in an interior, the name is that cell's `FULL`. An empty name stays empty.
3. When the far door stands outdoors, the name is the [place name](../formats/weather.md#regn) at the
   far door.
4. When the far door cannot be found, the name is empty.

Neither the door's base name nor a name set on it by an alias or a script is ever in the prompt. An
ordinary door does show that name: the set one, else the base name.

The prompt is "Open", a new line, and the destination, also when the load door stands open. An
ordinary door shows "Close" while it is open or opening. For a locked door the player has no right
to enter, it is "Unlock", the destination, and the lock level. An inaccessible door shows no prompt.

The door's own names still decide whether it works:

| Base name (`FULL`) | Set name | Result |
| --- | --- | --- |
| Empty | None | The crosshair cannot target it, and use is refused |
| Empty | Set | The crosshair targets it and shows the destination. Use is refused |
| Set | Any | It works. With an empty destination the prompt is "Open" and an empty line |

The refusal for an empty base name holds for every actor, the player and NPCs.

A press or `Activate` through an activate parent makes the parent object the user of the door. The
lock test is for actors only, so a locked ordinary door opens and keeps its lock data. A load door
plays its animation and moves nobody. `SetOpen` does not ask for the lock either.

## The load door fade

A normal load door, one without the Automatic flag, fades the screen before the move:

1. The use key starts the door's open animation and its open sound.
2. The fade waits until the "Open" sequence in the door's NIF model reaches its stop time. It waits
   only when the model has a controller manager with both an "Open" and a "Close" sequence, in
   upper or lower case, and the door's cell is attached. In every other case the fade starts at
   once, in the same step as the use. Examples are a door with no loaded model, with one sequence
   missing, or with only a behaviour graph.
3. The fade overlay opens. It stays clear for 0.01 s, then turns black, linearly, over 0.4 s,
   and stays black.
4. When "Open" ends, the door starts its "Close" sequence at once, while the fade runs.
5. At the end of the fade the game queues the player's move. The load follows
   ([loading screens](../ui/loading-screens.md#timing)).

The 0.01 s and the 0.4 s are INI values, not game settings in `Skyrim.esm`. The fade never looks
at the destination, so a door into the same interior fades the same way. If the player's own
fade already runs, the move is queued at once with no screen fade. While the overlay is open,
player input is dropped, so the player cannot use the door again during the fade
([fades and input](../camera/vehicle-camera.md#looking-around-while-seated)). A new use while the
"Open" or the "Close" animation plays does nothing.

The wait has no time-out. When the "Open" sequence never ends, there is no fade and no move.
Examples are a sequence that loops, and a door that is disabled or unloaded while it opens.

### The open state of a load door

| Moment of a normal use | `GetOpenState` | In a save |
| --- | --- | --- |
| Before the use | 3, closed | Closed |
| While it opens | 2, opening | Open |
| From the start of the closing | 4, closing | Closed |
| After it | 3, closed | Closed |

`GetOpenState` also gives 1 for an open door and 0 for something that is not a door.

A script's `SetOpen` acts only when the state differs. It plays the door's animation and never
starts the fade or a move. The door then stays open, and most likely a save keeps it open.

When the player uses a load door that is already open, it only closes, and the player does not move.
The lock is tested first, as for any use. The door's open sound plays, with the "Close" animation
and its own sounds, and `OnClose` comes at the end of the animation. It is no crime. An NPC that
uses an open load door closes it too, but [goes through](../ai/npc-door-travel.md#at-the-door).

Example: a script opens a load door with `SetOpen`. The prompt still says "Open". The first use by
the player closes the door, and the second one opens it and moves the player.

Of 221 vanilla door models, 183 have both sequences. All of those play once, typically in 0.6 to
1.33 s. The other 38 fade at once: 33 have no animation, 4 have only a behaviour graph, and 1 has a
graph and sequences with other names.

A load door refuses a rider with the fail sound and no message
([travel on a mount](mount-travel.md#doors)).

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
  ([player controls](../scripting/papyrus-script-state.md#player-controls)).
- The "To" line is built from `sTo` ("To") and the destination name, such as "To Skyrim". One
  language setting puts the name first. A name set on the door reference wins over the name of
  the destination. It is a HUD line of its own: the crosshair plays no part.
- The fade is an INI value, 0.5 s. After it the door is used, and the move is queued at once,
  with no second fade.
- `fTeleportDoorActivateDelayTimer` (0.6 s in `Skyrim.esm`) does nothing in the game. The game
  program never reads its value, so it times no teleport, fade, or second use of a door.

In MQ101 the player enters Helgen Keep through two automatic doors, 00025FAE and 00025FB2, in
front of the visible keep doors. The quest locks Activate and fighting until the player is inside,
so the visible doors cannot be used. Both automatic doors have the enable parent 000F8214
(`dunCGPostMajorClutterMarker`) with the opposite flag, so they go away when the marker is enabled
after the quest.

An NPC with an automatic door on its path fades out from 150 units before it and uses the door when
it arrives
([NPC door travel](../ai/npc-door-travel.md#at-the-door)). A loaded NPC that goes through any door
fades its body out over 0.5 s, then moves. An NPC that is not loaded moves at once. A door with
the `FNAM` "Minimal Use" flag (0x08) is left out of an NPC's path when another way exists. The
open sound of a normal load door starts as it is used and plays over the fade, so most of an
open animation is hidden by the black. Most automatic doors have no model and so no animation.

A move whose linked door cannot be found still fades back in
([a failed door transition](../ui/loading-screens.md#a-failed-door-transition)).
