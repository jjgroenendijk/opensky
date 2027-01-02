---
type: Subsystem
title: Actor resolution
description: "How OpenSky turns a placed actor into a rendered one: the resolvers, the equipped and carried items, the weapon attachment, body weight, assembly, and per-cell accounting."
tags: [engine, actors, template, armor, facegen, weapon, streaming]
---

# Actor resolution

The game's rules are on [the Skyrim page](../../skyrim/actors/actor-resolution.md). This page
explains how OpenSky walks those links and builds the actor's models.

The steps run in order on the cell build queue: collect the ACHRs, resolve the templates,
resolve the visual parts, then assemble the models.

## Template chain

`ActorTemplateResolver` follows `TPLT` links by the rules on the Skyrim page. Its walk adds these
rules:

- Every resolved field records which NPC_ supplied it.
- A loop, a dangling FormID, or an empty list throws an error.

## Visual parts

`ActorVisualResolver` turns a resolved appearance into models by the rules on the Skyrim page.
A broken outfit, skin, or race chain throws an error. OpenSky never silently shows a naked
actor. A missing optional part is skipped with a reason, so every part is counted.

## Equipped items

Each equipped FormID becomes one of three things:

- an ARMO: a worn part, with the same ARMA choice and slot masking as an outfit. A shield
  becomes an attachment (below);
- a WEAP with a `MODL`: an attachment (below);
- an AMMO: the quiver, an attachment on `Quiver` (below);
- anything else: a skipped part with the reason `unrenderableEquipment`.

An equipped set never throws. A script can equip a token item, and that is normal. A cell
rebuild picks up equipment changes ([runtime state](../saves/runtime-state.md)).

## Carried items

An NPC also holds a weapon it carries in its `CNTO` list, beside its outfit. Out of combat
OpenSky picks it once at load:

