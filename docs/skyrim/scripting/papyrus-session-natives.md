---
type: Game Behaviour
title: Papyrus session natives and engine events
description: How KnockAreaEffect staggers actors in a radius and when Game.IsPlayerSungazing is true.
tags: [engine, papyrus, session, events]
---

# Papyrus session natives and engine events

## KnockAreaEffect

- `KnockAreaEffect(afMagnitude, afRadius)` staggers the actors in the radius. It makes no
  ragdoll, no knockdown, and no push; the stagger clip's own motion is all the movement.
  - It checks every loaded actor at full AI detail, and the player. It skips the reference that
    calls it. The distance d is the 3D distance from the reference; an actor on the edge counts.
  - Strength = afMagnitude × (1 − d² / r²), with r = `afRadius`. At 0.0001 or less the actor is
    skipped. The target's "Mod Incoming Stagger" perk entry point scales it, then it is clamped to
    at most 1, and 0 or less does nothing.
  - The actor then starts the normal stagger ([starting a
    stagger](../combat/hit-reactions.md#starting-a-stagger)), with `staggerDirection` 0, as if hit
    from the front. The "No Knockdowns" race flag is not read. An actor already staggered, dead,
    unconscious, restrained, or knocked down is skipped.
  - Example: Helgen's tower wall calls it with magnitude 1 and r = 1.5 × the wall's length. An
    actor at half of r staggers with 0.75, an actor at 90 % of r with 0.19.

## The sun

`Game.GetSunPositionX`, `Y`, and `Z` give the point 100,000 units from the player's eye toward
the sun. They return 0 in an interior and at night, when the wiki says the sun is not up.
`Game.IsPlayerSungazing` is true when, on a player update, all of these hold:

- the sky is the full outdoor sky, so never in an interior;
- the game hour is from the climate's sunrise begin to its sunset end, both included;
- the sun's visibility is at its full 1.0. It fades toward (1 - occlusion)² of the sun disc, so
  a partly hidden sun, or one still fading in, does not count. The weather is not tested itself;
- the cosine of the angle between the character's facing (heading and pitch, not the camera)
  and the sun direction is above 0.98480803: a half-angle of 10 degrees. An INI setting holds
  the threshold, and the install's INI files do not change it. View mode and zoom play no part.

The flag turns true on the first such update. After 0.5 s of gazing without a break (another INI
value), the modifier of `Game.SetSunGazeImageSpaceModifier` is applied once, at strength 1.0.
Failing any condition clears the flag and the timer. `OnPlayerBowShot` reports the flag as it is
when the arrow is released. Example: at noon outdoors with a clear sun, aiming 8 degrees off it
gazes (cos 8° = 0.9903), and 11 degrees off does not (0.9816).
