---
type: Subsystem
title: Locks and lockpicking
description: How OpenSky stores a changed lock, sets the level of a leveled lock, relocks a cell, runs
  the lockpicking menu, and saves locks.
tags: [engine, interaction, inventory, progression]
---

# Locks and lockpicking

The game's rules are on [the Skyrim page](../../skyrim/world/locks.md).

OpenSky keeps the plugin value as the baseline and stores a change as a runtime component, so a
picked lock stays open and a save remembers it.

## Levels

Without string tables the English level names stay.

## Leveled locks

Papyrus `SetLockLevel` to another level stops the scaling. The native `GetLockLevel` and the
condition function answer the scaled level.

A reference's own zone (`XEZN`) counts before its cell's zone, and an exterior cell without one
takes the worldspace's. The cell build records the zone of each locked reference.

A quest route asks for the same level. A door in a loaded cell has the zone its cell build recorded.
For a door elsewhere the route reads the door's own zone, its cell's, or its worldspace's from the
records. The cell of an exterior door is the grid cell at its position. The record of a persistent
door is under the worldspace's persistent `CELL`, which is not a place.

The stored level stays the authored one. `openskycli ess locks <save.ess>` lists each `ExtraLock`
beside the plugin's `XLOC`.

## The use-key gate

Which of `sOpenWithKey` and `sOpenedContainer` shows for which target is OpenSky's reading of their
words.

## Cell lock lists

OpenSky locks the locks when the interior first joins the loaded world, not when it is built again.
It relocks when a listed actor walks through a load door out of the loaded interior, and when the
off-screen schedule moves a listed actor out of an interior. Off screen, the cell's doors are the
far sides of the loaded doors that lead into it, so a move while neither side is loaded relocks
nothing; the next load still locks the interior's own locks. A load door the leaving actor owns
closes the interior to visitors, as the owner's own lock does.

While the list is active, OpenSky sends each listed actor that is not in combat to the player, once
a second, and frees it when the list ends. After an owner's lock or unlock ended the list, it stays
off while the listed actors are still on the same way out. While the list is active, the player
cannot rest.

## Papyrus

`Lock` with `abAsOwner` on a load door marks the interiors on its two sides as opened or closed by
the owner ([bounty](../../skyrim/crime/bounty.md#opened-by-the-owner)). Only an interior with an
owner counts: one a script set, its own `XOWN`, or the owner of its encounter zone. The lock and
unlock package steps count as the owner too, and may first
[warn a stranger](../crime/bounty.md#owners-that-lock-their-doors). The mark and the end of an
active list come in the next simulation step.

`Lock` on a reference with no `XLOC` gives it level 1. This is an OpenSky choice.

## Lockpicking model

Sweet-spot widening: `fLockpickBrokenPicksMult` degrees for each pick this lock broke; 0 in the
install. This is OpenSky's reading.

The turn speed (1.5 turns per second) and the return speed (3) are OpenSky's own. The
lockpicking session is a pure value: the sweet spot is drawn from a seeded generator by the
coordinator, so a test can replay a session.

## Perks

The perk runtime binds the lock as the locked reference, and the condition function
`GetLockLevel` (65) answers with its level. On any other reference, the function answers from
the reference's own lock: the level it shows, 255 for a lock that needs a key, and 0 with no lock.
"Locksmith starts near the sweet spot" is OpenSky's reading of the entry point name.

## The menu

The menu draws the install's 3D lock in the [menu scene](../rendering/menu-scene.md), over the
paused world. The meshes, sequences, and sounds are on the Skyrim page.

The meshes do not hold the game's camera. The camera numbers are OpenSky's framing. The
lock is drawn unlit, with its diffuse texture, as every menu-scene mesh is. Below the lock,
the overlay keeps a turn bar, a pick health bar, the pick count, and the difficulty. When
the meshes fail to load, the overlay draws a 2D lock instead: the arc as dots, the pick, and
the keyhole turning with the lock.

| Input | Action |
| --- | --- |
| Mouse, A and D, left and right arrows | Move the pick |
| W or up arrow, held | Turn the lock |
| Escape | Leave |

These bindings are OpenSky's.

## Saves

The `LOCK` chunk holds every changed lock ([save format](../formats/save.md)).
