---
type: Game Behaviour
title: Actor resolution
description: "How the game turns a placed actor into a rendered one: template chains, visual parts, equipped items, the weapon attachment nodes, body weight, height, and armour texture swaps."
tags: [engine, actors, template, armor, facegen, weapon, streaming]
---

# Actor resolution

A placed actor (ACHR) names a base NPC_. Many fields of that NPC_ come from other records:
templates, the race, the outfit, and leveled lists. The record layouts are on
[actor records](../formats/actors.md) and [armor records](../formats/armor.md).

## Template chain

The game follows `TPLT` links. The template flags in `ACBS` decide which record supplies each
field group. The sources are the UESP NPC_ `ACBS` notes and the Creation Kit page "Template Data".

- Traits (`0x0001`): race, gender, skin, height and weight, voice type (`VTCK`), death item,
  head parts and face data, the far-away model `ANAM` and its distance, `DEST`, the sound
  level `NAM8`, the creature sounds with `CSCR` and `ACBS` `0x100`, and `ACBS` `0x80000`. `WNAM` is
  on the Creation Kit Traits tab, so it follows this flag. Neither source names `WNAM`; this is
  an inference.
- Stats (`0x0002`): the whole Stats tab — level, auto-calc, the health, magicka, and stamina
  offsets, speed, disposition, skills, `ACBS` `0x40000` and the bleedout override, and class
  (`CNAM`).
- Factions (`0x0004`): the `SNAM` run and `CRIF`. No open source says which flag owns
  `CRIF`. We group it with the memberships because both answer one question: is the actor a
  guard, and for whom? On the vanilla install, every NPC_ in `IsGuardFaction` has a `CRIF`
  that names a faction it is also a member of. 465 bases resolve to a crime faction.
- Spell list (`0x0008`): the spells and the perks.
- AI data (`0x0010`): the whole `AIDT` struct. Factions and AI data resolve in one walk,
  each on its own flag, because the hostility check reads both
  ([combat](../combat/loop.md)).
- AI packages (`0x0020`): the whole ordered `PKID` list. An empty local list is the answer
  when the flag is clear. See [package schedules](../ai/package-schedules.md).
- Base data (`0x0080`): the name, the short name `SHRT`, and the `ACBS` flags `0x2`
  (essential), `0x8` (respawn), `0x40`, `0x800` (protected), `0x2000`, `0x8000`, and
  `0x100000`.
- Inventory (`0x0100`): the default outfit (`DOFT`), the sleeping outfit (`SOFT`), the
  geared-up weapon count, and carried items, but not the death item.
