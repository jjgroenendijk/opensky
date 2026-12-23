---
type: Game Behaviour
title: Follower commands
description: What the sources say about follower command mode - the lines it plays, how a press starts it, the morality levels, and the settings.
tags: [game, ai, followers, dialogue]
---

# Follower commands

A follower can be told to "do something". The player points at a target, and the follower
uses it: it opens a door, pulls a lever, sits down, picks up an item, loots a container, or
attacks an actor. Pointed at open ground, it walks there and waits. This mode is called
command mode.

Sources:

- The Creation Kit wiki "Favors Tab" page (<https://ck.uesp.net/wiki/Favors_Tab>) names the
  line for each step.
- The UESP "Skyrim:Followers" page, sections Commands and Morality, lists the orders and the
  crimes each morality level allows.
- `SetNoFavorAllowed` (<https://ck.uesp.net/wiki/SetNoFavorAllowed_-_ObjectReference>) marks an
  object a follower may not use.

## The lines

Each step plays a Favors tab topic of the follower's dialogue:

| Subtype | When |
| --- | --- |
| `SHOW` | Command mode starts. |
| `AGRE` | The follower accepts the target. |
| `REFU` | The follower cannot use the target. |
| `MREF` | The order is a crime that the follower's morality forbids. |
| `FEXT` | Command mode ends without an order. |

## Holding the use key

UESP "Skyrim:Followers", section Commands: pointing at a follower and holding the use key starts
command mode.

## Crosshair

A locked door or container is unlocked first. The follower needs no lockpicks (UESP).

## Morality

UESP gives the four morality levels:

| Morality | The follower commits |
| --- | --- |
| 0 | Any crime. |
| 1 | Violence against enemies, and property crimes. |
| 2 | Property crimes only. |
| 3 | No crime. |

UESP says "you may be held responsible for the crime".

## Load doors

The UESP Followers page says a zone change (a loading screen) brings followers to the player
(<https://en.uesp.net/wiki/Skyrim:Followers>).

## Drawn weapon

A follower draws its weapon, and keeps it drawn, when all of these are true:

- it is marked as a teammate of the player;
- the player's weapon is drawn, or is just going away;
- the 3D distance to the player is below 2,000 units, a value built into the program;
- it stands, so it is not in furniture.

When one of them fails, the follower puts the weapon away. It keeps it when it has another reason:
a combat target, or a package with the Weapon Drawn flag. After a fight it puts the weapon away at
its next AI update, with no wait ([after combat](../combat/search.md#after-combat)).

When its right hand holds no weapon as it draws, the follower first equips the best weapon it has,
of any type its race may use. A spell in the hand does not count as a weapon. The best one has the
highest damage times the combat style's multiplier: the ranged one for a bow or a crossbow, else the
melee one. The higher gold value wins a tie. The distance to an enemy plays no part, and spells are
not in the choice.

## Settings

The Creation Kit wiki settings table lists three `fFavorRequest*` settings without a use:

| Setting | Value |
| --- | --- |
| `fFavorRequestPickDistance` | 2100 |
| `fFavorRequestRadius` | 4000 |
| `fFavorRequestWaitTimer` | 40 |
