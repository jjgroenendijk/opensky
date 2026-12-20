---
type: Game Behaviour
title: Cell scene build
description: How a cell's records are stored and found in the plugins - the group walk, the load order overrides, and where the base objects of a reference live.
tags: [engine, world, rendering, esm]
---

# Cell scene build

## Walk order

From the UESP "Groups" page:

1. The `WRLD` top group, then the `WRLD` record with the matching editor ID, then its world
   children group (type 1).
2. Depth first through the exterior block (type 4) and sub-block (type 5) groups. The block grid
   labels are not trusted. The cell is found by its decoded `XCLC` grid. If two `CELL` records
   carry the same grid, the first one in walk order wins.
3. The cell children group (type 6) that follows the matching `CELL`. No children group means a
   cell with no references, not an error.
4. Both the persistent (type 8) and temporary (type 9) groups, for their `REFR` records.

The worldspace persistent cell is not a grid cell, even though its `XCLC` says (0, 0)
([ESM groups](../formats/esm.md#worldspace-persistent-cell)). Each of its `REFR` and `ACHR`
records is added to the cell where it stands, found by dividing its position by 4096 and
rounding down. Teleport doors use the same rule
(see [interiors](interiors.md#finding-the-target)).

## Load order

A cell holds the records of every active plugin, not only `Skyrim.esm`.

- A later record with the same FormID replaces the earlier one in place. A new FormID joins the
  end. A record with the deleted flag removes it. An override that does not decode keeps the
- The `CELL` values (lighting, water, owner, regions) come from the last plugin that has the
  record. A cell that only a later plugin defines, such as a `HearthFires.esm` house interior,
  builds with that plugin's records alone.
- A worldspace is the last `WRLD` with the editor ID in the load order. Its exterior cells are
  the first plugin's cells by grid, with each later plugin's `CELL` records laid over them. So
  a plugin can add a whole worldspace, move a cell, or add cells to Tamriel.

Source: UESP [Mod File Format](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format) on
overrides across the load order.

## Base objects

A reference's base is a `STAT` first, then the placeable
base objects (`MSTT`, `TREE`, `FURN`, `ACTI`, `CONT`, `DOOR`, see
[world records](../formats/world-records.md)). `STAT` has one top group. The others have one each.

`MODL` paths do not start with `meshes\`. The mesh library adds it. This was checked against the
real archives ([first render cell](first-render-cell.md)).
