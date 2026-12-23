---
type: File Format
title: Navmesh records (NAVM, NAVI)
description: NVNM navmesh geometry and the NAVI index - byte layouts, the parent cell rule,
  door and obstacle cuts, and how the game uses an index entry.
tags: [format, plugin, records, navmesh, ai, pathing]
---

# Navmesh records (NAVM, NAVI)

A navmesh is the walkable surface actors find paths on. Two records hold it:

- `NAVM` holds the geometry of one navmesh. It sits in the children group of the cell it
  covers.
- `NAVI` is one record per plugin. It lists every navmesh, where it is, and which navmeshes
  connect.

See [navigation](../ai/navigation.md) for path finding.

## References

- UESP [`/NAVM`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/NAVM),
  [`/NVNM Field`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/NVNM_Field),
  [`/NAVI`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/NAVI),
  [`/NVMI Field`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/NVMI_Field),
  [`/NVPP Field`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/NVPP_Field).
- xEdit dev-4.1.6 `Core/wbDefinitionsTES5.pas`: `wbNVNM` at line 5557, `wbRecord(NAVM, ...)`
  at 5655, `wbRecord(NAVI, ...)` at 5672. The helpers are in `Core/wbDefinitionsCommon.pas`:
  `wbNavmeshGridCounter` (1643), `wbNAVIIslandDataDecider` (5329), `wbNAVIParentDecider`
  (5350), `wbNVNMParentDecider` (5372).
- Checked against the vanilla navmeshes around Whiterun.

Where the two sources disagree, xEdit was right. See "The parent cell rule".

## NAVM

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID. Rarely set |
| `NVNM` | struct | Geometry. Required |
| `ONAM` | FormID list | Base objects |
| `PNAM` | uint16 list | Preferred connector vertices |
| `NNAM` | uint16 list | Non-connector vertices |

Header flags: bit 26 "AutoGen" and bit 31 "Navmesh Gen Cell".

The game reads only `VMAD`, `EDID`, `OBND`, and `NVNM` of a `NAVM`. It skips `ONAM`, `PNAM`,
and `NNAM`, which serve the editor. It reads no field of a `NAVM` whose header says deleted.

In `Skyrim.esm`, `NVNM` is often larger than 64 KB. So it comes through the `XXXX` size
field (see [ESM container](esm.md)).

## NVNM geometry

Every count is a uint32 directly before its array. Arrays have no padding.

| Offset | Type | Meaning |
| --- | --- | --- |
| 0x00 | uint32 | Version. 12 in all vanilla records |
| 0x04 | uint32 | Type key: the CRC32 of the text `"PathingCell"`. When it is 0, the parent fields do not follow |
| 0x08 | FormID | Parent worldspace. Null for an interior |
| 0x0C | 4 bytes | Parent cell, or int16 grid Y and int16 grid X. See below |
| then | uint32 + array | Vertices: float32 x, y, z |
| then | uint32 + array | Triangles, 16 bytes each |
| then | uint32 + array | Edge links, 10 bytes each |
| then | uint32 + array | Door links, 10 bytes each |
| then | uint32 + array | Cover triangles, int16 each |
| then | struct | Navmesh grid |

Triangle, 16 bytes:

| Offset | Type | Meaning |
| --- | --- | --- |
| 0x00 | uint16 | Vertex 0 |
| 0x02 | uint16 | Vertex 1 |
| 0x04 | uint16 | Vertex 2 |
| 0x06 | int16 | Neighbor across edge 0-1, or -1 |
| 0x08 | int16 | Neighbor across edge 1-2, or -1 |
| 0x0A | int16 | Neighbor across edge 2-0, or -1 |
| 0x0C | uint16 | Flags |
| 0x0E | uint16 | Cover flags |

Triangle flags (names from xEdit `wbNavmeshTriangleFlags`):

