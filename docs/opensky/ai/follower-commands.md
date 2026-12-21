---
type: Subsystem
title: Follower commands
description: How a follower in the favour state takes a target from the player, agrees or refuses, then walks there and uses it, and where OpenSky guesses.
tags: [engine, ai, followers, dialogue]
---

# Follower commands

The sources and the lines are on [the Skyrim page](../../skyrim/ai/follower-commands.md).

## Flow

1. The follower's "I need you to do something" topic runs a result script that calls
   `SetDoingFavor`. The favour flag turns on, the follower says `SHOW`, and command mode starts
   ([Dialogue](../../skyrim/dialogue/runtime.md#favour-lines)). Holding the use key on the follower
   does the same, without the conversation ([Holding the use key](#holding-the-use-key)).
2. In command mode the use key does not activate the world. It gives the target under the
   crosshair to the follower instead. The crosshair reaches `fFavorRequestPickDistance` units.
   With nothing under the crosshair, the target is the first ground the view ray meets: static
   collision, or the terrain, tested every 32 units along the ray.
3. After a refusal, command mode stays open, so the player can pick another target.
4. After `AGRE`, command mode ends. The follower stops its packages, walks to the target, and
   acts. Then its packages run again and the favour flag turns off. No `FEXT` is said.
5. The Tween menu key (Tab) or the pause key ends command mode with `FEXT`. Neither opens its menu.

`IsDoingFavor` and `IsInFavorState` stay true while the follower walks to its target.

A follower's follow package comes from a quest alias. Alias packages run even while a
conversation holds the actor, so a command uses its own hold: no package of the follower runs
until the task ends.

## Holding the use key

A press on a living player teammate waits:

- Released before 0.5 seconds, it is a tap. The follower is activated as by any press, so the
  conversation opens.
- Held for 0.5 seconds, command mode starts, as the topic starts it.

The page gives neither the time nor the distance. The 0.5 seconds are OpenSky's choice, and
the press reaches as far as any use-key press. A press on any other target acts at once.

## What the follower does

| Target | Action |
| --- | --- |
| Loose item | Picks it up into its inventory. |
| Container or dead body | Takes every item in it. |
| Door or activator | Activates it. |
| Furniture | Sits or lies down in its nearest free seat. |
| Living actor | Starts combat with it, from where it stands. |
| Ground | Walks to the spot and waits there, then follows again. |

## Crosshair

While command mode runs, the crosshair names the order instead of the normal use verb:

| Target | Prompt |
| --- | --- |
| Living actor other than the follower | `sAttack` ("Attack") |
| Container with no lock and no owner | `sTakeAll` ("Take All") |
| Nothing, with ground the follower can reach | `sWaitHere` ("Wait There") |

Other targets keep their normal verb, so a locked chest still reads Unlock. The normal words
come back when command mode ends.

A seated follower stays seated only while its own packages let it. Its follow package may get
it up again when the player walks away.

that needs a key is refused with `REFU`.

The follower also refuses with `REFU` when the target is nothing, the follower itself, or an
object that a script marked with `SetNoFavorAllowed`. Furniture is checked in this order: a
trespass use of furniture with a bed marker gets `MREF`; else, without the furniture's `KNAM`
keyword (by its base or race) or a free marker it can use, the follower says `REFU`. Command mode
goes on after a refusal ([world records](../world/world-records.md)).

## Morality

OpenSky sorts each order into one crime kind:

- Property crime: taking an owned item, looting an owned container, or picking an owned lock.
- Violence: attacking an actor that is not already hostile to the player.

Violence needs morality 0, and a property crime needs morality 2 or lower.

Attacking an enemy is no crime. The player answers for a follower's theft and lockpicking, run past
the witnesses as the player's own crime is. Items taken by theft arrive marked stolen. An assault on
command is the follower's own, and costs the player nothing. When the follower then kills that
victim, the player answers for the murder ([crime](../crime/bounty.md#crimes-by-a-follower)).

## Load doors

When the player passes a load door, each living teammate comes along. OpenSky moves each one into
the destination cell, 64 units apart beside the player. A follower that waits on a command stays.

The followers stand beside the door's arrival point. The player's own move to that point lands a
frame later, so the player's feet at that moment are still on the other side of the door. An
exterior the player returns to is still loaded from before, so OpenSky builds the destination
cell again after the move. Otherwise the cell would not draw the followers it now holds.

## Drawn weapon

The combat loop's weapon step also asks which followers match the player's drawn weapon
([the rule](../../skyrim/ai/follower-commands.md#drawn-weapon)). A mod can set the distance with
`fAIDistanceTeammateDrawWeapon`. Before a follower draws outside a fight, it equips the weapon with
the highest base score of the [combat weapon choice](../../skyrim/combat/equipment.md#scores). There
is no target, so no distance term counts ([unverified values](../unverified-values.md)).

## Settings

Each use of the settings is OpenSky's reading:

| Setting | Use in OpenSky |
| --- | --- |
| `fFavorRequestPickDistance` | How far the crosshair reaches in command mode. |
| `fFavorRequestRadius` | Command mode ends with `FEXT` when the follower is farther from the player. |
| `fFavorRequestWaitTimer` | Seconds the follower waits at a spot on the ground before it follows again. |

Command mode has no time limit in OpenSky. It ends with an order, the pause key, or distance.

The follower acts when it is 128 units from the target, which is OpenSky's choice.

A follower that cannot start its walk yet, as while it gets up from a seat or a workbench, is
asked again each frame. After 10 seconds the order ends as unreachable
([unverified values](../unverified-values.md)). `openskycli game state favor` shows the
wait as `pendingWalk`.

## Checking it

`openskycli game debug favor <follower>` starts command mode as the topic does.
`openskycli game input hold activate --frames 40` on a follower starts it as a player
would; `input press activate` is a tap. `openskycli game debug teammate <ref>` makes any actor
a follower for this check.
`--target <ref>` then gives a target, or `--target x,y,z` a spot on the ground. `--exit` leaves
command mode. `openskycli game state
favor` shows the phase, the last decision, and how the last task ended.
