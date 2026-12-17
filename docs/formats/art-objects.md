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

## Attach techniques

An art model can name attach techniques in an `NiStringsExtraData` block named `AttachT` on its
root. Each string of the array is one entry. The game never splits a string and does not trim
spaces. A single-string `NiStringExtraData` named `AttachT` is ignored.

- The first `&` in an entry splits it into a name and an argument, but only when at least one
  character follows the `&`. `NamedNode&Hand&X` is `NamedNode` with argument `Hand&X`;
  `PArrayOnHand&` keeps its `&` and so matches no technique.
- Technique names are looked up through the engine's shared name table, which likely ignores
  case. An unknown name does nothing.
- The argument is one slot for the whole model, so a later entry without `&` likely still sees
  the argument of an earlier entry.

The target's race can replace an entry. For casting art the race is the caster's; for a hit
effect it is the target's. The game builds the text `AttachT_` plus the entry, argument
included, with each space written `%SPC%`, each `[` `%LBR%`, and each `]` `%RBR%`. The first
keyword in the race's `KWDA` whose editor ID starts with that text, compared with case, wins.
One character after the prefix is skipped, and the rest replaces the whole entry, then the `&`
split runs on it. The rest is not decoded. For example, `AttachT_PArrayOnHand_NamedNode&Foo`
turns the entry `PArrayOnHand` into `NamedNode&Foo`. A keyword with nothing after the skipped
character gives no replacement. No vanilla keyword holds `AttachT`.

There are four techniques. After all entries run, an art model that no technique placed under a
node, and that has children, goes under the attach node.

- `PArrayOnHand`: see [Particle arrays](#particle-arrays). It ignores the argument.
- `NamedNode&<name>`: searches the attach node and everything under it for an object with that
  name. A node found takes the art; with no such object, the attach node takes it. An object
  that is not a node, or no argument, does nothing.
- `HavokGeometry`: adds the art model's collision to the physics world of the target's cell, in
  the target actor's collision group.
- `MultiTechnique`: runs only when the root's `AttachT` holds one string and every child of the
  root has its own `AttachT`. Each child then runs its own techniques as an art model. A child
  whose techniques work gets an identity local transform, and moves onto the attach node when
  it is still under the art root.

`AttachLight` is not a technique: it names the node in the art model that holds the light of a
hit effect.

## Particle arrays

`PArrayOnHand` turns the art's array emitters into a particle array on the target:

- The technique collects only the `BSPSysArrayEmitter` modifiers of the art model's
  `NiParticleSystem` blocks. Other emitters keep emitting as before. A `BSPSysArrayEmitter` is a
  volume emitter with no fields of its own.
- It walks the target from the parent of the art's attach node. For casting art the attach node
  is the hand's magic node, so the walk starts at the hand bone. Hit-effect art attaches only to
  an actor; its attach node is the root of the actor's whole loaded 3D, for the player the first-
  or third-person model in use when the effect starts. The walk then starts at the scene node
  above that root, so it covers the skeleton, the body, and the worn models, and likely the other
  objects under the same scene node.
- Each node it meets, an `NiNode` or a subclass, becomes a source of each array emitter. The
  emitter's own emitter object is skipped. The mode that picks which objects count is not stored
  in the NIF; the technique always uses the nodes-only mode.
- It skips a node named in `sParticleArrayAttachExcludeList` (`Node1,Node2,Node3` in
  `Skyrim.esm`), but still walks that node's children. The list is split on commas only, so
  " Node2" with its space does not match `Node2`. Names are compared through the engine's shared
  name table, which likely ignores case. The list is read again each time the technique starts.
- The node list is read once, when the technique starts. Each source keeps a live link to its
  node, so a particle is born where the node is now. A node added later, such as armour put on
  after the start, never becomes a source; a node removed from the scene stays a source at its
  last position. The source count is a 16-bit number.

An array emitter also fills its own sources when its model loads: the children of its emitter
object. At birth a particle picks one source at random, all equally likely. Its position is
`parent + t x (source - parent)` in world space, with `t` uniform from 0 to 1, where `parent`
is the source's parent node; a source with no parent gives its own position. The position is
divided by the particle system's world scale when that scale is not 0 or 1. The velocity is not
turned. With no source, the particle is born at the system's origin. When the technique stops,
every source is cleared, the emitter's own too. There is no duplicate check.

No vanilla effect model under `meshes\effects` or `meshes\magic` holds a `BSPSysArrayEmitter`.
In the vanilla meshes, `NamedNode` appears in about 180 art models, `MultiTechnique` in 37, and
`HavokGeometry` in 4.

### Differences in OpenSky

- OpenSky reads `PArrayOnHand` only. It walks the actor's posed skeleton, not the worn models or
  other objects under the scene node, and it takes the node list each frame, so bones added
  later count too.
- OpenSky does not feed race keywords to the entry override yet.
- A particle on a target line is placed at the world point, without the division by the world
  scale.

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