| Bit | Name | What the game does |
| --- | --- | --- |
| `0x1`, `0x2`, `0x4` | Edge 0-1, 1-2, 2-0 link | The neighbour value is an index into this navmesh's edge links, not into its triangles |
| `0x8` | Deleted | No reader is known. Vanilla never sets it |
| `0x10` | No large creatures | Closed to an actor with a path radius above `fPathingLargeActorRadius` (80). Vanilla never sets it |
| `0x20` | Overlapping | An edge link is never paired with such a triangle, and a door never flags it as an obstacle. Vanilla never sets it |
| `0x40` | Preferred | A step into it costs 0.01 times ([search](../ai/navigation.md#search)) |
| `0x200` | Water | A swim cost, or closed, by what the actor can do |
| `0x400` | Door | Path finding never reads it. Only a navmesh cleanup pass, off by default, reads it to remove door links |
| `0x800` | Found | No reader is known. Nearly every vanilla triangle has it |
| `0x1000` | Obstacle | Never in a file. The game sets it on the triangles under an opening door or an obstacle reference ([the cut](#the-cut)) |

A neighbour value of -1 means no neighbour, with or without the link bit. With the bit, the
value must be below the edge link count, and a link whose navmesh FormID is 0 gives no
neighbour.

The game reads the cover flags as two groups of 6 bits: bits 0 to 5 and bits 6 to 11. Each
holds a 4-bit value and two more bits. A triangle has cover when any of bits 1 to 5 or 7 to 11
is set. Bit 14 marks a triangle for a pass that merges cover with its neighbours. xEdit says the
published names of the cover flag bits are wrong.

Edge link, 10 bytes: uint32 type, FormID of the other `NAVM`, int16 triangle. Types: 0
portal, 1 ledge up, 2 ledge down, 3 enable/disable portal.
The path search crosses a portal and a ledge down only. A ledge is stored twice, once as a
ledge down and once, from the other side, as a ledge up. Vanilla has no link of type 3.

The triangle index of an edge link belongs to the navmesh the link names, not to this one.
No source says this clearly. UESP says "the triangle that connects to the external navmesh",
which can be read both ways. The real data decides it. Checking the value
against the local triangles failed for more than half the Whiterun navmeshes, always on this
field, with values far too large (for example triangle 466 in a mesh of 172). xEdit agrees
indirectly: it gives the door link triangle a `wbTriangleLinksTo` check, and this one none.
So this value is not range-checked against the local triangles. It is checked against
the named navmesh.

Door link, 10 bytes: int16 triangle, a uint32 type key (the CRC32 of `"PathingDoor"`), and the
FormID of the door `REFR`. When the key is 0, the FormID does not follow and the entry is 6
bytes.

Navmesh grid: uint32 divisor, float32 grid size X and Y, 3 x float32 minimum, 3 x float32
maximum, then `divisor * divisor` lists, each a uint32 count and that many int16 triangle
indices. A divisor outside 0 to 12 means no lists follow, as in xEdit's
`wbNavmeshGridCounter`.

### Door obstacles

When a door starts to open, the game marks the triangles under it with the obstacle flag
`0x1000`, so the path search runs the door check there
([search](../ai/navigation.md#search)). When the door closes, the flag is cleared. This is
only done for a door that is not a load door and not a sliding door, whose 3D is loaded, and
only while door cutting is on, which is the default (`bCutDoors`). A door base with Minimal Use
(`DOOR` `FNAM` `0x08`) costs `fMinimalUsePathingCost` (409,600) to cross, for every NPC request;
the player has no such cost. A walker opens a door with [a box ahead of its
body](../ai/navigation.md#doors-on-the-path). Each actor within 250 units is told when a door changes
state.

### Obstacle references

A reference whose base record has header flag `0x02000000` ("Obstacle" on the UESP page
[Mod File Format](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format)) cuts the navmesh too.
A base without that flag cuts only when it is a door.
When its 3D loads, the game walks its node tree, and each collision body on a layer with `COLL`
`GNAM` `0x04` ([COLL](records.md#coll)) becomes one obstacle piece. When the 3D unloads, the
pieces go. A piece is kept only when its box in the world passes a size test. With h its vertical
size and dx and dy its sizes along world x and y:

1. h of 96 or more (twice the minimum height): an obstacle.
2. Else h below 48 (the minimum height): not an obstacle.
3. Else dx of 16 or more (the minimum width): an obstacle.
4. Else dy below 16: an obstacle.
5. Else not an obstacle.

Step 4 reads "below" where step 3 reads "at least", so a piece 48 to 96 units tall is dropped only
when it is thin along x and at least 16 units wide along y. Example: a crate 60 tall, 10 along x,
and 40 along y is dropped; one 60 tall, 10 along x, and 10 along y is kept.

A piece whose body moves, such as an animated gate or a pushed cart, is cut again only when both
of these are true:

- it moved more than 5 units, or turned more than 5 degrees, since its last cut;
- at least 1 s has passed since that cut. The INI default sets the 1 s. Each piece has its own time.

A body the physics moves counts as moving only while the physics engine keeps it awake. When it
goes to sleep, it is cut again without the 1 s, and it leaves the list of moving pieces.

Cuts reach the navmesh in batches. A new batch starts at the earliest 0.5 s after the last one was
finished, so the first door in a quiet time starts its cut on that same frame. The work runs in the
background, and the cut shows when it is done. A door that opens during a batch waits for the next
one. The 0.5 s is one clock for the whole game. A batch also waits while a navmesh it must cut is
not ready yet. When a cell has loaded in full, the game does not wait for the clock and finishes the
waiting work at once. While a batch is being built, no move checks run; the changes come after it.
Example: a second door opens while the first one's cut is being built. Its cut starts 0.5 s after
that batch ends.

A piece stores its body and the reference's FormID, nothing door-specific. Each cut triangle keeps
a list of the pieces on it. A door and an obstacle reference look the same to the search; only the
FormID tells them apart.

### The cut

Doors and obstacle references cut the same way. Each collision body is cut on its own:

1. The shape's bounds are taken in the body's own space. Their 8 corners are turned by the body's
   full world rotation and moved to its position.
2. The corners are expressed in a frame that turns about z only. Its up is world up. Its facing is
   one of the body's own axes, laid flat: the axis that follows the most vertical one.
3. The box is the bounds of the corners in that frame. A second box in world axes is kept for the
   first test below.
4. The box's thinnest side, in its own frame, is shrunk by 0.49 of its length on each side, so
   the box becomes a slab about 2% as thick, through the middle. No actor radius and no other
   margin is added.

In an exterior cell, a corner just past a cell border is pushed 30 units in the positive direction.
This happens before the boxes of step 3 are measured. The x and the y of each of the 8 corners are
tested apart, along the world axes: the remainder of the coordinate divided by 4096, with its sign
kept, must be less than 15 units from 0. So above 0 only the side away from 0 moves: 4100 becomes
4130, and 4090 stays. Below 0 it is also the side away from 0, and the push crosses the border:
-4100 becomes -4070. At coordinate 0 both sides move.

A triangle that already has flag `0x20` is skipped. A triangle is tested in two steps:

- Its height range is widened, from its lowest point + 16 to its highest point + 128. That range
  must overlap the world-axes box.
- At each point checked, a navmesh height z counts only when it lies from 128 units below the
  box's bottom up to 16 units below the box's top.

A triangle that overlaps the slab and passes both steps gets flag `0x1000`. Example: a door whose
box runs from z = 0 to z = 200 cuts navmesh at heights from -128 to 184.

On the install, 2 `STAT`, 57 `ACTI`, and 6 `MSTT` bases have the obstacle flag. Most are gates,
portcullises, drawbridges, and retractable bridges, such as `PortGatePole01`, `NorPortcullis`, and
`WRDrawBridge01`, so the cut follows the part as it opens and closes.

## The parent cell rule

The 4 bytes at 0x0C are either a `CELL` FormID or a pair of int16 grid values. The sources
disagree on how to tell:

- xEdit (`wbNVNMParentDecider`): if the parent worldspace is null, it is an interior and a
  `CELL` FormID follows. Otherwise the grid pair follows.
- UESP: the switch is whether the worldspace is `0x0000003C` (Tamriel). This cannot work for
  other worldspaces.

The xEdit rule is the right one. For every navmesh around Whiterun, the parent from `NVNM`, the
cell the record was found under, and the `NAVI` entry all agree.

The grid pair is Y first, like exterior cell group labels.

## NAVI

`Skyrim.esm` has one `NAVI` record.

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `NVER` | uint32 | Version, `0x0C` |
| `NVMI` | struct | One entry per navmesh. Repeats |
| `NVPP` | struct | Precomputed paths between road-marker navmeshes |
| `NVSI` | FormID list | Deleted navmeshes. No count; the FormIDs fill the field |

`NVPP` is a uint32 path count, then per path a uint32 count and that many `NAVM` FormIDs.
Then a uint32 road marker count, then per marker a navmesh FormID and a uint32 index. The
game loads the pairs into a lookup table. With `n` markers there are `n x n` paths: path
`i x n + j` runs from the navmesh of marker `i` to the navmesh of marker `j`, both included.
`Skyrim.esm` has 10 markers and 100 paths, and every path starts and ends that way. A path from
a marker to itself holds only its own navmesh. An `NVER` below 5 marks an old layout. A later
`NVMI` for a navmesh replaces an earlier one.

## NVMI entry

| Offset | Type | Meaning |
| --- | --- | --- |
| 0x00 | FormID | The `NAVM` |
| 0x04 | uint32 | Flags. The game keeps the low 8 bits. Bit 5: island data follows. Bit 6 (`0x40`): road marker |
| 0x08 | 3 x float32 | Rough center, game units |
| 0x14 | float32 | Preferred path percentage |
| then | uint32 + FormID list | Neighbours reached only through triangles that are not preferred |
| then | uint32 + FormID list | Neighbours reached through at least one preferred triangle |
| then | uint32 + array | Door links: uint32 type key, `REFR` FormID. No FormID after a key of 0 |
| then | uint8 | Has island data |
| then | struct | Island data, only when the byte is not 0 |
| then | struct | The same parent cell field that `NVNM` has |

Island data: 3 x float32 minimum, 3 x float32 maximum, a counted list of triangles (3 x
uint16 vertex indices), and a counted list of vertices (3 x float32). It is a rough summary mesh,
which the game uses while the real navmesh is not loaded:

- to pick [the navmesh of a route's end](#the-navmesh-of-a-routes-end);
- to gather the loaded navmeshes near a point or box. The game goes from the point's navmesh to its
  neighbours for as long as a neighbour's island box overlaps the search box. Without island data
  the loaded bounds are used. The search for [open
  edges](../ai/velocity-obstacles.md#open-navmesh-edges) and for nearby triangles depends on this;
- to find the navmesh of a [stuck spot](../ai/path-fitting.md#stuck-spots), and of a road marker
  when that table is built again.

After loading, the game drops an entry that has no neighbours, no doors, and no island data.

The preferred path percentage is the share of the navmesh's triangles that are preferred, from
0 to 1. The game uses flag bit 3 for its own state while it runs.

Bit 6 (`0x40`) marks a navmesh that holds a placed reference of the default object "Road
Marker" (`DOBJ` `DRMN`, a `STAT`). xEdit calls it "not edited", which is wrong. The game sets
it again, and rebuilds the `NVPP` table, only for a `NAVI` that changed while the game runs.
In play the value from the file is used as it is.

### How the game uses an entry

The entries let the game plan a route through navmeshes that are not loaded. It searches over
navmeshes first, and the triangle search then enters only the navmeshes on that route.

- A step to a neighbour costs the distance between the two centres, times
  max(1 - preferred percentage of the current navmesh, 0.1), times 3 for a neighbour of the
  first list or 1 for a neighbour of the second list.
- The first and the last navmesh use the real start and goal points, not their centres.
- A door of the door list leads to the door its `XTEL` names. It costs 3 times the distance
  from the current centre to the door plus from the far door to the next centre or the goal.
- A door whose base `DOOR` has the Minimal Use flag (`0x08`) costs
  `fMinimalUsePathingCost` (409,600) more only when the request asks for it, as the quest
  marker's does. A door the actor may pass costs 1 more. A door the actor may not use is handled
  in one of three ways, by the request: it is skipped, it is used with no penalty, or it costs the
  same 409,600 more. After that, the request's own door cost still applies and may refuse the
  door. For the player and the quest marker that second check is the same passability check, so
  a door the player may not pass is always refused here, whatever the mode. The three modes take
  effect in the fallback search over cell doors, which skips disabled doors. A fourth mode drops
  the Minimal Use cost.
- The estimate to the goal is 0.1 times the 3D distance from the navmesh centre to the goal, when
  the start and the goal are in the same area. For a step through a door, the distance starts at the
  near door. Otherwise the estimate is 1 everywhere. The areas come from the `NVMI` parents of the
  first and the last navmesh, and the test is made once per search. Outdoors the worldspace must be
  the same, and the grid square does not matter. Indoors the cell must be the same.
- The search stops at the goal's navmesh, or at any navmesh whose `NVMI` flag byte has bit
  `0x40`, the road-marker navmeshes. When the search stops before the
  goal's navmesh, a second search runs back from the goal. The game uses the backward route
  alone when it reaches the start, joins the two halves when they end on the same navmesh, and
  otherwise joins them through a `NVPP` path: each half's navmesh maps to a road marker, the
  path between the two markers is looked up, and navmeshes that overlap are trimmed.

```mermaid
flowchart TD
    F[Search from the start] -->|reaches the goal| Done[Use that route]
    F -->|stops at a road marker A| B[Search back from the goal]
    B -->|reaches the start| Back[Use the backward route alone]
    B -->|stops at road marker A| Join[Join the two halves]
    B -->|stops at road marker B| P[Join through the NVPP path from A to B]
```

Example: a navmesh with half its triangles preferred has a percentage of 0.5. A neighbour of
its second list, 1,000 units away, costs 1,000 x 0.5 x 1 = 500. The same neighbour in the first
list costs 1,500.

### The navmesh of a route's end

The quest marker, package walks, and unloaded actors all pick the navmesh of a start or a goal by
the same rule. The candidates are the navmeshes whose `NVMI` parent is the cell of the point ([which
cell](../ai/navigation-off-mesh.md#a-point-on-a-triangle)). A single candidate is taken with no
test.

In a loaded cell:

1. The triangle that holds the point in X and Y and is nearest in height wins. Triangles with flag
   `0x20` are skipped. On a tie the first wins, and a triangle less than 40 units away in height
   ends the search.
2. When no triangle holds the point, the triangle whose centre is nearest gives the navmesh. The
   measure is dx² + dy² + k × dz², where k is 5 for a point at or above the centre and 10 for one
   below it. The point itself does not move.

In a cell that is not loaded, the [island data](#nvmi-entry) decides, outdoors and indoors:

1. The first navmesh whose island holds the point. X and Y must be inside the box, its edges
   included, and the height within the box ± 180. When the island has triangles, X and Y must also
   be inside one of them, with the triangle's height there within ± 180.
2. Else the nearest navmesh with island data, when it is less than 128 units away in 3D. The
   distance goes to its triangles, or to its box when it has none. On a tie the first wins.
3. Else the last candidate that has no island data and has at least one door or neighbour.
4. Else none, and the route fails.

"First" and "last" follow an order that the game makes when it loads the records. It is not the
order in the file, and it is not known. It matters only for islands that overlap, for exact ties,
and in step 3 when several candidates fit.

When a path is planned again for a later leg, the rule is shorter: the first island that holds the
point, else the only navmesh that is not ruled out, else the first one when all navmeshes of the
cell are connected.

## Vanilla navmeshes around Whiterun

The Whiterun hold interiors, the WhiterunWorld city, and the Tamriel cells around the first
render cell:

| Measure | Value |
| --- | --- |
| `NAVM` records | 189, from 133 cells, no errors |
| Geometry | 24,113 vertices, 28,177 triangles |
| Edge links | 2,302: 2,274 portal, 14 ledge up, 14 ledge down |
| Door links | 96 |
| `NVNM` versions | 12 only |
| `NAVI` | version 12, 15,462 entries, 8,664 islands, 1,103 with doors, no deletions |
| `NVPP` | 100 paths, 10 road markers |
