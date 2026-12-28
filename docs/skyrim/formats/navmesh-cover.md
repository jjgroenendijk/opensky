---
type: File Format
title: Navmesh cover flags
description: What the cover flags of a navmesh triangle mean - which edge each group belongs to, the height values, the open ends, and how an NPC stands behind the cover.
tags: [format, navmesh, combat, ai]
---

# Navmesh cover flags

Each triangle of a [navmesh](navmesh.md#nvnm-geometry) has 16 bits of cover flags. They say which of
its edges a fighter can use as [cover](../combat/ranged-movement.md#use-cover). The counts below come
from a sample of 3,820 vanilla navmeshes.

## The bits

| Bits | Edge |
| --- | --- |
| 0 to 5 | Vertex 0 to vertex 1 |
| 6 to 11 | Vertex 1 to vertex 2 |

The third edge, from vertex 2 to vertex 0, can never have cover. Nothing reads bits 12, 13, and 15.
Bit 14 belongs to a pass that merges cover with its neighbours, and the running game never starts it.

The lowest 4 bits of a group are a value:

| Value | Meaning |
| --- | --- |
| 0 | No cover |
| 2 | A ledge: the ground drops at this edge, and there is no wall |
| 4 to 14 | The height in steps of 16 units, so 64 to 224 |
| 15 | No height limit |
| 1, 3 | Not found in the sample |

The other two bits tell which end of the edge is open, so that a fighter can lean out there:

| Bit of the group | First group | Second group | Open end |
| --- | --- | --- | --- |
| 5th | `0x10` | `0x400` | The second vertex of the edge |
| 6th | `0x20` | `0x800` | The first vertex of the edge |

Vanilla triangles run counter-clockwise seen from above (99.96%). So for an NPC in the triangle that
faces the wall, the 5th bit means the left end and the 6th bit the right end.

The wall stands on the outer side of the edge. About 99% of the cover edges have no neighbour
triangle.

The list of cover triangles in the record holds the triangles with any cover bit but bits 0 and 6.
This held for 3,729 of the 3,820 navmeshes. The game builds the list again when an object cuts the
navmesh. No step of the cover search was found that reads it: the search reads the flags of each
triangle.

## Room on an edge

Edges are not joined while the game runs. Each edge is a cover of its own and must be at least 2
radii long. Each NPC books a stretch of 4 radii, or the whole edge when it is shorter. Another NPC
can use the rest.

## Where the NPC stands and leans out

The NPC hides in the triangle, one radius + 16 units from the edge. Its full height and its crouched
height are turned into the same 16-unit steps. The crouched height is 0.57 × the full height, and
counts only when the NPC can crouch. A rest below a quarter of a step rounds down, any other rounds
up. A human of 128 units has 8 steps, and 5 when crouched.

| Cover | Where it hides | Where it attacks |
| --- | --- | --- |
| Low: at most the crouched step, and below the full step | At the middle of the edge. On an edge 2 to 3 bookings long, at one end: the first vertex when the second end is open, else the second vertex | Over the top, from the same spot |
| Higher | Half a booking from an open end. One end must be open | 2 radii + 16 units past that end. With both ends open both are tested, and the right one wins when both pass |
| Ledge | 128 units further back | One radius + 16 units from the edge. The target must be lower, and the line from the target over the edge must pass above the hiding NPC |

An NPC that hides while it flees needs only a height of at least the crouched step. No end has to be
open.

**The line test.** The line from the hiding spot to the target, at the height of the feet, is taken
where it crosses the edge. That height + 32 units must be below the top of the cover. The top is the
ground + the height of the cover, counted as at least 64 units. A ledge counts as 64.

## The search

The search is a cheapest-path search over the triangles that starts at the NPC. On each triangle it
tests the edge from vertex 0 to 1, and then the edge from vertex 1 to 2. The first edge that passes
every rule wins.
