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

1. Run to an [ally](#the-ally).
2. Leave by a [load door](#the-door).
3. Run to cover at least 1,024 units from the foes. The search for it reaches 3,072 units.
4. Run to a [far place](#the-far-place) without passing close to a foe.
5. The same, but a path near foes is only less liked.

Steps 4 and 5 are tried only while the target is within 8,192 units outdoors, or 4,096 indoors. Below
the High process level, and with the target in another cell or worldspace, no step is tried.

When a run ends, the actor [hides](#the-hiding). When no step works, its Confidence rises by one step
and the next round starts at the next update. The raised value counts at the next flee test. The
Confidence cannot rise above 4, and never for a Cowardly actor. Then the actor hides where it stands.

```mermaid
flowchart TD
    S[Flee] --> A{Does an ally, a door, cover,<br/>or a far place work?}
    A -- yes --> R[Run there]
    R --> H[Hide]
    A -- no --> U{Can the Confidence rise?}
    U -- no --> H
    U -- yes --> C[Confidence rises by one step]
    H -- "attacked, or the target is near" --> C
    C --> Q{Ratio now at or above<br/>the threshold?}
    Q -- yes --> F[Fight]
    Q -- no --> S
```

### The ally

An ally fits when all of these hold:

- it is 1,536 to 4,096 units away;
- its Confidence is above 0, and it does not flee;
- it is hostile to the target, or would help the fleeing actor, and it is not hostile to that actor;
- it is at least as far from the target as the fleeing actor is;
- it is inside the [combat area](combat-area.md), when that is on.

One path search has every ally that fits as a goal, and the cheapest path wins. The run stops when the
two centres are 64 units plus both body radii apart. The ally's place is read once, at the start.

### The door

This step has a chance of 33%, rolled each time the steps come to it, before a door is looked for. The
door is the nearest load door in straight distance that passes all of these:

- it is within 1,024 units;
- no target of the group is within 128 units of it;
- it is not the last door this actor fled through, when that was less than 30 s ago;
- the target is in the same cell or worldspace as the actor;
- it leads to the same encounter zone, or the actor's own zone has the "Disable Combat Boundary"
  flag;
- the actor's race can open doors.

The actor really goes to the other cell. It keeps its group and its target, and hides there. No step
sends it back: it returns when it stops fleeing and chases its target, or when the fight ends and its
package calls it.

### The far place

The goal is the navmesh triangle with the cheapest path that is far enough from the target. Nothing
is random. "Far enough" is the present distance plus 4,096 units outdoors, or plus 2,048 indoors,
from the place where the target stood when the run began. When none is far enough, a partial path
is taken.

Each target of the group within 3,072 units of the actor gets a zone at the start of the run. Its
radius is 256 units plus the radius of that foe. In step 4 the zone is closed, and an actor that
starts inside may walk out. In step 5 it only [costs more](../ai/combat-path-search.md#zones-of-each-movement).

### The hiding

The actor stops where it is, with its weapon drawn, and turns to the target all the time. When the
group lost the target, it faces half a turn away from the direction it had at the start of the hiding,
so back along its run. Only the cover step picks a place behind cover, and at low cover the actor
crouches. No cower step was found in a fight.

The first test comes after 1 s, and then one comes every 0.5 s. The hiding ends when one of these
holds. The size of a body is its half length to the front:

- it was attacked since the hiding began;
- it has no clear line to its target, and the distance is below 128 units plus both sizes;
- it has a clear line, and the distance is below 384 units plus both sizes. This uses the places both
  will have in 0.5 s.

An end by an attack or a near target raises the Confidence by one step, by the same limits as above.
Else the hiding goes on until the actor stops fleeing or has no target.

## What ends it

| Cause | Result |
| --- | --- |
| The ratio is at or above the threshold | The actor fights again. No distance is needed |
| No target is left | Combat ends, and the actor returns to its package |
| The Confidence rose, because no step worked or a hiding ended | The actor fights if the ratio is now enough |

The raised Confidence lasts for that fight.

While it flees, the actor makes no weapon blow and casts no attack spell, summon, cloak, or
paralysis, also when it is cornered or hit. It may heal, turn invisible, raise a ward, and [drink
potions](npc-potions.md). It strikes again only when it no longer flees.

A child flees at any ratio, by the steps above. An essential actor that is
[down](../physics/ragdoll.md#bleedout) counts as fleeing but lies still, because lying still ranks
above the flight. Plain bleedout is not named by the flee test.

## Hiding without a flight

A fighter that does not flee can hide too. It must have no attack that can reach its target, and one
of these must hold, tested in this order:

1. It is already hiding.
2. It was attacked less than 1 s ago.
3. The target can shoot it. All of these must hold:
   - the greatest range of the target's own equipment, with both body sizes added, is more than 1,024
     units, as with a bow or a ranged spell;
   - the target faces the fighter to within 30 degrees, measured flat and with the turn of its head;
   - the distance, height included, is below a limit plus both body sizes. The limit is 4,096 units
     at 0 degrees and falls evenly to 1,024 at 30 degrees.

The first of these that works wins:

| Step | Distances |
| --- | --- |
| Run to cover | At least 1,024 units from the target. The path search reaches 3,072 |
| Run to a far place | The present distance plus 4,096 outdoors or 2,048 indoors. Only while the target is within 8,192 outdoors or 4,096 indoors |
| Stay | None |

The zones round the foes are closed for both runs, and the [combat area](combat-area.md) limits the
goals. Then the fighter [hides](#the-hiding), with the same end tests. This hiding does not raise the
Confidence.

## Outside a fight

An actor with Aggression 0 that is not in combat can flee from a hostile actor that it notices
([aggro radius](../ai/aggro-radius.md)). The other actor must be alive and hostile to it, and the
[strength ratio](behavior.md#confidence-and-assistance) must be below its Confidence threshold. A
Cowardly actor always passes that test. An NPC criminal flees from a guard in the same way, without
the Confidence test ([NPC criminals](../crime/reports.md#npc-criminals)). This flight is a flee
package. It makes no combat group, and the actor does not count as in combat.

The actor runs, at level 2. It remembers every foe it flees from. The nearest living one is chosen
again at every update. It decides if a door fits and if the actor must run again. All foes together
shape the path.

A load door fits when all of these hold:

- it is within 4,000 units;
- it is nearer to the NPC than to the foe, or the foe is more than 800 units from the door outdoors,
  or more than 128 indoors;
- it is unlocked, or the NPC has the key, and a path reaches it;
- the NPC's race can open doors.

The NPC goes through, so it can leave the cell. It looks for a door at the start and then every 20 s.

### The run without a door

This search is only for a flight outside a fight, and for a spectator of a fight that steps back. The
game searches the navmesh outwards from the actor. The goal is the cheapest triangle whose
centre fits both of these:

- it is at least 2,500 units outdoors, or 600 indoors, from the place where the run starts, measured
  flat;
- it lies outside the danger circle of every foe. The circle has a radius of 256 units.

The cost of one step is a sum:

- the flat length of the step;
- for each foe whose circle holds the new place: radius² × (1 − distance² / radius²);
- 1,000,000 × the cosine of the angle between the step and the direction to the middle of all foes,
  only when that cosine is above 0. The middle is the plain average of their positions at the start
  of the run.

So the actor uses every way that does not lead towards the middle of its foes first. It takes a step
towards them only when there is no other way. A step to the side costs nothing extra. With a door as
the goal, the same search runs, and 10 × the flat distance to the door is added.

When no place fits, the actor stays where it is, and the next update tries again.

The distances above are for the flight that the game starts itself. A package record with the Flee
procedure can set its own:

- "Distance to Flee" is the "too near" limit and the least distance of the goal. At 100 or less the
  usual values apply.
- The radius is the radius of the danger circle.
- The template `FleeFrom` has a radius of 200 and a distance of 0.
- The template `FleeTo` names a place to go to. Then the actor takes the [normal path
  search](../ai/navigation.md#search), which does not avoid foes.

### When it runs again

`fFleeDistanceExterior` (5,000) and `fFleeDistanceInterior` (3,000) are the "too near" limits. While
the nearest foe is nearer than this, a new run starts when the last one is nearly over. Farther away,
the actor waits. The two settings act only here, not in a fight.

Example: a foe stands 600 units north of a farmer outdoors. The farmer runs at least 2,500 units, to
the south, east, or west. The foe is then about 3,000 units away, so the farmer runs again.

It says a line of the Flee subtype to the player, at random every 10 to 20 s
(`fIdleChatterCommentTimer`, `fIdleChatterCommentTimerMax`). It says this only while it stands, not
while it runs.

A foe is forgotten when it is dead, disabled, or not detected for 30 s. When the NPC has arrived and
still remembers a foe, it stands and plays its normal idle. The flight ends after 5 s of standing
without a foe. While the player is still hostile to it, the flight goes on. Then the NPC goes on
with its normal package, and so goes back to its package place.
