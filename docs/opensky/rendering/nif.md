---
type: Subsystem
title: NIF mesh reading
description: How OpenSky reads a NIF file - strings, blocks, the transposed matrices, the
  scene walk, geometry decoding, and the camera animation reader.
tags: [format, mesh, geometry, io]
---

# NIF mesh reading

The file layout is on [the Skyrim page](../../skyrim/formats/nif.md). This page covers how
OpenSky reads it.

## Strings

Strings follow the [string decoding](../decisions/string-decoding.md) policy. A garbage name
must not reject the mesh.

## Header and blocks

A version above 130 is rejected. The reader accepts only the little-endian endian byte (1).

Unknown or unneeded blocks (controllers, PhysX) are skipped by size, so OpenSky can walk
the file without knowing every block type. A block larger than the bytes left is an error, and
the caller skips the mesh.

## Shared node fields

Typed decoding rejects streams other than 83 and 100. The local transform is `T * R * S` with
column vectors (see [coordinates](../decisions/coordinates.md)).

### Matrix33 is transposed

OpenSky multiplies column vectors (`M * v`), and NIF multiplies row vectors. So OpenSky
transposes every `Matrix33` when it reads it. Reading each group of three floats as a row gives
the transpose directly.

Static meshes do not show the mistake, because their node rotations are almost all
identity. A skeleton does. Without the transpose, the bind pose from `skeleton.nif`'s nodes
disagrees with the same file's `NiSkinData` by up to about 10 units on a thigh, and with
`skeleton.hkx` by up to 61.9 units. With the transpose, the rig matches the NIF bind pose to
5.3e-5, and `rootParentToSkin * boneWorld * skinToBone` is the identity to 8e-6 for every
bone of a vanilla body. See [actor animation](../animation/actor-animation.md).

## Multi-bounds

Each mesh below a `BSMultiBoundNode` keeps that node's box. Every view tests it after the box of
the whole model, on the CPU and [on the GPU](gpu-culling.md). With nested nodes the nearest one counts.
A box with its own turn (`BSMultiBoundOBB`) becomes the smallest upright box around it. A skinned
mesh has no box. The mesh preview shows the boxes.

## NiSwitchNode

The mesh walk enters only the active child. An index past the child list draws nothing. The
bone hierarchy walk and the collision placement walk enter every child, because a bone
transform does not depend on which child draws.

## NiStringExtraData

OpenSky matches a `Prn` value to the bone whose name starts with it.

## BSBehaviorGraphExtraData

How OpenSky runs it: [object animation](../animation/object-animation.md).

## BSFurnitureMarkerNode

How OpenSky uses the markers: [furniture](../world/furniture.md).

## BSTriShape

OpenSky builds the vertex layout from the attribute flags. If the size it gets differs from
bits 0-3 of the vertex desc, the shape is rejected. This catches layouts OpenSky does not know.

### BSDynamicTriShape

OpenSky joins the positions in the tail with the `NiSkinPartition` vertex stream by vertex
index. A wrong byte count, bad values, or a different vertex count rejects the shape.

## NiTriShape

OpenSky reads the three `BSLODTriShape` counts so: falling counts are
taken as prefixes of the triangle list: level n draws the first `count[n]` triangles. Other
counts are taken as runs, and level n leaves out the last n runs. Counts that do not fit the
list give one level. This reading is OpenSky's; no source states it.

OpenSky turns an `NiTriShape` and its data into the same shape a `BSTriShape` gives, so it
draws, collides, and emits particles the same way.

## From scene graph to meshes

- The walk starts at the footer roots. It follows node children and composes
  `parent * local` down the tree. `BSTriShape`, `BSSubIndexTriShape`,
  `BSDynamicTriShape`, `NiTriShape`, and `BSLODTriShape` become meshes with their
  model-space transform.
- Every walk leaves the root's translation, rotation, and scale out, because a placed
  reference's transform replaces them. A model attached to an actor bone keeps them.
- Materials are shared by (shader property, alpha property) pair.
- Collision and controller blocks end the walk of their subtree.
- A shape or node named `EditorMarker` is dropped with its subtree, because the game does
  not draw it. A mesh with only editor-marker geometry has nothing to draw.
- A shape or node with the `NiAVObject` hidden flag (flags bit 0) is dropped with its
  subtree, because the game does not draw it.
- A shape with no shader property is dropped, because the game does not draw it. On the
  install, `openskycli gaps --only meshes` counts 7,916 such shapes.
- A shape named `CurrentPlane` or `CurrentPlane:<n>`, and the first child of a node named
  `CurrentPlane`, is dropped too. The collision decode keeps its transform and bound radius as a
  water current ([water physics](../../skyrim/physics/water-physics.md#current-planes)).
- A ref out of range, a loop, or depth above 64 is an error. A subtree used under two
  parents is allowed; only a loop on the current path is an error.
- Every scene walk (bind pose, meshes, particles, collision targets) uses one explicit work
  stack, not recursion. With recursion, the real depth limit was the thread's stack: a
  512 KB secondary thread, or the main thread under Address Sanitizer, ran out before depth
  64. The limit of 64 is again a rule about plausible files.

## Camera animation

OpenSky reads the first `NiCamera` block, walks up to the nearest node whose controller chain
holds a transform controller, and composes the camera offset under that node's keys. The
reader skips the top and bottom frustum floats. It ignores the scale keys of the
`NiTransformData`; [sequence](nif-sequences.md) playback applies them.

Between two keys OpenSky blends linearly: translations mix, quaternions slerp, and XYZ rotation
data mixes each angle, then applies X, then Y, then Z. A `BSFrustumFOVController` before the
transform controller sets the horizontal field of view the shot uses instead of the frustum's
value ([NIF controllers](nif-controllers.md)).
