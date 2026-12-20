---
type: Subsystem
title: Furniture instant entry
description: How the game puts an actor straight into its furniture without the walk or the
  entry clip, such as a dragon onto its perch.
tags: [engine, furniture, actors]
---

# Furniture instant entry

The instant entry is one way into [furniture](furniture.md).

The instant entry puts an actor straight into its furniture:

1. Reserve the marker and set the actor's quick flag.
2. Set sit state 1, or 5 for a bed, which links the furniture graph.
3. Send `ActionActivate` with the furniture as the target. The activate idle tree runs now, and
   `IsEnteringInteractionQuick` reads 1.
4. If the action succeeds, set sit state 3, or 7; if it fails, force the actor out with no exit
   clip. Then clear the flag.
5. With the furniture's 3D loaded, move the actor onto the marker with its heading at once.

The move needs high or middle-high processing. It takes the marker's x and y offsets with z set
to 0, through the furniture reference's position, rotation, and scale, so the actor stands at
the reference's own height. The heading is the reference's rotation plus the marker's heading. A
perch without 3D is not moved, and the entry still succeeds; other furniture without 3D fails. A
failed entry plays no exit clip: sit state 4, the exit as an instant action, then sit state 0,
with no recorded furniture and no reservation. The instant entry never sets the flying state.

The furniture must be neither disabled nor deleted, and be a perch, have its 3D, or be in an
attached cell.

A pose set-up pass runs the instant entry. It visits one actor and skips a dead, knocked-down, or
ragdolled one. When the running package is the stand-up or a land-at package and the actor is a
flyer with 3D, the pass first puts it in cruising flight. Then the Sit, Sleep, Sandbox, and
Patrol steps walk their furniture candidates, each in the actor's cell or worldspace. Ordinary
furniture with no 3D, in a cell that is not attached, is sat in directly (sit state 3). A perch
always goes on to the marker search, and a free marker gets the instant entry. The pass runs:

- once after the player goes through a load door into an interior, over every actor of the new
  cell: not the player, an actor in combat, a dead one, one with no AI or low processing, one
  whose package follows, accompanies, or escorts the player, or one with a reserved marker;
- when an actor's behaviour graph is built, unless that actor is in the player's cell or the
  door sweep will visit it;
- when a save finishes loading, for each loaded actor with 3D;
- when a flying actor's 3D is attached, while no save loads and its sit state is not 3 or 7.
  This step first sets sit state 0 and clears the movement path. After the pass, unless a
  take-off is under way, it sets flying state 2, puts `TweenPosition` and `TweenRotation` on the
  actor's own place and heading, sets `TweenEntryDirection` 0, and runs `ActionFlyStart`
  (`FlyStartCruise`), even when the pass has just seated the actor.

Nothing in the pass tests distance, the flying state, or whether the actor already travels to the
furniture. A flyer that heads for a perch never reserves a marker, so the door sweep always takes
it. A low-process activate step and the player's arrival by travel into furniture also use the
instant entry.
No Papyrus function and no console command sets the quick flag.

At Helgen, `DragonTowerAttack` (`GetIsID DragonTowerHole01` on the target) has only
`EnterTowerAttackInstant`, which needs `IsEnteringInteractionQuick` 1 and raises
`EnterPerchTowerAttackInstant`. So the tower wall is entered either by the perch's own landing,
`FlyStopPerchTowerAttack`, or by the instant entry. An ordinary activation of it finds no idle.

Stage 25 of `MQ101DragonAttack` disables Alduin and stage 50 enables him again, while his package
sits him at the tower hole. An Enable gives the actor a new AI process, marks it for the pose
set-up pass when its graph is built, moves it to its package's start location, and queues its
3D. For a flyer whose Sit package's first furniture is a perch, that location step puts it on
the perch with flying state 5. The pose set-up pass then seats Alduin by the instant entry, and
stage 40's `PlayIdle` of `PerchTowerAttackSmashBite` breaks the wall. The game seats him before
the 3D-attach step, as the wall opens in the game; when that step comes first, its cruising
would take him off the perch.

OpenSky passes each event that reaches an actor's effect graphs to the graph of the furniture
the actor uses, a seat or a perch, until it stands up.

OpenSky runs the instant entry only for a dragon: when it first appears among the loaded
flyers, out of the air, with a Sit package on a loaded perch. It puts the dragon on the perch's
marker with the marker's own height, and runs no cruising afterwards. The load-door sweep, the
save-load pass, the graph-build pass, and the low-process activate step do not run it.
