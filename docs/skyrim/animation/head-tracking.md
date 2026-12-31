---
type: Game Behaviour
title: Head tracking
description: How an actor chooses what it looks at, how long it looks, and how the behaviour graph turns the head and the eyes.
tags: [engine, animation, actor, dialogue, scenes, app-ui]
---

# Head tracking

A loaded actor turns its neck and head toward what it looks at.

## What an actor looks at

An actor has six look slots, numbered 0 to 5. The highest slot that holds a target wins.

| Slot | Holds |
| --- | --- |
| 5 | A warned target of the [aggro radius](../ai/aggro-radius.md), or the target of a [UseWeapon](../ai/use-weapon-procedure.md) step with Headtrack Target. It is cleared when a special animation ends |
| 4 | The dialogue target |
| 3 | The combat target |
| 2 | The script target: `Actor.SetLookAt` without pathing, a console look command, and one package or scene step |
| 1 | An actor, set by several systems. One is the pursuit of the [KeepAnEyeOn](../ai/hold-and-watch-procedures.md) step |
| 0 | The default target, below |

```mermaid
flowchart TD
    A[Head tracking update of one actor] --> B{Script turned head tracking off?}
    B -- yes --> Z[No update]
    B -- no --> C{bDisableHeadTracking, a target that is the actor itself or a door, or no target?}
    C -- no --> D{Script target is the highest slot, and its cycle runs?}
    D -- no --> E[Look at the highest slot's target]
    D -- yes --> F{Script timer at or above 0?}
    F -- yes --> G[Look at the script target]
    F -- no --> H[Look at the default target, if any]
    C -- yes --> I{Race has DATA flag 0x8000 and the actor has a path?}
    I -- yes --> J[Look at the path point]
    I -- no --> K[Graph head tracking is cleared: look ahead]
```

An actor as target gives its head. Any other reference gives its position now, read again on each
update, and not the centre of its model. So the head looks at the foot of a tall statue.

