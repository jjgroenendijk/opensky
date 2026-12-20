---
type: File Format
title: Actor response files
description: The meshes\responses text files that map behaviour graph events to engine
  actions, for actors and for the player.
tags: [format, animation, behavior, actors]
---

# Actor response files

A behaviour graph sends events, such as `weaponSwing` or `idleChairGetUp`. Two plain text files
say which engine action each event asks for. Both are in `Skyrim - Animations.bsa`:

- `meshes\responses\actorresponse.txt`, for every actor;
- `meshes\responses\playercharacterresponse.txt`, for the player.

No spec page covers these files: the UESP mirror has none. The layout below was read from the
install's own files with `openskycli vfs cat`.

## Layout

Each line is `event : action`, with a space on each side of the colon. Lines end in `\r\n`; the
last line of the player's file has no line end. The actor file has 88 lines and the player's 14.

The event is a graph event name. The game matches it without case: the graphs send
`IdleChairGetUp`, and the file writes `idleChairGetUp`. The action is the name of one engine
action. Two events may name one action: `attackStop` and `bashStop` both name
`AttackStopHandler`.

One line is not an event. `BackupResponse : ActorResponse` in the player's file names the file
that answers every event the player's file lacks. So the player uses its own action for the
events it lists and the actor's action for the rest.

## The furniture and flight lines

| Event | Actor file | Player file |
| --- | --- | --- |
| `idleChairSitting` | `ChairEnterHandler` | `PlayerChairEnterHandler` |
| `idleBedSleeping` | `BedEnterHandler` | `PlayerBedEnterHandler` |
| `idleChairGetUp` | `ChairFurnitureExitHandler` | `PlayerFurnitureExitHandler` |
| `idleBedGetUp` | `BedFurnitureExitHandler` | `PlayerFurnitureExitHandler` |
| `idleSleepGetUp` | `BedFurnitureExitHandler` | none: the actor's |

What these actions do is on the [furniture](../engine/furniture.md#sitting-down-and-standing-up)
page.

The flight lines give the events that set a flying actor's state
([dragon flight](../engine/dragon-flight.md)): `FlightTakeOff`, `FlightCruising`,
`FlightHovering`, `FlightLanding`, `FlightPerching`, `FlightLanded`, and `FlightLandEnd`, and the
flight actions `FlightAction`, `FlightActionEntryEnd`, `FlightActionEnd`, `FlightActionGrab`,
`FlightActionRelease`, and `FlightCrashLandStart`. The file has no line for `FlightLand`.

## What OpenSky reads

OpenSky parses both files into a table of event to action, and asks the player's table first for
the player. It acts on the furniture lines. Its other event handling matches event names
directly ([animation events](../engine/animation-events.md)), so a mod that renames an event in
these files changes only the furniture events in OpenSky.

No line in these files passes events to a furniture's own graph. That comes from the link between
the actor's graph and the furniture's graph ([furniture](../engine/furniture.md#the-furniture-graph)).
