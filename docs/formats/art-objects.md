---
type: File Format
title: Art objects (ARTO)
description: Layout of Skyrim SE ARTO records and the magic-effect and dual-cast links that
  name them.
tags: [format, plugin, records, magic]
---

# Art objects

An `ARTO` art object is a model that the magic system attaches to something: the hands of a
caster, the body of a target, or an enchanted weapon. The record holds only the model and what
kind of art it is. The effect that uses it is on [magic records](magic-records.md).

Sources: UESP "Skyrim Mod:Mod File Format/ARTO"
(<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/ARTO>) and xEdit `dev-4.1.6`
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/9fb016884bec138ea6c7b872cec831537d464c3e/Core/wbDefinitionsTES5.pas)
(`wbRecord(ARTO, ...)` at line 7446). All integers are little-endian.

## Fields

| field | type | meaning |
| --- | --- | --- |
| `EDID` | zstring | editor ID |
| `OBND` | 6 x int16 | bounds |
| `MODL` | zstring | model path, relative to `meshes/` |
| `MODT`, `MODS` | bytes | model texture hashes and alternate textures; not read |
| `DNAM` | uint32 | art type (below) |

Art type, from the xEdit enum:

| value | meaning |
| --- | --- |
| 0 | magic casting |
| 1 | magic hit effect |
| 2 | enchantment effect |

The game keeps the art type and no rule reads it.
An unknown value is kept as its number. A field that is too short is counted as malformed and
the rest of the record still decodes.

## Links that name an ARTO

| record | where | meaning |
| --- | --- | --- |
| `MGEF` | `DATA` offset `0x5C` | casting art |
| `MGEF` | `DATA` offset `0x60` | hit-effect art |
| `MGEF` | `DATA` offset `0x74` | enchant art |
| `DUAL` | `DATA` offset `0x0C` | hit-effect art of a dual cast |

The hit shader and the hit-effect art are each chosen on their own:

1. On a dual cast, a non-empty `DUAL` link wins.
2. Else, when the `MGEF` names hit visuals (`DATA` offset `0x78`, an `RFCT`), the `RFCT`'s shader
   or art is used, even when that field is empty.
3. Only an `MGEF` with no hit visuals uses its own hit shader and hit-effect art.

Example: an `RFCT` with art and no shader gives the hit its art and no shader at all. Of the
`RFCT` flags only `0x1` (rotate to face target) is read: the hit art then turns to face the caster.
Every frame, the art's +Z axis points from the hit actor's centre to the caster's centre, a full
3D direction that replaces the art's world orientation. An actor's centre is its feet plus half
its height, or its feet when dead; an object's is its model's position. The roll around +Z
follows the world axes. When the two points meet, the art takes the plain world orientation. When
the caster is gone, the art keeps its last orientation.

OpenSky follows this order for the hit shader and the hit-effect art, and turns the hit art to
face the caster. `openskycli game state` names what each effect faces under `facing`.

The `DUAL` record counts only when the spell is dual cast. Each non-empty `DUAL` link then
replaces the effect's own projectile, explosion, hit shader, hit-effect art, and impact data set
([spellcasting](../engine/spellcasting.md)). The `DUAL` impact data set covers every projectile
impact, a cone's ground marks too. An area explosion's impacts come from its `EXPL`, so a dual
cast changes them only through the `DUAL` explosion.

`MGEF DATA` offset `0x6C` is the dual-cast art. It names a `DUAL`, not an `ARTO`. Each link
resolves relative to the plugin that wrote it, like every other FormID link.

## Particle arrays

An art model can name attach techniques in the `AttachT` string extra data on its root. One of
them, `PArrayOnHand`, turns the art's particle emitters into a particle array on the target:

- An entry may carry an argument after `&`.
- The target's model can override an entry with extra data named `AttachT_<entry>`, where a
  space is written `%SPC%`, `[` is `%LBR%`, and `]` is `%RBR%`.
- The technique collects only the `BSPSysArrayEmitter` modifiers of the art model's
  `NiParticleSystem` blocks. Other emitters keep emitting as before.
- It walks the target model from the parent of the art's attach node: the hand bone for casting
  art, and the scene node above the model's root for art on a reference. Each node it meets,
  an `NiNode` or a subclass, becomes a source of each array emitter. The emitter's own emitter
  object is skipped. The mode that picks which objects count is not stored in the NIF; the
  technique always uses the nodes-only mode.
- It skips a node named in `sParticleArrayAttachExcludeList` (`Node1,Node2,Node3` in
  `Skyrim.esm`), but still walks that node's children. The list is split on commas only, so
  " Node2" with its space does not match `Node2`. Names are compared through the engine's shared
  name table, which likely ignores case. The list is read again each time the technique starts.

An array emitter also fills its own sources when its model loads: the children of its emitter
object. At birth a particle picks one source at random, all equally likely. Its position is
`parent + t x (source - parent)` in world space, with `t` uniform from 0 to 1, where `parent`
is the source's parent node; a source with no parent gives its own position. The position is
divided by the particle system's world scale when that scale is not 0 or 1. The velocity is not
turned. With no source, the particle is born at the system's origin. When the technique stops,
every source is cleared, the emitter's own too. There is no cap on sources, no duplicate check,
and no refresh while the art plays.

No vanilla effect model under `meshes\effects` or `meshes\magic` holds a `BSPSysArrayEmitter`.

## Confirmed on the real install

The five masters (`Skyrim.esm`, `Update.esm`, `Dawnguard.esm`, `HearthFires.esm`,
`Dragonborn.esm`) carry 318 ARTO records, and all of them decode. By art type: 80 magic
casting, 225 magic hit effect, 13 enchantment effect. No record has an unknown type. 314
records carry `MODT`, which OpenSky does not read; no other field is left unread. The game does
not use it either: it preloads hashed textures only for the base of a placed reference, and an
art object is never one.

The MGEF and DUAL records of the same files hold 1,046 non-null ARTO links. Every one
resolves in the art-object store. Examples: `AbsorbBlueHandFX01` is casting art,
`AbsorbSpellHitEffect01` is hit-effect art, and `BoundSwordEnchEffects` is enchantment art.
