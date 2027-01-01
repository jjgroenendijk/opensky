---
type: Subsystem
title: Casting graph events
description: When OpenSky raises the casting graph events for each hand, the dual cast lead, and NPC casters.
tags: [engine, magic, casting, animation, behavior]
---

# Casting graph events

The game's events are on [the Skyrim page](../../skyrim/magic/casting-graph.md).

- A hand raises its start event in the step in which it hears its begin-cast event, before the
  graph's next update. The lead of a dual cast raises the `DualMagic_` start event. The player's
  press waits while the other hand may still join, up to the 0.05 second window.
- A hand whose cast ends with no spell thrown raises its interrupt event, such as
  `MRh_Equipped_Event`.
- A fire-and-forget hand raises its ready event when the charge is full, and its release event
  when the button is let go. The spell then waits for the spell-fire event
  ([casting cues](spellcasting.md#casting-cues)).
- A concentration hand raises its release event when the charge is full. A spell with no charge
  time, such as Flames, raises it right after its start event, in the same step. The graph's loop then
  raises the spell-fire event that starts the spell.
- A dual cast raises the left hand's ready and release events, and either hand's spell-fire event
  releases it.
- A ritual spell raises its start event without a hand prefix. When its cast is broken off, the
  hand raises `RitualSpellOut`. A spell that fills both hands is cast by the left hand, and either
  button holds it.
- An NPC's graph gets the same events, and its `bWantCastLeft` and `bWantCastRight` flags.
- A spell counts as a ward or telekinesis when any of its effects carries the keyword. Lesser
  Ward has an armour effect beside its ward effect, and only the ward effect carries `MagicWard`.
- The readout's casting cue line names the last graph event a cast raised.
