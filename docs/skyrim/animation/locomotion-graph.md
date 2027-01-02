---
type: Game Behaviour
title: Locomotion graph
description: The behavior graph names the player's movement uses, the Direction unit, and how the game
  drives the graph through action records.
tags: [engine, animation, behavior, locomotion, player]
---

# Locomotion graph

## Names

Every name comes from the census of the install's own behavior files
([HKX behavior graph objects](../formats/hkx-behavior.md)), not from memory. `0_master.hkx` alone
declares 230 variables and 1,217 events, and a name that only sounds right resolves to nothing.

The graph's speed sampler writes `SpeedSampled` from `Speed` through the [speed
data](../formats/speed-data.md) table, so the blend plays feet at the speed the body moves.
`TurnDelta` is the yaw rate times -57.2958, the game's heading turning clockwise.

The `Direction` unit comes from the graph data. `MT_Direction_Blend` in `mt_behavior.hkx` is a
cyclic parametric blender over 0 to 1, with `MT_ForwardBlend` at 0, `MT_RightBlend` at 0.25,
`MT_BackwardBlend` at 0.5, and `MT_LeftBlend` at 0.75.

## How the game drives the graph

The game does not raise `moveStart`, `SprintStart`, or `JumpLandEnd` by name; those names are not in
the program. It performs action records (`AACT`) from `Skyrim.esm`, and the idles attached to those
actions send the graph events.

```mermaid
flowchart LR
    MS[Speed crosses 5 units per second] -- "up" --> AMS[ActionMoveStart]
    MS -- "down, not while it turns back" --> AMT[ActionMoveStop]
    MV[Start, stop, or turn back] --> CF[ActionIdle<br/>with CyclicFreeze or CyclicCrossBlend]
    SW[Sprint switch] --> ASP[ActionSprintStart or ActionSprintStop]
    FL[Per-frame fall and land check] -- "every frame of the fall" --> AF[ActionFall]
    FL -- "touch down" --> AL[ActionLand]
    AMS --> I[Idle of the action]
    AMT --> I
    ASP --> I
    AF --> I
    AL --> I
    I --> G[Graph event]
```

The same rules hold for the player and for NPCs, unless the text says otherwise. No action waits in
a queue: each one is tried at once, and a refused one is not tried again by the same step.

### When each action is performed