Every slot loses a target actor that is no longer loaded. When the looker dies, all its slots are
cleared. `Actor.SetHeadTracking(false)` stops the actor's whole head-tracking update, and the
animation events `HeadTrackingOff` and `HeadTrackingOn` switch the same flag. `Actor.SetLookAt` with
pathing does not use slot 2: it [turns the body](body-turn.md#a-look-with-pathing).

### Who fills a slot

- **Slot 5** also holds the exact target of a shout, spell, or weapon step in a package. It is also
  cleared when the step ends, when combat starts, or when the actor picks a new package.
- **Slot 4** holds the player during a [conversation](../dialogue/mode.md), until the conversation
  ends. Only the player is ever a dialogue target.
- **Slot 3** is set every frame for an NPC in combat, never for the player. A restrained actor does
  not get it, and neither do some riders and flying actors. It is cleared when the fight stops or
  when the actor no longer knows its target.
- **Slot 2** also holds the [`HTID` alias](../formats/scenes.md) of a scene line, or the player when
  the line says so, for the length of the line.
- **Slot 1** counts only when its target is an actor.

No step was found where a hit, a noise, or a thrown object sets a slot.

These things clear slot 2:

- `Actor.ClearLookAt`, or the console command that stops a look;
- a scene line with no listener;
- the start and the end of a scene's package action;
- entering or leaving a scene.

A script's `Say` moves the target of slot 2 to slot 1 for a nearby speaker.

Slot 1 holds, for as long as the thing in the first column lasts:

| While the actor | It looks at |
| --- | --- |
| Says a line | The actor it speaks to |
| Talks with another NPC | Its partner |
| Stays 5 seconds [after a conversation](../dialogue/mode.md#the-look-after-a-conversation) | The player |
| Runs an Activate step | The target, when it is an actor |
| Runs a Follow package | The leader |
| Was summoned and follows its caster | The caster |
| Warns somebody | The warned actor |
| Is a guard that chases a criminal | The criminal |
| Watches a fight | The [first threat](../dialogue/watching-and-bodies.md#what-a-watcher-does) |

### The hold after a slot is cleared

When a slot is cleared, the old target mostly becomes the default target, and is held for
`fAIHoldDefaultHeadTrackTimer` (5 s). So the head does not jump away. This does not happen when:

- combat ends;
- the actor enters or leaves a scene;
- a force greet starts;
- the actor finds a body;
- a vampire or a cannibal feeds.

When a talk or dialogue package ends, the same step clears slot 4 with the 5 s hold and sets the
check timer below to 1 s. The closing of the menu does not set this timer, and neither does the end
of a line. A talk or dialogue package ends when:

- the talk step of a greeting or a force greet ends or is refused;
- the actor enters or leaves a conversation scene;
- combat, death, or a new package stops the talk;
- a warning or a chase starts;
- the actor finds a body;
- the talk partner is gone.

The page about [dialogue](../dialogue/mode.md#the-look-after-a-conversation) says what the NPC looks
at after a goodbye and after the back key.

### The script target

In a scene, an actor does not stare at a script target without end. A timer starts at
`fAIStayonScriptHeadtrack` (20) and counts down with the frame time. While it is 0 or more, the
actor looks at the script target. Below 0 it looks at its default target, if it has one. When the
timer falls below `fAIRevertToScriptTracking` (-3) it starts again at 20. So the cycle is 20 s on
the script target and 3 s away.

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

The cycle runs only while all of these are true:

- the actor is in a scene;
- slot 2 is the highest slot in use;
- the actor says no line, and its line timer is at 0;
- the actor does not talk with the player;
- the third flag of [`Game.SetInChargen`](../scripting/papyrus-script-state.md) is off.

Else the timer stands still, and the actor stays on the script target with no time limit. Example: a
script calls `SetLookAt` on a guard that is in no scene. The guard never looks away.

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
  limit for the looker's current target, nor for a looker that talks with the player;
- is not a non-player actor closer than 100 units, unless the looker's AI already has that actor as
  its own target;
- is detected by the looker, at detection level 1 or more. This is the test `GetDetected` makes
  ([condition functions](../scripting/condition-functions.md)). A player who is already the target
  must also pass the looker's line-of-sight flag, described below;
- is in the looker's line of sight, when the looker moves at 5 units per second or more;
- is not, together with the looker, sitting or lying;
- is not the looker's horse, its rider, or its vehicle.

The distance counts only for the pick. Once the player is the default target, no distance test
drops the player: the player stays until another valid candidate is picked, or until the looker's
line-of-sight flag is off, which clears the target at once. That test runs on every run of the
actor's head tracking update, not only when its check timer runs out, and it leaves the hold timer
as it is. An actor outside the distance gate, or past the frame's limit of actors, skips the
update that frame. Its graph head tracking is then off for the frame.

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

A [vehicle](../world/vehicles.md) set by `Actor.SetVehicle` changes the test, as on the carts of the
ride to Helgen. When the looker or the candidate has one, the angle, close range, detection, and
sitting tests are skipped. The distance limit stays.

The detection test reads the stored record of the pair, the same one that `GetDetected` reads. The
game works a record out only when something asks for it:

| Age of the record | Answer |
| --- | --- |
| Up to 1 s | The stored result |
| 1 to 2 s | The stored result, and a new check is asked for |
| More than 2 s, or no record | "Not detected", and a new check is asked for |

So the first question about a pair gives "not detected", and a later one gives the real answer. The
head check itself is such a question, every 1 to 1.5 s for each actor. The [detection
schedule](../ai/detection-schedule.md) says who else asks, and after how long an unused record goes.

The game has an interior multiplier (0.5), a best distance (500), and an INI maximum angle (90) for
head tracking, and no rule reads them.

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

`fPathLookAtPointTime` is 2 s, and the two distances are 128 and 512 units.

- **`speed`** is the real speed now, from the distance the actor moved. It is not the speed of its
  movement type. In a [paired animation](paired-animations.md) it comes from the clip.
- **`offset`** is the length of the actor's body from front to back, times its scale, and at least
  32 units. It is the same when the actor stands, walks, runs, or rides.

A path shorter than the distance gives its end, but only when at least the smallest distance of path
is left. Otherwise there is no point. The point is raised to the actor's eye height, or to the eye
height of sneaking while it sneaks. For a rider it is raised to the height of the body point. The
point is worked out again on every update, with no hold time.

Example: an actor has an offset of 32, so its smallest distance is 160 units. At 100 units per
second it looks at the point 200 units along its path. At 50 it looks 160 units ahead, and at 400 it
looks 512 units ahead.

The rule has no exception for the player. But the player has a path only while the game walks the
player along one, for example when a package drives the player. So in normal play the player most
likely has no path point.

### `bDisableHeadTracking`

`bDisableHeadTracking` is an INI setting in the section `[HeadTracking]`, 0 by default. It does
not stop head tracking. It makes every actor ignore its look targets: a walking actor still
looks at its path point, and any other actor's graph head tracking is cleared.

## How the head turns

Only the [behaviour graph](#the-reach-of-the-head) turns the head. A race without `DATA` flag
`0x8000` gets no head turn at all. These game settings have names that promise more, but no running
code uses them, with or without the race flag:

- the pitch range: `fTrackMinZ` and `fTrackMaxZ` (-60 and 60, not in `Skyrim.esm`);
- the flat angle: `fTrackXY` (60, not in `Skyrim.esm`);
- the turn speeds: `fHeadTrackSpeedMin`, `fHeadTrackSpeedMinAngle`, `fHeadTrackSpeedMax`, and
  `fHeadTrackSpeedMaxAngle`;
- the dead zone: `fTrackDeadZoneXY` and `fTrackDeadZoneZ`.

`fTrackSpeed` (5 radians per second) drives only the small random [eye
movements](../actors/face-morphs.md#eye-movement) of the face.

### Through the behaviour graph

A race with `DATA` flag `0x8000` ([RACE DATA](../formats/race-data.md)) also drives the look
through its graph. The look target goes to the graph variable `TargetLocation`, and graph head
tracking is turned on; with no target it is turned off, and `TargetLocation` keeps its last value.
A graph can switch the look off by state, as a dragon's does [on some
perches](../magic/shouts.md#a-breath-from-a-perch). When the actor's own head-track flag is set,
the graph bool `LookAtOutOfRange` makes the body turn toward the target. The combat head-tracking
angle is `LookAtHeadingMaxAngle` times 2. A scene line waits for `LookAtOutOfRange` only in [one
rare case](../dialogue/scenes.md#facing-the-listener). A race without the flag runs none of this.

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

The angle is measured in three dimensions. Between the two angles the last state stays.

- **Target out of reach:** the head turns to its limit on the target's side, and stays there for as
  long as the target exists. The graph bool `LookAtOutOfRange` is then true.
- **No target:** the head goes back to the front slowly.

A horse has a limit of 85 degrees and no threshold. When its target is out of reach, the head goes
back to the front.

### The speed of the turn

In each frame the head goes a share of the way that is left:

```text
share = min(1, gain * frame seconds * 30)
```

| Gain | Graph variable | Value |
| --- | --- | --- |
| Toward a target | `LookAtOnGain` | 0.12 |
| Back to the front | `LookAtOffGain` | 0.015 |
| The eyes, both ways | `LookAtEyeOnGain`, `LookAtEyeOffGain` | 1.0 |

The variables replace the gain of 0.05 that the behaviour file gives. A horse has a gain of 0.05 in
both directions. Example: at 60 frames per second the share toward a target is 0.12 x 30 / 60 =
0.06. So the head starts fast and slows down near the target.

### Sharing the turn over the bones

1. The bones go in the order of the table: 5, 20, 20, and 30 degrees.
2. Each bone takes the angle that is still left, divided by the number of bones that are left.
3. Its own limit cuts that part. The rest goes on to the next bones.

Example: for a turn of 40 degrees, the first bone would take 10 and gets 5. Of the 35 left, the
second takes 11.7, then the third takes 11.7, and the last takes the final 11.7.

The first two bones turn only while the graph variable `bHeadTrackSpine` is on. It starts on, and
the game never writes it. On a cart only the last two bones turn.

### The eyes

The same part of the graph turns one eye bone, up to 70 degrees, with a gain of 1.0. The eyes aim at
the real target, also when the head has stopped at its limit. On a cart the eye bone does not turn.

### Where the settings are

Some settings are in the INI section `[HeadTracking]`, and the others are game settings, which a
plugin can change. The two kinds are separate lists. So a plugin setting with the name of an INI
setting most likely does nothing, and no vanilla plugin has one.

| Setting | Kind | Vanilla |
| --- | --- | --- |
| `bDisableHeadTracking` | INI | 0: actors use their look targets |
| `iUpdateActorsPerFrame` | INI | 10 actors per frame |
| `fUpdateDelaySecondsMin`, `fUpdateDelaySecondsMax` | INI | 1 to 1.5 seconds |
| `fUpdateDelayNewTargetSecondsMin`, `fUpdateDelayNewTargetSecondsMax` | INI | 3 to 8 seconds |
| `fMinPathLookAtPointDist`, `fMaxPathLookAtPointDist` | INI | 128 and 512 units |
| `fPathLookAtPointTime` | INI | 2 seconds |
| `fAIMaxHeadTrackDistance` | Game setting | 400 units |
| `fAIMaxLargeCreatureHeadTrackDistance` | Game setting | 12000 units |
| `fAIMaxHeadTrackDistanceFromPC` | Game setting | 2000 units |
| `fAIHoldDefaultHeadTrackTimer` | Game setting | 5 seconds |
| `fAIStayonScriptHeadtrack` | Game setting | 20 |
| `fAIRevertToScriptTracking` | Game setting | -3 |

`Skyrim.esm` holds the turn speeds, the dead zone, `fTrackSpeed`, and the settings for glances. The
values of settings that it does not hold are from the Creation Kit wiki
(<https://ck.uesp.net/wiki/Category:Settings>).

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

Every offset is 0 in vanilla, so the head of a vanilla actor never glances. The small random eye
movements go on for the player, and for an NPC with a target.
