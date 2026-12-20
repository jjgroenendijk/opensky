---
type: Subsystem
title: hkaSkeleton in OpenSky
description: How OpenSky reads hkaSkeleton objects and maps HKX bones to NIF nodes.
tags: [format, havok, hkx, skeleton, animation]
---

# hkaSkeleton in OpenSky

The object layout is on [the Skyrim page](../../skyrim/formats/hka-skeleton.md).
No Havok SDK or Bethesda code was used.

`openskycli skeleton <hkx-key> [--nif <nif-key>]` prints a skeleton and its NIF match (see
[CLI](../tools/cli.md)).

A bone without a name fixup is an error. Skinning and the NIF map use the name as the key, so a
nameless bone is malformed. OpenSky drops the `w` of translation and scale and does not check it.
The 10 used values (3 translation, 4 rotation, 3 scale) must be finite numbers.

## Error checks

- Every array must fit inside the section data.
- An array with size above 0 must have a fixup.
- Parents, bones, and reference pose must have the same count.
- A parent index must be -1 or a valid bone index.

OpenSky does not require a parent to come before its child.

## Mapping bones to NIF nodes

OpenSky matches each HKX bone to the NIF node with exactly the same name. It does not ignore case
or spaces, because that would hide real differences. The exact match leaves `Shield` and `SHIELD`
apart, and a loose match would hide the difference.