| Action | When |
| --- | --- |
| `ActionMoveStart`, `ActionMoveStop` | [Starting and stopping](#starting-stopping-and-turning-back) |
| `ActionIdle` | The same place. Its event is given in advance: `CyclicFreeze` or `CyclicCrossBlend` |
| `ActionTurnRight`, `ActionTurnLeft` | The turn rate rises to 1 degree per second or more. Also right after an accepted Idle Stop Instant, when `iSyncIdleLocomotion` is not 1 and `iSyncTurnState` is 0 (right) or 2 (left). When `iSyncIdleLocomotion` is 1, `ActionMoveStart` is performed there instead. This holds for the player too. A refused instant stop is followed by a try of the normal Idle Stop, and then by no such action |
| `ActionTurnStop` | The turn rate falls below 1 degree per second |
| `ActionMoveForward`, `ActionMoveBackward` | `Direction` crosses into the front or the back half. Front is below 0.25, or 0.75 and above |
| `ActionMoveRight`, `ActionMoveLeft` | `Direction` crosses between right, above 0 up to 0.5, and left. The install has no idles for them |
| The path start, path end, and large movement delta | An NPC that follows a path, when a clip fits |
| `ActionJump` | The jump key, or an order to an NPC. It works in water. The player's key does nothing while `iSyncSprintState` is 1. The actor gets height only when the action is [accepted](#an-accepted-jump) |
| `ActionFall` | Every frame in which the actor was in the air before its move, is still in the air, and has a vertical speed of 0 or less |
| `ActionLand` | The actor was in the air before its move and now is not. `VelocityZ` is written just before, and nowhere else |
| The swim state change | At the start and at the end of swimming |
| The water walk start | The effect lifts the actor out of the water |
| `ActionSprintStart`, `ActionSprintStop` | [Sprint](#sprint) |
| The sneak action | [Sneak](#sneak) |

The check for a fall and a landing is skipped for moves that something else controls, such as
flying. The landing performs only `ActionLand`; no movement or sprint start follows it, and none
follows the landing clip.

### Starting, stopping, and turning back

An actor moves when its speed is 5 units per second or more. Each frame compares three velocities:
the present one, the wished one, and the new one after the acceleration. The speed class, sneaking,
and a drawn weapon play no part.

| Change | What is performed |
| --- | --- |
| Start: the present speed is below 5, the new one is 5 or more | `ActionMoveStart`, then `CyclicCrossBlend` |
| Turn back: the present and the wished speed are 5 or more, and the directions are more than 90 degrees apart | `CyclicFreeze`, once. The actor brakes to 0 along its old direction, and the direction is marked as frozen |
| The braking ends: the new velocity is 5 or more and within 90 degrees of the wish | `CyclicCrossBlend`. The mark is cleared |
| The wish goes away during the braking, and the new speed is below 5 | `CyclicCrossBlend`, then `ActionMoveStop`. The mark is cleared |
| Plain stop: the new and the wished speed are below 5, the present one is 5 or more | `CyclicFreeze`, with no mark |

`ActionIdle` gets its event in advance, so no idle is searched and no idle condition is tested.

The step that writes `Speed` is a second sender, at the High process level. It performs
`ActionMoveStart` when `Speed` rises to 5 or more, so a start can perform it twice. It performs
`ActionMoveStop` when `Speed` falls below 5 and the direction is not frozen. This is the normal
stop. So a turn back plays no stop.

In the graph the two cyclic events change no state. `CyclicFreeze` holds the blend of the movement
directions as it is, and `CyclicCrossBlend` blends from the held pose to the live one.

The table holds for actors with the normal acceleration: NPCs and a ridden horse. A player on foot
under its own control gets only `ActionMoveStart` and `ActionMoveStop`, from `Speed` crossing 5, and
the changes below.

Example: an NPC runs forward and then wants to go back. `CyclicFreeze` holds the run blend while the
body brakes, and `CyclicCrossBlend` blends into the backward run. No stop clip plays.

### Fast changes in third person

In third person the wished direction and speed of the player on foot drive the body 0.14 s late. So
a start, a stop, and `Direction` and `Speed`, which come from the real movement, are late as well.
In first person nothing is delayed and the two cyclic events are never sent.

The input at the present moment shows a fast change before the body makes it. A fast change begins
when the direction turns at 600 degrees per second or more, or the speed changes by 1000 units per
second squared or more. A change over several frames in a row is one change. When it is over, its
start and its end are compared. If the directions are more than 60 degrees apart, two events are
sent:

| Event | When, with frame `n` the first with the new direction |
| --- | --- |
| `CyclicFreeze` | The first frame more than 0.14 s after frame `n - 1`, the start of the change |
| `CyclicCrossBlend` | The first frame more than 0.14 s after frame `n`, the end of the change |

In the frame of `CyclicCrossBlend` the body keeps its speed and takes the new direction at once,
with no ramp. So a player who turns from forward to back does not brake to 0. It flips.

Example: a run of 370 forward turns into a run to the right, at 60 frames a second.

| Frame | Velocity | `Direction` |
| --- | --- | --- |
| Up to `n + 7` | 370 forward | 0 |
| `n + 8`, `CyclicFreeze` | One step of the ramp: about 17 right and 353 forward | About 0.008 |
| `n + 9`, `CyclicCrossBlend` | About 353, straight to the right | 0.25 |
| After | Ramps to 370 | 0.25 |

A wish of less than 5 units per second has no direction of its own and keeps the one of the frame
before, for as long as the player stands still. It is an angle from the player's own facing, so a
turn of the camera does not change it. Before the first key it is forward. First person does not
change it. So a stop never sends the two events, and a start sends them when the new key is more
than 60 degrees from the last one:

| Case | The two events |
| --- | --- |
| Lets go of the keys | Never |
| Stands, then presses the direction used last | No |
| Stands, the last direction was forward or there was no key yet, presses back, left, or right | Yes |
| Stands, the last direction was forward, presses forward and left | No, 45 degrees |
| Runs right, stops, and later presses left | The stop sends nothing, the new start sends both |
| Runs right, lets go, and presses forward in the next frame or one frame later | Yes, one change of 90 degrees |

Example: the player stands and presses back, with a top speed of 370 at 60 frames a second. The body
stands up to frame `n + 7`. In frame `n + 8` comes `CyclicFreeze`, with the first step of the ramp,
about 25 units per second backward. In frame `n + 9` comes `CyclicCrossBlend`, and the body keeps
about 25. Then it ramps up.

A change of the speed with the same direction sends neither event. When two keys overlap for a few
frames, the change is two steps of 45 degrees, and neither sends an event. An INI setting, on by
default, switches this sender. The animation change thresholds of the movement type record replace
the numbers when they are set. The normal human types do not set them.

### An accepted jump

A jump is accepted when an idle passes its conditions and the graph handles its event in its present
state. The graph is asked at once. "Handled" means that a transition or an active node took the
event. When an idle passed but the graph ignored the event, the actor gets no height.

- For the player in the swimming state a refused jump still counts as accepted. Its height is then
  multiplied by the swim factor.
- A rider gets no height when its mount performs the jump. An actor that is getting on or off a
  mount cannot jump.
- The height is multiplied by the scale of the actor.
- An NPC follows the same rule and gets its height from the order.
- The human idles are `JumpDirectionalStart` at a speed above 10, else `JumpStandingStart`.

### The fall event

Nothing stops the program from performing `ActionFall` in each frame of a fall. Only the conditions
of the idles limit it:

| Race | Vertical speed | Event |
| --- | --- | --- |
| Human | Below -350, or -1000 while it casts. Also alive, not knocked down, and not seated | `JumpFallDirectional` at a speed above 10, else `JumpFall` |
| Werewolf | Below -350 | |
| Vampire Lord | As the human, without the knock-down and seat tests | |
| Horse | -400 or below | `forwardFallStart` at a speed of 130 or more, else `fallStart` |

So a short or slow fall sends no event. No condition asks if the actor falls already, so the event
reaches the graph in each frame, and the graph makes it harmless. In `0_master` a second `JumpFall`
in the fall state does not enter the state again, and the clip does not start again. The same holds
for `JumpFallDirectional`. When the speed crosses 10 during the fall, the graph changes between the
two fall states. The first entry and each change fire `InterruptCast`.

### Sprint

The sprint key is a switch: each press turns it over, and holding it does nothing more.

The player sprints while all of these are true. They are tested each frame:

- the sprint switch is on, and the player moves;
- no state such as a stagger blocks it;
- the input points forward, and less than 0.5 sideways;
- it is not [falling fast](#falling-fast), and not over-encumbered;
- no attack runs. This is not tested when the player already sprints;
- the stamina is above 0.

When one fails, the stop action is performed and the switch goes off. An action refused because
there is no stamina flashes the stamina meter.

In sneak, without the perk for the silent roll, no sprint idle fits. The start is refused, the actor
stays in sneak at the sneak speed, and no stamina is used. `iSyncSprintState` is still set to 1, so
the game does not try again while the switch stays on, and the jump key does nothing. When the actor
stops moving, the switch goes off. The stop idle is refused too, but the variable goes to 0. In
`0_master` normal movement enters the sprint state by itself when `iSyncSprintState` is 1, so an
actor that leaves sneak with the switch on really sprints: the graph sets `IsSprinting`, the next
update marks the actor as sprinting, and the player's stamina falls from the update after that. With
the perk, an actor that sneaks and does not block does the roll.

#### Falling fast

An actor falls fast when it is in the air and its vertical speed is below minus
`fJumpFallVelocityMin`, which is 700 units per second. Swimming and climbing do not count, nor do
the height and the time of the fall. Example: a fall at 650 keeps the sprint. At 701 the stop action
is performed and the switch goes off, so the player must press the key again after the landing. The
sprint start of every actor is refused while it falls fast. On a ridden horse the test reads the
horse.

On a horse the key is the same switch, and the tests look at the horse: it runs or already sprints,
it does not fall fast or attack, the input is as above, and the stamina of the horse is above 0. Two
things differ. An over-encumbered player can sprint on a horse, and the press itself still needs
stamina of the player.

An NPC sprints while all of these are true:

- its package or its combat wants it, and it has a sprint speed;
- the rest of its path is long enough;
- the next path point is at least 0.5 s of sprinting away, and within 5 degrees of its facing.

It stops when the wish ends or the path gets too short.

### Sneak

One action both starts and stops sneaking. The player's key performs it. For an NPC, each frame
compares the wanted stance with the real one; a script, a package flag, a sneaking player it
follows, or combat can want it. An actor cannot start to sneak while it rides. When the stop is
refused, sneaking still ends if the actor does not swim, does not ride, and `iIsInSneak` is 0.

The key does nothing during a sprint, and the sprint goes on. The start idle fails because the actor
sprints, and the next idle, the stop, has no conditions. Its event leaves the sprint state as it is.
The press is not stored, so the player must press again after the sprint.

### The landing idle

The idle tree of `ActionLand` for a human is tested in this order:

| Case | Test | Event |
| --- | --- | --- |
| In water | The actor swims | `SwimStart` |
| Soft | `VelocityZ` is at or above a limit | `JumpLandEnd` |
| Directional | `VelocityZ` is below -200 and the speed is above 10 | The directional landing |
| Hard | `VelocityZ` is below -200 | The hard landing |
| Otherwise | Always | The soft landing |

The werewolf uses -250 in place of -200. Example: a jump on the spot from a high rock lands with
`VelocityZ` -600 and speed 0, so the landing is hard. With a run it is directional.

### A refused idle

When no idle fits, no event is sent and the graph stays in its state. The rest of the step still
happens: the movement state changes, so an actor with no start clip still moves.

The sync variables are written after every try, accepted or refused. Only an actor without a graph
is skipped:

| Action | Variable | Value |
| --- | --- | --- |
| Move start, move stop | `iSyncIdleLocomotion` | 1, 0 |
| Turn right, turn stop, turn left | `iSyncTurnState` | 0, 1, 2 |
| Forward, backward | `iSyncForwardState` | 0, 1 |
| Right, left | `iSyncStrafeState` | 0, 1 |
| Sprint start, sprint stop | `iSyncSprintState` | 1, 0 |

The program also handles `Speed`, `Direction`, `SpeedSampled`, `IsSprinting`, and `bInJumpState` by
name. A read of `bInJumpState` blocks mounting. `bCrashLand` and `LandTypeIndex` are never written
or read: a dragon's crash uses its own flight order and the conditions of its idles.
