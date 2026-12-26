---
type: Subsystem
title: Dynamic body contacts
description: How a moving body finds contacts against convex shapes, triangle meshes, and
  other moving bodies, the three rules that make a surface's side trustworthy, and shape sweeps.
tags: [engine, physics, collision, havok]
---

# Dynamic body contacts

This page covers how the [dynamic body](dynamic-bodies.md) solver finds contacts. A
contact with the static world comes from one sample point with a skin radius on one body, tested
against the other surface. A hull's samples are its corners, and a radial volume's are its two
segment ends. The only question asked of the other surface is: how deep is this sphere inside you?

For a convex volume, a sphere whose centre is inside is pushed out along the nearest face. One whose
centre is outside is pushed away from the nearest point of the volume.

## Triangles need a side

Against a triangle the answer must be signed. An unsigned distance flips the push direction the
moment a corner passes through a floor, which pushes the body further through. Three rules make the
sign trustworthy. Each replaced a rule that real data proved wrong.

### A surface faces the way it is wound

A decoded triangle mesh's normal comes from its winding. Vanilla winds front faces outward. This
was checked over a whole interior's architecture and furniture.

The old rule turned the normal toward the body's center of mass. It assumed that a convex body
resting on a surface has its center outside it. Real clutter breaks that: one vanilla model's
decoded center of mass is below every corner of its own collider. It read the shelf it stood on as
facing down, was pushed through the shelf, and sped out of the world. Any body thin enough to sink
past half its thickness flips the same way.

`bhkBoxShape` and `bhkConvexVerticesShape` are the exception. Their triangle connections are made
by OpenSky, not written by an author, so their winding means nothing. They face away from an
interior point instead: the box's origin, or the hull's point cloud center. Both are exact for a
convex shape.

### The nearest surface of a shape decides

Ranking by depth picks the far face of anything a sample is inside. That pushed clutter placed just
inside a shelf top down through the shelf.

Ranking by distance is only half the fix. A near face that says "outside" must overrule a far face
that says "deep inside". Otherwise a shape acts like loose faces, not a solid. Without this, a body
hovering three units over a shelf board found the board's underside twenty units away, was told it
was twenty units inside, and was pushed down through it. So a triangle returns its distance whether
or not there is penetration, and the caller keeps the nearest answer of either kind.

The same rule holds across shapes. A compressed mesh is placed as several shapes, so a board's top
face and its underside can be in different ones. A sample behind a face is dropped when another
shape has a nearer face, whether the sample is outside that face or touches it. A sample in front of
a face, inside its skin, is the normal resting contact and is always kept. Without this, a jug on
the farmhouse shelf and one on a thin table were pushed down through the board in the
[real-data probe](../testing.md).

The nearer face counts when the sample touches it, too. A bowl in the same shelf rests with its
samples inside the skin of the board's top. The board's front edge is in another shape, 17 units
away. Once the bowl came within reach of that edge, it was told it was 17 units inside, and was
pushed out of the front of the shelf and off it.

### The rim pushes from the rim

A sphere in front of a triangle touches it at the triangle's nearest point, and the push goes from
that point to the sphere's centre. Past the rim that direction is tilted, so a ball rolls off. The
triangle's own plane is the wrong answer there: it reaches past the rim, and a ball 5 units past the
board of a crate came to rest on the air beside it.

Two cases need care:

- Two faces that meet at a sharp rim are equally near to a sphere past it, which can be in front of
  one and behind the other. The one in front wins.
- A flat floor can be split into two shapes. Near the seam, one shape's face holds the ball, and the
  other shape's rim would add a tilted push that turns it. A rim contact is dropped when the same
  sample touches a face of another shape and the rim is not above that face.

### A triangle is prepared once

A step asks the same triangle about every sample of every nearby body. So each triangle stores its
cross product, normal, facing, and bounds once. A sample's query then skips a triangle with one dot
product: the distance to the triangle's plane is a lower bound on the distance to the triangle, so a
triangle that cannot beat the current best never reaches the closest-point test. This skip is exact.

Triangle work runs in the shape's own space. A placed shape has many more corners than a body has
samples. So moving a few samples through one inverse matrix is cheaper than moving every triangle
through the forward one. The placement is a rotation and translation with uniform scale, so lengths
convert back exactly.

### Triangle blocks

A room's mesh can hold thousands of triangles, and a jug stands near a few of them. The boxes of
every 16 triangles in a row are worked out once for each mesh. A body then skips a whole block with
one test. The blocks keep the order of the mesh, so the result is the same as a test of every
triangle.

## Body against body

Two moving bodies are tested one volume pair at a time. Each pair kind has its own test, so a
stack rests on whole faces, not on the corners that happen to be inside the other body.

