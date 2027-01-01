---
type: Game Behaviour
title: Casting graph events
description: The behaviour graph events that start, ready, release, and fire a cast in each hand, which start event each kind of spell gets, and how a dual cast differs.
tags: [engine, magic, casting, animation, behavior]
---

# Casting graph events

A cast plays its clips through the actor's behaviour graph. The graph enters a casting state, and
an event that names the kind of cast picks the clips. The clips then raise the spell-fire event
that releases the spell ([casting cues](spellcasting.md#casting-cues)).

## Hand variables

- While a hand casts, the game sets `bWantCastRight` or `bWantCastLeft` to true. The graph raises
  `BeginCastRight` or `BeginCastLeft` itself when the value turns from false to true.
- The variable `NotCasting` is false while one of the hand states that play the casting clips is
  active. It is true again when the last of them is left, and then the graph raises `CastStop` in its
  next update and leaves the casting state. The want-cast variable has no part in this.
- `iRightHandType` and `iLeftHandType` hold 9 for a spell and 8 for a staff. A staff plays the
  staff clips.

## The start event

The start event comes from the attack action of the hand: the right attack for the right hand, the
left attack for the left hand. The action picks the first idle in its tree whose conditions pass.
The idles for a spell need the hand to hold a spell. The event name starts with the hand's prefix:
`MRh_` for the right hand and `MLh_` for the left hand.

| Casting type | Delivery or keyword | Event after the prefix |
| --- | --- | --- |
| Fire and forget | Self | `SpellSelfStart` |
| Fire and forget | Aimed, Target Actor, or Target Location | `SpellAimedStart` |
| Fire and forget | Contact | none |
| Concentration | Self, with the `MagicTelekinesis` keyword | `SpellTelekinesisStart` |
| Concentration | Self, with the `MagicWard` keyword | `WardStart` |
| Concentration | Self, other spells | `SpellSelfConcentrationStart` |
| Concentration | Aimed, Target Actor, or Target Location | `SpellAimedConcentrationStart` |
| Constant effect | any | none |

The telekinesis keyword is checked before the ward keyword. The tree has two more branches before
these: one for an actor in bleed-out, and one for [ritual spells](#ritual-spells).

The bleed-out branch sends the same hand events as for a standing actor: aimed, self, concentration,
and ward casts. It has no ritual cast and no dual cast. The idles exist for humans and draugr, but a
human graph does nothing with these events in bleed-out, so no cast is seen. An essential actor that
is [down](../physics/ragdoll.md#bleedout) uses no item, so it does not cast at all.

## Ritual spells

A keyword makes a spell a ritual spell: `RitualSpellEffect` or `RitualSpellIllusion`. The idle
records ask for it. The `BothHands` slot is a separate thing. It usually goes with the keyword, but
not always.

| Ritual | Event |
| --- | --- |
| Fire and forget | `RitualSpellStart` |
| Concentration | `RitualSpellAimConcentrationStart` |
| Broken off | `RitualSpellOut` |

The vanilla ritual spells are Fire Storm, Blizzard, Lightning Storm, Flame, Frost, and Storm Thrall,
Dead Thrall, Mayhem, Harmony, Call to Arms, Hysteria, Mass Paralysis, Dragonhide, Guardian Circle,
and Bane of the Undead. Some quest spells have the keyword too, for example for Arniel, Dawnbreaker,
Harkon, and the Dragonborn Black Books. Three have another slot: `DLC2StandingStoneSunSpell` and
`DLC2StandingStoneWindSpell` use `Voice`, and `DLC2dunKarstaagBlizzard` uses `EitherHand`. The
vampires' invisibility has `BothHands` without the keyword, so it plays the normal clips.

The names have no hand prefix. The conditions of the idles look at the spell in the right hand, for
both buttons. The **equip slot**, and not the keyword, decides which hand casts:

- The player casts with the left hand, by either button, when the slot has the "uses all parents" flag.
  In `Skyrim.esm` that is `BothHands`.
- An NPC casts with the first parent of the slot. For `BothHands` that is `LeftHand`.
- `DLC2dunKarstaagBlizzard` uses the hand of the button, and the spells in the `Voice` slot use the
  voice.

So with `BothHands` the ready and release events are `MLh_SpellReady_Event` and
`MLh_SpellRelease_Event`.

| Ritual cast | What the graph does |
| --- | --- |
| Fire and forget | The release clip raises `MLh_SpellFire_Event` and `MRh_SpellFire_Event` together at 0.567 s. The spell leaves on the left one. `RitualSpellOut` comes at 0.995 s |
| Concentration | The ready event starts the charge loop, and the release event the cast loop, which raises both fire events at once. `RitualSpellOut` ends it |
| Broken off | The interrupt action sends `RitualSpellOut`, by `InterruptLeftRitualSpell` or `InterruptRightRitualSpell`. `MLh_Equipped_Event` does nothing here |

An NPC can cast a ritual spell. It takes both hands, and the left hand's
[loop](../combat/npc-casting.md) casts it. It is rated like any other spell and needs the skill. Few
vanilla NPCs own one directly. `dunLabyrinthianDremora` has Fire Storm.

## A fire-and-forget cast

The right hand of an aimed spell, in order:

1. `bWantCastRight` turns true. Nothing else happens yet.
2. The next graph update raises `BeginCastRight` and enters the casting state. When that update is
   done, the caster hears the event and the charge starts. At the same moment the right attack action
   sends `MRh_SpellAimedStart`, which the graph takes at once. The next update of the graph would
   raise `CastStop`, so the start event must come before it.
3. The graph plays the charge clips and loops until the charge is full.
4. When the charge is full, the right ready action raises `MRh_SpellReady_Event`. The program
   never names this event: it is the event of IDLE `ReadyRight` (`042BEB`). The program names only
   the `SpellFire` events and `InterruptCast`.
5. When the button is let go, the right release action raises `MRh_SpellRelease_Event`.
6. The release clip raises `MRh_SpellFire_Event` 0.17 seconds in. The spell leaves on this event.
   A self spell's release fires at 0.37 seconds, and a staff's at 0.34 seconds.
7. At the end of the clip the graph raises `MRh_Equipped_Event`.

A swing of the other hand does not stop a cast that has started. Raising the guard does.

A shout performs no ready action ([voice actions](shouts.md#voice-actions)). A failed start action
ends a cast that has a charge time, and does not stop one that has none.

A touch spell [picks its target](spell-delivery.md#touch) at the spell-fire event. No contact event
of the clip is used.

## A concentration cast

1. The start event is raised, as above.
2. The charge clip waits for `MRh_SpellRelease_Event`, from the right release action. The caster
   sends that action when the charge finishes, without a ready action and without waiting for
   the button. A spell with no charge time, such as Flames, sends it right after the start event,
   with no graph update between them.
3. The graph enters its loop. Entering the loop raises `MRh_SpellFire_Event`, and the effect starts.
4. When the cast ends, the right interrupt action sends `MRh_Equipped_Event`, which leaves the
   casting clips. Then `bWantCastRight` turns false, and the graph raises `CastStop` in its next
   update. Letting go of the button ends the cast this way; it sends no second release.

A cast of any kind that is broken off ends with the same interrupt action.

## A dual cast

A dual cast starts from the left attack action. Its branch is checked first, with the condition
that the actor is dual casting. The events have the prefix `DualMagic_`:

- `DualMagic_SpellAimedStart` and `DualMagic_SpellSelfStart`
- `DualMagic_SpellAimedConcentrationStart` and `DualMagic_SpellSelfConcentrationStart`
- `DualMagic_WardStart`

There is no dual telekinesis event. After the start, the ready and release events use the left
prefix (`MLh_SpellReady_Event`, `MLh_SpellRelease_Event`), and the clips raise
`MLh_SpellFire_Event`. The dual concentration clip raises it 0.17 seconds in.

The game holds back the first press while a dual cast is possible. That is when both hands hold
the same spell, neither hand casts yet, and a perk lets the actor dual cast the spell:

- The first press goes through once its button has been held for more than 0.05 seconds.
- A press of the other button inside that window starts one dual cast. No single start event is
  raised.
- A second press after the window cannot join. The first hand already casts alone, and the second
  hand starts its own single cast.
- A tap shorter than the window casts nothing: the held press is dropped, and only the release goes
  on.

A dual cast runs on the left caster only, and both buttons drive it. `ActionDualRelease` holds
no magic branch; it is only used for a staff bash.

## NPCs

NPCs use the same trees and the same events. A staff and a scroll have no idles of their own. They
use the same spell idles and events, and a staff only selects other clips by its type number. An NPC
needs no perk to [dual cast](../combat/npc-casting.md#dual-casting).

For the left hand, the right hand, and the voice, every cast leaves at the graph's spell-fire event
of that hand. This holds for an aimed, a self, and a concentration spell, a staff, and a scroll. A
dual cast leaves at the left hand's event. The charge also starts only at the graph's begin-cast
event. Powers, abilities, and script casts need no animation.

| Case | Result |
| --- | --- |
| No graph, or no "hand is ready" value in it | The NPC never starts the cast |
| No idle fits the release | The cast is broken off, and the magicka comes back |
| The release plays, but the event never comes | Nothing leaves. There is no time limit |
| A shout without its event | Broken off after 8 s |
