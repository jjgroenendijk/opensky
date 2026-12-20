---
type: Game Behaviour
title: Centre on cell
description: Where the console's coc command puts the player in a cell - the marker order, the fallbacks, and the twelve interiors checked in the reference game.
tags: [engine, cells, console, teleport]
---

# Centre on cell

The console command `coc <cell>` (CenterOnCell) moves the player into a cell.

## Which reference the player lands on

The game looks at every reference the cell has loaded, persistent and temporary alike. It skips
deleted references, and it does not skip disabled ones. In an exterior cell a reference counts
only when its position lies inside the cell's 4096 x 4096 square. In an interior every
reference counts.

```mermaid
flowchart TD
    start([coc into a cell]) --> a{A COCMarkerHeading?}
    a -- yes --> pa[Its position and rotation]
    a -- no --> b{An XMarkerHeading?}
    b -- yes --> pb[Its position and rotation]
    b -- no --> c{An XMarker?}
    c -- yes --> pc[Its position, rotation 0]
    c -- no --> d{A load door that leads into this cell?}
    d -- yes --> pd[The door's arrival point, rotation 0]
    d -- no --> e{A reference of a STAT?}
    e -- yes --> pe[Its position, rotation 0]
    e -- no --> f{Any reference?}
    f -- yes --> pf[Its position, rotation 0]
    f -- no --> pg[The middle of the cell, z = 0]
```

The markers are the `STAT` records `COCMarkerHeading` (`0x32`), `XMarkerHeading` (`0x34`), and
`XMarker` (`0x3B`). With no reference at all, an interior puts the player at (2048, 2048, 0),
and an exterior at its south-west corner plus (2048, 2048), with z = 0. In an exterior the
height then rises to the land or the water, whichever is higher, when that is above the chosen
height.

When a cell has several references of one kind, the game takes the first one it meets. It meets
them in the order of a hash table keyed by where each reference sits in memory. That order
changes from one run to the next, so no rule over FormIDs, the plugin's order, or positions
gives the game's choice. The CK wiki's "most recently placed"
([CenterOnCell](https://ck.uesp.net/wiki/CenterOnCell)) does not hold.

## Checked in the reference game

On 2026-11-15 the reference game ran `coc` into twelve interiors without a `COCMarkerHeading`
(`.logs/coc-probe/`, local only). Every cell with an `XMarkerHeading` put the player on one, and
the two cells with only `XMarker` references put the player on an `XMarker`:

| Cell | Kind | Game's reference |
| --- | --- | --- |
| `WhiterunBanneredMare` | `XMarkerHeading` | `0010C076` |
| `MorthalHighmoonHall` | `XMarkerHeading` | `0300521C` |
| `FalkreathJarlsLonghouse` | `XMarkerHeading` | `03005217` |
| `WinterholdJarlsLonghouse` | `XMarkerHeading` | `000FCEE4` |
| `IvarsteadFellstarFarm` | `XMarkerHeading` | `0002124B` |
| `SolitudeFletcher` | `XMarkerHeading` | `0008CA3B` |
| `IvarsteadVilemyrInn` | `XMarkerHeading` | `00021241` |
| `WinterholdCollegeHallofAttainment` | `XMarkerHeading` | `00020032` |
| `WinterholdCollegeArcanaeum` | `XMarkerHeading` | `0002726D` |
| `SolitudeBardsCollege` | `XMarkerHeading` | `0006F1B1` |
| `WindhelmCalixtosHouseofCuriosities` | `XMarker` | `00105A4C` |
| `MarkarthShrineofTalos` | `XMarker` | `000871D6` |

The kind is the same in all twelve cells.
