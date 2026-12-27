---
type: File Format
title: NIF extra data
description: The NiExtraData blocks of Skyrim SE meshes and their layouts.
tags: [format, mesh]
---

# NIF extra data

An extra data block is a named value that a scene object carries. A node lists its extra
data refs in its shared `NiObjectNET` fields ([NIF](nif.md#shared-node-fields)).
The game reads the root node's extra data when it loads a model, for example the `BSX`
flags and the `INV` inventory marker.

Reference: NifTools [`nif.xml`](https://github.com/niftools/nifxml/blob/develop/nif.xml),
develop commit `292bb9403cbf4052c58d66e80906b6bde1700779`. Every block below starts with the
`NiExtraData` name, a uint32 string-table index (-1 is none). The layouts were confirmed by
decoding every block of every vanilla mesh with the same decoder and reporting a block whose
bytes are not used up exactly.

`NiStringExtraData`, `NiTextKeyExtraData`, `BSBehaviorGraphExtraData`, and
`BSFurnitureMarkerNode` are on the [NIF](nif.md) page.

## Layouts

After the name:

| Block | Fields |
| --- | --- |
| `NiIntegerExtraData` | uint32 value |
| `BSXFlags` | uint32 flags, below |
| `NiFloatExtraData` | float32 value |
| `NiBooleanExtraData` | uint8 value |
| `NiStringsExtraData` | uint32 count, then that many `SizedString` |
| `NiBinaryExtraData` | uint32 count, then that many bytes |
| `BSInvMarker` | uint16 x 3 rotation in thousandths of a radian, float32 zoom |
| `BSBound` | float32 x 3 centre, float32 x 3 half size |
| `BSDistantObjectLargeRefExtraData` | uint8 large reference flag |
| `BSDecalPlacementVectorExtraData` | float32 value, uint16 block count, then blocks |
| `BSBoneLODExtraData` | uint32 count, then pairs of uint32 distance and string index |

A decal placement block is a uint16 vector count, then that many points (float32 x 3),
then the same number of normals (float32 x 3).

## BSX flags

`nif.xml` `BSXFlags`, by bit: 0 animated, 1 Havok, 2 ragdoll, 3 complex, 4 add-ons, 5
editor marker, 6 dynamic, 7 articulated, 8 needs transform updates, 9 external emittance,
10 magic shader particles, 11 lights, 12 breakable.

Bit 4 says the model holds add-on nodes. The condition function `CanHaveFlames` reads it
(<https://ck.uesp.net/wiki/CanHaveFlames>).

## Inventory marker

`BSInvMarker` sets how the inventory menu turns and zooms a model. `nif.xml` stores the
three angles as uint16 values, in thousandths of a radian: vanilla values are at most 6283,
which is 2 pi in thousandths. The game turns each axis the opposite way from a plain rotation
and combines them as X times Y times Z, so a model's point turns about Z first, then Y, then X.
The result replaces the model's own turn. The [item preview](../ui/item-preview.md) and the
[3D book](../ui/books.md#placement-and-lights) use the same turn; the book adds its lean.
The zoom multiplies the size the menu fits the model to.

## Add-on nodes

A `BSValueNode` is an `NiNode` with a uint32 value and a uint8 flags byte (bit 0 billboard
world Z, bit 1 use player adjust). The value is the `DATA` index of an `ADDN` record
(<https://ck.uesp.net/wiki/AddOnNode>). The wiki gives examples: `CWFXCatapultProjectile.nif`
uses indices 5, 6, 71, and 74.

With the [`ADDN`](visual-effects.md#addn) flag `0x1`, as in all vanilla records, the node becomes a
birth place of the record's shared particle system. Without the flag, the game places a copy of the
model at the node. The kind of model that holds the node decides what it gets:

| Model | Shared particles | Own copy |
| --- | --- | --- |
| Placed reference, [hazard](../magic/hazard-looks.md) | With `BSXFlags` bit 4 | With `BSXFlags` bit 4 |
| Worn or held item | Yes | With `BSXFlags` bit 4 |
| Projectile | With `BSXFlags` bit 4 | No |
| Impact, the one-shot model of an explosion, water splash | Yes | No |
| Hit art and casting art | No | No |

Each new particle takes the node's place, rotation, and scale at its birth, so the births follow a
node that a sequence moves. A living particle of a world-space system flies on from where it was
born, also when the model with the node is gone. A hidden node gives no births, and a hidden branch
of a model is skipped. With flag bit 0 the node keeps zero world rotation.

## What uses the rest

- `BSBound`, with the extra data name `BBX`, is the object box of any reference whose model has it:
  the centre minus and plus the half size. Without it the box is the base record's `OBND`. Body
  height, body radius, the water depth on a body, and the body points use this box.
- `BSDistantObjectLargeRefExtraData` belongs to object LOD. A shape whose flag is not 0 switches off
  the segment of a cell while the game shows real large references there. It does not choose the
  large references.
- `BSDecalPlacementVectorExtraData` has the name `DVPG`, and at most 8 blocks of at most 8 vectors.
  The first list holds points and the second unit directions. The game never reads them to place a
  decal. It only keeps the block on a worn model and moves it to the skeleton node `Weapon`.
- `BSBoneLODExtraData` gives the camera distance at which each bone stops animating.
