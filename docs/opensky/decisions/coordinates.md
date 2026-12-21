---
type: Decision
title: Coordinate systems, units, matrix conventions
description: World space stays Skyrim Z-up right-handed at native units; view/projection
  convert to Metal NDC. Fixes matrix convention, winding/cull, near/far, REFR euler.
tags: [decision, coordinates, math, rendering]
---

# Coordinates + units

Binding for every subsystem that touches positions, rotations, or projection.

## Decision

World space = Skyrim's, untouched. The axes, the unit, and the cell size are on
[the Skyrim page](../../skyrim/world/coordinates.md). Mesh vertices,
REFR placements, terrain heights flow through the engine verbatim — no per-asset rewrite,
no unit scaling. View + projection matrices alone convert to Metal clip space.

Why: one conversion point instead of N asset rewrites. Parsed data stays byte-comparable
to disk (probe/debug friendly), community docs (UESP, xEdit) stay directly applicable,
no drift risk between converted + unconverted assets.

## Matrix convention

- `simd` `float4x4`, column-major, column vectors: transform = `M * v`.
- Composition right-to-left: `world = T * R * S`, `clip = P * V * M * v`.
- All MatrixMath helpers follow this; anything else is a bug.
- A format that multiplies row vectors is converted at its decoder, never
  carried inward. NIF is one: its `Matrix33` is transposed on read
  ([NIF](../rendering/nif.md)). Havok needs no conversion.

## View + projection (basis change lives here)

- Eye space: Metal-conventional — +x right, +y up, camera looks down −z.
- `MatrixMath.lookAt(eye:target:up:)` builds the view matrix directly from Z-up world
  vectors; pass world up = +Z. Proper rotation + translation (det +1, no reflection) —
  the Z-up -> y-up basis change falls out of the RH orthonormal basis construction.
- `MatrixMath.zUpToYUp` = constant basis-change matrix (x,y,z) -> (x,z,−y), det +1.
  For fixed debug cameras + tests; `lookAt` already subsumes it.
- Projection: existing `MatrixMath.perspective` — RH, clip z in [0,1] (Metal NDC),
  `w = −z_eye`. Unchanged.

## Triangle winding + cull mode

Decision: `frontFacingWinding = .counterClockwise`, `cullMode = .back`. Observed, no
longer provisional.

Authoring rule (world space): a face is front when its vertices wind counter-clockwise
seen from outside — right-hand-rule triangle normal points outward. Matches Gamebryo/NIF
content (OpenMW renders the same meshes in OpenGL with CCW front) and OpenSky demo
geometry.

Observed on the demo scene's single-sided ground plane: under our
proper-rotation view + RH Metal projection, CCW-from-outside geometry reaches Metal's
rasterizer classified counter-clockwise — with the earlier provisional `.clockwise`
front the plane culled away entirely (interior faces of closed boxes masked the bug;
a single-sided quad exposed it). The original D3D-window-coords reasoning was off by
exactly one y-flip: Metal evaluates winding in NDC orientation (y-up), not framebuffer
y-down.

Checked against vanilla content (a `WhiterunExterior06` offscreen render): wall segments, towers and
building LODs all render solid from outside — nothing inside-out. Decision final.

## Near/far planes at Skyrim scale

Defaults: near = 10 units (~14 cm), far = 350,000 units (about 85 cells, ~5 km).

- The far plane lies past the distant LOD reach, `fBlockMaximumDistance` 250,000 units, plus
  half the diagonal of a level-32 block (about 92,700 units). A nearer far plane clipped the
  far mountains, so the horizon showed sky behind the nearer ridges.
- The view's depth attachment is `depth32Float_stencil8`. With the standard 0-to-1 depth, stored
  depth is about `1 - near / z`, so precision depends on the near plane, not the far one. At 20,000
  units one depth step is about 2.4 units. Do not shrink near below ~1 unit.
- Reverse-Z would give more precision far away. It is not built, because nothing shows
  depth fighting at the distances LOD draws.

## REFR euler rotation — order + sign

The storage, the probe observations, and the measured order are on
[the Skyrim page](../../skyrim/world/coordinates.md#refr-euler-rotation--order--sign).

Convention (with our CCW-positive rotation helpers):

```text
R = Rx(−rotX) * Ry(−rotY) * Rz(−rotZ)
world = T(position) * R * S(scale)      // XSCL uniform scale, default 1
```

`MatrixMath.placement(position:rotation:scale:)` implements exactly this compose.
