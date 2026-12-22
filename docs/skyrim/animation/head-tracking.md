---
type: Game Behaviour
title: Head tracking
description: How an actor chooses what it looks at, and the game settings that limit the neck and head turn.
tags: [engine, animation, actor, dialogue, scenes, app-ui]
---

# Head tracking

A loaded actor turns its neck and head toward what it looks at.

## What an actor looks at

An actor has six look slots, numbered 0 to 5. The highest slot that holds a target wins.

| Slot | Holds |
| --- | --- |
| 5 | A warned target of the [aggro radius](../ai/aggro-radius.md). It is cleared when a special animation ends |
| 4 | The dialogue target |
| 3 | Not known |
| 2 | The script target: `Actor.SetLookAt` without pathing, a console look command, and one package or scene step |
| 1 | An actor, set by several systems |
| 0 | The default target, below |

```mermaid
flowchart TD
    A[Head tracking update of one actor] --> B{Script turned head tracking off?}
    B -- yes --> Z[No update]
    B -- no --> C{bDisableHeadTracking, a target that is the actor itself or a door, or no target?}
    C -- no --> D{Highest slot is the script target?}
    D -- no --> E[Look at the highest slot's target]
    D -- yes --> F{Script timer at or above 0?}
    F -- yes --> G[Look at the script target]
    F -- no --> H[Look at the default target, if any]
    C -- yes --> I{Race has DATA flag 0x8000 and the actor has a path?}
    I -- yes --> J[Look at the path point]
    I -- no --> K[Graph head tracking is cleared: look ahead]
```

`Actor.ClearLookAt` and the end of a dialogue clear their slot. The old target then becomes the
default target and is held for `fAIHoldDefaultHeadTrackTimer` (5 s), and the check timer below
is set to 1 s. A target actor that is no longer loaded leaves every slot. A dead actor does not
look at anything. `Actor.SetLookAt` with pathing does not use slot 2: it stores a separate
look-at reference. `Actor.SetHeadTracking(false)` stops the actor's whole head-tracking update.

A scene line makes its speaker look at the action's `HTID` alias for the length of the line
([scene records](../formats/scenes.md)). It uses slot 2, like a script target. The dialogue menu
makes the speaker look at the player for the whole conversation, through slot 4. Only the player is
ever a dialogue target.

### The script target

An actor does not stare at a script target without end. A timer starts at
`fAIStayonScriptHeadtrack` (20) and counts down with the frame time. While it is 0 or more, the
actor looks at the script target. Below 0 it looks at its default target, if it has one. When
the timer falls below `fAIRevertToScriptTracking` (-3) it starts again at 20. So the cycle is
20 s on the script target and 3 s away.

```mermaid
gantt
    title One script target cycle
    dateFormat s
    axisFormat %S s
    section Looks at
    Script target :a, 0, 20s
    Default target :b, after a, 3s
    Script target again :c, after b, 20s
```

The cycle runs only while slot 2 is the highest slot in use. The game also checks two actor
flags, one actor timer, and one actor state before it runs the cycle; which ones is not known.

### The default target

Each actor has a check timer. It is drawn evenly from `fUpdateDelaySecondsMin` to
`fUpdateDelaySecondsMax` (1.0 to 1.5 s) when the actor is made, and again each time it runs
out. At most `iUpdateActorsPerFrame` (10) actors check in one frame, and only actors within
`fAIMaxHeadTrackDistanceFromPC` (2000 units) of the player check at all. A large creature
checks within `fAIMaxLargeCreatureHeadTrackDistance` (12000 units).

A check picks a new default target only when slots 1, 3, 4, and 5 are empty and the hold timer
is below 0. A script target in slot 2 does not stop the pick. When a target is found, it goes
into slot 0 and the hold timer becomes `fAIHoldDefaultHeadTrackTimer` (5 s), so an actor keeps a
target for at least 5 s. It may pick the same target again. When no target is found, the old
default target stays.

After each try a second timer is drawn evenly from `fUpdateDelayNewTargetSecondsMin` to
`fUpdateDelayNewTargetSecondsMax` (3.0 to 8.0 s) and counts down. No rule in the actor's own
update reads it, so it is neither the hold time nor a wait before the look.

The player is tested first, then the loaded actors in list order. Every candidate scores 0, and a
later candidate wins only with a higher score, so the player wins whenever the player is valid.
Otherwise the first valid actor wins. A valid target:

