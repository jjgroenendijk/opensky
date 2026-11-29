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

The first rule that applies wins:

1. A given target. The dialogue menu makes the speaker look at the player for the whole
   conversation. A scene line makes its speaker look at the action's `HTID` alias for the
   length of the line ([scene records](../formats/scenes.md)). Both count as dialogue.
2. The default target, below.
3. Nothing: the head returns to the body's forward axis.

A dead actor does not look at anything.

### The default target

Each actor checks its default head-tracking target every 1.0 to 1.5 s. At most 10 actors check
in one frame, and only actors within 2000 units of the player check at all. A large creature
checks within 12000 units of the player. An actor picks a
new target only when no stronger look target is active, such as one from a script, dialogue,
or combat, and its hold time is over. The hold time is 5 s from each pick, so an actor looks at
a target for at least 5 s. It may pick the same target again.

The player is tested first and always wins when valid. Otherwise the first valid actor in the
list of nearby actors with full AI wins. There is no nearest-first order. A valid target:

- is a loaded, enabled actor other than the looker;
- is within 400 units, or 12000 units for a large creature looker. A large creature is an
  actor whose race has the size Extra Large (`RACE DATA` size 3), such as a dragon, a giant, or
  a mammoth. A race of size Large does not count;
- is within 120 degrees either side of the looker's heading, when it is a new target;
- is not a non-player actor closer than 100 units;
- is detected by the looker;
- is not, together with the looker, sitting or lying.

A non-player actor that walks along a path and picks a new NPC as its default target may greet
it in passing ([random conversations](random-conversations.md#hellos-in-passing-ahel)).

In OpenSky the head tracking of an actor takes only the player as default target, within 384
units and for `fAIHoldDefaultHeadTrackTimer` seconds after the player leaves that distance. The
social pass adds the rules above for NPC targets
([random conversations](random-conversations.md#where-opensky-differs)).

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
| `fAIMaxLargeCreatureHeadTrackDistance` | 12000 units |
| `fAIMaxHeadTrackDistanceFromPC` | 2000 units |
| `fUpdateDelaySeconds` | 1 to 1.5 seconds |
| `fUpdateDelayNewTargetSeconds` | 3 to 8 seconds |
| `fAIRevertToScriptTracking` | -3 |
| `fAIStayonScriptHeadtrack` | 20 |
| `fMinPathLookAtPointDist`, `fMaxPathLookAtPointDist` | 128 and 512 units |
| `fPathLookAtPointTime` | 2 seconds |
| `bDisableHeadTracking` | a switch that turns head tracking off |

The look-down limits of a rider are `fMountedMaxLookingDown` (40 degrees) and
`fFlyingMountedMaxLookingDown` (70); a horse pitches up at most `fHorseMaxUpwardPitch` (25) and a
dragon `fDragonMaxUpwardPitch` (45).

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
