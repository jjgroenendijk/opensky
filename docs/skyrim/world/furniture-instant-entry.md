---
type: Game Behaviour
title: Furniture instant entry
description: How the game puts an actor straight into its furniture without the walk or the entry clip, such
  as a dragon onto its perch.
tags: [engine, furniture, actors]
---

# Furniture instant entry

The instant entry is one way into [furniture](furniture.md).

The instant entry puts an actor straight into its furniture:

1. Reserve the marker and set the actor's quick flag.
2. Set sit state 1, or 5 for a bed, which links the furniture graph.
3. Test `ActionActivate` with the furniture as the target. The activate idle tree runs now, and
   `IsEnteringInteractionQuick` reads 1. This needs the actor's behaviour graph.
4. Ask for the clips of the idle's event, before all waiting idles. If this succeeds, set sit state
   3, or 7, at once; if it fails, force the actor out with no exit clip. Then clear the flag.
5. With the furniture's 3D loaded, move the actor onto the marker with its heading at once.
6. Send the event to the graph in a later frame, when the clips are ready. If the furniture is gone
   or the graph refuses the event, the actor is forced out then.

The waiting entry has its own place. A [`PlayIdle`](../animation/idle-runtime.md#papyrus-playidle) in
the meantime passes the sit check and waits beside it, and neither replaces the other. The entry is
sent first, also when both are ready in the same frame. Only when its clips still load and the idle's
clips are ready is the idle sent first, and the graph can then refuse it.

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
Patrol steps look at their furniture ([below](#which-furniture)). Ordinary
furniture with no 3D, in a cell that is not attached, is sat in directly (sit state 3). A perch
always goes on to the marker search, and a free marker gets the instant entry. The pass runs:

- once after the player goes through a load door into an interior, over every actor of the new
  cell: not the player, an actor in combat, a dead one, one with no AI or low processing, one
  whose package follows, accompanies, or escorts the player, or one with a reserved marker. The
  people of the new cell are at the High level by then ([below](#entering-an-interior));
- when an actor's behaviour graph is built, unless that actor is in the player's cell or the
  door sweep will visit it. While a loading screen is open, an actor in the player's cell gets the
  pass too, such as after a door to the outside;
- when a save finishes loading, for each loaded actor with 3D;
- when the 3D of a flyer in the air is attached
  ([the 3D attach](dragon-package-flight.md#when-the-3d-is-attached)). That step first sets sit
  state 0 and clears the movement path, and after the pass it can start the cruise, even when the
  pass has just seated the actor. A flyer that already sat before the attach skips this step.

The pass itself tests neither distance nor whether the actor already travels to the
furniture. A flyer that heads for a perch never reserves a marker, so the door sweep always takes
it. The player's arrival by travel into furniture also uses the instant entry. An Activate step at
the low [process levels](../ai/ai-process-levels.md) does not: it counts the furniture and seats
nobody.
No Papyrus function and no console command sets the quick flag.

## Which furniture

Only the running step of the package counts. For Sequence[Travel, Sit] a Travel that has not ended
stays the running step, so the actor walks to its seat. In the pass a Travel step does nothing but
put a rider on its horse.

| Running step | What the pass does |
| --- | --- |
| Sit | Takes the first furniture, in the order of its targets, that has a free marker |
| Sleep | The same, but nothing while the actor has a path running |
| Sandbox | Uses the seat or bed of its activity. With no activity, or one with no object such as wandering, it first makes a pick by the normal rules |
| Patrol | Uses a free marker of the patrol's present marker, when that is furniture, and nothing while the actor has a path. A flyer at a Sky Marker starts to cruise ([package flight](dragon-package-flight.md#patrol)) |
| Orbit | A flyer starts to cruise |
| Hover | A flyer goes to its hover point in phase 3 |

- There is no distance limit, and the actor need not be in its package's place. The furniture must
  be in the same interior or the same worldspace. For a sandbox the actor must be in the same cell
  or worldspace as its place.
- On the furniture, the actor's own reserved marker wins, then the first free marker in the list,
  not the nearest. A marker whose keyword the actor lacks comes last.
- When the sandbox picks an idle marker, a standing meal, or wandering, the pass does nothing. The
  normal update starts that activity later, with a walk.
- An actor whose sandbox activity still has a seat from before gets that seat again, with no new
  pick.
- For an actor that the pass seats, the clock of the activity started at the pick, so it already
  runs when the actor sits.

The first frame shows the seat loop. An ordinary chair has an instant idle of its own, and the human
graph goes from it straight to the loop. The sound of sitting down still plays. Furniture without
such an idle most likely starts its normal entry clip.

## Entering an interior

```mermaid
sequenceDiagram
    participant P as Player
    participant C as New cell
    participant A as Its actors
    P->>C: loading screen open, player put in the cell
    Note over C: the cell is attached
    C->>A: other references first, then the actors go to High
    Note over A: from Low or Middle-low: placed on the navmesh<br/>by the rules of arriving
    A->>A: 3D and behaviour graph are made
    C->>A: the pass seats them
    C->>P: loading screen closes
```

The placement is on the page about [actors outside the loaded
area](../actors/unloaded-actors.md#arriving-in-the-loaded-area). An actor from
Middle-low or Low lost its seat on the way down, so it is placed like any other. A seated actor from
Middle-high stays in its seat.

So most people who should sit already do when the player sees the room. The 3D of all of them is
most likely ready by then. An actor is not seated when its sandbox picks something without a seat,
when no place is free, when it is dead, down, or in combat, when it follows or escorts the player,
when it already holds a marker, when another step runs, or when the furniture refuses the entry.

Example: a guest of an inn has a sandbox and was at the Low level. The player walks in. The guest
has no activity, so the pass picks one. A chair gives a guest who already sits. An idle marker gives
a guest who stands and then walks to it.

## An exterior cell that attaches

No sweep goes over the actors of an exterior cell while the player walks. Each actor gets the pass
when its behaviour graph is built. Its level is set just before that, so the pass finds it at High
when the cell is attached, and at Middle-high when the cell is only loaded, but never at Low. The
pass does the same at both levels. Which of the two happens more often is not known.

At Helgen, `DragonTowerAttack` (`GetIsID DragonTowerHole01` on the target) has only
`EnterTowerAttackInstant`, which needs `IsEnteringInteractionQuick` 1 and raises
`EnterPerchTowerAttackInstant`. So the tower wall is entered either by the perch's own landing,
`FlyStopPerchTowerAttack`, or by the instant entry. An ordinary activation of it finds no idle.

Stage 25 of `MQ101DragonAttack` disables Alduin and stage 50 enables him again, while his package
sits him at the tower hole. An Enable gives the actor a new AI process, marks it for the pose
set-up pass when its graph is built, moves it to its package's start location, and queues its
3D. For a flyer whose Sit package's first furniture is a perch, that location step puts it on
the perch with flying state 5. The pose set-up pass then seats Alduin by the instant entry, and
stage 40's `PlayIdle` of `PerchTowerAttackSmashBite` breaks the wall. The graph is built and the
pass runs while the 3D is being built, so he sits before the 3D-attach step.

`Enable` returns before the 3D exists: the script waits only until the work of the frame's end is
done, normally one frame. A `PlayIdle` before the graph exists is lost, and the wall stays closed. So
the bite depends on a fast load. The game always loads the 3D through its queue, and the player's cell
and its 8 neighbours are the most urgent class.
