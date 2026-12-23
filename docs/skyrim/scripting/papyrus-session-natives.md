---
type: Game Behaviour
title: Papyrus session natives and engine events
description: How KnockAreaEffect staggers actors in a radius, when Game.IsPlayerSungazing is true,
  where TakeScreenshot writes, and the event order of a scripted equip.
tags: [engine, papyrus, session, events]
---

# Papyrus session natives and engine events

## TakeScreenshot

`Debug.TakeScreenshot(asFilename)` writes the file `asFilename` + `.bmp` in the game folder. The
content is a TGA image, whatever the name says. A file with that name is overwritten. An empty name
writes nothing. Example: `TakeScreenshot("inn")` writes `inn.bmp`, and a second call replaces it.

## IncrementStat

`Game.IncrementStat(asStatName, aiModAmount)` changes a [stat](../progression/statistics.md). It
never sends `OnTrackedStatsEvent` ([tracked stats](papyrus-registrations.md#tracked-stats)). An
unknown name is an error. For the name X the script log says: Misc stat "X" is not a stat.

## Events of a scripted equip

An item that a scripted equip pushes out of its slot gets its unequip events, all before the equip
events of the new item:

1. for each item pushed out: `OnObjectUnequipped` on the actor, then `OnUnequipped` on the item;
2. `OnObjectEquipped` on the actor, then `OnEquipped` on the new item.

Example: an actor wears a fur helmet, and a script equips an iron helmet. The order is
`OnObjectUnequipped(fur)`, `OnUnequipped` on the fur helmet, `OnObjectEquipped(iron)`, `OnEquipped`
on the iron helmet.

`SetOutfit` first removes every copy that the old outfit made, each with its unequip events and
`OnItemRemoved`. Then it makes the new pieces, with no `OnItemAdded`, and equips them one by one.
The [outfit rules](../items/inventory-state.md#outfits) give the details.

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
    dying, unconscious, paralysed, restrained, or knocked down is skipped. A reanimated actor counts
    as living, and an actor that is getting up is hit. A stagger that already runs goes on
    unchanged. The mark of a stagger ends with its animation, or after 3 s.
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
