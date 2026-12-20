---
type: Subsystem
title: Papyrus spell natives
description: Which spell natives OpenSky registers, where each one goes, and how it handles casting
  sources.
tags: [engine, papyrus, magic]
---

# Papyrus spell natives

The game's rules are on [the Skyrim page](../../skyrim/scripting/papyrus-spell-natives.md).

These natives sit on [spellcasting](../magic/spellcasting.md) and [active effects](../magic/active-effects.md),
through [the world bridge](papyrus-activation.md#the-world-bridge).

Which natives are registered was measured, not chosen. The native census over the install's
compiled scripts ranks every native by call sites, and the magic head of that list is what is
registered. The counts are the References column.

| Native | References | What it does | Source |
| --- | ---: | --- | --- |
| `bool RemoveSpell(Spell)` | 311 | Forgets the spell and clears any hand holding it | [RemoveSpell - Actor](https://ck.uesp.net/wiki/RemoveSpell_-_Actor) |
| `bool AddSpell(Spell, bool abVerbose = true)` | 278 | Teaches it. False if already known | [AddSpell - Actor](https://ck.uesp.net/wiki/AddSpell_-_Actor) |
| `Cast(ObjectReference akSource, ObjectReference akTarget = None)` | 277 | Casts the spell at once from `akSource` | [Cast - Spell](https://ck.uesp.net/wiki/Cast_-_Spell) |
| `RemoteCast(ObjectReference akSource, Actor akBlameActor, ObjectReference akTarget = None)` | 6 | As `Cast`, with the blamed actor as the caster of the hit. A source that is no actor casts as the blamed actor | [RemoteCast - Spell](https://ck.uesp.net/wiki/RemoteCast_-_Spell) |
| `bool HasSpell(Form)` | 72 | Whether the actor knows it | [HasSpell - Actor](https://ck.uesp.net/wiki/HasSpell_-_Actor) |
| `Spell GetEquippedSpell(int aiSource)` | 40 | The spell ready at that source, or `None` | [GetEquippedSpell - Actor](https://ck.uesp.net/wiki/GetEquippedSpell_-_Actor) |
| `EquipSpell(Spell, int aiSource)` | 37 | Readies it, teaching it first if needed | [EquipSpell - Actor](https://ck.uesp.net/wiki/EquipSpell_-_Actor) |
| `bool HasMagicEffect(MagicEffect)` | 31 | Whether a spell acting on the actor can apply that `MGEF`: an active effect, or an effect of a carried ability, disease, or addiction | [HasMagicEffect - Actor](https://ck.uesp.net/wiki/HasMagicEffect_-_Actor) |
| `bool DispelSpell(Spell)` | 30 | Removes every effect that spell applied | [DispelSpell - Actor](https://ck.uesp.net/wiki/DispelSpell_-_Actor) |
| `UnequipSpell(Spell, int aiSource)` | 21 | Clears that hand, only if it holds the spell | [UnequipSpell - Actor](https://ck.uesp.net/wiki/UnequipSpell_-_Actor) |
| `DispelAllSpells()` | 16 | Removes every effect that can be dispelled | [DispelAllSpells - Actor](https://ck.uesp.net/wiki/DispelAllSpells_-_Actor) |
| `bool HasMagicEffectWithKeyword(Keyword)` | 8 | Whether such an effect has that keyword | [HasMagicEffectWithKeyword - Actor](https://ck.uesp.net/wiki/HasMagicEffectWithKeyword_-_Actor) |

## Where each goes

- Learning, forgetting, and readying go through the spellbook, so a scripted `AddSpell` is saved
  like reading a spell tome. Readying a hand works against worn equipment.
- Dispelling goes through the active effect runtime, so each removed effect gives back its modifier
  slot.
- `Spell.Cast` goes through the caster, so it applies the effect list with the same code a player's
  cast uses.

Casting sources are xEdit's `wbCastingSourceEnum`: 0 Left, 1 Right, 2 Voice, 3 Instant.
