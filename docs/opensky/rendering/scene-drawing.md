---
type: Subsystem
title: Scene drawing
description: How a render scene reaches the GPU - the terrain splat pipeline and its texture binding
  choice, frustum culling, instanced draw groups, and swapping scenes between frames with a retire
  list and residency rules.
tags: [rendering, metal, terrain, culling, streaming]
---

# Scene drawing

This page covers what the [Metal 4 renderer](metal4-renderer.md) does with a scene:
terrain, culling, instancing, and swapping.

## Opaque alpha

Opaque and alpha-test draws do not write their own alpha. Their alpha (texture alpha times vertex
alpha) only decides the alpha test. The shader writes the snow and reflection masks to the alpha of
the scene target instead, for the passes that read them. The frame is premultiplied when it is saved
or shown, so a lower alpha would turn a lit pixel pure white, and alpha 0 would turn it black.
Vanilla meshes need this: the ground skirt of `MountainCliffSlope.nif` has vertex alpha from 0 to
0.5 and no `NiAlphaProperty`, because the game fades it into the terrain.

## Solid surfaces

An Apple GPU can skip the shading of a pixel that a nearer surface covers. It cannot do this for a
pipeline whose fragment function may drop a pixel (`discard_fragment`), because the surface behind
might still show. The lit-mesh shader drops pixels for screen-door fades, membrane holes, fire
refraction, and overlay materials, so it has three opaque pipelines. The renderer picks one for each
draw from the draw's uniforms:

| Pipeline | Used for |
| --- | --- |
| Opaque | Groups that may drop a pixel, and groups with an instance that fades or is cut |
| Solid | Everything else |
| Plain | Solid static meshes with only a normal map and specular light; the other terms are left out when the shader compiles, so it is smaller |

The GPU culling kernel steps the fades of large groups itself. The CPU does not read them back. It
follows the slowest fade an instance of the group can still have, and uses the solid pipeline once
that fade is over. A material that gets a new term in the shader needs that term in
`ShadingTermSetPlain`, or its draws use the solid pipeline.

## Blended shapes

A shape whose `NiAlphaProperty` blends and does not alpha-test draws in its own pass,
after the cell water plane: stream water, foam, and waterfalls such as
`Effects\FXCreekFlatLong01.nif`. Skinned shapes take this pass too: a FaceGen head's beard
and brows (for example `beardshort06.dds` and `malebrow_1.dds` on Ralof) blend without a test,
so an opaque draw shows their clear texels as dark patches on the face. The pass sorts its
groups farthest first, tests depth without writing it, and blends straight alpha. These
shapes cast no sun shadow. They ride the alpha-test list, so culling and texture streaming
treat them like any other group.

A shape that both blends and alpha-tests stays in the alpha-test pass, because foliage and
hair often set both and need depth writes and shadows. Instances inside one group are not
sorted.

## Terrain splat

Terrain has its own pipeline. It draws one item per `LAND` quadrant
([terrain](../world/terrain.md)),
between the opaque and alpha-test lists. One draw blends the quadrant's `BTXT` base texture with up
to 8 `ATXT` layer textures by the per-vertex `VTXT` opacities (UESP LAND).

The textures bind per quadrant: the base at the diffuse slot, and the layers as an MSL
`array<texture2d<float>, 8>` on the 8 slots after it. Unused slots get the base texture again, so
every declared argument is valid. The shader loop stops at the layer count. Two other ways were
rejected:

- A `texture2d_array` needs the same size, format, and mip count in every layer. Vanilla `TXST`
  textures differ, so it would need copies at load time.
- One draw per layer needs a blending pipeline, a depth-equal state, and N draws with framebuffer
  blending. One pass with a shader loop is cheaper.

The cap is 8 layers, `ATXT` layer numbers 0 to 7, the format maximum per UESP and xEdit. Vanilla
peaks near 6 per quadrant ([land](../world/land.md)), so nothing real is dropped. Extras are
dropped
and counted.

Weights are a second vertex stream (two float4 lanes, stride 32), so the 48-byte static layout stays
as it is. `VTXT` positions 0 to 288 index the 17 by 17 quadrant grid row by row (UESP LAND), which
is
the order the mesh builder writes vertices, so a sample maps to a vertex one to one.

