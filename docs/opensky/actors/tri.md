---
type: Subsystem
title: FaceGen TRI expressions in OpenSky
description: How OpenSky reads a TRI file, checks it, and finds the TRI of a face through HDPT
  records.
tags: [format, tri, facegen, morph, expression, hdpt]
---

# FaceGen TRI expression container

The `FRTRI003` layout is on [the Skyrim page](../../skyrim/formats/tri.md).

OpenSky reads the base mesh shape and the named morph targets. It checks and skips the
character-creation modifier tables, the modifier vertices, and the UV data, because
expressions do not use them.

## Header

A negative count, a UV flag other than 0 or 1, another version, or counts that need more
bytes than the file has, make the file malformed.

## Body

Every vertex, UV, and scale must be a finite number. Every vertex index must be below its vertex
count. The UV indices of the faces are skipped without this check. The body must end exactly at the
end of the file. Extra bytes make it malformed.

## Named morph target

An empty name, bad UTF-8, a missing null, a scale that is not finite, or too few offset bytes
make the target invalid.

## How a face finds its TRI

OpenSky finds the `.tri` path through records:

1. Take the head parts from the race (`RACE`, per gender) and from the NPC (`NPC_ PNAM`).
2. Read each head part's (`HDPT`) `EDID` and its `NAM0` and `NAM1` pairs.
3. Pick the pair with `NAM0 = 1`, which xEdit calls the expression TRI. `NAM0 = 0` is the
   race morph and `NAM0 = 2` is the character-creation morph.
4. `NAM1` is relative to `Data/Meshes`, so add `meshes\` in front.
5. Match the `HDPT` `EDID` to the `BSDynamicTriShape` name in the face mesh, ignoring case.
6. The shape must be skinned, and its vertex count must equal the TRI vertex count.

Each failure has its own reason, so the UI can say why a face part has no expressions.

See [face morph runtime](face-morphs.md) for how the offsets reach the GPU.