- Script (`0x0200`): the `VMAD` scripts. This flag works differently from the others. The
  template's scripts are added to the `NPC_`'s own scripts, and one of the same name replaces
  the own one. The chain stops before a leveled list, and only its last `NPC_` adds scripts
  ([VMAD](../formats/vmad.md#header-and-scripts)). A placed actor runs them as well as the
  scripts in its own `ACHR` ([Papyrus world](../scripting/papyrus-world.md)).
- Default package list (`0x0400`): `DPLT` and the four override lists `SPOR`, `OCOR`,
  `GWOR`, and `ECOR`.
- Attack data (`0x0800`): the template's attacks, but only when they differ from the
  template race's attacks. An NPC left with no attacks uses its own race's.
- Keywords (`0x1000`): the template's `KWDA` replaces the whole list.
- `0x0040` has no reader.

The walk rules:

- Follow `TPLT` always. The flags choose fields, not links.
- A record passes a field up only while it has a `TPLT` and that field's flag is set. A set
  flag without a `TPLT` does nothing. The last record in the chain always supplies the field.
- At an LVLN, roll for the base at its encounter level and difficulty
  ([leveled lists](../items/leveled-lists.md)). When the chain ends in an LVLN, the flags
  that count are the bitwise AND of the flags of every NPC on the chain, and the unique flag
  (`0x20`) is cleared.

### Race for stats

The race is resolved twice. The traits race is the one the renderer uses. The stats race is
the `RNAM` of the record that supplied the stats, and the starting attributes come from it.
No source says which race the game uses for the attributes when the two differ. `Skyrim.esm`
answers it. With the traits race, 61 of 4,297 auto-calc records disagree with the values in
their own `DNAM`. With the stats race, 26 disagree, and all 26 come from one stale template
(see [actor values](../progression/actor-values.md)). The records that change are the skeleton,
draugr, and creature ones, where traits and stats give different races.

## Visual parts

The game turns a resolved appearance into models:

- Skeleton: the race `ANAM` for the gender.
- Skin: NPC_ `WNAM`, else race `WNAM`, then the ARMO, then its ARMAs that fit the race.
- Outfit: NPC_ `DOFT`, then the OTFT entries. An ARMO is used directly. An LVLI rolls for the
  actor's base, the same roll its inventory makes, so the drawn outfit is the carried one.
- An ARMA fits a race when its primary race matches or its extra-race list contains it. A race
  with an armour race (`RACE` `RNAM`) is tested as that race instead of itself.
- Model: `MOD2` for male and `MOD3` for female. If one is missing, use the other. Vanilla
  has male-only ARMAs that both genders wear (`StormCloakBootsAA`).
- First-person model: `MOD4` or `MOD5`, with the same gender fallback. A part without one is
  dropped in first person. It does not fall back to the third-person model, because that
  mesh is skinned to bones the first-person skeleton does not have
  ([behavior runtime](../animation/behavior-runtime.md)).

Slot masking: the slots of all worn ARMOs form one mask. A skin armature whose slots overlap
the mask is hidden, so no body geometry shows under clothes. An ARMA's own slots decide the
overlap; without them, the slots of its ARMO decide.

Draw order: all worn parts are sorted by ARMA priority, lowest first. Priority never hides a
part (see [armor records](../formats/armor.md)). The sort is stable, so ties keep resolution
order. It also reorders the armatures inside one ARMO. For example, Heimskr's
`ClothesMonkRobesHooded` `00107106` lists `MonkRobesAA` `000BAD04` (priority 15) before
`MonkHoodAA` `000BAD03` (priority 10). So the hood is drawn first.

## Equipped items

An actor that the game has changed has an equipped set. That set replaces the `DOFT` chain.
It does not add to it, because the starting equipped set already is the default outfit. An
empty set means an undressed actor, so the skin shows again.

## Carried items

An NPC also holds a weapon it carries in its `CNTO` list, beside its outfit.

In a fight the game scores every usable item again each second, unarmed and each bow and ammo
pair included, and fills both hands and the voice from the scores. A weapon whose type the race's
`VNAM` lacks is never chosen ([combat equipment choice](../combat/equipment.md)).

## Weapon attachment

A drawn weapon is a rigid model on a named bone. The bone names come from
`meshes\actors\character\character assets\skeleton.hkx`:

| bone | parent | use |
| --- | --- | --- |
| `Weapon` (43) | `NPC R Hand [RHnd]` | drawn right-hand weapon, and a drawn crossbow |
| `Shield` (42) | `NPC L Hand [LHnd]` | drawn left-hand shield, and a drawn bow |
| `Quiver` (60) | spine | quiver |
| `WeaponSword`, `WeaponAxe`, `WeaponDagger`, `WeaponMace` | pelvis | sheathed |
| `WeaponBack`, `WeaponBow` | spine | sheathed on the back. `WeaponBow` holds both a bow and a crossbow |

The node in `skeleton.nif` is spelled `WEAPON`, but the Havok rig spells it `Weapon`.

A shield model is rigid: it has no skin. Its `Prn` extra data names `SHIELD`, as a sword names
`WeaponSword` ([NIF](../formats/nif.md#nistringextradata)).

Any other worn model with no skin and a `Prn` hangs from that bone the same way. The vampire
lord's cape, `meshes\actors\vampirelord\character assets\vampirecape.nif`, is one plain
`BSTriShape` with no skin, and its `Prn` names `NPC Spine2 [Spn2]` (read on the install). The
game's cape cloth starts only on a
cape whose geometry has dynamic vertices (`BSDynamicTriShape`), so the vanilla cape does not
swing in the game either.

An `AMMO` model holds the quiver with its arrows under the node `ArrowQuiver`, and the arrow on
the string (`Arrow:0`) beside it. Its `Prn` names `QUIVER`. On the ground the same model shows
[as many arrows as the pile has](../items/dropped-items.md#arrows-and-bolts-on-the-ground).

The vanilla skeleton (`skeleton.nif`) has no node for a shield on the back. So a sheathed shield
stays on the arm, as in the game. Vanilla has no left-hand sheath nodes either.

Worn armour and the actor's weight [move the sheathed weapons
outward](../animation/weapon-adjust.md).

A bow is skinned to its own `Bow_*` bones, which bend the string while the bow is drawn. The
actor's skeleton has none of them. They are moved by [the bow's own behaviour
graph](../animation/weapon-adjust.md#the-bow-string).

## Body weight

Many body and armour models come in pairs: `_0.nif` is the thin body and `_1.nif` the heavy
one. Both files have the same shapes and the same vertex order, so the game blends them vertex
for vertex. The weight is `NPC_ NAM7`, 0 to 100, a Traits-tab field that follows the template
chain like the head parts.

An ARMA names the heavy file: `IronCuirassAA` `MOD2` is `Armor\Iron\Male\CuirassLight_1.nif`,
and the archive holds `cuirasslight_0.nif` beside it.

```text
w = weight / 100
vertex = _0 vertex x (1 - w) + _1 vertex x w
```

The weight is not rounded. Weight 0 uses only the `_0` file, and weight 100 only the `_1` file. The
blend needs the weight-slider byte of the addon to be 2 or more for that sex. Without it, or when
the other file is missing, the game draws the file that the record names.

The game keeps each blended model under a name made of the weight in whole percent, the addon, the
armour, and the sex. So two actors of weight 50.2 and 49.8 can share the model that was built first.

The weight blend is the only body morph the game has. Heads add the race and chargen morphs
(head part assembly).

## Height

An actor's height is its own `NPC_` `NAM6` value times its race's height for its sex, from
`RACE` `DATA` ([actors format](../formats/actors.md)). `NAM6` is a Traits-tab field, so it follows
the `useTraits` template link like the face. A missing or zero value counts as 1.

```text
full scale = reference scale x NAM6 height x race height for the sex
```

The reference scale is held between 0.01 and 10. The full scale has no limit of its own.

Example: a Nord man with `NAM6` 1.05 and the `NordRace` male height 1.03 has height 1.0815. Over a
reference scale of 1, he draws 5 % taller than a Nord with `NAM6` 1.

The full scale multiplies these things:

- The drawn model, so the skeleton, the body, the head, and what the actor wears grow together.
- The walk and run speeds, so a taller actor walks faster by the same factor.
- The jump height, for every actor.
- The collision shape and the step height of some actors only. An adult person keeps the plain shape
  ([size and scale](../physics/character-shapes.md#size-and-scale)).

### The player

The player follows the same rules as an NPC. The player record has height 1, so the race decides:

| Race | Male | Female |
| --- | --- | --- |
| Nord | 1.03 | 1.03 |
| High Elf | 1.08 | 1.08 |
| Orc | 1.045 | 1.045 |
| Wood Elf | 0.98 | 1.0 |
| Breton, Khajiit | 1.0 | 0.95 |
| Argonian | 1.01 | 1.0 |
| Redguard | 1.005 | 1.0 |
| Imperial, Dark Elf | 1.0 | 1.0 |
| `DLC1VampireBeastRace` | 1.08 | 1.0 |
| `WerewolfBeastRace` | 1.13 | 1.0 |

The third-person model gets the full scale each time it is loaded. A race change loads the new
race's model with its new scale. So does picking a race or a sex in the race menu.

A separate step sets the scale of both skeletons and builds the movement capsule again. It runs
after the load of a `SetRace` call, on a move of the weight slider, and when the race menu takes off
the player's clothes and puts them back. It is the only step that scales the [first-person
skeleton](../camera/first-person.md#anchoring-the-rig).

The [third-person camera](../camera/player-camera.md#the-third-person-pivot) does not follow the
scale.

## Armour texture swaps

An ARMA model carries alternate textures in `MO2S` (male) and `MO3S` (female), in the same layout
as a static's `MODS` ([armor](../formats/armor.md)). Each entry names a shape in the mesh and a
`TXST`. The `TXST` diffuse and normal paths are the textures of that shape. An entry whose `TXST`
is missing keeps the shape's own textures, as on a static.
