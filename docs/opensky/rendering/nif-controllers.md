---
type: Subsystem
title: NIF controllers and interpolators in OpenSky
description: How OpenSky uses the animation controller and interpolator blocks of Skyrim SE
  meshes.
tags: [format, mesh, animation]
---

# NIF controllers and interpolators in OpenSky

The block layouts and the game's rules are on
[the Skyrim page](../../skyrim/formats/nif-controllers.md). `openskycli gaps` decodes every
block of every vanilla mesh and reports a block whose bytes are not used up exactly.

## What OpenSky does with them

- Cinematic cameras. The renderer uses the field of view from a `BSFrustumFOVController` while
  the shot plays and keeps the drawable's aspect ratio.
- Sequences. `BSNiAlphaPropertyTestRefController` keys set an animated shape's alpha
  test threshold (0 to 255) in the effect pose. `NiFloatExtraDataController` keys feed the
  extra data they name. The 0.5 threshold for `hkVis:` is OpenSky's choice.

- Node controllers that play on their own clock. A transform controller that no manager feeds,
  a lag bone, and a bone LOD controller move nodes of a placed mesh
  ([object animation](../animation/object-animation.md#node-controllers)). The rules are on the
  Skyrim page.

- Shader property controllers that play on their own clock. See the next section.

- Lightning bolts. Each `BSProceduralLightningController` becomes a bolt at the first shape
  below its target node ([particles](particles.md#lightning)). A sequence feeds it
  by the interpolator IDs `Generation`, `Mutation`, `ArcOffset`, `Length`, and `Width`.

### Shader property controllers

The renderer's animation time maps into the keys of a controller that plays on its own clock.

The variable numbers come from nif.xml:

| Enum | Values OpenSky draws |
| --- | --- |
| `EffectShaderControlledVariable` | 0 emissive multiple, 1 to 4 falloff start and stop angle and opacity, 5 alpha, 6 U offset, 7 U scale, 8 V offset, 9 V scale |
| `EffectShaderControlledColor` | 0 emissive colour |
| `LightingShaderControlledFloat` | 0 refraction strength, 8 environment map scale, 9 glossiness, 10 specular strength, 11 emissive multiple, 12 alpha, 20 U offset, 21 U scale, 22 V offset, 23 V scale |
| `LightingShaderControlledColor` | 0 specular colour, 1 emissive colour |

On an effect shape the alpha and the emissive colour change the effect base colour.
`openskycli nif <path> --controllers` lists the controllers of a mesh.

### Node controller rules

- Path bank. OpenSky measures the bend c as the change of heading per unit of length, and
  rolls the other way in a right turn; the sign is not confirmed.
- Lag bone. The actor build reads the `LagBone` node from the skeleton mesh and adds it after
  the rig's bones, hung from the nearest rig bone above it. Each frame it trails that bone's
  motion in the world, where the actor's graph places the actor. Skins and props that name
  `LagBone` follow it, and `openskycli game state actors` shows each lag bone's trail under
  `lagBones`.
- Bone LOD. A placed mesh has no rig order, so there the named node and its subtree stop.
- OpenSky applies no `iBoneLODDistMult` value. It parses the `NiBSBoneLODController` node groups and
  uses none.

## Commands

- `openskycli skeleton --all` lists the bones of a rig with their importance values.
