---
type: Game Behaviour
title: Particle playback
description: How the game bounds and culls particles, draws particle strips, and builds a lightning
  bolt from a BSProceduralLightningController.
tags: [rendering, particles, weather]
---

# Particle playback

How a particle starts and moves is on [its own page](particle-motion.md). Its colour follows
the rules of [effect shapes](effect-shapes.md).

## Size and camera fade

A particle is a square that faces the camera plane and turns by its angle. Its half width is
radius × size × the scale of the system. A strip instead uses radius × size as its full width.

The four [Far/Near values](../formats/nif-particles.md#niparticlesystem-and-bsstripparticlesystem)
of the system fade each particle by the straight distance from its centre to the camera. The alpha
is 1 between the far start and the near start. It falls to 0 at the far end, and to 0 at the near
end. A far start of 0 means no far fade. A near start that is not above the near end gives a hard
cut at the near end. Example: the large smoke stores 0, 0, 128, 40, so a particle nearer than 128
units fades and is gone at 40.

The fade is part of the particle's vertex alpha. So with a palette for the alpha it goes into the
[palette lookup](effect-shapes.md) and does not multiply its result.

When the particle data has rotation angles, a particle whose alpha times this fade is 0.05 or less
is not drawn. Without them the squares do not turn.

Strips use neither the fade nor this rule.

## The bound

The game culls a particle system by the bound of its live particles, not by the one in the file. Each
update starts with an empty bound, and the bound modifier fills it. The bound is the sphere around a
box: every particle's position plus and minus radius × size. For strips the box holds the trail points.

The update skip spreads the measuring; it skips no frame. N is the smaller of the skip and
(live particles / 50, rounded down) + 1, and at least 1. A skip of 65535 allows as many parts as the
maximum particle count gives by the same rule. Each update measures every N-th particle and starts one
further each time. The bound is the union of the last N parts. So a system with fewer than 50 live
particles is measured whole.

A system outside the view is not drawn, but its particles still move. With no live particles nothing
is drawn.

## Strips

A `BSStripParticleSystem` draws one trail per particle, through the places where that particle has
been. Particles are never joined to each other. A trail with fewer than 2 points is not drawn.

**The points.** A point keeps the colour, the size, and the radius that the particle had when the
point was made. It lives Max Point Count / 60 s. The oldest end slides along its segment as it runs
out. When the last kept point is 1/60 s old or less, the newest point is replaced and no new one is
added. A trail keeps at most Max Point Count + 3 points. When its particle dies, the trail gets no more
points and shrinks to nothing. Only then is the particle removed.

**The shape.** A trail is two flat ribbons that cross at 90 degrees, so its cut looks like a plus sign.
It does not turn to the camera. The full width at a point is radius × size.

- At the first segment t is the direction of travel, and u the unit vector along (0, 0.1, 1). The side
  of the first ribbon is u × t, made unit length. The side of the second is the first side × t.
- At each later point t is the unit sum of the direction of the new segment and that of the segment
  before. Both sides turn by the shortest turn from the old t to the new one, so the trail does not
  twist.

**The texture.** U is 0 at the oldest point and grows by 1 / (the most points this trail has had − 1)
per point. V is 0 on one edge and 1 on the other, on both ribbons.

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
