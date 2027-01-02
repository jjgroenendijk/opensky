---
type: File Format
title: NIF Havok collision
description: Skyrim SE bhk collision objects, collision filters, the shape graph, compressed
  meshes, triangle strips, and surface materials.
tags: [format, nif, havok, collision, geometry, physics]
---

# NIF Havok collision

A Skyrim NIF attaches Havok collision to a scene node through a collision object. A collision
object leads to a rigid body and a shape graph. The mass, joints, and ragdoll data
of a rigid body are in [NIF rigid bodies](nif-rigid-body.md). The per-cell
collision world is in [collision world](../physics/collision-world.md).

Main source: NifTools [`nif.xml`](https://github.com/niftools/nifxml/blob/develop/nif.xml),
types `bhkNiCollisionObject`, `bhkWorldObject`, `bhkEntity`, `bhkRigidBodyCInfo2010`, the
shape types below, `bhkCMSChunk`, `bhkCMSBigTri`, `bhkQsTransform`,
`hkPackedNiTriStripsData`, and `NiTriStripsData`. The compressed chunk math and strip
reading were checked against
[PyNifly/nifly](https://github.com/BadDogSkyrim/PyNifly/blob/main/NiflyDLL/NiflyWrapper.cpp).

## Units and transforms

Havok stores meters. Skyrim uses its own units. Every Havok position, translation, half
extent, and radius is multiplied by `69.99125` game units per meter. Rotations and shape
scale have no unit. Matrices use column vectors: `parent * local`.

The one exception is the `NiTriStripsData` under a `bhkNiTriStripsShape`. Its vertices are
already in game units, so they are not multiplied. The transforms above them still are.
Example: in `landscape\trees\treepineforestuprooted01.nif` the strip vertices span 2400
units in x, about the length of the drawn trunk, and a `bhkTransformShape` moves them by
-16.66 meters (-1166 units).

The transform of a shape is built in this order:

1. The model transform of the target `NiAVObject`, from the scene walk.
2. `bhkRigidBodyT` adds its stored translation and rotation. Plain `bhkRigidBody` stores the
   same fields but ignores them.
3. `bhkTransformShape` and `bhkConvexTransformShape` add their `Matrix44`.
4. A compressed mesh chunk may add a `bhkQsTransform` to its vertices.

Real data check: `mineoreiron04.nif` has collision bounds within 1 to 2 units of its render
bounds on each side. City walls follow their render footprint in X and Y but reach higher,
which fits blockers placed on purpose.

## Collision object and body

| Block | Fields read |
| --- | --- |
| `bhkCollisionObject` | Target ref, uint16 flags, rigid body ref |
| `bhkBlendCollisionObject` | The same three, then two blend gain floats (not read) |
| `bhkRigidBody` / `bhkRigidBodyT` | Shape ref, `HavokFilter`, 20-byte world info, response and callback bytes, `bhkRigidBodyCInfo2010`, constraint refs, uint16 body flags |
| `HavokFilter` | uint8 layer, uint8 flags, uint16 group |

The filter flags byte is a bit field (`nif.xml` `CollisionFilterFlags`): bits 0-4 are a
biped part, bit 5 "MOPP Scaled", bit 6 "No Collision", bit 7 "Linked Group". The biped part
has a meaning only on layers `SKYL_BIPED` (8), `SKYL_DEADBIP` (32), and `SKYL_BIPED_NO_CC`
(33). On other layers there is no part, and 0 is not "no part", because 0 is itself a part
(`P_OTHER`, which vanilla puts on `NPC Neck`). Every body of the vanilla human
`skeleton.nif` is on layer 8, group 0, with the correct part number. See
[ragdoll self-collision](../physics/ragdoll-solver.md#self-collision).

Two bodies in the same group do not collide, except the parts of a ragdoll and bodies with the
"Linked Group" bit. When an object enters the world, all its bodies get the group of its first
body. When that group is 0, the object gets a new number that no other object has, unless its
layer has a fixed group. Clutter, weapons, props, and debris have none. So two copies of a model
with group 0 collide, and two copies of a model with another group do not.

When the root node has no collision object, the first direct child with one takes its part. If its
body moves, it moves the whole object ([objects with several
bodies](../physics/objects-with-several-bodies.md)).

A body is solid for the player when all of these are true:

- Neither layer is `SKYL_TRIGGER` (12) or `SKYL_NONCOLLIDABLE` (15).
- Neither filter has the "No Collision" bit (`0x40`).
- Both response types are `RESPONSE_SIMPLE_CONTACT` (1).

A trigger volume is a body on layer 12 in either filter. This is not the same as "not
solid": layer 15, the "No Collision" bit, or another response also make a body not solid,
without making it a trigger. Trigger bodies go to the per-cell trigger set for
`OnTriggerEnter` and `OnTriggerLeave`.

## Shape phantoms

A `bhkSPCollisionObject` holds the same three fields as `bhkCollisionObject`, but its body
ref names a `bhkSimpleShapePhantom`. A phantom reports overlaps and pushes nothing:

| Field | Type |
| --- | --- |
| Shape | Ref |
| Filter | `HavokFilter` |
| World object info and unused bytes | 28 bytes |
| Transform | `Matrix44`, phantom to target node |

The transform's last float is 0 on the install, for example in
`traps\pressureplate\trapstonepressureplate02.nif` and `traps\tripwire\traptripwire01.nif`.
The matrix places the phantom.

On the
install, most phantoms are on layer 12 (trigger) or layer 30 (character controller), and
their shapes are mostly transform, capsule, convex, and sphere shapes.

## Shape graph

`bhkCylinderShape` is a material, a float32 convex radius, 8 unused bytes, two
`Vector4` end points, a float32 radius, and 12 unused bytes. `bhkPlaneShape` is a material,
12 unused bytes, a `Vector3` normal, a float32 distance from the origin, then `Vector4`
half extents and a `Vector4` centre. On the install, 70 cylinders are mostly in
`_resourcepack` meshes, and the one plane is in
`plants\switchnodechildren\slaughterfisheggcluster01_1.nif`.

A `bhkConvexVerticesShape` stores points and plane equations, but no faces. A plane's normal gives
the direction of a face: the face is every point furthest along that normal. The planes cannot be
used as they are, because some sit outside the points by the shape's convex radius. For example, the
leaf of `architecture\farmhouse\farmhouseldoor01.nif` has a radius of 0.05 Havok units, and each of
its planes lies that far outside its points.

### Convex radius

A box, a convex hull, and a cylinder store a convex radius after the material: a shell
around the shape, so the solid reaches that far past the stored points. For example, a
radius of 0.05 Havok units is 3.5 game units on each side. A sphere and a capsule store their
whole radius, so nothing grows them. Against a triangle the distance is taken between the
stored shapes, and then the radius of both sides is taken off. So the edges and corners of the
grown shape are round, also those of a box.

Convex planes: XYZ is the outward normal, with no unit. W is the signed distance and gets
the unit factor.

## Compressed mesh

`bhkCompressedMeshShapeData` has, in order: compression data and a bounding box, counted
material arrays, chunk material records, a named material count, 32-byte transforms, big
vertices, 12-byte big triangles, chunks, and a convex piece count.

- Big vertices are float4 XYZ, times the shape scale and the unit factor.
- A big triangle is three uint16 indices, a material index, and welding data.
- A chunk has a translation, a material, a chunk reference, a transform index, uint16 XYZ
  values, an index list, strip lengths, and welding data.

A chunk vertex is:

`point = chunkTranslation + SIMD3(uint16XYZ) / 1000`

Then the chunk transform, if any, then the shape scale and unit factor. Strips alternate
their winding. Indices after all strips are plain triangles.

### Welding

Welding data stops a body from catching on the edge between two flat triangles. It holds one 5-bit
number `i` for each edge of a triangle. From 0 to 30 it is an angle, `i x 12 - 180` degrees, so 15
means flat, a greater number an outward (convex) edge, and a smaller one an inward (concave) edge.
31 means there is no neighbour and no correction.

It applies to every sphere, capsule, or convex shape that touches a triangle of a compressed mesh or
of the land. Triangles of `bhkPackedNiTriStripsShape` and `bhkNiTriStripsShape` have type 6. The
layer and the motion type do not matter. A ray does not use it. A contact on the flat face does not
change. A contact on an edge can change, and one on a corner uses one of its edges.

| Welding type | Meaning |
| --- | --- |
| 0 | One-sided, the front is anticlockwise |
| 4 | One-sided, the front is clockwise |
| 5 | Two-sided |
| 6 | None |

One-sided welding:

1. With an angle above 0, the normal of the contact may lean away from the normal of the triangle by
   up to that angle. With 0 or less it may not lean at all.
2. A normal that leans further becomes the normal of the triangle, turned around the edge by the
   limit.
3. The depth is measured again along the new normal.
4. On a mesh, the contact is dropped when the centre of the shape is behind the new normal.

Example: the edge between two flat squares has 15, which is 0 degrees. So a contact there always
gets the normal of the triangle, and a box that slides over the edge does not catch.

So the numbers 0 to 14 all act like 15 in one-sided welding.

Two-sided welding keeps a normal inside the limits and moves one outside them to the nearer limit.
It drops a contact in the forbidden middle or on a corner. The number 31 has no special meaning
here.

The type is a byte right after the bounding box of `bhkCompressedMeshShapeData`, before the material
type byte. It holds for all triangles of the shape. Every mesh of the install has type 0.

The welding list of a chunk is as long as its index list. A triangle uses the value at the place of
its first index. So a strip of length `L` uses its first `L - 2` values, and a plain triangle uses
the first of its three. Example: a strip of length 5 and one plain triangle use values 0, 1, 2, and
5.

The edges follow the order of the corners in the file:

| Triangle | Bits 0 to 4 | Bits 5 to 9 | Bits 10 to 14 |
| --- | --- | --- | --- |
| Strip, place 0, 2, 4, ... in its strip | First-second | Second-third | Third-first |
| Strip, place 1, 3, 5, ... in its strip | Second-third | First-second | Third-first |
| Plain triangle and big triangle | First-second | Second-third | Third-first |

Bit 15 is not used.

### The welding of the land

The [land](../physics/collision-world.md#land) has no stored welding. The game makes one-sided
numbers from the angle between two neighbouring triangles: above 0 for an outward edge, below 0
for an inward one. The angle is rounded toward flat to a multiple of 12 degrees, and the number is
that multiple divided by 12, plus 15. So every edge flatter than about 12 degrees gets 15.

The game works out the angle with a fast formula, so the limits are a little off:

| Limit | 12 | 24 | 36 | 48 | 60 | 72 | 84 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| True angle where the number changes | 12.19 | 24.34 | 36.09 | 48.05 | 59.74 | 71.70 | 83.94 |

Above 90 degrees the limits mirror: the one for 96 is 180 minus the one for 84.

Each quadrant is welded alone. An edge on its border has no neighbour there, and gets 15, not 31. So
a ridge that runs exactly along a border acts as if it were flat.

Example: a ridge along a grid line has the heights 0, 32, 0 over two squares of 128 units. Its true
angle is 28.07 degrees, so it rounds to 24 and gets 17: a normal may lean up to 24 degrees. A valley
with the heights 32, 0, 32 gets 13, which acts like 15.

### Chunk references

A chunk with a reference other than `0xffff` is a second copy of another chunk of the same list,
counted from 0. It takes the translation, vertices, indices, strips, welding, and material of that
chunk, and only the transform index is its own. Its own arrays are never used and can be empty. Only
one step is followed: a reference in the other chunk is ignored. Transform index `0xffff` means no
transform.

Every chunk on the install has reference `0xffff` and a transform index.

## Triangle strips

`hkPackedNiTriStripsData` has uint16 triangles, each with a welding value that no contact uses,
float3 or float16 vertices, then sub-shape rows (`hkSubPartData`: Havok filter, vertex count,
material). The sub-shapes split the vertex array. A triangle belongs to the sub-shape of its first
vertex.

`NiTriStripsData` starts with the old `NiGeometryData` fields. One wrong width moves every
later field, so here is the order (`NiGeometryData -> NiTriBasedGeomData ->
NiTriStripsData`):

| Field | Width | Note |
| --- | --- | --- |
| Group ID | uint32 | |
| Num Vertices | uint16 | |
| Keep Flags, Compress Flags | 1 byte each | |
| Has Vertices | 1 byte | |
| Vertices | 12 bytes each | |
| BS Vector Flags | uint16 | Bit 0: one UV set. Bit 12: tangents |
| Material CRC | uint32 | A render material name, not a Havok surface |
| Has Normals | 1 byte | Normals 12 bytes each, then tangents and bitangents 24 each |
| Bounding sphere | 16 bytes | Center and radius |
| Has Vertex Colors | 1 byte | Colors 16 bytes each |
| UV set | 8 bytes each | Once, when bit 0 is set |
| Consistency Flags | uint16 | Not uint32 |
| Additional Data | ref | |
| Num Triangles | uint16 | Must match the triangles built |
| Num Strips, strip lengths | uint16 each | |
| Has Points | 1 byte | |
| Points | uint16 each | The sum of the strip lengths |

Reading Consistency Flags as 4 bytes once lost the collision of every vanilla mesh that uses
`bhkNiTriStripsShape`, such as `clutter\coffins\nordiccoffinstatic03` and the fallen pine
`landscape\trees\treepineforestuprooted01`.

One vanilla mesh, `dungeons\caves\green\epic\cavegemid01`, has two strip shapes. A
`bhkTransformShape` moves one of them 146.3 meters (10,240 units) along x, away from the
drawn rock.

## Surface material

Every shape has a `SkyrimHavokMaterial` value. One shape has one material. Some blocks
store several.

| Block | Material |
| --- | --- |
| `bhkSphereShape`, `bhkBoxShape`, `bhkCapsuleShape`, `bhkConvexVerticesShape` | First uint32 of the shape |
| `bhkNiTriStripsShape` | First uint32 of the shape, for all its strips blocks |
| `bhkPackedNiTriStripsShape` | The sub-shape each triangle is in |
| `bhkCompressedMeshShape` | The chunk material table, per chunk and per big triangle |

`NiTriStripsData`'s Material CRC is not a surface. Turning the value
into a `MATT` record needs the plugin. See [material types](material-type.md).

Real data check: in Tamriel cell (6, -2), every shape's material resolves to a `MATT`.
`mineoreiron04.nif` gives one `MaterialDirt` shape and one `MaterialStone` shape, so a mesh can hold
shapes of more than one material.

## MOPP

MOPP ("memory optimised partial polytope", nif.xml) is a search tree over the child shape's
triangles. It only finds which triangles may touch a box faster, and holds no shape of its
own. A test against the child's triangles gives the same contacts, so no vanilla file needs it.
