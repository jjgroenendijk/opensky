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

OpenSky's [item preview](../ui/inventory-menu.md#item-preview) and [3D book](../ui/books.md) turn
the model by the marker. The preview also scales it by the marker's zoom.

## Add-on nodes

The cell builder places each add-on model at its node when it builds a cell. A hidden
subtree, and every child of a switch node but the active one, holds no add-on nodes. When
two `ADDN` records use the same index, the record with the lowest form ID wins.
