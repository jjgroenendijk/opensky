---
type: Subsystem
title: Perception and detection
description: How OpenSky evaluates an observer and a target - view cone, line of sight, gait noise, the level that builds into unaware, suspicious, and detected.
tags: [engine, ai, perception, detection, stealth, sneak]
---

# Perception and detection

The game's rules, with their sources, are on [the Skyrim page](../../skyrim/ai/detection.md).

This page covers what one observer makes of one target in OpenSky, and how the value builds up into
a state.

## One evaluation

Perception runs on the same 1/60 s fixed step as combat and actor values, and stops when the
world is paused. One evaluation of an observer and a target:

1. Distance, feet to feet. A seated player's feet are where the vehicle seat holds them.
2. View cone: a wedge of `viewConeHalfAngleDegrees` on each side of the observer's facing. It is
   flat in XY, because no actor tilts its head here.
3. Line of sight: one ray from the observer's eye to the target's eye, against fixed collision.
   Actors do not block it. A guard behind another guard can still see the player. Interaction
   targeting makes the same choice.
4. The detection value, from the three above plus the target's gait and crouch.
5. The pair's level goes up or down, and the level gives a state.

The ray uses the exact ray test, not the swept shape a projectile uses, because a sight line has
no thickness. A pair beyond the range of both senses is skipped before the ray, because the
attenuation would make everything zero anyway.

Observers are actors something already simulates: hostile to the player, engaged by the combat
behavior, or running a package. Every observer tracks the player. An observer also tracks each NPC
it attacks on sight, within 4096 units, as the combat loop finds them once a second
([NPC foes](../combat/loop.md#npc-foes)). Past the cap of 64 pairs, the player's pairs come first.
An NPC target is seen standing still, so it makes no movement noise.

The view cone is 190 degrees wide: 95 degrees on each side of the facing.

### Light level

OpenSky samples the stored light value itself. It is sampled at half the target's eye height
from the light the scene pass shades it with: the ambient colour, the sun (or the cell's
directional light indoors), and the 8 nearest point lights with the shader's
`(1 - d / r) ^ falloff`. The Rec. 709 luminance of that sum, divided by `fullLightLuminance`,
times 100, is the value. The game also scales one linear light unit as level 100; the Rec. 709
weighting, the 8-light cap and the falloff shape are OpenSky's. There is no shadow test and no
facing term. So a target in the shade of a wall at noon still counts as lit.

### Gait multipliers

| Gait | Multiplier | Source |
| --- | --- | --- |
| Standing still | 0 | Vanilla rule |
| Sneak | `sneakMovementMult` = 0.75 | OpenSky |
| Walk, swim | 1 | Vanilla base |
| Run | `fSneakRunningMult` = 2 | `Skyrim.esm` |
| Sprint | `sprintMovementMult` = 3 | OpenSky |

Sneak and sprint use OpenSky multipliers. Swimming uses the walking value.

### Noise radius

The noise radius is how far a target at one gait can be heard, in world units. It is the
distance where the sound and the observer's skill exactly cancel `fSneakBaseValue` and the
sneaker's skill. The evaluation does
not use it. Zero is a
real answer: a target too quiet to notice even up close has no radius.

Where each constant and each input comes from is on the
[detection constants](detection-constants.md) page.

## Level and state

OpenSky's awareness level is its own model; the game recomputes an integer detection value and
uses the combat group's stealth pool ([detection](../../skyrim/ai/detection.md#detection-state)).
UESP describes detection as "an entire system of Stealth Points, like hit points but for
stealth". The visible behavior depends on that: the eye opens slowly, and a guard looks over and
goes back to work. A yes or no answer per frame would flicker at every doorway. So each pair has
a level from 0 to 100:

- A positive detection value adds `min(1, value / fullDetectionValue) * gainPerSecond` per
  second, and stores the target's position as the place to investigate.
- A value of zero or less removes `decayPerSecond` per second. At zero the stored position is
  forgotten, so an old position is never visited.

| Level | State |
| --- | --- |
| Below `suspiciousLevel` | Unaware |
| From `suspiciousLevel` | Suspicious |
| At `detectedLevel` | Detected |

`GetDetected` is true only in the detected state. A suspicious observer has detected nothing. It
has a place to look.

With these values, a target at full signal is detected in 1 second. A target that disappears
from a full level drops below suspicious at 3.75 seconds and is forgotten at 5 seconds.

## Stealth points

In OpenSky the hold starts when an aggressive observer hears the target's
[sound event](detection-events.md#in-opensky). The event also puts that observer in
its Alert state: an unaware observer becomes suspicious of the target, and the place of the
event is the place it searches.

The pool sets the pair's state, which combat reads. Crime witnesses read the level's own state,
because the wiki says the pool is for aggression, not for seeing a theft.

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
