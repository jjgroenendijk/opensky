---
type: File Format
title: FaceGen TRI expression container
description: FRTRI003 layout, named morph targets, and the HDPT records that link a face mesh to
  its TRI.
tags: [format, tri, facegen, morph, expression, hdpt]
---

# FaceGen TRI expression container

A `.tri` file holds morph targets for a head part. A morph target is a set of vertex
offsets, for example `Aah` for an open mouth. Skyrim's facial expressions use `FRTRI003`
files. Expressions use the base mesh shape and the named morph targets, not the
character-creation modifier tables, the modifier vertices, or the UV data.

Sources: NifTools PyFFI
[`tri.xml`](https://github.com/niftools/pyffi/blob/master/pyffi/formats/tri/tri.xml) and
its [`pyffi.formats.tri` decoder](https://github.com/niftools/pyffi/blob/master/pyffi/formats/tri/__init__.py)
for the file. xEdit dev-4.1.6
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
for the record links.

## Header

All integers are little-endian. The header is 64 bytes.

| Offset | Type | Meaning |
| --- | --- | --- |
| 0x00 | char[5] | `FRTRI` |
| 0x05 | char[3] | Version, `003` |
| 0x08 | int32 | Base vertex count |
| 0x0C | int32 | Triangle count |
| 0x10 | int32 | Quad count |
| 0x14 | int32 | Unknown count, used only to find later data |
| 0x18 | int32 | Unknown count, used only to find later data |
| 0x1C | int32 | UV count |
| 0x20 | int32 | Has UV, 0 or 1 |
| 0x24 | int32 | Morph target count |
| 0x28 | int32 | Modifier count |
| 0x2C | int32 | Modifier vertex count |
| 0x30 | int32[4] | Reserved or unknown |

## Body

The body follows the counts in this order:

1. Base vertices: `vertexCount` x 3 float32.
2. Modifier vertices: `modifierVertexCount` x 3 float32.
3. Triangles: `triangleCount` x 3 uint32 vertex indices.
4. Quads: `quadCount` x 4 uint32 vertex indices.
5. UVs: `uvCount` x 2 float32.
6. If has UV is 1: triangle and quad UV indices, in the same shapes as steps 3 and 4.
7. Named morph targets.
8. Character-creation modifiers.

## Named morph target

| Type | Meaning |
| --- | --- |
| uint32 | Length of the name, with its null byte |
| char[length] | UTF-8 name, ending with a null byte |
| float32 | Scale |
| `int16[vertexCount][3]` | Position offsets |

The offset of a vertex is `Float(component) * scale`. A target has one offset for every
base vertex. It is not sparse.

## How a face finds its TRI

The face `.nif` does not store the `.tri` path.

Vanilla examples:

| `HDPT` editor ID | TRI | Vertices |
| --- | --- | ---: |
| `MaleHeadNord` | `MaleHead.tri` | 898 |
| `FemaleHeadNord` | `FemaleHead.tri` | 996 |
| `MaleMouthHumanoidDefault` | `MouthHuman.tri` | 141 |
| `FemaleMouthHumanoidDefault` | `MouthHumanF.tri` | 141 |

The race's `PNAM` and `UNAM` FaceGen clamps, 5 and 3 on every vanilla race, have no reader. No
clamp applies to morph weights or to the race menu sliders.
