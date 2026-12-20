---
type: Game Behaviour
title: Particle playback
description: How the game builds a lightning bolt from a BSProceduralLightningController: the
  tree, the mesh, and the time tracks.
tags: [rendering, particles, weather]
---

# Particle playback

## Lightning

A `BSProceduralLightningController` grows a lightning bolt. Its target is a node. The first
shape below that node is empty and hidden in the file: the controller fills it and shows it.
The bolt sits at that shape and takes its effect shader and alpha property. nif.xml names the
controller's fields; the rules below say how the game builds the bolt from them.

### The tree

A bolt is a tree. The main bolt has depth 0. Each child is one step deeper than its parent.

| Value at depth d | Rule |
| --- | --- |
| Segments | 2 to the power of the subdivisions; a child has one subdivision less |
| Length | `0.5^d x length + 0.25^d x r x length variation`, with r random in -1 to 1 |
| Width | `child width multiplier^d x width`, the same along the whole bolt |
| Arc size | `0.5^d x arc offset` |
| Branch count and variation | Halved at each depth, rounded down |

A bolt gets a whole number of children, uniform random from `max(branches - variation, 0)`
to `branches + variation`. A child of a parent with fewer than 2 subdivisions gets no
branches, so the tree ends there. Subdivisions must be 1 to 12.

Every bolt runs along the shape's +Y. A child runs parallel to its parent. It starts at one
of the parent's points, on the parent's bent centre line: point index `i`, random from 0 to
`n / 2 - 1` for a parent of `n` segments, so always in the first half.

The points of a bolt move sideways only, in the shape's XZ plane. Every point of a span moves in
one random direction by the arc size times a tent: 1 at the middle of the span, 0 at both ends.
Then each half does the same with half the size. Both ends stay in place.

For example, a main bolt with 3 subdivisions, length 512, width 16, 2 branches, and a child
width multiplier of 0.5 has 8 segments. Each of its 2 children has 4 segments, is 256 long
and 8 wide, and has 1 child of its own with 2 segments, 128 long and 4 wide.

### The mesh

Each bolt is two flat ribbons that cross along the bolt, one wide in the shape's X and one
wide in its Z. Each point is a ring of 4 vertices at ±width / 2 in X and in Z, so a ribbon is
the bolt's width wide in total. They do not turn to the eye. The texture's U is 0 or 1 across
a ribbon, and its V runs from 0 at the start of the bolt to 1 at its end (`i / n`).

The vertex alpha is 0 at the far end of every bolt and at the start of the main bolt. With
"fade main bolt" or "fade child bolts" set, the alpha of a point i of n segments is
`1 - i^2 / n^2`. Without the flag it is 1 between the ends.

### Time

Tracks decide when the bolt changes. They come from the controller sequence in play, by
interpolator ID, or from the controller's own interpolators when no sequence feeds it.

| Track | Effect |
| --- | --- |
| `Generation` (bool) | The bolt shows only while it is on. Each change to on grows a new random tree |
| `Mutation` (bool) | Each change gives the same tree new lengths and bends |
| `ArcOffset` (float) | With the "animate arc offset" flag, the arc size follows it: each point's X and Z are scaled by the new arc over the old one, with no new shape. Without the flag nothing moves between mutations |
| `Length`, `Width` (float) | Replace the stored field |

A controller that no generation track feeds builds nothing.

The 12 vanilla meshes with a lightning controller, such as `meshes\magic\lightningbolt01.nif`,
feed only these five IDs. Their `mIdle`
sequence holds the generation on with one key and flips the mutation several times a second.
The meshes with `mBegin`, `mLoop`, and `mEnd` key the generation only in `mBegin`; the other two
leave every track unset.
