---
type: Subsystem
title: NIF extra data in OpenSky
description: What OpenSky does with the NiExtraData blocks of Skyrim SE meshes.
tags: [format, mesh]
---

# NIF extra data in OpenSky

The layouts of the blocks are on [the Skyrim page](../../skyrim/formats/nif-extra-data.md).
`openskycli gaps` decodes every block of every vanilla mesh with the same decoder and reports
a block whose bytes are not used up exactly.

## Inventory marker

OpenSky's inventory preview turns the model by the marker before it measures the model's
bounds, then fits and centres it, scales by the zoom, and spins it by the menu's yaw.

## Add-on nodes

The cell builder places each add-on model at its node when it builds a cell. A hidden
subtree, and every child of a switch node but the active one, holds no add-on nodes. When
two `ADDN` records use the same index, the record with the lowest form ID wins.
