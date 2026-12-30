---
type: Subsystem
title: Papyrus event registrations
description: How OpenSky checks line of sight and tracked stats for registered scripts, and saves the registrations.
tags: [engine, papyrus, events]
---

# Papyrus event registrations

The game's rules are on [the Skyrim page](../../skyrim/scripting/papyrus-registrations.md).

Some events reach a script only after it asks for them. The registration belongs to the
script instance that called the native: a quest, an alias, a reference script, or an active
magic effect. Other scripts on the same form do not hear the event. Registrations of a
script that no longer runs are dropped.

The natives exist on `Form`, `Alias`, and `ActiveMagicEffect`, like the update timers
([timers](papyrus-timers.md)).

## Line of sight

`LineOfSightWatch` holds the list of pairs that goes round, and decides the events. It asks for one
look at a pair and gets one of three answers:

| Answer | Meaning | Ends the frame |
| --- | --- | --- |
| `unavailable` | The pair cannot be checked, and its state stays | No |
| `refused` | Not seen, found without a ray | No |
| `checked` | A real check | Yes |

`ScriptSightCheck` gives the answers. The player looks through the camera of the session and the
projection matrix. The ball of the target is the sphere of its model, which loads off the main
actor. Until then it is the sphere around the `OBND` box of the base record. The height of the rays
comes from the same box.

An NPC looks through the detection records. A registration asks for a check of its pair, so
detection also tracks a pair that nothing else needs. `HasLOS` uses the same two ways.

## Tracked stats

The coordinator reads the world-state journal once a frame, so every change since the last frame is
reported, in name order. `Game.IncrementStat` marks its journal entry, and the reader passes over
it. A loaded game is not reported as changes.

## Saves

The [`PREG` chunk](../formats/save-script-chunks.md#preg-registrations) holds the registrations.
`PTMR` holds the update timers, but not those of magic effect scripts, which are in `PREG` too. The
scripts of an effect attach after the load, so their registrations wait for them. An inventory
filter is part of the script state of its reference.