| Pair | Test |
| --- | --- |
| Two hulls | Separating axes, then face clipping |
| Two spheres or capsules | The closest points of their two segments |
| A hull and a sphere or capsule | Each one's samples against the other's volume, as above |

The hull test is the textbook separating axis test (SAT). The axes are each hull's face normals
and the cross product of every pair of edge directions, one from each hull. An axis on which the
hulls are apart by more than the contact margin ends the test with no contact. Otherwise the axis
with the least overlap wins. An edge axis wins only when it beats the best face by 0.05 units,
because a face gives steadier contacts.

- A face axis makes that face the reference face. The other hull's face that points most against
  it is clipped to the reference face's sides (Sutherland-Hodgman clipping). Every clipped point
  within the margin is a contact, placed on the reference face. More than four are cut to four:
  the deepest, the one farthest from it, and the two that spread them most. So a box on a box
  touches at four corners, and a box over an edge touches only where it is over the face.
- An edge axis gives one contact, at the closest points of the two edges.

A hull's faces and edges are found once per body. The points that lie on each plane, sorted around
the plane's centre, make its face. Parallel edge directions are merged, so a box has three.
For each edge direction the hull also keeps its outline: the points on the convex outline when
the hull is seen along that direction. An edge axis is square to both edge directions, so only
the outline points can be the highest or lowest on it. A box has four outline points per
direction, so an edge axis costs half the dot products.

Most edge axes cannot win, and the search does not measure those in full. One point of each hull
already limits the separation: the hulls are at most as far apart as those two points are along the
axis. When that is not more than the best axis so far, the axis is skipped. The two points are the
ones that decided the last measured axis, because the next axis is often close to it.

## Contact patches

A body's contacts that share one surface, the same other body, and a normal within about 11
degrees form a patch. The solver handles a patch first, as one contact, then each point.

The patch contact sits where the body's centre of mass projects onto the patch, along the normal.
When that projection is outside the patch's polygon, it moves to the polygon's nearest edge. So
a body whose centre is over its foot carries its weight there with no spin, and a body leaning
past its edge still tips over that edge. The points that follow see only what rotation is left.

A solver that takes the corners one at a time lets the first corner cancel all of gravity's
speed, so the other corners have nothing left to stop. Every step then pushes the same corner,
and that steady one-sided push spins the body. Vanilla clutter makes this worse: its authored
inertia is large, so a contact impulse barely turns it. The glazed goblet (`GlazedGoblet01`), a
wide cup on a narrow foot, spins this way off its foot and off its shelf without patches.

Friction is added up per contact over the passes and kept inside the limit the normal impulse
allows, so four passes cannot add four full friction impulses.

## Warm starting

Each contact starts a substep with the impulse it ended the last substep with, before the
solver passes run. This is called warm starting. A contact matches one from the last substep
when it has the same other body, is the same kind (patch or point), and lies within 2 units of
it in the body's own frame. It starts with 90% of that impulse. A wrong match then fades out
instead of pushing on.

Every second pass runs through the contacts in reverse order, so the same corner does not
always go first.

Four passes that start from zero cannot carry the weight of a tall stack down to the floor: a
stack of five boxes leans and falls. Carried over, the impulses add up over the substeps, and
the stack rests. The first substep has nothing to start
from, so the top box of such a stack can shift by about a unit while it settles.

[WARNING] The match distance and the 90% share are OpenSky's choices, not values from the game.

## Two limits

- Contact margin, 1.5 units, is added to every sample's skin. A hull corner has no skin of its own.
  Without a margin, a resting box would make contacts only while already inside the floor, and
  would jitter between touching and free. The box that picks a body's static shapes grows by the
  margin too. A sphere's bounding radius ends at its surface, so without it a sphere resting in
  its margin would lose the floor every other step and never sleep.
- Recovery depth, 48 units, is how far behind a surface a contact still counts. Past it, the sample
  belongs to other geometry, so a body above one floor is not pulled by a triangle in the room
  below. It is capped per body at the body's own size: a sample cannot be deeper inside a surface
  than its body is big. The depth also grows the box used to find candidate triangles. A flat 48
  units around a tankard let almost half a room's triangles through to the exact test. Scaling it
  to the body halved the step time.

## Shape sweeps

A shape sweep moves a sphere or capsule along a straight line against placed collision, and returns
the first hit. Hit volumes and projectiles use it, and it checks the tunneling guard. It reuses the
tests above: an overlap test at sampled distances along the path, then bisection onto the first
touching distance.

The overlap test measures to the nearest point of a shape, so a sphere that passes beside the end of
a wall does not hit it. Ties break like the use-key ray: nearest first, then the lower reference FormID.
