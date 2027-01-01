---
type: Game Behaviour
title: Hits on a flying dragon
description: Which hit reactions a dragon shows while it takes off, flies, hovers, lands, or sits on a perch.
tags: [game, animation, combat]
---

# Hits on a flying dragon

The program does not look at the [flight phase](dragon-flight.md#phases) before a hit reaction. The
dragon's behaviour graph decides: only some of its states take the event. An event that no active
state takes is refused, and nothing keeps it for later.

## Stagger

Three checks run, in this order:

1. The program refuses an actor that is already staggered, dead, knocked down, paralysed,
   unconscious, or restrained, an actor without 3D, and an amount of 0 or less.
2. The idle record `DragonStaggerStartRoot` refuses a dragon that bleeds out.
3. The graph takes `staggerStart` in some states only:

| Phase | Does the dragon stagger? |
| --- | --- |
| 0, on the ground | Yes, once the graph is in `ST_Ground`. Not in the touchdown |
| 1, taking off | No |
| 2, cruising | Yes, with a flight stagger. Then it flies on |
| 3, hovering | Yes, with a hover stagger. Then it hovers on |
| 4, landing | No |
| 5, perched | Yes on a tower, word wall, or rock perch. No on a tower-attack or lake-dive perch |
| 6, grab | No |

When the graph refuses the event, the dragon is not marked as staggered, and the next hit tries again.
A blow, a bash, an arrow, a magic effect with the Stagger archetype, and `KnockAreaEffect` all take
this way. A script that sends `staggerStart` itself skips the first two checks. The race's base mass
of 4 makes a dragon's stagger amount small.

## Other reactions

| Reaction | Does it reach a flying dragon? |
| --- | --- |
| Recoil | No. The dragon's graph has no recoil in any state |
| Knockdown by a push | Yes, in every phase. The phase does not change. Its value after the dragon gets up is `[unknown]` |
| Paralysis | The race has the keyword `ImmuneParalysis`, which the conditions of the effects test `[likely]` |
| Bleedout | A landing ignores `bleedOutStart` |
| Death | Held back until the dragon is down ([phases](dragon-flight.md#phases)) |

An injured or a crash landing is not a hit reaction. It is a choice of clip when a landing starts.
