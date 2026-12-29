---
type: Subsystem
title: Perception and detection
description: How OpenSky checks an observer and a target - view cone, line of sight, movement noise, the detection value, and the state that combat reads.
tags: [engine, ai, perception, detection, stealth, sneak]
---

# Perception and detection

The game's rules, with their sources, are on [the Skyrim page](../../skyrim/ai/detection.md).

This page covers what one observer makes of one target in OpenSky, and what the rest of the engine
reads of it.

## One evaluation

Perception runs on the same 1/60 s fixed step as combat and actor values, and stops when the
world is paused. One evaluation of an observer and a target:

1. Distance, feet to feet. A seated player's feet are where the vehicle seat holds them.
2. View cone: a wedge of `viewConeHalfAngleDegrees` on each side of the observer's facing. It is
   flat in XY, because no actor tilts its head here.
3. Line of sight: one ray from the observer's eye to the target's eye, against fixed collision.
   Actors do not block it. A guard behind another guard can still see the player. Interaction
   targeting makes the same choice.
4. The detection value, from the three above plus the target's movement and crouch. It replaces the
   value of the last check.
5. Without a value above 0, the target's [sound event](detection-events.md#in-opensky) and its
   projectiles. One that the observer notices sets the value to 0.

The ray uses the exact ray test, not the swept shape a projectile uses, because a sight line has
no thickness. A pair beyond the range of both senses is skipped before the ray, because the
attenuation would make everything zero anyway.

Observers are actors something already simulates: hostile to the player, engaged by the combat
behavior, or running a package. Every such observer checks the player. It also checks the actors that
its rules ask about: the foes it attacks on sight ([NPC foes](../combat/loop.md#npc-foes)), the
targets of its [combat group](../combat/groups.md), and a killing or an attack it may witness. The
player is an observer too, for the targets of the player's own group. An NPC target is seen standing
still, so it makes no movement noise. How often a pair is checked, its range, and the limit on pairs
are on [Detection schedule](detection-schedule.md).

The view cone is 190 degrees wide: 95 degrees on each side of the facing, its edge left out.

### Light level

The level follows the game's [rules](../../skyrim/ai/detection.md#light-level). It is sampled at the
target's middle [body point](../../skyrim/ai/body-points.md) from the light of the loaded scene: the
ambient colour, the sun (or the cell's directional light indoors), and every active point light. The
player's sample is kept for 0.5 seconds and any other actor's for 2 seconds, on the renderer's
clock. There is no shadow test, so a target in the shade of a wall at noon still counts as lit.
Without a renderer every actor has level 100.

### Body points

A bone counts while the scene has a pose for the actor. The player's bones come from the
third-person body, in the first-person view too. An actor with neither a skeleton box nor object
bounds is 128 units high.

### Movement

The player's movement comes from its present horizontal speed, sneaking or not. It stands still
below 5 units a second. It runs from 82.5% of the way between the walk and run speeds of its
movement type, the same share that [combat](../combat/loop.md) uses. An NPC target is seen standing
still.

### Noise radius

The noise radius is how far a target at one gait can be heard, in world units. It is the
distance where the sound and the observer's skill exactly cancel `fSneakBaseValue` and the
sneaker's skill. The evaluation does
not use it. Zero is a
real answer: a target too quiet to notice even up close has no radius.

Where each constant and each input comes from is on the
[detection constants](detection-constants.md) page.

## Value and state

A pair keeps the whole-number value of its last check. A pair that no check judged yet has -1000.
`GetDetected`, crime witnesses, guards, and door owners read the value alone: above 0 the target is
detected. The value changes only at a check, which the [schedule](detection-schedule.md) times.

A pair also keeps the place of the last value of 0 or more, as the place to search, and the time
since then. Both are dropped after 30 seconds, when the game's record expires.

An observer that is told of its target, such as the victim of a caught pickpocket, gets the value
100 with a line of sight. The value then stays for 1 second, the time between two checks of the
game.

Combat reads a state:

| State | Aggressive observer | Any other observer |
| --- | --- | --- |
| Unaware | A value below 0, and the target is not kept | A value below 0 |
| Suspicious | A value of 0, or a value above 0 while the stealth points last | A value of 0 |
| Detected | A sighting that counts, or a [kept target](#keeping-a-combat-target) | A value above 0 |

## Stealth points

In OpenSky the hold starts when an aggressive observer hears the target's
[sound event](detection-events.md#in-opensky). The event also puts that observer in
its Alert state: its value becomes 0 for as long as the event lasts, and the place of the event is
the place it searches.

The pool decides the pair's state, which combat reads. Crime witnesses read the value, because the
wiki says the pool is for aggression, not for seeing a theft.

## Keeping a combat target

OpenSky keeps one pool and one record per target, shared by every hostile observer, and one state
per pair ([stealth points](../../skyrim/ai/detection.md#stealth-points)). The record follows the
rules above: the 768-unit limit, the four lost rules, the caps at 50 and 75, and both removal times.
A fighter searches for 30 s and then gives up; the 60 s rule only delays the removal of the record.

## Sneak training

The rule is on [the Skyrim page](../../skyrim/ai/detection.md#sneak-training). Its counted actors are
the tracked observers that the stealth meter does not leave out. OpenSky keeps one pool of
[stealth points](#stealth-points) per target, so in combat that pool gives the target value of the
sneak eye. The eye moves once per frame, and closing fully gives the 2.5 uses in that frame.

## Who runs detection

When the game checks a pair, and the limits OpenSky puts on the pass, are on the
[detection schedule](detection-schedule.md) page.

## Checking it

`openskycli gmst detection` prints every setting with its source, and
`openskycli gmst list <s>` prints any group of game settings ([CLI](../tools/cli.md)).

Arrows and aimed spells of an NPC use the [aim
point](../../skyrim/ai/body-points.md#the-aim-point-of-an-npc) of its target. A target without body
points is aimed at in the middle of its capsule.