- is a loaded, enabled actor other than the looker;
- is within `fAIMaxHeadTrackDistance` (400 units), or 12000 units for a large creature looker.
  A large creature is an actor whose race has the size Extra Large (`RACE DATA` size 3), such as
  a dragon, a giant, or a mammoth. A race of size Large does not count;
- is within 120 degrees either side of the looker's heading, measured flat. There is no angle
  limit for the looker's current target;
- is not a non-player actor closer than 100 units;
- is detected by the looker, at detection level 1 or more. This is the test `GetDetected` makes
  ([condition functions](../scripting/condition-functions.md)). A player who is already the target
  must also pass the looker's line-of-sight flag, described below;
- is in the looker's line of sight, when the looker moves at 5 units per second or more;
- is not, together with the looker, sitting or lying.

The distance counts only for the pick. Once the player is the default target, no distance test
drops the player: the player stays until another valid candidate is picked, or until the looker's
line-of-sight flag is off, which clears the target at once. That test runs on every run of the
actor's head tracking update, not only when its check timer runs out, and it leaves the hold timer
as it is. An actor outside the distance gate, or past the frame's limit of actors, skips the update
that frame.

Each detection update stores three facts about the looker and the player:

| Fact | True when |
| --- | --- |
| Level | The detection level; -1000 means none |
| In view | The player is within the looker's detection distance, passes the line-of-sight test, and is within half the view cone of the looker's facing |
| Line of sight | The player is within the looker's detection distance and passes the line-of-sight test, whatever way the looker faces |

The last one is the flag that keeps a tracked player. It changes only when detection updates, not
every frame. The view cone is a game setting with a default of 190 degrees, so half is 95 degrees;
`Skyrim.esm` does not set it. The detection distance is the looker's base distance; past a set angle
from the looker's facing it shrinks gradually, down to a fixed rear factor directly behind.

Example: the player steps in front of an NPC, 350 units away and 60 degrees off its heading, and is
picked at the next check. The player then walks behind the NPC, 900 units away, still in the line
of sight and within detection distance. The player stays the target; only the neck limits stop the
visible turn.

One link between the two actors, perhaps riding, lifts the angle, close-range, and detection
tests. Which link it is, and one more state test, are not known. The game has an interior
multiplier (0.5), a best distance (500), and an INI maximum angle (90) for head tracking, and no
rule reads them.

