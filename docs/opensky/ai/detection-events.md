---
type: Subsystem
title: Detection events
description: How OpenSky keeps a sound event per actor for detection and checks it for an observer that sees nothing.
tags: [engine, stealth, detection, npc, audio]
---

# Detection events

The game's rules are on [the Skyrim page](../../skyrim/ai/detection-events.md).

## In OpenSky

OpenSky keeps the last sound event of each actor and drops it after 5 seconds. An NPC's events
are checked only by an observer that tracks that NPC as a target.

| Action | Level |
| --- | --- |
| A spell cast | The casting sound level of the costliest effect, once when the cast starts, at the feet of the caster |
| A landed projectile | The sound level of the impact data that its own set names for the surface, with or without a sound to play. No set or no entry makes no event |
| The explosion of a projectile | The explosion record's sound level, or Normal without one |
| An explosion of a spell or a script with an owner | The same, at the blast |
| A summon | Loud, at the place of the summon |
| `ObjectReference.CreateDetectionEvent` | The level given, at the reference |

An observer whose formula value is not positive checks the event when the rule in [who checks an
event](../../skyrim/ai/detection-events.md#who-checks-an-event) lets it. An observer in combat
counts as fighting, and an aggressive observer, one that is hostile or fighting, counts as one that
would attack the player.

- The event must be within the distance on the Skyrim page.
- The sound-only formula runs with the event's level as the Action sound, at the distance to
  the event. A wall between the observer's eyes and the event multiplies the sound by
  `fSneakSoundLosMult`. When the place is in view, the fixed light level adds a sight term.
- On a positive result an unaware observer becomes suspicious, the event is the place it
  searches, the pair's value becomes 0, and the target's
  [stealth points](detection.md#stealth-points) wait. The points wait once for one
  event. The observer stays suspicious for as long as the event lasts.
- Without a heard event, the observer checks the nearest of the target's flying projectiles
  the same way, as a Normal sound at the projectile. It skips the scan for a
  target that is neither the player nor in combat.

`openskycli game state actors` shows the player's live event in an actor's `detection` as
`soundEvent`, with its `level` and its `age` in seconds. `game debug detectionevent <level>`
makes an event of the player at the player's feet.
