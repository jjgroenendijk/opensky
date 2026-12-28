---
type: Game Behaviour
title: Fleeing
description: How an NPC flees in a fight and outside one - where it runs, how it hides, what ends the flight, what it may still do, children, and the load doors it uses.
tags: [engine, combat, combat-ai, npc]
---

# Fleeing

An actor in a fight flees when its strength ratio is below its Confidence threshold
([Confidence](behavior.md#confidence-and-assistance)). An actor outside a fight can flee too, by
another rule. The two flights differ in where the actor runs and in how they end.

## The flight in a fight

Every step runs at run speed. The actor may say a flee line, 3 to 5 s apart. Then it takes the first
of these that works:

1. Run to an ally 1,536 to 4,096 units away. The ally must have a Confidence above 0, must not flee,
   must be farther from the target, and must be inside the [combat area](combat-area.md).
2. Leave by a load door within 1,024 units. This has a chance of 33%. No foe may be within 128 units
   of the door, and it must not be the door used in the last 30 s.
3. Run to cover at least 1,024 units from the foes. The search for it reaches 3,072 units.
4. Run to a navmesh place farther from the target: the present distance plus 4,096 units outdoors,
   or plus 2,048 indoors. The path must not pass close to foes.
5. The same, but a path near foes is only less liked.

When the run ends, the actor draws its weapon, faces the target, and hides. The weapon is never put
away. No cower step was found in a fight. It tests every 0.5 s, and the hiding ends when:

- it is attacked;
- a hidden foe is within its reach plus 128 units;
- a visible foe is within its reach plus 384 units.

Then the steps start again from the first.

```mermaid
flowchart TD
    S[Flee] --> A{An ally, a door, cover,<br/>or a far place works?}
    A -- yes --> R[Run there]
    R --> H[Face the target and hide]
    H -- "attacked, or a foe is near" --> S
    A -- no --> H2{Can it hide?}
    H2 -- yes --> H
    H2 -- no --> N["No way to flee:<br/>Confidence rises by one step"]
    N --> Q{Ratio now at or above<br/>the threshold?}
    Q -- yes --> F[Fight]
    Q -- no --> S
```

## What ends it

| Cause | Result |
| --- | --- |
| The ratio is at or above the threshold | The actor fights again. No distance is needed |
| No target is left | Combat ends, and the actor returns to its package |
| No way to flee: every step and the hiding failed | Confidence rises by one step, never above 4, and never for a Cowardly actor. The actor fights if the ratio is now enough |

The raised Confidence lasts for that fight.

While it flees, the actor makes no weapon blow and casts no attack spell, summon, cloak, or
paralysis, also when it is cornered or hit. It may heal, turn invisible, raise a ward, and [drink
potions](npc-potions.md). It strikes again only when it no longer flees.

A child flees at any ratio, by the steps above. An essential actor that is
[down](../physics/ragdoll.md#bleedout) counts as fleeing but lies still, because lying still ranks
above the flight. Plain bleedout is not named by the flee test.

## Outside a fight

An actor with Aggression 0 that is not in combat can flee from a hostile actor that it notices
([aggro radius](../ai/aggro-radius.md)). This flight is a flee package. It makes no combat group,
and the actor does not count as in combat.

The actor runs, at level 2. It prefers a load door. When no door fits, it goes away from the foe:
5,000 units outdoors (`fFleeDistanceExterior`) or 3,000 indoors (`fFleeDistanceInterior`), moved to
the nearest navmesh. When that direction has no place, it tries other directions. When none works, it
takes any path that brings it at least 2,500 units away outdoors, or 600 indoors. The two settings
act only here, not in a fight.

A load door fits when all of these hold:

- it is within 4,000 units;
- it is nearer to the NPC than to the foe, or the foe is more than 800 units from the door outdoors,
  or more than 128 indoors;
- it is unlocked, or the NPC has the key, and a path reaches it;
- the NPC's race can open doors.

The NPC goes through, so it can leave the cell.

It says a line of the Flee subtype to the player, at random every 10 to 20 s
(`fIdleChatterCommentTimer`, `fIdleChatterCommentTimerMax`). It says this only while it stands, not
while it runs.

A foe is forgotten when it is dead, disabled, or not detected for 30 s. When the NPC has arrived and
still remembers a foe, it stands and plays its normal idle. The flight ends after 5 s of standing
without a foe. While the player is still hostile to it, the flight goes on. Then the NPC goes on
with its normal package, and so goes back to its package place.

An NPC criminal flees from a guard by the same doors and distances ([NPC
criminals](../crime/reports.md#npc-criminals)).
