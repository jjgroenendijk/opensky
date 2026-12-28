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
| `bool RemoveSpell(Spell)` | 311 | Forgets a spell the script or a book added, and empties its hands. Always true | [RemoveSpell - Actor](https://ck.uesp.net/wiki/RemoveSpell_-_Actor) |
| `bool AddSpell(Spell, bool abVerbose = true)` | 278 | Teaches it. False if already known | [AddSpell - Actor](https://ck.uesp.net/wiki/AddSpell_-_Actor) |
| `Cast(ObjectReference akSource, ObjectReference akTarget = None)` | 277 | Casts the spell at once from `akSource` | [Cast - Spell](https://ck.uesp.net/wiki/Cast_-_Spell) |
| `RemoteCast(ObjectReference akSource, Actor akBlameActor, ObjectReference akTarget = None)` | 6 | As `Cast`. When the source is no actor, the blamed actor is the caster of the hit | [RemoteCast - Spell](https://ck.uesp.net/wiki/RemoteCast_-_Spell) |
| `bool HasSpell(Form)` | 72 | Whether the actor knows it, or its record lists the shout | [HasSpell - Actor](https://ck.uesp.net/wiki/HasSpell_-_Actor) |
| `Spell GetEquippedSpell(int aiSource)` | 40 | The spell ready at that source, or `None`. Source 2 gives a power | [GetEquippedSpell - Actor](https://ck.uesp.net/wiki/GetEquippedSpell_-_Actor) |
| `EquipSpell(Spell, int aiSource)` | 37 | Readies it, without teaching it | [EquipSpell - Actor](https://ck.uesp.net/wiki/EquipSpell_-_Actor) |
| `bool HasMagicEffect(MagicEffect)` | 31 | Whether an active effect on the actor comes from that `MGEF` | [HasMagicEffect - Actor](https://ck.uesp.net/wiki/HasMagicEffect_-_Actor) |
| `bool DispelSpell(Spell)` | 30 | Ends every effect that spell applied. Always true | [DispelSpell - Actor](https://ck.uesp.net/wiki/DispelSpell_-_Actor) |
| `UnequipSpell(Spell, int aiSource)` | 21 | Empties the place where that spell would go | [UnequipSpell - Actor](https://ck.uesp.net/wiki/UnequipSpell_-_Actor) |
| `DispelAllSpells()` | 16 | Removes every effect that can be dispelled | [DispelAllSpells - Actor](https://ck.uesp.net/wiki/DispelAllSpells_-_Actor) |
| `bool HasMagicEffectWithKeyword(Keyword)` | 8 | Whether such an effect has that keyword | [HasMagicEffectWithKeyword - Actor](https://ck.uesp.net/wiki/HasMagicEffectWithKeyword_-_Actor) |

## Where each goes

- Learning, forgetting, and readying go through the spellbook, so a scripted `AddSpell` is saved
  like reading a spell tome. A hand may hold a spell the actor does not know. Readying a hand
  works against worn equipment.
- Dispelling goes through the active effect runtime, so each removed effect gives back its modifier
  slot.
- `Spell.Cast`, `RemoteCast`, `Scroll.Cast`, and `DoCombatSpellApply` go through `ScriptCasts`, apart
  from the hand casts of `CasterRuntime`. It picks the targets of each delivery and lands them with
  the code a hand cast uses, so resistances, wards, and perks count. The world adapter aims a
  scripted shot.
- A concentration spell of a script is kept by its source, one for each. It applies once a second,
  as a held spell does, and its flame or beam is shown from the source. `InterruptCast` ends it. A
  save does not keep it.
- The effects of a script's cast show in the next frame step.
- `Preload` counts per spell. The models it names are read, parsed, and uploaded on the background
  load queue, in a mesh library of their own, and the effects library takes them over between two
  frames. `Unload` drops only loads that are not taken over yet. `PrecacheCharGen` answers at once,
  because the race menu loads its own art.
- The equip events of spells, powers, and shouts are read from the world-state journal, like those
  of items, so every way to ready a spell sends them.

Casting sources are xEdit's `wbCastingSourceEnum`: 0 Left, 1 Right, 2 Voice, 3 Instant.
