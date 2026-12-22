---
type: Subsystem
title: Impacts and decals
description: How OpenSky shows an impact model and places a decal, and the values it chose itself.
tags: [rendering, effects, combat, audio]
---

# Impacts and decals

The game's rules are on [the Skyrim page](../../skyrim/rendering/decals.md).

The impact model plays as a short effect at the contact point. It lives 2 s, like other
instant effect art ([visual effects](visual-effects.md)), and its NIF particle
systems run while it lives. With `IPCT` `DATA` orientation 0 the model's up turns to the
surface normal; any other orientation follows the projectile, which a contact point does not
carry, so the model stands upright.

## Decals

| Step | What OpenSky does |
| --- | --- |
| Size | A projectile's decal is square: one random width inside the `DODT` minimum and maximum. Other decals pick a random width and height |
| Turn | A random angle from 0 to 2π around the surface normal |
| Box | The decal is a box along the surface normal. It reaches the `DODT` depth to each side of the surface, so it is 2 × depth thick. Blood sprayed around a hit and blood on the ground reach 48 |
| Angle | Each pixel keeps the surface only when its normal meets the box axis at a cosine above the shared angle cosine, and fades toward that angle |
| Texture | One cell of a 2 x 2 grid, unless `DODT` has the no-subtextures flag |
| Parallax | A lit decal with a `TX04` height map moves its texture by the height: parallax occlusion in the `DODT` passes and scale with `DODT` flag `0x1`, plain parallax without it |
| Color | `DODT` color, divided by 255, times the texture |
| Alpha | `DODT` `0x2` blends by the texture's alpha, and `0x4` keeps only alpha above 128. With neither the decal is opaque |
| Spacing | Projectile and other decals use the divisor 16. Blood sprayed around a hit uses its `IPCT` placement radius, and a radius of 0 or less turns the rule off |

The box draws after the scene depth copy, as skin decals do (below). Each pixel the box covers
reads the scene depth and finds the surface point there. The texture draws where that point
lies inside the box, so the mark follows uneven ground and wraps a corner. A world decal marks
no skinned mesh: it draws only where no skinned mesh set the stencil bit. A frame with no depth
copy, or a decal whose `DODT` depth is 0, draws a flat quad 0.5 units off the surface instead,
depth tested, with no depth write.

A decal whose texture set has a normal map draws after the effect membranes, lit by the sun,
ambient light, and shadow, with fog. One without a normal map draws unlit, with fog. The random
values come from a fixed seed, so a run places the same decals each time.

## Skin decals

- An actor with no pose, or a hit with no body bone, keeps the decal in the actor's own frame
  (its feet, turned to its facing), facing out from its middle, level with the ground.
- Each frame with skin decals rebuilds the decal batches. A decal whose bone is gone, such as
  on a body part the actor no longer has, is not drawn.
- It draws as a box around the decal, not as a flat quad. Each pixel the box covers reads
  the scene depth and finds the surface point there. The texture draws where that point lies
  inside the box, so the mark wraps around an arm or a head. The box reaches as far in front
  of and behind the decal as its widest half side.
- A frame with skin decals copies the scene depth, as the water does
  ([water](water.md)). The boxes draw right after the copy. A frame with no copy,
  such as one with a non-perspective camera, draws them as flat quads.
- The box marks only skinned meshes, as the game does. Each skinned mesh that writes depth
  sets one stencil bit (the top bit of the 8-bit stencil) where it draws, and the box draws
  only where that bit is set. The depth split keeps the stencil, so the bit is still there
  after the copy. The ground near the feet and a held weapon stay clean. The SWF clip
  counts use the 7 bits below it.
- Its width and height are at most 16 units.

## Values OpenSky chose

- Picking the skin decal's bone by the nearest origin, the box depth, and the 16-unit size cap are
  OpenSky's own. Past the `uMaxSkinDecalPerActor` of the INI files, an actor's oldest skin decal
  goes.
- Plain parallax moves the texture by (height × 0.08 − 0.04) along the view, as lit meshes do, and
  parallax occlusion reaches 0.04 × the `DODT` scale deep. Both numbers are OpenSky's own. A lit
  decal's specular follows the game's rule for when it is on and uses the shininess as the exponent.
- The 2 x 2 subtexture grid is a reading of the vanilla blood textures, not a confirmed rule.
