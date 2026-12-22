---
type: Engine
title: Navmesh records (NAVM, NAVI) in OpenSky
description: How OpenSky reads NVNM navmesh geometry and the NAVI index, which fields it
  skips, and how it cuts navmeshes.
tags: [format, plugin, records, navmesh, ai, pathing]
---

# Navmesh records (NAVM, NAVI) in OpenSky

The byte layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/navmesh.md).
See [navigation](../ai/navigation.md) for path finding.

## NAVM

OpenSky reads neither header flag, "AutoGen" nor "Navmesh Gen Cell". A `NAVM` without `NVNM` is
an error, because a navmesh with no surface cannot be used.

## NVNM geometry

OpenSky keeps cover flags as a raw number and keeps unknown edge link types. It checks the
neighbour range of a triangle against the right array. It does not range-check the edge link
triangle when decoding; path finding checks it against the named navmesh.

### The cut

In OpenSky an obstacle reference's fixed bodies cut when its cell loads. The bodies of an animated
part, and the loose bodies the physics moves, are cut again as they move, by the 5 units, 5 degrees,
and 1 s rule on the Skyrim page, in batches at most every 0.5 s. `NavigationObstacleLedger` keeps
the clock of each piece. A path through a cut triangle passes the
[obstacle check](../ai/navigation.md#search).

## The parent cell rule

OpenSky uses the xEdit rule.

## NVMI entry

A `NAVM` without an entry gets one built from its geometry: the centre is the average of its
vertices, the percentage is counted from its triangles, the two lists come from its edge
links, and the doors come from its door links. Such an entry has no island data.

## Safety

- Every count is checked against the bytes left before it sizes an array. A broken count
  is an error, not a huge allocation.
- Every vertex, triangle, and door index that points inside this navmesh is range-checked.
  The edge link triangle is not (see NVNM geometry). The cover triangle list and every grid square
  list are kept and checked the same way: an index past the last triangle rejects the
  navmesh.
- A broken `NVMI` entry is counted and skipped. One bad entry must not lose every other
  navmesh.
