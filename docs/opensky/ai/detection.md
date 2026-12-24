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
behavior, or running a package. Every observer tracks the player. An observer also tracks each NPC
it attacks on sight, within 4096 units, as the combat loop finds them once a second
([NPC foes](../combat/loop.md#npc-foes)). Past the cap of 64 pairs, the player's pairs come first.
An NPC target is seen standing still, so it makes no movement noise.

The view cone is 190 degrees wide: 95 degrees on each side of the facing, its edge left out.

### Light level

OpenSky samples the stored light value itself. It is sampled at half the target's eye height
from the light the scene pass shades it with: the ambient colour, the sun (or the cell's
directional light indoors), and the 8 nearest point lights with the shader's
`(1 - d / r) ^ falloff`. The Rec. 709 luminance of that sum, divided by `fullLightLuminance`,
times 100, is the value. The game also scales one linear light unit as level 100; the Rec. 709
weighting, the 8-light cap and the falloff shape are OpenSky's. There is no shadow test and no
facing term. So a target in the shade of a wall at noon still counts as lit.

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
detected. OpenSky checks a tracked pair several times a second, so the value follows a target
faster than the game's check once a second does.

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

Each frame, the target earns the skill uses (`fSkillUsageSneakPerSecond`, 0.625 per second) when an
observer within 960 units tracks it and no observer has detected it. These are the uses the Skyrim
page gives. 960 units is OpenSky's reading of 45 feet.

## Who runs detection

When the game checks a pair, and the limits OpenSky puts on the pass, are on the
[detection schedule](detection-schedule.md) page.

## Checking it

`openskycli gmst detection` prints every setting with its source, and
`openskycli gmst list <s>` prints any group of game settings ([CLI](../tools/cli.md)).

OpenSky samples light at half the player's eye height. A spell aims at the middle of its
target's capsule ([body points](../../skyrim/ai/detection.md#body-points)).