A non-player actor that walks along a path and picks a new NPC as its default target may greet
it in passing ([random conversations](../dialogue/random-conversations.md#hellos-in-passing-ahel)).

### The path point

A walking actor with nothing to look at looks along its path. This applies to every actor in the
update, the player included, but only to a race with `DATA` flag `0x8000`
([RACE DATA](../formats/race-data.md)). The path point is used when the actor has no valid
target, when the target is the actor itself or a door, when `bDisableHeadTracking` is on, or
when the actor is not alive and well. An actor with no path gets no point.

```text
distance = clamp(speed * fPathLookAtPointTime,
                 fMinPathLookAtPointDist + offset, fMaxPathLookAtPointDist)
```

`fPathLookAtPointTime` is 2 s, and the two distances are 128 and 512 units. `offset` comes from
the actor's movement state; what it holds is not known. A path shorter than the distance gives
its end, but only when at least the smallest distance of path is left. Otherwise there is no
point. The point is raised to the actor's eye height and worked out again on every update, with
no hold time. Example: an actor that walks at 100 units per second looks at the point 200 units
along its path, and one that runs at 400 looks 512 units ahead.

### `bDisableHeadTracking`

`bDisableHeadTracking` is an INI setting in the section `[HeadTracking]`, 0 by default. It does
not stop head tracking. It makes every actor ignore its look targets: a walking actor still
looks at its path point, and any other actor's graph head tracking is cleared.

## How the head turns

The limits and the speed come from the game settings. The table gives the vanilla values. The values
come from the Creation Kit wiki page "Category:Settings"
(<https://ck.uesp.net/wiki/Category:Settings>). A setting that `Skyrim.esm` does not hold keeps the
wiki value.

| Rule | Setting | Vanilla |
| --- | --- | --- |
| Pitch range | `fTrackMinZ`, `fTrackMaxZ` | -60 to 60 degrees |
| Slowest turn, at or below the smaller angle still to go | `fHeadTrackSpeedMin`, `fHeadTrackSpeedMinAngle` | 60 degrees per second, 5 degrees |
| Fastest turn, at or above the larger angle still to go | `fHeadTrackSpeedMax`, `fHeadTrackSpeedMaxAngle` | 200 degrees per second, 10 degrees |
| Dead zone | `fTrackDeadZoneXY`, `fTrackDeadZoneZ` | 8 degrees on each axis |
| Turn speed cap | `fTrackSpeed` | 5 radians per second |
| Hold on the player | `fAIHoldDefaultHeadTrackTimer` | 5 seconds |

`fTrackMinZ` and `fTrackMaxZ` are not in `Skyrim.esm`. `fTrackXY` (60) is not either, and it has no
effect. The [behaviour graph](#the-reach-of-the-head) sets how far the head turns.

### Through the behaviour graph

A race with `DATA` flag `0x8000` ([RACE DATA](../formats/race-data.md)) also
drives the look through its graph. The look target goes to the graph variable `TargetLocation`,
and graph head tracking is turned on; with no target it is turned off. When the actor's own
head-track flag is set, the graph bool `LookAtOutOfRange` makes the body turn toward the target.
The combat head-tracking angle is `LookAtHeadingMaxAngle` times 2. A scene line waits for
`LookAtOutOfRange` only in [one rare case](../dialogue/scenes.md#facing-the-listener). A race
without the flag runs none of this.

### The reach of the head

The behaviour file `0_master.hkx` holds the reach. The angle is a cone around the front of the head
as the animation poses it, so height counts too.

| Value | Standing | On a cart |
| --- | --- | --- |
| Limit | 85 degrees | 95 degrees |
| Threshold | 10 degrees | 15 degrees |
| Out of reach above | 95 degrees | 110 degrees |
| Back in reach at or below | 85 degrees | 95 degrees |
| Bones that turn, and the limit of each | 4: 5, 20, 20, and 30 degrees | 2: 20 and 30 degrees |

Between the two angles the last state stays. The turn has a gain of 0.05. When the target is out of
reach, the head stays turned to the edge.

More head-tracking settings and their vanilla values:

| Setting | Vanilla |
| --- | --- |
| `iUpdateActorsPerFrame:HeadTracking` | 10 actors per frame |
| `fAIMaxHeadTrackDistance` | 400 units |
| `fAIMaxLargeCreatureHeadTrackDistance` | 12000 units |
| `fAIMaxHeadTrackDistanceFromPC` | 2000 units |
| `fUpdateDelaySecondsMin`, `fUpdateDelaySecondsMax` | 1 to 1.5 seconds |
| `fUpdateDelayNewTargetSecondsMin`, `fUpdateDelayNewTargetSecondsMax` | 3 to 8 seconds |
| `fAIRevertToScriptTracking` | -3 |
| `fAIStayonScriptHeadtrack` | 20 |
| `fMinPathLookAtPointDist`, `fMaxPathLookAtPointDist` | 128 and 512 units |
| `fPathLookAtPointTime` | 2 seconds |
| `bDisableHeadTracking` | 0: actors use their look targets |

The look-down limits of a rider are `fMountedMaxLookingDown` (the program's default is 40 degrees;
`Update.esm` sets 30, the value in play, and it applies only while the weapon is out,
[riding](../world/riding.md#steering)) and `fFlyingMountedMaxLookingDown` (70); a horse pitches up
at most `fHorseMaxUpwardPitch` (25) and a dragon `fDragonMaxUpwardPitch` (45).

### Glances

| Part | Idle setting | Dialogue setting | Vanilla |
| --- | --- | --- | --- |
| Offset size | `fAIHeadTrackOffsetRandomValueMin`, `...Max` | `fAIHeadTrackDialogueOffsetRandomValue` | 0 degrees |
| Pick timer | `fAIHeadTrackPickNewOffsetTimer` | `fAIHeadTrackDialoguePickNewOffsetTimer` | 2 seconds |
| Reset timer | `fAIHeadTrackResetPositionTimer` | `fAIHeadTrackDialogueResetPositionTimer` | 4 seconds |
| Stay time | `fAIHeadTrackStayInOffsetMin`, `...Max` | `fAIHeadTrackDialogueStayInOffsetMin`, `...Max` | 1 to 2 seconds |

Every offset is 0 in vanilla, so a vanilla actor never glances.
