---
type: Subsystem
title: AI spell use
description: "How OpenSky casts NPC spells: the shared cast path, which spells become options, and what a released cast does."
tags: [engine, magic, combat, combat-ai, npc, spells]
---

# AI spell use

The game's rules for where the spells come from and how a spell is rated are on [the Skyrim page](../../skyrim/ai/ai-spell-use.md).

An NPC that owns spells casts them in a fight. The decision of when to cast is on the
[combat behavior](../combat/behavior.md) page. This page covers what stands behind it.

## The same path as the player

So casts in progress are keyed by the actor and the hand, not the hand alone: two actors charging at
once are two casts.

## Where an NPC's spells come from

The list is added to the actor's spellbook the first time the combat loop asks what that actor can
cast, and its abilities are applied in the same pass.

This is done late, not at cell build: a cell of
forty townsfolk who never fight would otherwise write forty spellbooks into the save, repeating what
their records say. Doing it twice changes nothing.

## Which spells become options

A known spell becomes a combat option only if it passes four checks. Self healing and shouts are
separate choices of the fight ([combat behavior](../combat/behavior.md)).

| Check | Refuses |
| --- | --- |
| The spell type is spell | An ability, which is carried, and a power, a once-a-day resource this layer has no rule for |
| The delivery is not self | A self buff or heal, which is not something to throw at someone |
| Some effect entry is hostile | A heal or buff cast at an enemy |
| OpenSky runs the delivery, and the `ETYP` takes a hand | A cast that would only be counted as missing, or one with no hand to cast from |

An option carries the cost, the range (`SPIT`'s, or the session's aimed limit for a record that sets
none), the charge time, and whether it is held. The machine reads these and never reads a record.

In the install, `LvlBanditWizard`'s nine known spells give two options: Ice Spike at 48 magicka and
Ice Storm at 144, both aimed and reaching 4,000 units.

## What a released cast does

The same as the player's. An aimed fire-and-forget spell fires its `PROJ`
([spell delivery](../magic/spell-delivery.md)). A target actor spell applies to what the caster's aim
ray reaches. A held spell is held for 1.5 s and applies once a second. Only the ray differs: an NPC's
spell leaves the NPC's own eye, aimed at the middle of the player's capsule.

A held cast whose `SPIT` minimum duration has not passed is dropped too. The player's release waits
for the minimum because their button is still held. An NPC has no button.

## Script effects

- After an NPC casts a spell with a Script effect, it casts no such spell for the largest script
  AI delay of that spell's effects. Its other spells stay open.
