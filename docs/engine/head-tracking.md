---
type: Subsystem
title: Head tracking
description: How an actor chooses what it looks at, and how the neck and head turn on top of the
  clip it plays.
tags: [engine, animation, actor, dialogue, scenes, app-ui]
---

# Head tracking

A loaded actor turns its neck and head toward what it looks at. The turn is drawn on top of
the clip the actor plays, so it works with any idle, walk, or combat clip. It needs each actor to
have its own skinning palette ([actor animation](actor-animation.md)).

## What an actor looks at

An actor has six look slots, numbered 0 to 5. The highest slot that holds a target wins.

| Slot | Holds |
| --- | --- |
| 5 | Not known. It is cleared when a special animation ends |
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
([scene records](../formats/scenes.md)). The dialogue menu makes the speaker look at the player
for the whole conversation. Both are dialogue targets.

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
  ([condition functions](condition-functions.md)). A player who is already the target must also
  pass the looker's line-of-sight flag, described below;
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
it in passing ([random conversations](random-conversations.md#hellos-in-passing-ahel)).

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

### In OpenSky

OpenSky keeps three of the slots: dialogue, script, and default. The other three have no known
source. Its differences:

- The social pass picks the default target by the rules above
  ([random conversations](random-conversations.md#where-opensky-differs)), with the first valid
  candidate in place of the score, and the player tested first. OpenSky reads "level 1 or more" as
  its own `GetDetected` test: the looker has detected the player. The flag that keeps a tracked
  player is the line-of-sight result of OpenSky's last detection evaluation of the pair. An NPC
  candidate needs the line of sight alone, because OpenSky has no detection of one NPC by another.
- The script cycle always runs while the script target is the strongest one, because the game's
  extra conditions are not known.
- `Actor.SetLookAt` with pathing is treated as one without.
- The path point uses an `offset` of 0 and the speed of the actor's gait. Only actors that walk
  a navigation path have a point, so the player has none.
- The check timer after a dialogue ends is not set to 1 s.
- The INI settings of the section `[HeadTracking]` are read as game settings of the same name, so
  an INI file does not change them.

## How the head turns

The look is two angles measured from the body's forward axis: yaw to the side and pitch up or
down. The target is taken into the actor's own frame through the drawn transform, and the
angles are measured from an eye point 120 units up. So the turn does not depend on how each
bone's own axes point.

The limits and the speed come from the game settings. The table gives the vanilla values. The
values come from the Creation Kit wiki page "Category:Settings"
(<https://ck.uesp.net/wiki/Category:Settings>), and were read again from `Skyrim.esm` with
`openskycli gmst list`. A setting that `Skyrim.esm` does not hold keeps the wiki value.

| Rule | Setting | Vanilla |
| --- | --- | --- |
| Largest yaw | `fTrackXY` | 60 degrees |
| Pitch range | `fTrackMinZ`, `fTrackMaxZ` | -60 to 60 degrees |
| Slowest turn, at or below the smaller angle still to go | `fHeadTrackSpeedMin`, `fHeadTrackSpeedMinAngle` | 60 degrees per second, 5 degrees |
| Fastest turn, at or above the larger angle still to go | `fHeadTrackSpeedMax`, `fHeadTrackSpeedMaxAngle` | 200 degrees per second, 10 degrees |
| Dead zone | `fTrackDeadZoneXY`, `fTrackDeadZoneZ` | 8 degrees on each axis |
| Turn speed cap | `fTrackSpeed` | 5 radians per second |
| Hold on the player | `fAIHoldDefaultHeadTrackTimer` | 5 seconds |
| Target further round than | none | 108 degrees: behind, so the actor looks ahead |
| Neck share of the turn | none | 40 percent; the head takes the rest |

Between the two speed angles the speed is a straight blend, capped at `fTrackSpeed`. The axis
with more to turn moves at that speed, and the other by the same share of its own turn, so the
head moves in a straight line and both angles arrive together. A head at rest does not move while
its goal stays inside the dead zone. Once the goal leaves it, the head turns until it arrives.
A head with no target always turns back to forward.

`fTrackXY`, `fTrackMinZ`, and `fTrackMaxZ` are not in `Skyrim.esm`.

[WARNING] The wiki gives these settings no units. OpenSky reads the angles as degrees and the
speeds as degrees per second, because a 60 degree yaw matches what an actor does in the game.
The pitch range is wider than the 30 degrees OpenSky used before; it was not compared with the
game. The behind angle and the neck share are OpenSky's own.

### Through the behaviour graph

A race with `DATA` flag `0x8000` ([RACE DATA](../formats/race-data.md)) also
drives the look through its graph. The look target goes to the graph variable `TargetLocation`,
and graph head tracking is turned on; with no target it is turned off. When the actor's own
head-track flag is set, the graph bool `LookAtOutOfRange` makes the body turn toward the target.
The combat head-tracking angle is `LookAtHeadingMaxAngle` times 2. Scene dialogue cannot start
while `LookAtOutOfRange` is true and the angle to the partner is above
`fAIMinAngleRangeToStartSceneDialogue` (20 degrees), or above
`fAIMaxAngleRangeMovingToStartSceneDialogue` (80) while the actor moves. A race without the flag
runs none of this.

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
[riding](riding.md#steering)) and `fFlyingMountedMaxLookingDown` (70); a horse pitches up at most
`fHorseMaxUpwardPitch` (25) and a dragon `fDragonMaxUpwardPitch` (45).

### Glances

While an actor looks at a target, it can glance away. Each cycle lasts the reset timer. At the
start of the cycle the actor looks straight at its target. After the pick timer it glances by a
random offset on each axis, with a random sign, for a random stay time. Then it looks back. In
dialogue the `fAIHeadTrackDialogue...` settings apply, else the `fAIHeadTrack...` ones.

| Part | Idle setting | Dialogue setting | Vanilla |
| --- | --- | --- | --- |
| Offset size | `fAIHeadTrackOffsetRandomValueMin`, `...Max` | `fAIHeadTrackDialogueOffsetRandomValue` | 0 degrees |
| Pick timer | `fAIHeadTrackPickNewOffsetTimer` | `fAIHeadTrackDialoguePickNewOffsetTimer` | 2 seconds |
| Reset timer | `fAIHeadTrackResetPositionTimer` | `fAIHeadTrackDialogueResetPositionTimer` | 4 seconds |
| Stay time | `fAIHeadTrackStayInOffsetMin`, `...Max` | `fAIHeadTrackDialogueStayInOffsetMin`, `...Max` | 1 to 2 seconds |

Each actor's cycle starts at a point taken from its form ID, so a crowd does not glance
together.

[WARNING] Every offset is 0 in vanilla, so a vanilla actor never glances, and the game could
not be observed to confirm this reading. How the timers fit together, and degrees as the unit,
are OpenSky's reading of the names.

The neck bone `NPC Neck [Neck]` turns first, about its own position, with every bone under it.
Then `NPC Head [Head]` turns about its new position, with every bone under it, such as the eyes.
A skeleton without these bones, such as a horse, is left as it is.

A speaking actor's [lip track](../formats/lip.md) adds a small pitch, yaw, and roll on top of
the look, through the same two bones and shares. Roll tilts around the forward axis. The lip
track's turn has no limit and no speed: it follows the recorded curve.

The eyes move as face morphs, not as bones ([face morphs](face-morphs.md)).
