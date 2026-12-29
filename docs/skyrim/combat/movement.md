---
type: Game Behaviour
title: Combat movement
description: Which movement branch an NPC in combat runs, the distances it uses, the tests of every move, and how it advances, surrounds, takes a place around its target, and flanks.
tags: [engine, combat, ai, navigation]
---

# Combat movement

An NPC in combat runs one movement loop beside its attack and block loops
([combat blocking](blocking.md#loops-that-run-together)). The loop picks one branch.

```mermaid
flowchart TD
    A["Movement loop"] --> L{"Flees, or outside its combat area?"}
    L -- yes --> X["Flee, or return to the area"]
    L -- no --> B{"Greatest range minus the radii above 1024?"}
    B -- yes --> R["Ranged movement"]
    B -- no --> C{"Combat style DATA flag 0x02?"}
    C -- yes --> F["Flanking movement"]
    C -- no --> M["Close movement"]
```

The branch is chosen again every 0.25 s, also in the middle of a move. So a move can be cut by a
[flight](fleeing.md), by the [return to the combat area](combat-area.md#returning-to-the-area), or
by a [search](search.md). The flanking branch needs no roll: an NPC whose style has the flanking
flag always flanks while it is not in [ranged movement](ranged-movement.md). The range in this test
can be the range of the [ideal set](equipment-movement.md).

No rule of the movement asks if the NPC rides. But an NPC on a horse gets off in its first combat
updates, so these moves are seen only on foot. It stays on a flying mount, and it stays on while its
package has the [Ignore Combat](groups.md#ignore-combat) flag.

## Distances

"Radii" is the sum of both actors' radii: both forward half sizes, each times its scale ([attack
data](attack-data.md#the-ais-pick)). It is worked out at each equipment choice, about once a second,
not per frame.

- `reach` = the smallest best range of the [items that count](equipment-movement.md#the-score-and-range-of-a-set)
  plus radii. For a melee weapon this is 0.75 × weapon reach + radii. It has a lower limit from both
  bodies' sizes. Its upper limit is the preferred distance of the style (1,024, 1,280, or 1,536) +
  radii.
- The greatest range = the smallest maximum range of the same items + radii. For a melee weapon this
  is weapon reach + radii. Both come from the ideal set when
  [its rule holds](equipment-movement.md).
- `inner` and `outer` are the [advance radii](approach.md#advance-radii) without any reach. `inner`
  is 0 for most fighters.

This table uses a sword of reach 141, two humans with a radius of 14 each, and `inner` 0:

| Rule | Distance used | Value |
| --- | --- | --- |
| Out of range | Greatest range + inner, 0.5 s ahead | 169 |
| Goal of the advance, and the booked place | reach + inner | 133.75 |
| Closest place at a wall | 0.67 × that goal | 89.6 |
| Place when no gap is free | The target's own position | 0 |
| Goal of the chase and the flank | reach | 133.75 |
| The slow band begins | reach + inner + 96 | 229.75 |
| The run begins | reach + outer (128, 256, or 512) | 261.75, 389.75, or 645.75 |
| The sprint stops | Greatest range + 768 | 937 |
| The sprint stops, for a target that moves away | Greatest range | 169 |
| Surround ring | reach + inner + 128 to + 384, middle + 256 | 261.75 to 517.75, middle 389.75 |
| The stalk starts | Below greatest range + 256 | 425 |
| The stalk walks again | At the greatest range, then to reach | 169, then 133.75 |
| Distance of a circle | The present one, at least reach | 133.75 |
| The circle ends | 1,024 + greatest range | 1,193 |
| The circle also ends | Path point nearer to the target than 0.5 × reach | 66.9 |
| Goal of a fall back | reach + the fall back distance F | 133.75 + F |
| The fall back is cancelled | 256 + greatest range | 425 |
| The back off starts | Below 0.75 × (reach + inner) | 100.3 |
| Goal of the back off | reach + inner | 133.75 |
| [Attack test](attack-reach.md#the-rule), between the predicted places | Weapon reach + radii. When the NPC itself moves more than 32 units until the strike: 0.9 × weapon reach + radii | 169, or 154.9 |
| Equipment choice, out of reach | Weapon reach + 256 + radii, and + 384 when held | 425, or 809 |
| Unreachable distance | reach + inner | 133.75 |

### The predicted distance

Some rules use the distance 0.5 s ahead. Both actors are moved by their real present velocity, not
by the wanted one. When the actor follows a path, the path's own future point is used first. When
the point moves more than 32 units and the navmesh line to it is not free, the present position is
used.

- The melee "out of range" test uses the flat distance. Height is added only when the centres differ
  by at least half the height of the taller actor.
- The ranged band, the end of a circle, and the cancel of a fall back use the full 3D distance.
- The [attack test](attack-reach.md) predicts to the strike, not 0.5 s ahead.

An actor "moves away" from another, or "moves toward" it, by its real velocity on the ground plane.
Only the sign counts, so there is no angle limit. An actor that stands still, below about 0.0001
units a second, does neither. The [start of a block](blocking.md#the-block-loop) has a rule of its
own.

## The tests of every move

**Combat area.** A goal outside the [combat area](combat-area.md) is pulled back along the line to
its edge. The move still starts when enough length is left.

**Least length.** The game follows the straight line from the NPC to the goal on the navmesh, at the
centre and at both sides of the body. At a wall, the goal is pulled back to the wall less the body
radius. The move fails when less than the least length is left. Nothing is searched around the goal.

| Move | Least length |
| --- | --- |
| Circle, distant circle, fall back | The larger of the radius and 64 |
| Back off | 64 |
| Strafe | The larger of 2 × radius and 96 |
| An archer's move to its range | The larger of 2 × radius and 64 |
| Fall back to a ranged weapon, dodge | The whole line must be free |

Other actors near the line are predicted ahead. One in the way shortens the move, or fails it. From
a water triangle the move fails. From off the navmesh, the line passes unchecked.

**Facing.** An angle in these rules is the whole cone, so half of it lies on each side:

| Rule | To each side |
| --- | --- |
| "Faces the target within 60 degrees" | 30 degrees |
| Fall back, "the target faces the actor" | 30 degrees |
| Circle, the point off the target's facing | 75 degrees |

How a path follows a moving target, and which moves face the target, is on the page about [moving
paths](moving-paths.md).

**Sight.** When the NPC sees the target now, the goal of a circle, a strafe, or an archer's move to
its range must see it too.

While a move runs, only the state of the path, a change of the target, and the move's own rule are
tested. A move does not end because an attack, a block, a cast, or a draw starts.

### Moving while something else runs

A clip can drive the body: the graph then says that the animation moves the actor, or that it may
turn it. Staggers, power attacks, and paired moves do this, and many attacks of creatures ([the
list](driving-clips.md)). A circle, a distant circle, a fall back, a back off, a
strafe, a flank distant, and a sideways step to an attack location cannot start in that state. They
fail at once.

| Situation | What happens |
| --- | --- |
| The clip drives the body | Only the clip moves the NPC. The walk on the path and the turning pause |
| The clip drives the body but allows turning | The clip moves the NPC, and the NPC still turns |
| A normal attack, block, cast, or drawn bow | For a human the path goes on without a stop. Many attacks of creatures drive the body |
| After a driving clip | The path was not cancelled. The walk goes on from the [nearest point ahead](driving-clips.md#the-path-afterwards) of where the NPC now stands |

After an attack that drove the body, the next melee attack or bash waits until the movement settles,
at most 1.5 s.

Each move has a speed level: walk 1, fast walk 1.33, jog 1.66, and run 2.

```text
speed = (2 - level) x walk speed + (level - 1) x run speed
```

Both speeds come from the present [movement type](../formats/movement-types.md). An attack, a block,
a cast, or a drawn bow never changes the level. It only changes the movement type. So a run during a
swing uses the run figure of the attack type. The sprint is separate. Within 96 units of its goal
the NPC slows down smoothly.

| State | Movement type | Walk / run forward | Run back | Run to the side |
| --- | --- | --- | --- | --- |
| Normal, or a weapon or bow held | `NPC_Default_MT`, `NPC_1HM_MT`, `NPC_2HM_MT`, `NPC_Bow_MT` | 80 / 370 | 205 | 370 |
| One-handed attack | `NPC_Attacking_MT` | 80 / 288 | see the record | 288 |
| Two-handed attack | `NPC_Attacking2H_MT` | 76 / 180 | 105 | 135 |
| Power attack | `NPC_PowerAttacking_MT` | 80 / 370 | see the record | see the record |
| Block | `NPC_Blocking_MT` | 81 / 81 | 71 | see the record |
| Shield charge | `NPC_Blocking_ShieldCharge_MT` | 81 / 370 | see the record | see the record |
| Bow drawn | `NPC_BowDrawn_MT` | 120 / 135 | 98 | 115 |
| Bow drawn, quick shot | `NPC_BowDrawn_QuickShot_MT` | 120 / 370 | see the record | see the record |
| Spell held or cast | `NPC_Magic_MT`, `NPC_MagicCasting_MT` | 80 / 370 | 171 | 370 |
| Sprint | `NPC_Sprinting_MT` | 500 | | |
| Bleedout | `NPC_Bleedout_MT` | 20 / 20 | 16.5 | 22 |

A swing while the other hand casts keeps the magic movement type. How the combat turn is worked out
is on the [assist](assist.md#npc-attack-tracking) page.

## Close movement

The close loop checks three cases in order and runs the first that applies.

| Case | Choices, in order |
| --- | --- |
| Out of range | Fall back to a ranged weapon, advance, surround, distant circle, wait 0.25 s |
| Out of position | Reposition, surround, wait 0.25 s |
| In range | Circle or fall back, back off, wait 0.25 s ([close-range movement](../formats/combat-style.md#close-range-movement)) |

Each move ends when its path ends or fails, by its own rule, or when the NPC's combat target
changes. Then the loop starts again from the top.

Circle, fall back, and back off ask for one straight path on the navmesh to a point. They have
no arrival distance of their own and no time limit: the move ends when the path walker ends its
path. Moving away uses fast walk, level 1.33, with the backward or sideways speeds of the
movement type. The move is checked every 0.1 s; the first check of a fall back comes after 0.5 s.

## Out of range

The NPC is out of range when the flat distance predicted 0.5 s ahead is above the greatest range
plus `inner`. One case stays in range: the NPC holds a place around its target (below), its distance
now is inside that range, and its bearing lies inside the place's full width.

```mermaid
flowchart TD
    A["Out of range"] --> B{"A held item with a best range<br/>above 1024, and its rules pass?"}
    B -- yes --> W["Fall back to a ranged weapon"]
    B -- no --> C["Advance to a free place"]
    C -- "path fails for over 1 s" --> D{"Surround: outside the ring?"}
    C -- "arrives" --> Z["Loop starts again"]
    D -- "beyond or closer" --> E["Run to the ring's middle"]
    D -- "inside the ring" --> F{"Distant circle roll passes?"}
    E --> Z
    F -- yes --> G["Walk around the target"]
    F -- no --> H["Wait 0.25 s"]
    G --> Z
    H --> Z
```

**Fall back to a ranged weapon** starts only when all of these hold:

- the item chosen now has a best range above 1,024 units, and every wanted item is already in the
  hands;
- the target is not moving toward the NPC;
- the NPC faces the target within 30 degrees to each side;
- the distance is below 1,024 units;
- the whole straight line back is free.

The NPC walks straight back at fast walk to 1,024 units from the target, with its face to the
target. It does not change the weapon here: that was done before. The move ends at the path's end or
on a change of the target. The first check comes after 0.5 s, then one every 0.1 s. It is cancelled
once the NPC is more than 1.5 radii from its path point and either moves toward the target or fails
the [20 degree rule](ranged-movement.md#the-20-degree-rule). No rule ends it because the target has
caught the NPC. This move is almost never seen, most likely: an NPC with such an item already uses
ranged movement when its range less the radii is above 1,024.

**The advance** always starts. Its goal is a free place around the target at `reach + inner`. The
NPC books that place when its path is planned. It walks at the
[approach speeds](approach.md#speed), with the bands at `reach + inner` and
`reach + outer`, and turns to face the target within 768 units.

- The advance ends when its path ends. It also ends early while the path runs, when the target
  moves slower than 5 units a second, the NPC is inside the goal distance, and its bearing lies in
  its own place or a free place can be booked there.
- A failed path is asked for again every 0.25 s. The advance fails only when its path has failed
  for more than 1 s. So surround and distant circle run only when no path reaches a place, for
  example when the target stands on a ledge.

**Surround** uses a ring from `reach + inner + 128` to `reach + inner + 384` from the target.

- When the target has a combat area, the area must allow the ring's middle, `+ 256`. Otherwise the
  surround fails at once.
- Beyond the ring, the NPC runs toward the target and stops at the middle. It picks no bearing and
  books no place.
- Closer than the ring, the NPC runs away from the target to the middle.
- Inside the ring the surround fails at once, and the next choice runs.

**Distant circle** starts only when all of these hold:

- a roll passes `lerp(circle, 0.25, 0.75)`, with the style's `CSCR` circle value;
- the NPC's movement is not driven by an animation;
- the NPC faces the target within 30 degrees to each side.

Its angle is drawn from 30 degrees to `lerp(circle, 30, 90)` degrees, times 0.75 against the
player, and at least `3 * radius / distance` radians. The NPC's position is turned about the
target by that angle, at the same distance and height. The side is drawn at even odds, and the
other side is tried once. The NPC walks there at fast walk.

## Places around the target

Each target has one circle of booked arcs, shared by all groups. The places move with the target. A
fighter books an arc centred on its bearing from the target, so two fighters do not stand in one
place. No limit counts the fighters; the arcs only have to fit around the circle.

The arc's width, in radians, is `max(2 * radius * 1.25, width * 2) / distance`, held between 10 and
180 degrees. This `radius` is not the one of the radii above. It is half the actor's larger
side-to-side size, times its scale, at least 16. `width` is its full side-to-side size, times its
scale, at least 32.

### Which place

1. The NPC gives up its old arc first.
2. The game tests 24 bearings, one every 15 degrees of the compass. It does not step out from the
   NPC's own bearing.
3. A bearing is good when the free gap there is at least as wide as the arc.
4. The line from the target outward must be free on the navmesh. When a wall cuts it, the place
   moves closer to the target. It must stay beyond 0.67 times the goal distance, and the wider arc
   must still fit.
5. The place nearest to the NPC is tried first. Places near its old arc and within 60 degrees count
   as 0.75 of their distance. When the straight way to the place is free, it is booked.
6. Otherwise one path search takes all good places as goals. The place reached first is booked.
7. When the NPC's own bearing lies within 0.67 times half the arc of that place, it books its own
   bearing.

With the target more than 2,048 units away, no place is booked, and the NPC heads for the target.
When no gap is free, it walks to the target's own position. A failure of this kind does not mark the
target as [unreachable](../ai/navigation-off-mesh.md#combat-paths). Other failures do.

A large creature stands at the same distance on its bearing. `reach` already holds both radii, so
`reach + inner` is never less than the two bodies together. The attack test uses the weapon reach
plus the radii, so the creature can attack from there when `inner` is 0. With `inner` above 0 it
needs an attack that carries it forward.

### Who books, and for how long

The advance, the flank, and the chase book a place. A circle and a reposition book again. Ranged
movement and cover book nothing, so a ranged NPC books a place only when it changes to close
movement. Followers follow the same rules. The player books nothing, so the player's position does
not count as a place. The player's body most likely only stands in the way of paths.

| Event | What happens to the place |
| --- | --- |
| The NPC changes its target | The running move ends. The old place is given back when the NPC books at the new target |
| The NPC changes to ranged movement, flees, or searches | The close movement ends, and the place is given back |
| The NPC dies or combat ends | The whole combat movement ends, and the place is given back in the same step. An essential actor that only goes down most likely keeps its place |

### Out of position

The NPC is out of position when it holds no arc, or when its bearing from the target is more than
0.67 times half the arc's width from the arc's centre.

Example: an NPC of radius 30 and width 60, 250 units away, books `max(75, 120) / 250 = 0.48`
radians, about 27.5 degrees. It is out of position once its bearing is more than `0.67 * 13.75`,
about 9.2 degrees, off the centre.

- Reposition first tries to book an arc at the NPC's bearing. When that works, it is done without
  moving. Otherwise it runs the advance move above.
- Surround runs as in the out-of-range case.

A melee NPC never strafes.

## Flanking

The flanking loop repeats two steps: a stalk, then the first that works of flank, chase, flank
distant, and watch. Attacks can start during every step, because the attack loops run beside them.
Flanking ends only when the NPC leaves this branch.

**Stalk.** It starts when the 3D distance is below the greatest range plus 256 units. The NPC stands
still and looks at the target within 768 units. It walks only when the distance reaches the greatest
range. It then goes to `reach`, starting at a jog, at most at a run. It never steps back when the
target comes too close. The stalk ends on a change of the target, after 10 s, or when its time is
over and no attack is in progress. The time is `lerp(stalk time, 0.01, 10)` s, with the style's
`CSCR` stalk time.

**Flank.** The goal is a booked place at `reach`. The path must swing around the target, counted
from the NPC's own start bearing, before it may turn in:

| 3D distance from the target | Swing needed |
| --- | --- |
| Up to `reach` + 384 | 180 degrees, so to the far side |
| Farther | 10 degrees at 384 units, rising to 30 degrees at 1,024 units. Both are measured from the target |

- Three variants, 15 degrees less, equal, and 15 degrees more, are tried on both sides. That makes
  six searches.
- The path may swing out to `reach + flank distance`, where the flank distance is `lerp(flank, 0,
  1024)` from the style's `CSCR` value. From beyond `reach` + 384 it may not go farther out than it
  is now.
- The path is made of steps of a third of that outer distance, held between 96 and 384 units.
- Ground within the target's radius plus 11 units has a cost value of 24. Normal ground is far
  cheaper, so the path goes round.
- The NPC faces where it walks, not the target. It walks at the approach speeds, at most at a run,
  with no sprint.
- It ends early when all of these hold: it is in the slow band, the target moves slower than 5 units
  a second, the NPC is inside `reach`, and its bearing is in its arc or can be booked.
- A failed path fails the step at once.

**Chase.** It is like the advance, with these differences:

| Rule | Advance | Chase |
| --- | --- | --- |
| Goal distance | `reach + inner` | `reach` |
| Already in the greatest range, with a free place at its own bearing | Moves on | Done without a step |
| Failed path | Tried again for up to 1 s | Fails at once |
| Early end, bearing | 0.67 of the half arc | The full arc |
| Sprint | Allowed | Allowed |

**Flank distant.** The NPC runs to any navmesh spot on the other side of the target, farther away
than the flank distance. A circle of the flank distance around the target costs more
([zones](../ai/combat-path-search.md#zones-of-each-movement)). The NPC faces where it runs, and the
step ends at the path's end. It cannot start while an animation drives the NPC.

**Watch.** The NPC stands and faces the target for 1 s.
