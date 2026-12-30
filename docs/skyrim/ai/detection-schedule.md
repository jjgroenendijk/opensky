---
type: Game Behaviour
title: Detection schedule
description: When the game checks one observer and target pair, and who asks for the check.
tags: [game, ai, perception, detection]
---

# Detection schedule

The [detection](detection.md) page gives the formula for one observer and one target. This page says
when that check runs.

## Who runs detection in the game

- Each actor runs its detection pass inside its own AI update. The update must not have ended
  early: the actor has 3D, its cell is attached, it is not the player, and it is not held in
  [dialogue mode](../dialogue/mode.md).
- A pass runs when the real time since the actor's last pass is over its interval. The next
  interval is random between `fDetectionUpdateTimeMin` (1 second) and `fDetectionUpdateTimeMax`
  (2 seconds). In a [complex scene](#complex-scenes) it is between 2.5 and 5 seconds. A new interval
  is drawn after each pass. A pass that the frame limit stopped draws none.
- `iUpdateDetectionsAllowedPerFrame` (100) limits the checks in one frame. Each observer and
  target pair counts as one. Once the limit is reached, no new pass starts, and the actor tries
  again on the next frame.
- A pass checks each actor in the high process level that has 3D, then the player.
- The observer keeps tracking a target only for a reason. There are nine: the observer is
  [hostile](hostility.md#aggression-draws-the-weapon) to it, the target is in combat, a
  teammate is involved, the observer watches for crime or trespass, the target is a corpse within
  a set range, and others. Without a reason the detection state of the pair is dropped. An old
  state expires after `fDetectionStateExpireTime`.
- An actor that runs its warn package for the aggro radius skips one of the hostility reasons.
- Combat can start on any result of 0 or more ([keeping a combat
  target](detection.md#keeping-a-combat-target)). `iAICombatMinDetection`,
  `fPlayerDetectActorValue`, `fSneakStealthBoyMult`, and `fSneakNoticeMin` are never read. The aggro
  radius rule is in [combat behaviour](aggro-radius.md).

### Complex scenes

A scene is complex when at least one reference of the default object "Complex Scene Object" is
loaded in an attached cell. In vanilla this is the static `ComplexSceneMARKER` (`0001C035`), and
`Skyrim.esm` has five references of it: `0009A781`, `000D6C31`, `000D6C32`, `000D6C33`, and
`000D6C34`. The references are counted every frame. The number of actors plays no part, and nothing
reads `iAINumberActorsComplexScene` (20). A console command about complex scenes reports the count.

These things also change in a complex scene:

- An actor waits 3 s between idles, not 0.1 s.
- Idle chatter is off.
- Actors and items may fade by other distance factors.
- Physics runs at most one step of 1/30 s for each update.
- Blood and hit effects that are far away are left out.
- Extra dead bodies are removed sooner.
- Some particles and decals are skipped.

## How often a pair is checked

A pair's check repeats at an interval that depends on who asks:

| Who asks | Interval | A stored result is reused when younger than |
| --- | --- | --- |
| A combat group, for a target beyond 2,048 units | 1.5 s | 3 s |
| The actor itself, or its group for the player or a target within 2,048 units | 1 s | 2 s |
| A group member whose own combat target is another NPC | 0.5 s | 1 s |
| A group member whose own combat target is the player | 0.25 s | 1 s |

These checks do not run inside the actor's pass. The pass decides which targets the actor keeps. The
checks come from a queue that is sorted by the time each one is due:

- After each new result, every asker says how often it wants that pair. The next check is due the
  shortest of these intervals later. A pair that nobody asks for is not checked again.
- A combat group asks for itself, so its checks do not wait for the pass of a member.
- A question about a pair whose result is older than the interval gets the old result and puts a new
  check in the queue. When the result is also too old for reuse, the answer is "not detected".

The observer must be within 8,192 units of the player, and the target within 8,192 units of the
observer. Both distances are in 3D, and both pairs must be in the same interior cell or worldspace.
Otherwise the result is "not detected", the value -1000.

## Group members below High

Once per second of game time, each combat group goes over its members that are below the High [process
level](ai-process-levels.md). The first time is 0.5 s after the group is made. A member and a target
closer than `fCombatDetectionLowDetectionDistance` (4,096 units), in the same interior cell or
worldspace, give [a sighting](detection.md#members-below-the-high-process-level). The step does not
test for 3D or an attached cell, so it also runs for a member in a cell that is not loaded. The
distance is the straight 3D one between the stored positions.

[likely] Each sighting changes what the group knows about the target:

- The best value rises to the value of the sighting, and the group remembers which member gave it.
- The target counts as noticed and seen now, at its present place.
- Its [stealth points](../combat/loop.md) go to 0, and a "lost" mark ends.
- A member says a "found again" line. The player's own group says none.
