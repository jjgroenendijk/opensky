---
type: Subsystem
title: Centre on cell
description: How OpenSky's debug teleport picks the reference in a cell, and how its pick compares with the reference game in twelve interiors.
tags: [engine, cells, console, teleport]
---

# Centre on cell

The game's rule is on [the Skyrim page](../../skyrim/world/center-on-cell.md).
OpenSky's `openskycli game debug teleport --cell` and `--x --y` use the same marker order.

OpenSky takes the reference with the highest FormID among those of the winning kind. It is a
fixed choice that does not change between runs.

## Checked in the reference game

The highest FormID among the references of the winning kind, in the twelve interiors the Skyrim page
lists:

| Cell | Highest FormID |
| --- | --- |
| `WhiterunBanneredMare` | `0010C076` |
| `MorthalHighmoonHall` | `0300521C` |
| `FalkreathJarlsLonghouse` | `03005217` |
| `WinterholdJarlsLonghouse` | `000FCEE4` |
| `IvarsteadFellstarFarm` | `0002124B` |
| `SolitudeFletcher` | `0008CA3B` |
| `IvarsteadVilemyrInn` | `00064624` |
| `WinterholdCollegeHallofAttainment` | `00020310` |
| `WinterholdCollegeArcanaeum` | `0201AA2C` |
| `SolitudeBardsCollege` | `0010DEB3` |
| `WindhelmCalixtosHouseofCuriosities` | `00105A59` |
| `MarkarthShrineofTalos` | `000871EE` |

The reference matches the game's in seven.
