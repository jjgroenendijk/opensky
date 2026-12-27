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

The cell builder places each add-on model at its node when it builds a cell, for a model with the
add-on bit. A hidden subtree, and every child of a switch node but the active one, holds no add-on
nodes. When two `ADDN` records use the same index, the record with the lowest form ID wins.

A mesh with add-on nodes and no shape still loads, because the fire of some hazards is all add-ons.

An effect model also starts the particle systems of its add-on nodes, when its kind feeds them
([which kinds do](../../skyrim/formats/nif-extra-data.md#add-on-nodes)). They move with the node.
When the model goes, the births stop and the living particles fly on. The systems of one `ADDN` form
one group. Each step, the group's emitters share its births by the limits of the particle file,
nearest to the camera first.