1. One weapon that fits the hands the outfit leaves free. A shield in the outfit leaves room for a
   one-handed weapon only. The weapon with the highest score wins, by [the game's
   rules](../../skyrim/items/inventory-equipment.md#what-an-npc-wears). Faendal's `csHumanMissile`
   has melee 0.83 and ranged 3.2, so he holds his hunting bow, not his dagger. An NPC with no
   combat style counts both multipliers as 1. A staff is never picked here.
2. A bow brings the first carried arrows in the list, and a crossbow the first bolts. Arrows
   without a bow stay carried.
3. Carried armour stays in the pack. Only a teammate wears it, after a trade with the player
   ([what an NPC wears](../items/inventory-equipment.md#what-an-npc-wears)).

The inventory baseline equips the same picks, so combat and the inventory menu see the
weapon that is drawn. Lydia (`HousecarlWhiterun`) carries a `SteelSword`, so she wears it at
the hip.

A new choice in a fight goes through the normal queued equip, not forced and with its sounds, and
the NPC then draws its weapons.

## Weapon attachment

The bone names, the sheath nodes, and the rigid models are on [the Skyrim
page](../../skyrim/actors/actor-resolution.md#weapon-attachment). The bone names are read with
`openskycli skeleton`, and the skeleton nodes with `openskycli nif`. The NIF bone lookup ignores
case.

A weapon is always skinned to a hand node. While it is sheathed, the pose places that hand node
on the sheath node, so a draw or a sheathe needs no rebuild:

| item | drawn | sheathed |
| --- | --- | --- |
| one-handed weapon | `Weapon` | `WeaponSword`, `WeaponDagger`, `WeaponAxe` or `WeaponMace` |
| two-handed weapon, staff | `Weapon` | `WeaponBack` |
| bow | `Shield` | `WeaponBow` |
| crossbow | `Weapon` | `WeaponBow` |
| second one-handed weapon (dual wield) | `Shield` | its type's sheath node |
| worn shield (slot 39) | `Shield` | `Shield` |
| arrows, bolts | `Quiver` | `Quiver` |
| hand-to-hand, unknown type | `Weapon` | `Weapon` |

A shield is an attachment: an ARMO whose `ETYP` takes a hand becomes an attachment on `Shield`, not
a part skinned to the body. A rigid model drawn as a body part sits at the actor's origin, which put
the shield at the feet.

The vampire lord's cape rides the upper spine and stays rigid. The quiver draws only the
`ArrowQuiver` branch, so no loose arrow hangs at the back. The sheath node comes from the WEAP
`DNAM` animation type. A weapon whose equip slot is the left hand, or a second one-handed weapon,
rides `Shield`. The player draws on the `BeginWeaponDraw` and `BeginWeaponSheathe` clip annotations
([melee combat](../combat/melee.md)). An NPC's graph
hears a draw when its fight starts or its package holds the weapon drawn, and its weapon moves on
the same annotations.

A dual-wielded pair of the same type shares one sheath node and overlaps.
A scene bakes placement transforms when it is built. The only transform that changes each
frame is GPU skinning. So `RigidAttachment` turns the weapon into a skinned mesh with one
bone, named after the attachment node. The actor's animation then moves it. With the shader
rule `world = modelMatrix * (bone * v)` and `modelMatrix = actorTransform * meshLocal`:

```text
rootParentToSkin   = meshLocal⁻¹
skinToBoneMatrices = [meshLocal]
bindPoseMatrices   = [meshLocal⁻¹ · restTransform · meshLocal]

world = actorTransform · meshLocal · meshLocal⁻¹ · boneWorld · meshLocal · v
      = actorTransform · boneWorld · (meshLocal · v)
```

The bind matrix uses the node's rest transform, so a weapon that is not animated still sits
in the hand.

A bow keeps the weights of its own bones. Each of them hangs from the node at its rest place, and
the bow's graph moves them there ([effect graphs](../animation/effect-graphs.md)). The palette is
then `skinToBone[i] = ownBone[i] · skinToBone[i]`, with the node as the bone. An attachment has no
bounds and is never culled, because the model's bounds are at the weapon origin, not in the hand.

An equipment change mid-animation continues the clip; it does not restart it. The animation
clock does not reset on a cell rebuild, and actors are posed before each draw.

## Body weight

A part whose model path ends in `_1.nif` loads its `_0.nif` sibling too, when the weight-slider byte
of its addon is on for the actor's sex. Each position and normal
moves from thin to heavy by the weight. A shape whose vertex count differs between the two files
keeps the heavy vertices, and a missing sibling keeps the heavy model.

The weight is not rounded, so the cache holds one copy of a body for each weight in use. The game
shares a model between weights that round to the same percent; OpenSky does not, because the shared
model would then depend on which actor loads first. An actor with no `NAM7` reads as 50; no source
gives the game's default.

## Height

`openskycli game state actors` reports each actor's `height`.

## Armour texture swaps

The resolver reads the `TXST` diffuse and normal paths, and the mesh loads with those textures on
that shape.

## Assembly

`ActorAssembler` loads the models for one actor:

- Load the race skeleton once. A missing skeleton is a skipped part with a reason.
- Load outfit parts first, then the visible skin parts, then the FaceGen head. The mesh
  cache key is the path plus the skeleton.
- Place every part with the ACHR position, rotation, and `XSCL` scale. The part bounds join
  into one world box.
- A posed actor is culled by the sphere around its posed bones, as the game culls it
  ([actor culling](../rendering/actor-culling.md)). Until its first pose, every part is
  culled with one cube around the root, whose half size is the farthest bind-pose corner of
  any part. A part's own box would hold only its bind pose, which a seated head or hand
  leaves.
- An actor with at least one body or head model renders. An actor with no model fails with
  `noCoreGeometry`.

The FaceGen head paths are on [actor records](actors.md). Expression morphs are on
[face morphs](face-morphs.md).

## Streaming and accounting

`CellSceneBuilderActors` collects the ACHRs a cell owns: its persistent and temporary
children, plus, in an exterior, the worldspace-persistent ACHRs whose position is in the
cell. The resolvers are built once, on the first cell with actors. Actor meshes belong to the
cell and are freed with it; skeletons stay loaded.

Each cell counts its actors exactly:

```text
discovered = rendered + disabled + failed
```

`disabled` is an ACHR with the "initially disabled" flag. `failed` is a malformed record, a broken
chain, or an actor with no geometry. Every failure has a reason string (`ACHR <id>: <why>`), and
`failed` must equal the number of reasons. The fly-path gate, `FlyPathGateRealDataTests`, checks
both rules ([benchmark](../tools/benchmark.md), [cell streaming](../world/cell-streaming.md)).

## Commands

- `openskycli record` and `openskycli vfs ls` show an `ARMA` and the archive files beside the model
  it names.
