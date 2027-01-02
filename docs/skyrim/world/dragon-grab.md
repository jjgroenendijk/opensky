---
type: Game Behaviour
title: Dragon grab
description: "How the FlightGrab procedure makes a dragon catch a target in flight: the approach, the clip events, the kill and the joint, the release, and what ends the procedure."
tags: [engine, dragon, packages, actors]
---

# Dragon grab

The FlightGrab procedure makes a flyer catch a target in the air and drop it. Only an actor whose
race flies can do it. Alduin uses it in three templates: `dunCGAlduinFlightGrabTemplate`,
`dunCGAlduinFlightGrabNoCollisionCheckTemplate`, and `MQ304AlduinFlightGrabTemplate`. Each is a
Sequence of a Patrol, the grab, and a Patrol, and the target is a linked reference. The flight
phases are on the [dragon flight](dragon-flight.md#phases) page.

## The approach

This is the version for the High and Middle-high [process levels](../ai/ai-process-levels.md).

1. A dragon on the ground or on a perch takes off first. The path is asked for in phases 1, 2, 3,
   and 4, so also during the take-off. A hover is not ended for it, and a landing is not called off:
   when the landing ends, the dragon takes off again.
2. The game looks up the idle for a right power attack on this target. It must be a flight
   [sequence of three clips](#the-clips): approach, action, and exit. With any other number of clips
   there is no path.
3. The aim is the "fly grab" part of the target's [body part data](../formats/body-parts.md), or
   else the target's position.
4. The game tries six directions, 60 degrees apart. The first is the straight line from the dragon
   to the target. For each it works out the start point from which the approach clip's own movement
   ends on the target.
5. It takes the start point with the shortest flat distance that it can use. The point must be more
   than $`2r`$ away, measured flat. The radius $`r`$ is the [flight
   radius](dragon-flight.md#the-flight-path) of the race times the actor's scale. It is 400 for
   Alduin and the other vanilla dragons, so the limit is 800. With no path, the procedure asks again
   on the next package update, with no wait and no last try. Each request starts from the dragon's
   present place. Until there is a path, the dragon [flies straight
   on](dragon-flight.md#the-flight-path).
6. The dragon flies to the start point at the gait of the package. A walk is 2,000 units a second.
   At the end of the path it has the average flat speed of the approach clip, 1,534.
7. It has arrived when the whole path is flown. Then it plays the approach clip. Distance and facing
   are not tested.

So there is no fixed grab distance. The clip decides it. The aim stays fixed from the moment the
path is built until the arrival, also when the target moves.

**The land tests.** Three tests look for ground in the way. They read stored highest points, which
include placed buildings, but not actors or things that moved during play. Indoors they always pass.
The second input of the procedure, "disable collision checks", skips all three.

| Test | It fails when | Then |
| --- | --- | --- |
| At the target | The highest ground within $`r`$ of the aim is 35 units or more above the aim | There is no path |
| The approach, from the start point to $`2r`$ before the aim | At one of its points, one every $`r`$, the ground height plus $`r`$ is above the point | The next direction is tried |
| The exit, from $`2r`$ after the aim to the end of the action clip, 2,558.5 forward and 2,048 up | The same | The next direction is tried |

A cell in memory gives the `MHDT` field of its `CELL`: 32 x 32 squares of 128 units. Other land
gives the `MHDT` field of the worldspace, one value for each 2,048 units. Example: in the Helgen
cell (4, -20) the stored values are up to 1,440 units above the land. So the test at the target also
fails beside a tall building.

## The clips

The idles are in this tree under `ActionRightPowerAttack`. All dragons share it.

```mermaid
flowchart TD
    A[KillMoveRootDragon] --> B["KillMoveRootDragonFlight<br/>dragon flies, target lacks keyword 0009A2 of Update.esm"]
    B --> C[KillMoveFlightDragonToNPC] --> D[KillMoveFlightDragonKillSnatch]
    D --> E["KillMoveFlightDragonKillSnatchStandard<br/>Sequence"]
    E --> F["1: approach<br/>to_Flight_Kill_Grab_Enter"]
    E --> G["2: action, when the target's GetDead is 0<br/>to_Flight_Kill_Grab_Action"]
    E --> H["3: exit<br/>to_Flight_Kill_Grab_Action_Failed"]
```

The order of the three children gives each its role. The movement is for an actor of scale 1:

| Clip | Forward | Up | Events |
| --- | --- | --- | --- |
| Approach | 1,533.55 | −1,533.17 | `FlightActionEntryEnd` at 1.0 s |
| Action | 2,558.5 | 2,048 | Grab at 0 s, release at 1.067 s, end at 2.167 s |
| Exit | 2,048 | 2,996 | End at 1.833 s |

The graph gets a place, a heading, and the entry direction, and it picks a front, left, or right
clip. The heading is the flat direction from the dragon to the place, never the target's own facing.
The entry direction is that heading minus the dragon's heading, as a part of a full turn from 0 to
1.

| Moment | Place |
| --- | --- |
| The arrival, once | The position of the target, which is its feet. For a missing target, the aim point, with the direction from the start point to the aim |
| Each update of the approach clip while the graph variable `bTweenUpdate` is true | The present place of the "fly grab" body part, or the target's position when it has none |

Within 0.1 units of the place, the heading is the dragon's own. The graph bends the clip onto the
place, so the dragon follows a moving target in this second only.

In phase 6 `TargetSpeed` is the speed of the package's gait, 2,000 at a walk, and not that of the
clip. `HasTweenSpeed` is false, and `TweenSpeed` and `DistToGoal` keep their last values.

## The events

```mermaid
sequenceDiagram
    participant G as Dragon's graph
    participant D as Dragon
    participant T as Target
    Note over D: at the start point: GetFlyingState 6
    G->>D: FlightAction
    Note over D,T: state 6; no collision between the two
    G->>D: FlightActionEntryEnd
    Note over D: action clip, or the exit clip when<br/>the idle's conditions fail
    G->>D: FlightActionGrab
    D->>T: killed, and joined to the dragon's node
    G->>D: FlightActionRelease
    D->>T: joint removed, the body falls
    G->>D: FlightActionEnd
    Note over D,T: collision between the two is back
```

- The text after the event name `FlightActionGrab` names the dragon's node. In the vanilla files it
  is `NPC RLegFoot`, the right foot, for the grab and the release. The target's side is the "fly
  grab" body part. A target that is not an actor uses its first physics body.
- A ball joint connects the two, centre to centre. The target's mass is multiplied by 0.0001 while
  it hangs, and by 10,000 at the release, so it is normal again.
- A killed target hangs and falls as a ragdoll, not in an idle. The fall gives no extra damage.
- A target that stays alive gets the joint, but no ragdoll. Its bodies follow its animation, so the
  joint cannot pull it. It stays at its place, and the dragon flies on without it [likely].

## The kill

At the grab the game ends a delayed kill of the target, asks for a kill with the dragon as the
killer, starts the ragdoll, and then joins the two, all in one step. It does not look at the result
of the kill, so every target gets the joint.

| Target | At the grab |
| --- | --- |
| An ordinary actor | Dies |
| Essential, or protected, because only the player may kill a protected actor | Goes into the [essential down state](../physics/bleedout.md#essential-actor-down) |
| Already in that down state | Nothing. Its down time does not start again |
| Essential or protected, and also unconscious or restrained | Is not killed. Its `Health` is set to 30% of its base |
| A child | Is not killed, and goes on with its package |
| A raised dead actor | Can always be killed |

No test was found that stops the player from being the target. The kill does nothing to a player who
is already dead or in god mode.

The release does not make a target stand up. The normal rules of the down state do.

## The end

- **Success:** the flying state was 6 through these steps, and then changes to another state.
- **Failure:** the target is missing, disabled, or dead while the state is not 6. An actor in the
  essential down state counts as dead here, and one in plain bleedout does not. The test runs at the
  start of every update, also during the take-off and the approach. During state 6 a
  dead or missing target does not fail the procedure. It goes on until state 6 ends, and a missing
  target fails it then.
- An actor whose race cannot fly does nothing and stays in the procedure. Only the failure test can
  end it.
- State 6 has no time limit. Without `FlightActionEnd` the collision between the two stays off.
- State 6 also starts when the approach idle cannot play. Then no event ends it, and the dragon
  waits for ever [likely].
- `FlightActionEnd` itself only turns that collision back on. The graph then goes to its normal
  flight, state 2. The dragon flies on from the height where the clip ends, about 2,048 above the
  grab after the action and 2,996 after the exit, times the scale [likely]. Nothing corrects the
  height. The speed goes on from the speed of the clip.
- At the Middle-low and Low levels nothing is carried. The dragon flies straight to the target at
  the walk speed of its flying movement type, 2,000. One that left the High level at its run speed
  keeps that, 7,400 [likely]. When the path ends, the target is killed with no killer, by the rules
  of the table, and the procedure succeeds.
- When the game places an actor in the middle of this step, it puts the actor 1,000 units above the
  target, cruising.

### When something goes wrong in state 6

Only the clip events undo the joint and the collision, and only while the grab path is still the
dragon's present flight order.

| Case | The procedure | The joint, the light mass, and the collision |
| --- | --- | --- |
| Another package takes over and gives no flight order before the events | Ends | The events undo them |
| Another package takes over and gives a flight order first | Ends | They stay as they are |
| The dragon should die | Goes on. The death is [held back](dragon-flight.md#phases) | The events undo them |
| The target's 3D unloads | Goes on | Gone with the bodies. New 3D is normal [likely] |
| The dragon's 3D unloads | Goes on as at the Low level | The joint is gone. The target keeps the light mass until it gets new 3D [likely] |

A save keeps a joint that exists, and a load makes it again.
