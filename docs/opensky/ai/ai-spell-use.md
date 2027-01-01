---
type: Subsystem
title: AI spell use
description: "How OpenSky casts NPC spells: the shared cast path, where the list of options comes from, and what the graph starts."
tags: [engine, magic, combat, combat-ai, npc, spells]
---

# AI spell use

The game's rules for where the spells come from and how a spell is rated are on [the Skyrim page](../../skyrim/ai/ai-spell-use.md).

An NPC that owns spells casts them in a fight. The loops that decide when to cast are on the
[combat behavior](../combat/behavior.md#magic-beside-the-machine) page. This page covers what stands
behind them.

## The same path as the player

An NPC casts through the caster runtime that the player's hands use. Casts in progress are keyed by
the actor and the hand, so two actors that charge at once are two casts, and one NPC can cast with
both hands.

The graph of the NPC starts and ends its casts, as the player's does. The charge starts at the
begin-cast event of the hand, and the spell leaves at the spell-fire event. Neither wait has a time
limit ([casting cues](../magic/spellcasting.md#casting-cues)).

## Where an NPC's spells come from

The spells of an actor's records are added to its spellbook the first time the combat loop asks what
that actor can cast.

This is done late, not at cell build: a cell of forty townsfolk who never fight would otherwise write
forty spellbooks into the save, repeating what their records say. Doing it twice changes nothing.

## Which items become options

The list holds the known spells, the scrolls, the staffs, the potions, and the shouts. A spell, a
scroll, or a staff whose `ETYP` takes no hand is left out. So is every item that asks for more skill
than the actor has. The [tests and scores](../../skyrim/combat/magic-choice.md) then pick from the
list.

When the fight only needs what is in the hands, just those spells and staffs are read.
