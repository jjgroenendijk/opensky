---
type: Game Behaviour
title: Exterior cells near Whiterun, ranked for a first render
description: A probe of the Whiterun plains exterior cells in Skyrim.esm - ref counts, base
  types, and model counts per cell - and how a STAT MODL path maps to an archive key.
tags: [cell, probe, whiterun, modl]
---

# First render cell

## Probe

Scanned Tamriel exterior cells grid x in [-2,10], y in [-9,3] (Whiterun plains box) with
a parser: 170 cells, STAT index 9 720 records. Ranked by STAT ratio + model economy.

Top candidates:

| cell | grid | refs | STAT | models | scaled | non-STAT |
| --- | --- | --- | --- | --- | --- | --- |
| WhiterunExterior06 | (6,-2) | 16 | 15 (94%) | 8 | 2 | ACTI 1 |
| WhiterunExterior03 | (6,-3) | 17 | 13 (76%) | 10 | 1 | MSTT 3 |
| WhiterunExterior12 | (7,0) | 24 | 19 (79%) | 15 | 10 | TREE 5 |
| WhiterunExterior10 | (7,-1) | 34 | 28 (82%) | 17 | 10 | TREE 4, ACTI 1, FURN 1 |

Farm cells all have too many refs and models: ChillfurrowFarmExterior
127 refs / 30 models, PelagiaFarmExterior 127 / 28, BattleBornFarmExterior 153 / 34;
ChillfurrowFarmEdge (38 refs) is 47% STAT, dominated by 18 TREE refs.

WhiterunExterior06 content: Whiterun city-wall segments (`wrwallcap01`,
`wrwallstr01`, `wrwallstrup128`, curve/divide variants), Jorrvaskr + Bannered Mare LOD
stand-ins — unmistakably Whiterun, seen from the plains. All 8 model paths resolve in
the vanilla BSAs; 2 scaled refs + wall curves exercise the full REFR transform
(translation, yaw, scale), which is how the [coordinates](coordinates.md)
rules were checked visually.

## MODL path prefix (probe finding)

STAT MODL values in `Skyrim.esm` carry no `meshes\` prefix
(`architecture\whiterun\wrcitywalls\wrwallcap01.nif`); BSA/VFS keys do. Verified on all
8 target-cell models: raw path 0/8 hits, `meshes\` + path 8/8. This mirrors the `textures/` rule in
[NIF mesh](../formats/nif.md).
