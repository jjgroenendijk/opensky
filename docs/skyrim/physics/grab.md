---
type: Game Behaviour
title: Grab
description: How the player grabs, holds, and drops a loose object or a body in the game - what can be
  grabbed, the hold spring and its force, and what makes the game let go.
tags: [engine, physics, havok, player, input]
---

# Grab

The player can hold a loose object or a dead body in front of the camera, carry it, and let go.
A spring pulls the object toward a point ahead of the eye.

Telekinesis and the Grab Actor effect use the same spring with [their own values](#magic-holds).

All values below are the ones that apply in play. Where `Skyrim.esm` overrides the program's
built-in default, the page gives the plugin value.

## Starting a grab

The player holds Activate on the crosshair reference for at least 0.2 seconds while holding
nothing. Then:

- The object needs 3D with a collision body, and must not be held already.
- The physics mass of the first body of its model must be 100 kg or less. That is the body on the
  root node, else the first one going down the node tree.
- The spring holds the body that the crosshair hit. Without one, it holds the heaviest body.
- A living actor can be grabbed only when the "grab the living" control option is on, which it
  is not by default, or through the grab-actor effect. Otherwise the actor must be dead or dying.
- Telekinesis holds no actor, living or dead. Its target needs a body on the clutter or weapon layer
  that is not fixed or keyframed, and its base must not be a container.
- The hand holds an actor by the body that was hit, the grab-actor effect by the body of
  [one skeleton node](#magic-holds). The hand never makes a living actor limp: its animation still
  drives its bodies, so the spring most likely cannot carry it. Grab Actor makes it limp first.
- A non-actor body that is keyframed or fixed is let go at once.

The grab most likely reaches as far as the crosshair activation pick.

## Holding

- The hold distance is the distance from the player's eye to the grabbed point, at the moment of
  the grab. It is never less than the player's collision radius + 5.
- Each frame the target point = the eye position + the look direction × the hold distance. So
  when the player turns, the object swings around the player at the same distance.
- A ray toward the target point shortens it for that frame when something is in the way.

The spring:

| Term | Value |
| --- | --- |
| Damping | 0.5 |
| Elasticity | 0.2 × e |
| Object damping | 0.75 |
| Maximum force | 100 × s |

s and e are the force scale and the elasticity scale:

```mermaid
flowchart TD
    A[Grabbed object] --> B{An actor?}
    B -- yes --> C[m = total physics mass of every body,<br/>clamped to 0 to 150]
    C --> D["s = 0.2 + 0.8 × (150 − m) / 150, e = 1"]
    D --> E{Constraints of the grabbed body:<br/>none, or contact only?}
    E -- yes --> F[s = s × 0.2, e = 0.1]
    E -- no, a joint --> G[Keep s and e]
    B -- no --> H{Collision layer 14, TRAP?}
    H -- yes --> I[s = 0.5, e = 0.1]
    H -- no --> J[s = 1, e = 1]
```

Example: a body of total mass 90 gives s = 0.2 + 0.8 × 60 / 150 = 0.52. With a ragdoll joint on the
grabbed body, the maximum force is 52.

## Letting go

```mermaid
stateDiagram-v2
    [*] --> Empty
    Empty --> Holding: Activate held 0.2 s on a grabbable object
    Holding --> Empty: Activate pressed and released again
    Holding --> Empty: target point more than 96 from the held point
    Holding --> Empty: more than 10 away, and the heaviest touching body is over 4 × the held body's mass
    Holding --> Empty: object, its 3D, or its physics world gone
    Holding --> Empty: player state reset, such as a load
```

The held body is the one on the spring, not the whole object or ragdoll. A body touches when the
held body has a contact with it. A fixed body counts with mass 0, so it never causes a let-go. The
limit of 96 is for the hand only, not for the magic effects. The hold also ends when the held body
is the one that carries the player.

Releasing the Activate key that started the grab keeps the object held. On letting go, the spring
is removed and the object keeps its speed. Grab has no throw. It was not found whether opening a
menu lets go.

## Magic holds

| Held thing | Damping | Elasticity | Object damping | Maximum force |
| --- | --- | --- | --- | --- |
| Any other object | 0.5 | 0.075 | 0.95 | 1,000 |
| An object whose model has the "complex" bit (value 8) in its `BSXFlags`, and every actor | 0.9 | 0.1 | 0.7 | 1,000 |

The maximum force is multiplied by the mass of the body, so a heavy and a light body follow equally
well. The scales s and e of the hand are not used.

Telekinesis holds its object on the aim ray from the eye:

- The first distance is that of the object itself: its position at the pick, projected on the ray.
- The point lies 30 units further along the ray. So an object that is fully pulled in, at the least
  distance of 64, hangs 94 units from the eye.
- Each frame a ray goes from the eye along the aim, as long as the distance without the 30. When it
  hits something, the distance to the hit becomes the new distance. So the point can lie 30 units
  behind a wall, and the spring presses the object against it.
- The ray ignores the player and the first held object only. Another object of a dual cast shortens
  the distance for all.
- The shorter distance stays: the object does not move out again once the wall is gone, as it does
  in the hand.

One frame of the pull runs in this order: the speed grows, the distance shrinks by the new speed
times the frame time, a distance below 64 becomes 64 and completes the pull, the ray is tested, and
the point is placed. The ray may leave a distance below 64. The next frame puts it back to 64, which
also completes the pull. A distance that the ray shortened to 64 or more does not complete it.

A dual cast can hold up to 4 objects. The first is the normal pick. The others are the ones that
overlap a sphere of about 17.5 units around the centre of the first body, in no fixed order, and
each must be one Telekinesis can hold. All are pulled to the same point, each by its own spring.

Grab Actor takes an actor on the aim ray within 750 units:

- It knocks the actor down with a force of 0. The actor falls limp, is not pushed, and stays a
  ragdoll while it is held.
- The point is the eye plus `fMagicGrabActorMinDistance` (120) along the aim, at once and with no
  pull. The caster's `GrabActorOffset` is then added straight up. The 30 units are not added.
- It holds the body of the node `NPC Spine2 [Spn2]`. When the skeleton has no such node, the root is
  used, and when that has no body, the heaviest body of the actor. With no body at all the hold
  fails.
- The conditions of the `MGEF` are tested on the caster at each landing. They are tested once more
  on the actor that was found, when the effect starts, with the caster as the target of the
  condition. When they fail, the effect ends, and no other actor is tried.
- During the hold the two feet, `NPC L Foot [Lft ]` and `NPC R Foot [Rft ]`, have twice the normal
  gravity, and every other body has none. So the actor hangs upright from the chest. At the end all
  of them get normal gravity again.

The ray takes the first thing it hits, so it can find the horse and not the rider. No state of the
actor protects it, but the result differs:

| Actor | Result |
| --- | --- |
| Dead | Is taken |
| Rider, or an actor in furniture | Leaves the mount or the furniture at once, with no clip, and falls limp |
| Race with the No Knockdowns flag, race with the Immobile flag, or a restrained actor | Is held, but does not fall limp |

A hold that is lost, or a pick that finds nothing, ends the effect, but not the spell. While the
caster keeps casting, the next [renewal](../magic/spell-delivery.md) makes a new effect within 0.25
s, and it picks again along the aim of that moment. An effect that a renewal makes first lets go of
whatever the player holds.

The start of a cast of either spell is refused while the player holds anything: an object in the
hand, a Telekinesis object, or an actor. The cast stops, its fail sound plays, and the player reads
`sMagicTelekinesisNoRecast`. The game shows the same notice again only when 5 s have passed since it
was last shown. A renewal is never refused for this.

Only the player can cast these two spells. The cast of any other actor fails with the fail sound.

## The end of a magic hold

The game does not know why the spell ended. A release, no magicka, a stagger, and sheathing all give
the same result.

Telekinesis first pulls the object in. It starts at 50 units/s and gains 400 units/s each second, up
to 1,000, until the object is `fMagicTelekinesisDistanceMin` (64) units away. Then a charge grows
by 10 each second, up to 30.

| The effect ends | Result |
| --- | --- |
| After the pull is complete | Each object is thrown along the aim at 1,000 + charge units/s, with the throw sound. A dual cast doubles the speed |
| Before that | Its speed becomes 0, and it drops |
| Because the hold is lost | No throw, and all objects drop |

Only the first object of a dual cast can lose the hold. It does so when one of these is true:

- The object or its body is gone.
- It is more than 10 units off its place and touches a body of over 4 times its mass.
- The player stands on it.

When another object is gone, only that one is no longer moved, and the effect goes on.

Grab Actor throws the held actor at every end. It is [knocked down](ragdoll.md#knockdown) and pushed
away from the caster's position with `fMagicGrabActorThrowForce` (15). An actor of a No Knockdowns
race gets a stagger of full size instead. A dead actor, a restrained one, and one of an Immobile
race get nothing.

The throw then counts as an attack, unless the actor is dead or a ghost, or the player's right-hand
weapon has the Non-hostile flag:

1. A Calm effect on the actor ends.
2. A friend, an ally, or a teammate of the player bears it within the
   [limits of a friendly hit](../ai/hostility.md#friendly-fire). It may say a line, and nothing
   more happens.
3. An animal with an owner is a crime against that owner. Any other actor is an assault, when it
   does not yet fight the player and is not hostile to them. The normal [crime](../crime/bounty.md)
   rules follow.
4. An actor in furniture stands up.
5. The actor starts combat with the player. One already in combat makes the player known to its
   group.

The actor gets no `OnHit` event, and the throw makes no detection event.

Both Telekinesis sounds are default objects. They play on the player, not on the object, and once:

| Sound | When |
| --- | --- |
| `TKGS`, grab | An effect starts and its pick found something. A dual cast plays one for all its objects, and a new pick after a lost hold plays it again |
| `TKTS`, throw | The end of the effect, once for each object that is thrown. A dropped object plays nothing |

Grab Actor plays neither. The script of its vanilla effect plays
`MAGAlterationTelekinesisVampireThrow` on the caster when the effect ends, also when nobody was
held.

## Running

The player cannot run while the physics masses of all bodies of the held thing add up to more than
75 kg. This holds for a held actor too. Example: an object of three jointed bodies of 30 kg can be
grabbed, because its first body has 30 kg. The sum is 90 kg, so the player can only walk with it.
