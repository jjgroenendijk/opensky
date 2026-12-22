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

1. A dragon on the ground or on a perch takes off first.
2. The game looks up the idle for a right power attack on this target. The idle must be a flight
   sequence of three clips: approach, action, and exit.
3. The aim is the "fly grab" part of the target's [body part data](../formats/body-parts.md), or
   else the target's position.
4. The game tries six directions, 60 degrees apart. The first is the straight line from the dragon
   to the target. For each it works out the start point from which the approach clip's own movement
   ends on the target.
5. It takes the nearest start point it can use. The point must be more than 2 × the dragon's path
   radius away, measured flat. With no path, the procedure asks again on later updates.
6. The dragon flies to the start point and plays the approach clip.

So there is no fixed grab distance. The clip decides it.

The second input, "disable collision checks", skips a clearance test at the target, most likely of
the height above it, and two collision tests along the lines of approach and exit. With it false,
the game passes over a direction that is blocked.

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

- The text after the event name `FlightActionGrab` names the dragon's node. The target's side is the
  "fly grab" body part. A target that is not an actor uses its first physics body.
- A ball joint connects the two, centre to centre. The target's mass is multiplied by 0.0001 while
  it hangs, and by 10,000 at the release, so it is normal again.
- A killed target hangs and falls as a ragdoll, not in an idle. The fall gives no extra damage. How
  a target that stays alive looks in the air is not certain.

## The kill

At the grab the game ends a delayed kill of the target, asks for a kill with the dragon as the
killer, and joins the two. It does not look at the result of the kill, so the dragon carries off
every target.

| Target | At the grab |
| --- | --- |
| An ordinary actor | Dies |
| Essential, or protected, because only the player may kill a protected actor | Goes into bleed-out, and is carried alive |
| Already down | Is not killed, and gets some health back |
| A child | Is not killed |
| A raised dead actor | Can always be killed |

No test was found that stops the player from being the target. The kill does nothing to a player who
is already dead or in god mode, and the dragon still takes hold.

## The end

- **Success:** the flying state was 6 through these steps, and then changes to another state.
- **Failure:** the target is missing, disabled, or dead while the state is not 6. During state 6 a
  dead target does not fail the procedure.
- At the Middle-low and Low levels nothing is carried. The dragon flies to the target. When the path
  ends, the target is killed with no killer, by the rules of the table, and the procedure succeeds.
- When the game places an actor in the middle of this step, it puts the actor 1,000 units above the
  target, cruising.
