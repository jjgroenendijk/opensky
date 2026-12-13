---
type: Subsystem
title: Impacts and decals
description: How a footstep, a melee hit, or a projectile hit shows its impact model and
  leaves a decal, and the approximations OpenSky makes.
tags: [rendering, effects, combat, audio]
---

# Impacts and decals

An impact is what a contact shows: dust under a step, sparks off stone, blood spray from a
hit. A decal is the flat mark it can leave, such as a blood splat. Both come from the same
`IPCT` record that picks the impact sound ([footstep records](../formats/footstep.md)).

## Data flow

```text
footstep:   FSTP tag  -> IPDS -> IPCT for the ground material
melee hit:  WEAP INAM -> IPDS -> IPCT for the body material
projectile: PROJ / WEAP -> IPDS -> IPCT for the surface or body material
IPCT -> sound, MODL impact model, DNAM TXST + DODT decal
```

The material lookup follows the `MATT` `PNAM` parent chain ([material types](../formats/material-type.md)).
An actor's body material is its race's `RACE` `NAM4` impact material. On a struck actor the
impact set is the attacker's weapon `INAM`, else the attacker's race `NAM5`. A race with both
`DATA` `0x2000` and `0x4000` (no blood spray, no blood decal) gets no decal.

The impact model plays as a short effect at the contact point. It lives 2 s, like other
instant effect art ([visual effects](visual-effects.md)), and its NIF particle
systems run while it lives. With `IPCT` `DATA` orientation 0 the model's up turns to the
surface normal; any other orientation follows the projectile, which a contact point does not
carry, so the model stands upright.

## Decals

The decal texture is the `TXST` `TX00` diffuse. Its size and color come from `DODT`. The
`IPCT` `DODT` wins over the `TXST` one. `IPCT` `DATA` flag bit 0 means "no decal data": the
`IPCT` holds no `DODT`, so the `TXST` one applies. In `Skyrim.esm` the blood spray, the frost
blasts, the rune marks, and the dragon landing set it, and all of them leave a decal.

| Step | What OpenSky does |
| --- | --- |
| Size | A projectile's decal is square: one random width inside the `DODT` minimum and maximum. Other decals pick a random width and height |
| Turn | A random angle around the projectile's direction, or around the surface normal for other decals |
| Shape | A projectile's square is projected onto the surface along its flight, so an oblique hit stretches it |
| Texture | One cell of a 2 x 2 grid, unless `DODT` has the no-subtextures flag |
| Color | `DODT` color, divided by 255, times the texture |
| Alpha | `DODT` `0x2` blends by the texture's alpha, and `0x4` throws away alpha below 128. With neither the decal is opaque |
| Place | 0.5 units off the surface, depth tested, no depth write |

A decal whose texture set has a normal map draws after the effect membranes, lit by the sun,
ambient light, and shadow, with fog. One without a normal map draws unlit, with fog. The random
values come from a fixed seed, so a run places the same decals each time.

`[Decals] uMaxDecals` limits the live decals, 1000 by default; the oldest goes first. `[Display]
iMaxDecalsPerFrame` limits the decals placed in one frame, 100 by default; later ones that frame
are dropped. A decal lives 30 s by default, a `[Display]` setting.
`[Decals] bDecals` turns decals off ([graphics options](../engine/graphics-options.md)).

## What the game does

- Size: a projectile's decal is square. One random value between the `DODT` minimum and maximum
  width is kept per projectile and used for both sides; the height values are not used. A script
  `PlayImpactEffect` picks width and height separately.
- Direction: the decal projects along the projectile's direction, not along the surface normal,
  turned by a random angle from 0 to 2π around that direction.
- Subtexture: a random quarter of the texture, 0 to 3, or the whole texture with `DODT` flag
  0x8. Some projectiles give a fixed quarter and a fixed turn. A quarter's UV is UV × 0.5 + 0.25,
  moved by 0.5 for quarters 1, 2, and 3.
- Count: one decal per touched collision body whose material matches, and one per piece of
  geometry hit. The game walks the render geometry under the node that owns the struck collision
  body, and skips hidden pieces and decal pieces. An `[Decals]` INI option, on by default, lets
  alpha-blended and alpha-tested geometry get decals; with it off they are skipped. With no
  render geometry under that node, no decal is made. Skinned geometry gets skin decals.
- Limits: decals are made only while decals are on, within the decal distance of the player's
  position, under a per-frame and a total cap. The distance is a `[Display]` setting, 800 by
  default; a decal at exactly that distance is made. A forced decal skips the distance test.
- Spacing: a new decal is refused when its squared distance to an old one is at most
  (max(new width, new height) + old width)² / 16. The 16 is fixed for projectile decals. The
  positions are the hit points. Only decals on the same object as the struck geometry count,
  newest first. A refused hit changes nothing else: no old decal is refreshed, and the per-frame
  count does not grow. A forced decal, or the `[Decals]` force-all option (off by default),
  skips the rule.
- Look: `DODT` flag 0x2 alpha-blends the decal and 0x4 alpha-tests it at 128. The colour / 255 and
  the `IPCT` angle threshold go to the decal. The width, height, and `DODT` depth are divided by the
  struck node's world scale. The decal clips to a box of width and height, reaching the depth to
  both sides of the hit point along the projection, so 2 × depth thick. The texture set picks the
  lighting ([TXST](../formats/land.md#txst)).

## Skin decals

With `[Decals] bSkinnedDecals` on, a hit on an actor puts its decal on the actor instead of on
the ground:

- The decal rides the body bone whose origin is nearest the hit point, and faces out from
  that bone. Weapon, shield, quiver, camera, magic, arrow, and root nodes are not body bones.
  The bone moves with the animation, so a mark on a forearm follows the arm.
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
- `[Decals] uMaxSkinDecals` limits the live skin decals, 100 by default. `[Display]
  iMaxSkinDecalsPerFrame` limits those placed in one frame, 25 by default, and a `[Decals]`
  setting limits them to 25 per actor. `bDecals` off also turns them off.

## Where OpenSky differs

- A skin decal marks every skinned mesh inside its box, so a second actor standing in the box
  is marked too. Picking the bone by the nearest origin, the box depth, and the 16-unit size cap
  are OpenSky's own. Past 25 on one actor, its oldest skin decal goes.
- The spacing rule checks every live decal, not only those on the struck object, because a
  contact point does not say which object it hit. Blood sprayed around a hit skips the rule.
- Every hit decals the surface it struck once; OpenSky does not walk the render geometry under
  the struck body, so hidden pieces are not skipped.
- A decal is one flat quad. It does not wrap around a corner or follow uneven ground. A shot
  that meets the surface at a cosine of 0.2 or less lays its decal flat instead of stretching it.
- A lit decal uses the surface normal, not its own normal map, and has no parallax, glow, or
  environment look. Its specular follows the game's rule for when it is on and uses the
  shininess as the exponent, but it is a plain sun highlight at full strength, with no gloss
  map.
- The 2 x 2 subtexture grid is a reading of the vanilla blood textures, not a confirmed rule.
- Vanilla footstep `IPCT` records have a dust model and no decal, so steps leave no marks.
