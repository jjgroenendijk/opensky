---
type: Game Behaviour
title: Turning the body to a look target
description: When an actor turns its whole body toward what it looks at, when it does not, and what Actor.SetLookAt with pathing does.
tags: [engine, animation, actor, ai, dialogue]
---

# Turning the body to a look target

The [head](head-tracking.md) follows a look target by itself. The body turns too, but only once the
target is [out of the head's reach](head-tracking.md#the-reach-of-the-head). It starts to turn above
95 degrees. Then it steers until the error is 5 degrees or less, and the turn [runs
out](../ai/path-animations.md#the-normal-turn) and ends near 0. The turn itself is a [turn on the
spot](../ai/path-animations.md#turns-on-the-spot).

So the body does not follow a slowly moving target in small steps. It turns again when the target
has passed the head's reach.

## When the body does not turn

The body stays as it is when one of these is true for the actor:

- it is the player, or it has no loaded body;
- its race has `DATA` flag `0x1000` ([RACE DATA](../formats/race-data.md));
- it sits, sleeps, or uses furniture;
- it follows a path, or is in combat;
- it is paralysed, dead, restrained, unconscious, knocked down, or getting up;
- it flies without hovering;
- it has a [look with pathing](#a-look-with-pathing).

It also stays when one of these is true for the target:

- there is no target, it is the actor itself, or it is only the default target;
- the actor talks with the player, and the target is somebody else;
- the target is the player, who sneaks and is not detected.

An actor in a scene does not turn when the running action lacks the flag "Face target", unless the
actor talks with the player ([facing the listener](../dialogue/scenes.md#facing-the-listener)).

### The package of the actor

| Package | The body turns |
| --- | --- |
| Use Item At, Dialogue, Use Weapon, Activate, the In Game Dialogue package, and the package that reacts to a destroyed object | Never |
| Find, Escort, Wander | Not while the actor moves at 5 units per second or more |
| Sandbox | Not while it moves, nor at furniture or a marker |
| Travel, Patrol, Guard | Not when the package's place is a heading marker, an idle marker, or furniture. A target in [slot 5](head-tracking.md#what-an-actor-looks-at) lifts this |
| Any other | Yes |

Sleep is not in the table. The lying actor does not turn, so the package needs no rule.

### A head that turns far

A model can say that its head turns far by itself. The limit is a float on a controller for float
extra data, on the node `NPC Head [Head]` of the actor's model file. When the controller has a blend
float interpolator with a value of 90 or more, the body never turns to a look target.

No vanilla actor has this. 13 vanilla actor models have such a controller, and all of them are on
the nodes for weapons, shields, and magic.

## A look with pathing

`Actor.SetLookAt` has a second argument for pathing. With it, the call turns the body and not the
head:

1. The target must exist, and the actor needs AI data. Else the script log gets an error.
2. The body turns to the place where the target is now, when that is more than 5 degrees off.
3. The actor stores the target.
4. While the actor is at the High [level](../ai/ai-process-levels.md), each AI update asks for the
   turn again, toward the target's new place. So the body follows a target that moves.

The actor does not walk to the target, and it needs no package. The head does not use this target.
It follows the [six slots](head-tracking.md#what-an-actor-looks-at) as usual.

The body does not turn while the actor is seated, paralysed, dead, knocked down, restrained,
unconscious, or flying without hovering.

### How it ends

The stored target goes with `Actor.ClearLookAt`, with the console command that stops a look, when
the target is deleted, or when the actor leaves the High level. A new package most likely does not
clear it. A save keeps it.

### Other turns at the same time

An actor stores only one turn target, and the last writer wins. While a look with pathing is stored,
the look targets and packages of a High actor cannot turn its body. A fight cannot either:

```mermaid
sequenceDiagram
    participant A as High AI update
    participant T as Stored turn target
    participant M as Movement step
    participant C as Combat step
    A->>T: the look-at target
    M->>T: reads it and turns the body
    C->>T: the enemy
    Note over A,C: next frame
    A->>T: the look-at target again
    M->>T: reads it, so the enemy is never used
```

The start of a fight does not clear the look. So the fighter keeps its body on the look-at target,
and only its head follows the enemy, by slot 3. The turn toward the enemy works again once the look
has ended.
