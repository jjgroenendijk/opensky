---
type: Subsystem
title: HKX Packfile Container Reading
description: How OpenSky reads the container of an HKX packfile - header checks, class
  names, and the list of objects.
tags: [format, havok, hkx, animation]
---

# HKX packfile container reading

The layout of the container is on [the Skyrim page](../../skyrim/formats/hkx-container.md).

`openskycli hkx <key>` prints the container of a file (see [CLI](../tools/cli.md)).

## Header

OpenSky rejects a wrong magic, a pointer size other than 8, and big-endian files. Other file
versions are read, and the caller can see the version.

## Class names

OpenSky stops reading the `__classnames__` table at the end marker, and at a separator byte
that is not `0x09`, as HKX2Library does. This handles files with no end marker.

## Listing the objects

If a class name offset points nowhere, the object keeps no class name. The file is still
readable.
