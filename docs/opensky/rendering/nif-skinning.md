---
type: Subsystem
title: NIF skinning
description: How OpenSky reads skin blocks, picks a bone index space, builds the bind pose,
  and poses skinned trees.
tags: [format, mesh, skinning, skeleton, geometry]
---

# NIF skinning

The block layouts are on [the Skyrim page](../../skyrim/formats/nif-skinning.md). See
[actor animation](../animation/actor-animation.md) for how the pose is applied.

## NiSkinInstance

When the counts match and the partitions hold every triangle of the shape, OpenSky draws the
triangles in partition order and keeps each partition's range, so a cut can hide one body part
(see [ragdoll](../physics/ragdoll.md#decapitation)). `openskycli nif <path>` prints the ranges as
`body parts`.

## NiSkinData

OpenSky still reads the (vertex, weight) pairs of `BoneData`.

## NiSkinPartition

OpenSky draws the global triangle copies. The local faces are checked and skipped.

## Two bone index spaces

OpenSky uses the top-level stream when it exists (a normal skinned `BSTriShape`).
Otherwise it uses the partition indices through the vertex map and palette (FaceGen
`BSDynamicTriShape`, whose top-level stream is empty).

The rule is per vertex, not per shape. An empty top-level entry uses the partition entry when
that has weights. A vertex with no weights anywhere keeps zero weights. This is better than
refusing a mesh whose other vertices are fine. A weight total that is not a finite number is a
broken file and is refused.

## Skeleton and bind pose

OpenSky reads the node names and local transforms of `skeleton.nif` into a tree of world
transforms. Body and FaceGen bones are found by name in that tree. A missing bone rejects
the skin.

A bone name matches without regard to case. OpenSky tries the exact name first, then the name
in any case.

For a bind-pose render, `currentBoneToRootParent` comes from the body's inverse bind
transforms, so the result is the identity within float error. For FaceGen, it comes from
the world transforms of the referenced nodes. Animation later replaces the current bone
transforms without changing weights or GPU layout.

OpenSky moves each tree vertex by
`rootParentToSkin * boneNodeToRootParent * skinToBone` of its weighted bones once, when it
loads the model. The bounds, the shadows, and the draw then all use the posed tree.