The blend starts at the base and, in layer order, does `mix(albedo, layerColor, saturate(weight))`.
A straight blend is the plain reading of the opacities. The exact vanilla blend curve is not
confirmed. Lighting after the blend is the static path, so terrain matches buildings. Terrain is
always opaque. Its normal maps are on by default ([terrain](../world/terrain.md)). The UV tiling
density, 2 quads per repeat, is not confirmed either, but looks right at Whiterun.

## Frustum culling

The frustum is six inward planes taken from the combined `P * V` matrix, after Gribb and Hartmann,
"Fast Extraction of Viewing Frustum Planes from the World-View-Projection Matrix" (2001). It differs
from the paper twice. Column vectors (`clip = M * v`) put the planes on the rows, not the columns.
Metal's clip z runs 0 to 1, not OpenGL's -1 to 1, so near is row 2 alone and far is row 3 minus row
2. This was checked against the real projection coefficients.

The box test checks, per plane, only the corner furthest along the normal. A box that crosses a
plane
or is inside passes. Only a box fully outside one plane fails. So it never culls a visible box.

Every draw item has a world bounding box. A placement's box is shared by all its meshes, which is
safe. Terrain uses its patch box. An item with no box is never culled. One frustum is built per
frame from the exact view projection the shaders get. Draw stats count draw calls, drawn instances,
and culled instances.

## Instanced draws

Instances that share a mesh and a material draw as one instanced call. A group's key is the mesh,
the
diffuse texture, and the draw state: shadow casting, point-light and shadow reception, the face
morph, the layer, alpha blending, and whether it is an effect. A mesh belongs to one model, and the
model fixes one material per slot, so the mesh already implies the material. The texture is in the
key only as a safety check. Two instances of one mesh with different draw state draw in two
groups. The first
appearance fixes group order, so frames are deterministic. Merging cells groups again across them,
so neighbor cells that place the same model share one draw.

Group data (UV, alpha, threshold) stays in the 256-byte-aligned draw ring. Instance data (model
matrix, normal matrix, and grass data, 160 bytes) goes in a packed ring. The vertex shader indexes
it
with `[[instance_id]]`, bound at the group's first visible instance. `instance_id` starts at 0 in
each draw call, so the pointer lands on the group's visible instances.

Culling works per instance. Each frame writes only visible instances, packed, and draws the group
with that count. A fully culled group is skipped and uses no uniform slot. Terrain is not instanced.
Grass uses the instance ring with its own pipeline ([grass](../world/grass.md)).

## Billboard shapes

A rigid shape below an `NiBillboardNode` keeps the node's position, rest rotation, and mode in
its own frame. The flatten takes the nearest billboard above the shape. The static vertex shader
turns the shape about that node to the frame's camera, by the rules on the
[sequence page](nif-sequences.md#billboard-nodes). It works in world space from the
instance's model matrix, so each placement turns about its own pivot in the same instanced draw.
The turn also rotates the normal and the tangent frame. The draw ring stores the node's position
with the mode plus 1, so a zeroed slot draws the shape at rest.

A skinned shape is not turned here: its pose already holds the turn
([node controllers](../animation/object-animation.md#node-controllers)). A billboard shape casts no
sun shadow, because the shadow and ray-traced passes draw it unturned. Its motion for temporal
upscaling is the camera's motion only.

## Swapping scenes

A new scene replaces the old one between frames, which is what [cell
streaming](../world/cell-streaming.md)
needs. It runs on the same thread as drawing, so "between frames" comes from sharing that thread,
never from waiting on the GPU. A camera can come with it, which resets the sun and the fly pose.

- Rings have a capacity of the next power of two at or above the draw count, so most swaps reuse
  them. A bigger scene gets a new ring and retires the old one. A ring is never reused in place,
  because frames in flight may still read it.
- Retired allocations are kept alive in a list, tagged with the newest committed frame. An entry is
  dropped once the frame event shows that frame finished. The list is cleaned during drawing and
  swapping, and a swap never waits.
- Residency set membership has no reference count, and a removal takes effect at commit even if a
  queued frame still uses the allocation. So a swap only adds the new scene's allocations. Removal
  happens at cleanup, after the frame is proven done, and skips anything the live scene still uses.
  A swap from A to B and back to A, or two cells sharing a mesh, can make one allocation both
  retired
  and live.

The streamer keeps its cells in a composition keyed by cell coordinate. It merges them in (x, y)
order, so the merged scene is deterministic. Distant LOD joins the draw list and residency, but not
the bounds used to frame the first camera, so horizon models do not change the start view.
