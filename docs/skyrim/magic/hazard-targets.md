---
type: Game Behaviour
title: Hazard targets
description: When a hazard tests for actors, how it measures the distance, and which actors a hazard with a creator leaves out.
---

# Hazard targets

A hazard gives its spell to the actors near it, again and again. The rules here hold for a placed
`PHZD` and for a hazard that a launch or an explosion made. The fields are on
[hazard records](../formats/hazards.md).

```mermaid
flowchart TD
    A[The model is loaded and set up<br/>the clock starts at 0] --> B{Clock reached the<br/>target interval?}
    B -- no --> B
    B -- yes --> C[The clock goes back to 0]
    C --> D[Test each actor in high process,<br/>and always the player]
    D --> E{Inside the radius?}
    E -- no --> B
    E -- yes --> F{Does the hazard have a creator?}
    F -- no --> H[The actor gets the spell]
    F -- yes --> G{Is the actor hostile<br/>to the creator?}
    G -- yes --> H
    G -- no --> B
    H --> B
```

## When it tests

- There is one clock for the whole hazard, not one for each actor. An actor that walks in waits for
  the next test.
- The first test comes one full interval after the set-up. The time above the interval is lost.
- It tests only while its cell is attached, and no longer once its end has begun.
- An actor on which the hazard's spell still runs is skipped. A spell with duration 0 never runs on,
  so such a hazard hits at every test.

## Who is in reach

- The distance is the 3D distance from the hazard to the actor's own position, at its feet. It must
  be at most the record's radius times 22.
- Nothing else is tested. A wall or a floor between the two does not protect.
- With flag `0x01` only the player is tested.

## Whom it leaves out

A hazard without a creator hurts everybody in reach. A placed hazard has none, and neither has one
that an explosion made. A hazard of a spell belongs to its caster:

- The creator is never hurt.
- Any other actor is hurt only when it is hostile to the creator. The question is asked from the
  side of the actor. The first of these that fits makes it hostile:
  1. The actor's combat group has the creator on its target list.
  2. The creator's combat group has the actor on its list. This does not count when the creator
     ignores combat, and not for an ally or a friend, unless the creator is Frenzied.
  3. The actor's own [Aggression](../ai/hostility.md#aggression-draws-the-weapon) makes it hostile.
- The player has no special rule. The player's Aggression is 0, so the hazard of an NPC hurts the
  player only while the two fight.
- Nothing here asks whether an actor is essential or protected.

Example: at Helgen, Alduin breathes fire through the hole in the tower. His Aggression is 0, and no
faction makes him and the player enemies. The fires he leaves on the stairs reach the player, who
does not fight him, and do no harm.

## What the spell still checks

The creator casts the spell, and it goes through the checks of
[every hostile effect](spell-delivery.md#who-may-be-harmed). They are made again at every interval,
because each interval gives the spell anew.

`FireDragonHazard` has an interval of 0.3 s, and its spell takes 3 `Health` at once. So an actor
loses about 10 in each second for each hazard it stands in, before resistance and difficulty.
