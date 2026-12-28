---
type: Game Behaviour
title: Moving paths in combat
description: How the path of an NPC in combat follows a target that moves, how often it is searched again, and whether each move faces the target or the way it goes.
tags: [engine, combat, ai, navigation]
---

# Moving paths in combat

The moves of [combat movement](movement.md) and [ranged combat movement](ranged-movement.md) differ
in two things: whether their path follows the target, and where the NPC looks.

## When the path is searched again

A timer runs while the NPC follows the path. It does not run while a search is under way. When it
ends, the game compares the goal of the last search with the target's place 0.5 s ahead. When they
differ by more than 32 units, the path is searched again. The new search starts from the old path, so
the NPC keeps moving. The first check comes as soon as the first path runs.

When the NPC's group does not notice the target, its last known place is used.

| Distance to the target | Time between two checks |
| --- | --- |
| Up to 1,024 | 0.25 s |
| 2,048 | 0.70 s |
| 4,096 and more | 2.5 s |

Between the ends the time rises in a straight line with the squared distance:

```text
time = 0.25 + (2.5 - 0.25) x (distance² - 1024²) / (4096² - 1024²)
```

| Path | Moves |
| --- | --- |
| Follows the target | Advance, chase, stalk, flank, reposition, and a surround that starts from far away |
| Keeps its goal | Circle, distant circle, back off, fall back, strafe, move to its range, cover, attack location, flank distant, and a surround that starts too near |

The advance and the chase also book a new [place](movement.md#places-around-the-target) at each
search.

## Where the face points

Several steps can ask for a facing, each with a priority, and the highest one wins. With no wish, the
NPC faces along its path. A wish for the target counts only while the NPC's group notices the target.

| Move | Face |
| --- | --- |
| Surround, distant circle, circle, back off, fall back | The target, at any distance. When it is not noticed, its last known place, for up to 30 s |
| Advance, reposition, chase, stalk | The target within 768 units + radii, else along the path |
| Watch | The target |
| Flank | Along the path. The wish of a [melee weapon](attack-reach.md#facing-the-target) still turns it to the target, within reach + 512 + radii |
| Flank distant | Along the path. The weapon's wish wins only within reach + 128 + radii |
| Strafe, a circle of the ranged movement, move to its range, run to cover | The target, at any distance |
| Behind cover, when the attack spot is another place | Outward, toward the attack spot |
| Attack location, step sideways | The target |
| Attack location, path search | Along the path |

Example: a bandit with a sword of reach 141 and radii of 28 flanks. It looks along its path until
141 + 512 + 28 = 681 units from the target, and then at the target. On a distant flank it looks at
the target only within 297 units.
