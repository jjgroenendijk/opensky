---
type: Subsystem
title: Spellcasting
description: The spellbook component, readying a spell to a hand, what refuses a cast, abilities, cast input, the casting cues OpenSky adds, saving, and the script surface.
tags: [engine, magic, casting, spells, papyrus, conditions]
---

# Spellcasting

The game's rules are on [the Skyrim page](../../skyrim/magic/spellcasting.md). A cast hands its
effects to the [active effect runtime](active-effects.md). Spells aimed at something else are on the
[spell delivery](spell-delivery.md) page.

## The spellbook

The spellbook is a world state component ([runtime state](../saves/runtime-state.md)). It holds one
actor's known spells, the books it has read, the spell in each hand, and the game day each greater
power was last used.

These four live in one component because of one rule: a readied hand must name a known spell.
Forgetting a spell that is in a hand clears the hand in the same write. A save whose load order no
longer has a readied spell drops the hand instead of restoring it pointing at nothing. The
component's initializer enforces both.

A known spell this load order cannot resolve stays known, so removing a plugin destroys no progress.

## Where spells come from

The `SPCT` count before an actor's `SPLO` list is not read: counting the entries gives the same
answer and cannot disagree with the file.

A new game writes the spells of the player's `NPC_` record and of its race into the spellbook. A
race change removes the spells of the old race, except those that the `NPC_` record names too, and
adds those of the new race.

## Reading a tome

The space and the full stop of the "You already know" notice are OpenSky's.

## Readying a spell to a hand

Spells have their own equip path. The item path refuses anything the owner does not hold, because
equipping an item from nowhere is how a duplication bug hides. A spell is never held: it has no
stack, and it cannot be dropped, sold, or given. Widening the item path would remove that guard.

So the two share only what they collide over: hands. The spellbook runtime handles both directions.
Readying a spell unequips the weapon or shield in that hand, and equipping a weapon unequips the
spell in its hand.

The game's readings of the hands a spell names are on the Skyrim page. What readying does with each:

| Reading | What readying does |
| --- | --- |
| Fixed hands | Fills all of them |
| Choice of hands | Fills the asked hand, or refuses if the slot does not offer it |
| No hand, for a power with the `Voice` slot | Puts the power in the voice slot, and takes the shout out of it |
| No hand, for anything else | Refused as not hand-equippable |

## The cast

The cost is the one the [spell records](magic-records.md) already computed, so a manual
cost is respected. A one-millisecond slack keeps a held spell from missing a renewal, because the
steps of 1/60 s add up to slightly less than the renewal time.

Whoever breaks a cast off says whether the paid part is lost. It is lost for a stagger and for a
script's `InterruptCast`. It comes back for every other break-off that a caller asks for. A charge
that runs out of magicka ends by itself and returns nothing.

## Dual casting

The values are read from the install with `openskycli gmst list fMagicDualCasting`.

While a press may still become a dual cast, the caster holds it back. A second press starts both
hands, and a press let go in that time is dropped. A press that cannot become a dual cast, for
example without the perk, starts at once.

## Staffs

A staff casts from the hand it is in: the attack button for the right hand, and the block button
for the left. A staff in the left hand is no left weapon, so it neither swings nor blocks.

`openskycli game state player` shows the held staff under `staff`: the item, its enchantment, its
charge, and its capacity.

## What refuses a cast

Nothing fails silently.

| Refusal | Why |
| --- | --- |
| `noSpellReadied` | That hand holds no spell |
| `unknownSpell` | A readied spell this load order no longer has |
| `notCharged` | Released before the charge time |
| `insufficientMagicka` | At begin, at release, and during a held cast |
| `deliveryUnsupported` | A delivery OpenSky does not carry out ([spell delivery](spell-delivery.md)) |
| `abilityNotCastable` | An ability is carried, not cast |
| `powerAlreadyUsedToday` | The once-per-day rule |
| `castingAnother` | A self Invisibility spell while the other hand casts |

## Abilities and powers

So every entry of an ability is stored as a constant effect, whatever its duration, with the
source kind `ability`. `CarriedSpells` starts the abilities, diseases, and addictions of an
actor's record, race, and quest aliases when its body is loaded, and ends every effect when the
actor leaves. In between only an event changes them: a script, a race change, or contact with a
disease. So an ability that a script ended stays away until the body is loaded again ([the game's
rule](../../skyrim/magic/active-effects.md#effects-of-abilities)). An entry with conditions, such
as a night-only bonus, is suspended while they fail ([conditions](active-effects.md#conditions)).

The spellbook records the whole day number each power was last used.

The player's scripted state holds the power in the voice slot, beside the equipped shout, so a save
keeps it. Equipping a shout clears the power, and readying a power clears the shout. The press of
the shout button casts the power at once.

## Input

A held button becomes a begin edge and a release edge, so it does not restart the charge every
frame. Unequipping during a cast cancels the charge.

A press made while the hands are away only draws them. If the button is still held 1.5 seconds
later, the cast starts without a new press.

## Casting cues

The player's spell waits for the event of its hand, with no time limit. Without a running graph, as
in a session with no player model, it leaves at once. A staff fires on the event of its hand too: a
Staff of Firebolts in the right hand raised `MRh_SpellFire_Event` in a test run.

OpenSky holds the player's concentration hand in its ready phase, with no Ready sound, until the
event. The event checks the cost and starts the spell, or resets the hand with the notice. A release
before the event still casts the spell for its minimum time. An NPC's hand waits for the same event
of its own graph.

### Hand art and casting light

In OpenSky the player's hands follow these rules. An NPC's hand shows its art while it casts,
because NPC hands are only readied for a cast. The art and the light sit on the magic node of
the actor's posed skeleton: for the player in first person, the arms' skeleton. An actor with
no posed skeleton gets the light in front of its eye.

## Saving

The spellbook goes in the `SPLB` chunk ([save chunks](../formats/save.md#chunks)). Readied
hands are saved, and casts are not. A readied spell is a choice the player made. A charge in
progress is frame state, and restoring it would put the player back mid-cast with magicka already
spent. Nothing rejects a spellbook on content. Duplicates, a hand naming an unknown spell, and a
used-power entry for a forgotten spell are all cleaned up by the component's initializer.

## Script surface

Eight condition functions read a magic snapshot per actor
([conditions](../scripting/condition-records.md)).

Twelve Papyrus natives reach the spellbook and casting, `RemoteCast` among them
([spell natives](../scripting/papyrus-spell-natives.md)).

## Spell names

Without a string table, the record's own enum names stay.

## Skill and cost

The formulas are on [the Skyrim page](../../skyrim/magic/spellcasting.md#skill-and-cost). A staff
takes its charge by the same formula, unless its enchantment has a manual cost.

`SpellCostSettings.skillShare` takes the skill of each effect's own school. An effect whose school
is not a skill keeps its full cost.

No source gives either form of the area and range cost terms; it is OpenSky's reading of the
names. At the vanilla values neither changes a cost, so a stored cost stays as it is. A manual cost
is never changed.
