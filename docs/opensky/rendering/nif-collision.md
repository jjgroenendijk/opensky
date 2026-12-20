---
type: Subsystem
title: NIF Havok collision in OpenSky
description: How OpenSky reads bhk collision objects into triangle lists and convex shapes,
  and the per-material split.
tags: [format, nif, havok, collision, geometry, physics]
---

# NIF Havok collision in OpenSky

OpenSky follows each collision object to its rigid body and shape graph. It turns the shapes
into triangle lists or simple convex shapes in engine units. The layouts and the game's rules
are on [the Skyrim page](../../skyrim/formats/nif-collision.md).

## Units

Multiplied by 70, the strips of `landscape\trees\treepineforestuprooted01.nif` spanned 170,000
units, and the fallen pine held the player in the air far from the tree.

## Collision object and body

On layers other than `SKYL_BIPED`, `SKYL_DEADBIP`, and `SKYL_BIPED_NO_CC`, OpenSky reports no
biped part, not 0. See [ragdoll self-collision](../physics/ragdoll-solver.md#self-collision).

## Shape phantoms

OpenSky reads the last float of the phantom transform as 1, because the matrix places the
phantom: with 0 there, the reference's own translation would drop out when the two matrices
multiply.

OpenSky turns a phantom into a body that is never solid and never simulated: both filter
copies are the phantom's filter, both responses are `RESPONSE_NONE` (3), and it has no mass.
So a phantom on layer 12 joins the per-cell trigger set like any trigger body.

## Shape graph

| Block | What OpenSky does |
| --- | --- |
| `bhkMoppBvTreeShape` | Follows the child. Skips the MOPP bytecode |
| `bhkListShape` | Follows each child |
| `bhkTransformShape`, `bhkConvexTransformShape` | Adds the `Matrix44`, follows the child |
| `bhkCompressedMeshShape` | Reads scale and data. Gives big triangles and chunks, below |
| `bhkPackedNiTriStripsShape` | Reads scale and `hkPackedNiTriStripsData` |
| `bhkNiTriStripsShape` | Reads scale and each `NiTriStripsData` |
| `bhkConvexVerticesShape` | Reads the radius, vertices, and planes. Builds the hull faces once per model, below |
| `bhkCylinderShape` | Reads the convex radius, the two end points, and the radius. Becomes a 12-sided convex prism |
| `bhkPlaneShape` | Reads the normal, the distance, and a bounding box. Becomes a quad clipped to the box |
| `bhkBoxShape` | Reads the convex radius and the half extents |
| `bhkSphereShape` | Radius |
| `bhkCapsuleShape` | End points and the larger of the stored radii |

OpenSky uses each convex plane only for its normal: the face is every point furthest along
that normal, within 0.02 units. The prism of a cylinder stands in for the round wall so the
convex path can collide with it; its sides lie on the cylinder.

An unknown shape type is counted. A broken collision root is recorded, and its sibling
roots still decode. The walk stops at depth 64 and rejects loops. Every ref, count, index,
strip, transform index, and triangle total is checked before use. The walk uses an explicit
work stack, like the scene walk in [NIF](nif.md).

### Convex radius

OpenSky grows each box, hull, and cylinder by its radius when it reads it:

- A box adds the radius to each half extent.
- A hull moves each face out along its normal, and each point to where its faces meet.
- A cylinder adds the radius to its own radius and to each end.

OpenSky groups the vertices of each face, sorts them around the center, and makes triangles
once per model.

## Triangle strips

A `Has Vertices` byte of 0 is an error for collision.

OpenSky keeps the collision of `dungeons\caves\green\epic\cavegemid01` where the data puts it.

## Surface material

Where a block stores several materials, OpenSky makes one shape per material. A material index
past the end of the table gives geometry with no material. The geometry is kept.
`NiTriStripsData`'s Material CRC is skipped. The per-material split works on real data.

`openskycli collision` checks every model of an exterior cell (see [CLI](../tools/cli.md)).
