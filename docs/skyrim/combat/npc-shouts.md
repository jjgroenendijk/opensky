---
type: Game Behaviour
title: NPC shouts in a fight
description: The shout loop of a fighter - the chance, the tests before the start, the aim, what breaks a shout off, the wait after it, and what flight changes.
tags: [engine, combat, combat-ai, npc, magic, shouts]
---

# NPC shouts in a fight

The [equipment choice](equipment.md) selects a shout like any other item. The shout then has a loop
of its own, beside the [movement](movement.md) and the [loops of the hands](npc-casting.md). It
starts at once and needs no draw. The steps of the shout itself are on the
[shouts](../magic/shouts.md#an-npc-shout) page.

`O` is the offensive multiplier of the [combat style](../formats/combat-style.md). `blend(x, a, b)`
runs in a straight line from a at x = 0 to b at x = 1. "Radii" is the sum of both bodies' radii.

## The loop

```mermaid
flowchart TD
    A[Pass] --> B{"Roll the chance"}
    B -- fails --> W[Wait 0.25 s]
    B -- passes --> C{"All tests pass?"}
    C -- no --> W
    C -- yes --> D["Shout, until its voice cast ends"]
    D --> E["Wait 1 s"]
    W --> A
    E --> A
```

| Shout spell | Chance per pass |
| --- | --- |
| Attack, fire-and-forget | blend(`O`, 0.05, 0.75) |
| Attack, concentration | blend(`O`, 0.25, 1) |
| Every other kind | 1 |
| Any kind, [in flight](#a-flying-fighter) | 1 |

A concentration attack shout also has the [wait of a concentration
spell](npc-casting.md#the-loop-of-one-hand). The longer of the two waits counts. After that, the
voice recovery holds the first test back.

## Tests before the start

They run in this order:

| Test | Rule | Which shouts |
| --- | --- | --- |
| Voice ready | The graph bool `bVoiceReady` is true, the recovery left is exactly 0, and the actor is not staggered | All |
| Range | The predicted aim point is nearer than the maximum range + radii, in 3D | Aimed, Target Actor |
| Sight | The target is in sight | All but Self |
| No shout is running | | All |
| The kind's own test | The same as for a [hand spell](npc-casting.md#kinds-of-spells) of that kind, with its conditions and its pause. A shout costs no `Magicka` | All |
| Aim and path | The aim is within the angle below, and the path to the aim point is free | Aimed, Target Actor |
| Hands | No hand runs a cast. One that charges or is held ready counts too | All |

The angle is 15 degrees to each side. A race whose spells align with its magic node (`DATA` flag
`0x10000`, such as `DragonRace`) has a wider one:

```text
full cone    = LookAtHeadingMaxAngle x 2 x share
share        = 0.9 when the shouter stands, 0.5 at 5 units a second or more
to each side = half of the full cone, held between 15 and 90 degrees
```

Without the head-track flag (`0x8000`) such a race has 15 degrees. `DragonRace` has both flags.

## While it runs

- **No second look.** The shout runs on its own clock and leaves at its own time. Sight, angle, and
  path are not tested again.
- **Aim.** The lead counts 0.5 s plus the time to the spell: 0.2 s for one word, 0.9 s for two or
  three. So it is 1.4 s for three words. The aim point follows the target while the shout runs.
- **Turning.** The loop asks the body to face the predicted aim point while the target is in sight.
  This holds for Aimed and Target Actor shouts, and for hand spells in the same way. It wins over the
  facing of most moves. The distant flank, and a melee weapon in its near band, can rank higher.
- **What breaks it off.** The 8 s limit, the graph's interrupt event, death, and unload. The loop
  itself never stops a shout: not for lost sight, not for range, and not for a new item. The
  equipment choice cannot replace a shout that runs.
- **Beside other actions.** A swing, a drawn bow, and a raised guard have no test in the loop. Only
  the graph can refuse, through `bVoiceReady`. A shout does not stop the movement. While the voice
  cast holds its spell, no spell and no scroll in a hand can start. A staff still can.

`fAIShoutMinAimSeconds`, `fAIShoutToleranceDegrees`, and `fAIShoutRetryDelaySeconds` have no part in
this loop. Only the Shout package uses them.

## A flying fighter

It runs the same loop beside its flight. No flight move starts, stops, or forbids a shout.

| Flight state | Chance per pass |
| --- | --- |
| On the ground (0), perched (5) | The normal chance |
| Taking off (1), cruising (2), hovering (3), landing (4), flight action (6) | 1 |

A dragon that cruises is faster than 5 units a second, so it has the narrower cone. Its graph sets
`bVoiceReady` to false while it shouts or is busy. So a dragon in the air shouts as soon as its
recovery is over and the other tests pass.
