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
  (2 seconds). In a [complex scene](#complex-scenes) it is between 2.5 and 5 seconds.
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

The shortest interval any asker gives wins. Checks run only while the observer and the target
are both within 8,192 units of the player.
