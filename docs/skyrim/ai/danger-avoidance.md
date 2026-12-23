---
type: Game Behaviour
title: Danger avoidance
description: What the game counts as a danger to an actor - explosions, projectiles, and exploding objects - how a fighter scores and dodges them, and how onlookers keep their distance.
tags: [game, ai, combat, explosions, projectiles]
---

# Danger avoidance

The game keeps one list of threats. A threat is something that may hit or explode near an actor
soon. A fighter checks the list and may sidestep. A civilian who watches a fight keeps a distance
from it.

All values below are the ones that apply in play. Where `Skyrim.esm` overrides the program's
built-in default, the page gives the plugin value.

## What counts as a threat

| Source | It is a threat when |
| --- | --- |
| A launched projectile, also a plain arrow | Its damage is above 0. The damage is the sum of the projectile, the explosion, and the health damage of the spell |
| A destructible object, such as a barrel or a trap | One of its destruction stages explodes with a radius of at least 100 and damage of at least 25 |

When a dangerous destructible object takes damage:

```mermaid
flowchart TD
    H[Destructible object takes damage] --> A{Next explosive stage comes<br/>from timed self-damage within 5 s?}
    A -- yes --> R1[Add a threat until that time]
    A -- no --> B{Health left before<br/>that stage below 30?}
    B -- yes --> R2[Add a threat for 3 s]
    B -- no --> R3[Remove its threat]
```

Nobody uses the threat of an object that stands still. Only two things read the list: the dodge
below, which needs a threat that moves, and one voice line about a threat. So nobody dodges a
resting barrel that is about to explode, a rune, or a mine. A player sees nothing until it explodes.
A barrel that flies or rolls does count.

These dangers are not threats, and no rule was found that makes them areas to avoid on a path:

| Danger | Threat | Avoid area |
| --- | --- | --- |
| Flame or frost trap | No | Most likely only when its data holds an avoid box |
| Oil fire, a wall spell on the ground, a cloak | No | No |
| A flying projectile | Yes | No |

A path avoids three things: other actors, spots where actors got stuck, and boxes on the collision
layer `L_AVOIDBOX`.

## When a threat counts for an actor

- The threat moves toward the actor.
- It lies within 60 degrees to each side of the actor's facing.
- The space it sweeps touches the actor.
- It is not the actor's own projectile. An ally's arrow counts.

| Threat | Space it sweeps |
| --- | --- |
| Projectile | A ball of its collision radius + 16 units, moved by its velocity over the time |
| Cone projectile | The same, wider with the distance by the cone angle |
| Beam, flame | A capsule or a cone along its aim, as long as its range |
| Object about to explode | A ball of the explosion radius + 16 units |

The actor counts as a capsule, with half its larger side size as the radius and its height. The
capsule moves with the actor's real velocity. A beam or a flame uses the velocity of the shooter, so
it mostly does not count while the shooter stands.

## Dodging

The combat behaviour has a step for a dodge. Each actor in combat keeps a list of the threats that
will hit it within the next 1 s.

```mermaid
stateDiagram-v2
    [*] --> Watching
    Watching --> Watching: list made again every 0.25 s, or after 0.125 s with a new threat
    Watching --> Rolling: a new threat enters the list
    Rolling --> Watching: the roll fails
    Rolling --> Standing: it moves, and standing still for 2 s is safe
    Rolling --> Sidestep: otherwise
    Standing --> Watching: up to 1 s, then the old path goes on
    Sidestep --> Watching: the path ends, or a stagger
```

There is no limit of a score: any damage above 0 is enough. The chance is `fCombatDodgeChanceMin`
(0) + (`fCombatDodgeChanceMax` (1) − the minimum) × the style's Avoid Threat Chance (`CSTY`), so it
is the style's own value. Most vanilla styles have 0.2. It is rolled once for each new threat, not
for each sample.

1. When the actor moves, the game checks what standing still for 2 s
   (`fCombatDodgeAnticipateThreatTime`) would bring. When nothing would hit, the actor brakes and
   stands for up to 1 s, and then goes on with its old path.
2. Otherwise it goes on only when the hit is not too near already: `fCombatDodgeReactionTime` (0.15
   s) for a standing actor and `fCombatDodgeMovingReactionTime` (0.25 s) for a moving one.
3. It takes the first threat in the list and leaves to the side of its line of travel on which it
   already stands. The side is random when it is within half of its half width from the line.
4. The length of the step is the threat's radius, less the actor's offset from the line on its own
   side or plus it on the other side, plus the actor's full side-to-side width, plus
   `fCombatDodgeBufferDistance` (64 units).
5. The preferred side is tried first, then the other. The whole straight line must be free. The path
   has no bends.
6. A side is also rejected when the score along the move, with time = distance / the actor's move
   speed, is at least `fCombatDodgeAcceptableThreatScoreMult` (0.5) times the score of the first
   check, or when the move and the standing after it collect any score within 2 seconds. A score is
   the sum of the counted threats' damage divided by the actor's present `Health`.

The dodge looks like a sideways run, not a sprint, with the body turned to the threat and ordinary
movement animations. It uses 10 times the race's own acceleration and deceleration
(`fCombatDodgeAccelerationMult`, `fCombatDodgeDecelerationMult`). It replaces only the movement: an
attack, a block, a draw, and a cast go on.

Every actor in combat can dodge: a mage, an animal, a follower, or one that flees. It must be on
foot and not staggered, and its movement type must have speeds to the left and the right. An animal
without them cannot dodge. Nobody dodges outside combat. An NPC on a horse gets off when a fight
starts ([combat movement](../combat/movement.md)).

`fCombatAvoidThreatsChance` is never read. Several other threat settings, such
as the time to avoid a rune, are never read either.

## Onlookers

A civilian who sees a fight remembers the threat source for 5 seconds, and keeps away from it by a
radius set by the source's weapon. A higher level replaces a lower one, never the reverse.

| Source weapon | Radius | Level |
| --- | --- | --- |
| Melee | 512 | 1 |
| Ranged | 256 | 2 |
| Explosive | 512 | 3 |
| Mine | 256 | 3 |
| None | unchanged | unchanged |

What the onlooker then does is in
[random conversations](../dialogue/random-conversations.md#what-a-watcher-does): it head-tracks the
fight, says the ObserveCombat line, and steps away.
