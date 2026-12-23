---
type: Game Behaviour
title: Comments on the player's acts
description: Which NPC reacts to what the player just did, with which line and idle, and the wait
  before the next comment.
tags: [engine, dialogue, ai]
---

# Comments on the player's acts

The player swings a sword in a street, and a townsman says something about it. This page gives the
rule. It is not confirmed in the running game.

## The acts

The game keeps a list of the player's recent acts. An act stays in it for 1 second. While the player
is in combat, no act is added. Once per frame the game looks at the newest act only.

| Act | What records it | `DIAL` subtype |
| --- | --- | --- |
| 1 | A melee swing, fists included | `SWMW` |
| 2 | A spell that is not cast on the player | Player casts projectile spell |
| 3 | A shot with a bow, a crossbow, or a staff | `FIWE` |
| 4 | Grabs an object | `ZKEY` |
| 5 | A jump. Nothing was found that records it | Jump |
| 6 | Touches or pushes an object | `KNOO` |
| 7 | Stands on furniture | `STOF` |
| 8 | Zooms with a bow | `PIRN` |
| 9 | Destroys an object | `DEOB` |
| 10 | Looks at a locked door, container, or activator of another owner | `LOOB` |
| 11 | Looks at an NPC while sneaking | `PICT` |
| 12 | Casts a spell on himself | Player casts self spell |
| 13 | Shouts | `PCSH` |

- The numbers are the answers of
  [`GetPlayerAction`](../scripting/condition-functions-states.md#weight-player-actions-and-bumps).
- A grab stays in the list until the player lets go, and act 7 until he steps off. The end of the
  bow zoom removes act 8 early.
- The vanilla game and its DLC have no topic for acts 2, 5, and 12.
- The vanilla topics for `PCSH` are in seven quests. The guard dialogue is one of them.

## Which NPC reacts

At most one NPC reacts to an act.

```mermaid
flowchart TD
    A[The newest act] --> B{Shared wait over?}
    B -- no --> Z[Nothing]
    B -- yes --> C[Take the 10 nearest NPCs]
    C --> D{Next one closer than 350 units?}
    D -- no --> Z
    D -- yes --> E{Fit?}
    E -- no --> D
    E -- yes --> F[Start the wait again]
    F --> G[Acts 1 to 3: a reaction idle]
    G --> H[A line for the act, or a greeting]
```

- The 10 are taken before any test, so an unfit NPC uses up a place, and a dead one too. Only actors
  at the High [process level](../ai/ai-process-levels.md) are in the list.
- The distance is measured in 3D from the player. At exactly 350 units an NPC is too far.
- An NPC in another interior or worldspace is never near enough.

An NPC is fit when all of these are true:

- it is not dead, dying, or bleeding out, and not in combat;
- it detects the player;
- it is not asleep. An NPC that lies down or gets up is not refused;
- it is not the player's teammate, and it does not wait for his order;
- it is not talking, and none of its lines is starting;
- its package has the `PKDT` interrupt flag 0x10, "reaction to player actions";
- it is not paralysed, knocked down, or unconscious.

There is no chance roll. A line of sight is not needed. No test for a scene was found.

Acts 4 and 6 also need an owner test. The NPC must own the object, or have a high enough rank in the
faction that owns it. For an object without an owner, any fit NPC will do. For acts 4, 9, 10, and 11
the object must also be under the crosshair.

Example: a dead bandit lies 50 units away, a sleeping man 80 units, and a guard 200 units. The guard
comments.

**Act 8** has its own rule. Only the actor under the crosshair can comment, up to and including 400
units. It must be alive, awake, able to speak, and not in combat, with the same package flag. A
teammate may comment too. The act ignores the shared wait, but starts it again.

## The idle

Acts 1, 2, and 3 make the chosen NPC pick a reaction idle before it speaks. No other NPC plays one.
The idle needs a line of sight to the player. It is left out when the NPC runs a temporary package
that replaces its own. An NPC that moves at 5 units a second or more is stopped first.

## The line

The chosen NPC says a line of the act's subtype. When it has none, it greets: its forced topic
first, then a blocking topic whose conditions pass, then a hello (`HELO`). When that gives nothing
too, it is silent. No other NPC is tried.

While the player is in any conversation, the chosen NPC says nothing.

After the line starts, the [greeting timers](speech-timers.md) are set as after a hello. An NPC that
is free and does not sit then stops, and stays with the player for at most 5 seconds. It goes on at
once when its line ends earlier. A walking NPC
goes on when the `INFO` has the flag "can move while greeting".

## The wait

`fCommentOnPlayerActionsTimer` (20 s) is one wait for all NPCs and all acts.

- It starts when an NPC is chosen, also when that NPC finds no line. It does not start when no fit
  NPC is near.
- Loading a save or starting a new game sets it to 0.
- When an act is recorded with less than 0.1 s left, the wait becomes 0.1 s. So a first comment
  comes about 0.1 s after the act.
- When the wait ends, a melee swing in the list gets one try and is then removed. Any other act is
  tried again each frame while it is in the list.
- Inferred: a player who keeps holding an object gets a new comment about every 20 s.

`fCommentOnPlayerKnockingThings` (40 s) has no effect. The game never uses its value.
