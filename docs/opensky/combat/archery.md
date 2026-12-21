---
type: Subsystem
title: Archery
description: "How OpenSky runs a bow shot: the events it raises, the shot state machine, damage multipliers, stuck arrows, input, bow zoom, and NPC archers."
tags: [engine, combat, archery, behavior-graph, weapons]
---

# Archery

The game's rules are on [the Skyrim page](../../skyrim/combat/archery.md).

This page covers a bow shot, from the held mouse button to the arrow standing in a wall. It shares
the attack button, the graph event queue, and the impact chain with
[melee combat](melee.md). The arrow's flight is on the
[projectiles](projectiles.md) page.

## The graph decides

The engine raises `bowAttackStart` when the attack button goes down and `attackRelease` when it
comes up. `openskycli hkx meshes\actors\character\behaviors\0_master.hkx --set iRightHandType=7
--raise weapEquip --raise idle --raise bowAttackStart` shows the draw.

The engine does not decide that a draw began, how long it takes to reach full, or which frame the
arrow leaves the string. This matters even more than in melee: a release from a clock
would create an arrow when the bow is not there.

The graph names are on the Skyrim page. Each is declared by the third-person `0_master.hkx` that
OpenSky attaches.

OpenSky's player archery writes no graph variable. A sheathe or a stagger in
mid-draw sends no event either; OpenSky resets its own shot state and the graph leaves the draw
by itself. Archery writes no `iState_NPCBow*` value; the
[actor state graph](../animation/actor-state-graph.md) page says how `iState` reports a drawn bow.

Stepping the crossbow graph with `openskycli hkx` shows what happens after `crossbowAttackStart`.
The choice of ammunition is the same for a bow and a crossbow: the equipped one, else the first
carried one. An NPC with a crossbow picks bolts the same way. A bolt that hits counts as a crossbow
blow for the strike rules.

Archery is the third listener on the graph event queue, after footsteps and melee.

## The shot state machine

The state is a pure value over the fired names: no clock, no world, and no projectiles.

| Phase | Entered on | Meaning |
| --- | --- | --- |
| Idle | Start, `bowReset`, `BowRelease` | Nothing drawn |
| Nocked | `arrowAttach` | An arrow in the hand |
| Drawing | `BowDraw` | Pulling |
| Drawn | `bowDrawn` | Full draw. The damage curve reads this phase |
| Loosed | `arrowRelease` | The spawn frame |

OpenSky's own shot state machine follows. Loosed lasts exactly one frame, then returns to idle,
like melee's contact frame. A graph that fires `arrowRelease` and nothing else cannot stay in the
spawn window. A release without a nock is still a shot: the graph loosed an arrow, and refusing it
would drop a real shot only to keep the state machine tidy.

There is no draw and sheath machine here. Whether the bow is in hand is melee's draw state. This
machine only describes the shot on top of it.

## Damage

The draw power follows the game program's curve in seconds, not UESP's approximate one in frames.

The skill term is applied once, when the arrow hits, with the shooter's Archery at that moment. The
shot itself carries no skill term. The item and potion terms come from the Marksman Modifier and
Marksman Power Modifier actor values, which Fortify Archery enchantments and Fortify Marksman
potions move. The perk term comes from `Mod Attack Damage` ([perks](../progression/perks.md)).
Smithing improvement is in the bow damage: the bow's profile carries the tempering bonus of the
player's best copy, as a melee weapon does ([crafting](../items/crafting.md#tempering)). The shot
keeps the multiplier and the bow's enchantment from the moment it was loosed, so an arrow in the air
applies what the bow had then. An enchanted bow's arrow casts the enchantment on the actor it hits
and the bow pays its charge when the arrow leaves ([magic](../magic/active-effects.md)).

The speed in the curve is the bow's `DNAM` speed times the player's Weapon Speed Mult actor value,
which counts as 1 when it is 0 or less. `DrawPresses` keeps each press for 0.867 s after its release,
and a shot takes the oldest one left. A shot with none left has the lowest power, 0.35.

## Stuck arrows

An arrow that lands stays in what it hit. It uses the spawned object component that a dropped item
uses ([runtime state](../saves/runtime-state.md)). The base record is the `AMMO`, so a stuck arrow
uses the same ground model a spent arrow would be picked up as. The transform is the impact point,
turned along the flight direction. Roll is zero, because an arrow is round around its shaft.

The limit is UESP's, on the Skyrim page.

- A cell that unloads takes its stuck arrows with it. Once per frame the loaded cells are compared,
  and arrows in cells that are gone are removed. An empty loaded set means nothing is streamed, and
  removes nothing.
- Arrows in flight are not saved. A teleport, a world state reload, or the despawn control removes
  them without resolving them.

Removal drops the arrow's whole world state entry, not a deletion mark. A spawned object exists only
because the world state says so. Dropping it leaves nothing behind in the next save.

A stuck arrow is placed in the world, not attached to the bone of the actor it hit. An actor that
walks away leaves the arrow where it landed.

## Input

The left mouse button reports both a press and a held state. Melee acts on the press, archery on
the hold. Capture loss clears the held state, so a button pressed inside the view and released
outside cannot leave a bow drawn forever.

Which one acts depends on what is equipped: a `WEAP` with `DNAM` animation type bow. The animation
type decides which attack set a weapon runs, so it is the right question. A crossbow acts the same
way (above).

The arrow a shot uses is the equipped ammunition when it resolves to a flyable `PROJ`. With none
equipped, it is the first carried ammunition that does, in the inventory's fixed stack order. An
empty quiver stops the shot.

## Bow zoom

OpenSky reads the `Mod Bow Zoom` value as the share of the view's half-angle tangent.

`openskycli game state player` shows it under `bowZoom`: `zoomed`, `viewShare`, `timeScale`,
`fovYDegrees`, and `staminaPauseSeconds`.

- No source says what the `Mod Bow Zoom` number scales. OpenSky reads it as the share of the
  half-angle tangent, which is how a camera zoom scales the image. A reference game capture of
  the same scene has not checked it yet.
- The pause after a zoom comes from the setting's name and its default, not from an observation.

## NPC archers

combat loop's attack timing ([combat behaviour](behavior.md)), and its graph plays the shot
as below: the attack sends the draw event, the release waits for `bowDrawn`, and the arrow leaves
on `arrowRelease`. An archer without a running graph looses at the contact step.
The arrow is the first `AMMO` it has equipped or carries. A shot needs one, and each shot
removes one from its inventory, as in the game. The arrow it fired sticks where it lands.

The player's shots get no spread. The game also skips the spread under an "exact aim" flag of the
AI; OpenSky never sets it.
