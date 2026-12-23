---
type: File Format
title: Actor response files
description: The meshes\responses text files that map behaviour graph events to game
  actions, for actors and for the player.
tags: [format, animation, behavior, actors]
---

# Actor response files

A behaviour graph sends events, such as `weaponSwing` or `idleChairGetUp`. Two plain text files
say which game action each event asks for. Both are in `Skyrim - Animations.bsa`:

- `meshes\responses\actorresponse.txt`, for every actor;
- `meshes\responses\playercharacterresponse.txt`, for the player.

No spec page covers these files: the UESP mirror has none. The layout below was read from the
install's own files.

## Layout

Each line is `event : action`, with a space on each side of the colon. Lines end in `\r\n`; the
last line of the player's file has no line end. The actor file has 88 lines and the player's 14.

The event is a graph event name. The game matches it without case: the graphs send
`IdleChairGetUp`, and the file writes `idleChairGetUp`. The action is the name of one game
action. Two events may name one action: `attackStop` and `bashStop` both name
`AttackStopHandler`.

One line is not an event. `BackupResponse : ActorResponse` in the player's file names the file
that answers every event the player's file lacks. So the player uses its own action for the
events it lists and the actor's action for the rest.

## Action names

Most actions are named after their event, with `Handler` at the end: `HitFrame` asks for
`HitFrameHandler`. These differ:

| Event | Action |
| --- | --- |
| `weaponSwing`, `weaponLeftSwing` | `WeaponRightSwingHandler`, `WeaponLeftSwingHandler` |
| `BeginWeaponDraw`, `BeginWeaponSheathe` | `WeaponBeginDrawRightHandler`, `WeaponBeginSheatheRightHandler` |
| `weaponDraw`, `weaponSheathe` | `RightHandWeaponDrawHandler`, `RightHandWeaponSheatheHandler` |
| `preHitFrame` | `AnticipateAttackHandler` |
| `bashStop`, `staggerStop` | `AttackStopHandler`, `StaggeredStopHandler` |
| `AttackWinStartLeft`, `AttackWinEndLeft` | `AttackWinStartHandler`, `AttackWinEndHandler` |
| `MLh_SpellFire_Event`, `MRh_SpellFire_Event` | `LeftHandSpellFireHandler`, `RightHandSpellFireHandler` |
| `Voice_SpellFire_Event` | `VoiceSpellFireHandler` |
| `bowReset` | `ArrowDetachHandler` |
| `ActivationDone` | `ActionActivateDoneHandler` |
| `AddRagdollToWorld` | `AddRagdollHandler` |
| `AnimObjLoad`, `AnimObjDraw` | `AnimationObjectLoadHandler`, `AnimationObjectDrawHandler` |
| `ZeroOutCameraPitch` (player file) | `ZeroPitchHandler` |

## The furniture and flight lines

| Event | Actor file | Player file |
| --- | --- | --- |
| `idleChairSitting` | `ChairEnterHandler` | `PlayerChairEnterHandler` |
| `idleBedSleeping` | `BedEnterHandler` | `PlayerBedEnterHandler` |
| `idleChairGetUp` | `ChairFurnitureExitHandler` | `PlayerFurnitureExitHandler` |
| `idleBedGetUp` | `BedFurnitureExitHandler` | `PlayerFurnitureExitHandler` |
| `idleSleepGetUp` | `BedFurnitureExitHandler` | none: the actor's |

What these actions do is on the [furniture](../world/furniture.md#sitting-down-and-standing-up)
page.

The flight lines give the events that set a flying actor's state
([dragon flight](../world/dragon-flight.md)): `FlightTakeOff`, `FlightCruising`,
`FlightHovering`, `FlightLanding`, `FlightPerching`, `FlightLanded`, and `FlightLandEnd`, and the
flight actions `FlightAction`, `FlightActionEntryEnd`, `FlightActionEnd`, `FlightActionGrab`,
`FlightActionRelease`, and `FlightCrashLandStart`. The file has no line for `FlightLand`.

No line in these files passes events to a furniture's own graph. That comes from the link between
the actor's graph and the furniture's graph ([furniture](../world/furniture.md#the-furniture-graph)).
