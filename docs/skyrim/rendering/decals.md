---
type: Game Behaviour
title: Impacts and decals
description: How a footstep, a melee hit, or a projectile hit shows its impact model and leaves a
  decal.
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

The material lookup follows the `MATT` `PNAM` parent chain ([material
types](../formats/material-type.md)).
An actor's body material is its race's `RACE` `NAM4` impact material. On a struck actor the
impact set is the attacker's weapon `INAM`, else the attacker's race `NAM5`. A race with both
`DATA` `0x2000` and `0x4000` (no blood spray, no blood decal) gets no model and no decal.

## Decals

The decal texture is the `TXST` `TX00` diffuse. Its size and color come from `DODT`. The
`IPCT` `DODT` wins over the `TXST` one. `IPCT` `DATA` flag bit 0 means "no decal data": the
`IPCT` holds no `DODT`, so the `TXST` one applies. When the `TXST` has none either, the decal
takes the defaults below. In `Skyrim.esm` the blood spray, the frost blasts, the rune marks,
and the dragon landing set it, and all of them leave a decal.

The angle cosine is shared by every world decal. It starts at 0.25. Each impact with a decal
sets it to the cosine of its `IPCT` angle threshold, in degrees, but not below 0.01. A surface
pixel at cosine c to the box axis shows with alpha (c − cosine) / (1 − cosine), and is thrown
away at or below the cosine. A flat floor under a decal faces its axis, so c is 1 and it shows
fully.

An impact whose `DATA` flag sends it to a texture set with no `DODT` uses these defaults:
width and height 8 to 32, depth 32, shininess 4, parallax scale 1, 4 parallax passes, no flags,
and white.

`[Decals] uMaxDecals` limits the live decals, 1000 by default; the oldest goes first. `[Display]
iMaxDecalsPerFrame` limits the decals placed in one frame, 100 by default; later ones that frame
are dropped. A decal lives 30 s by default, a `[Display]` setting.
`[Decals] bDecals` turns decals off ([graphics options](graphics-options.md)).

## What the game does

- Size: a projectile's decal is square. One random value between the `DODT` minimum and maximum
  width is picked per impact and used for both sides, on every mesh piece the impact touches;
  the height values are not used. A script `PlayImpactEffect` picks width and height separately.
- Direction: the box axis is the impact normal, which points out of the struck surface. An arrow
  or a bolt takes it from the physics contact point, and a cone projectile, such as flames, from
  its ray hit. The flight direction is never the decal axis. The box is turned by a random angle
  from 0 to 2π around that normal. An oblique hit on a flat wall leaves the same square as a hit
  at 90°; the mark stretches only where the surface tilts away from the normal, as any box
  projection does.
- Runes: a lobbed projectile with the `PROJ` alternate trigger flag, a proximity above 0, and a
  spell takes the projectile's own rotation for the box, with no random turn and the whole
  texture.
- No decal: a projectile without a spell leaves no decal on an actor, and none is made beyond the
  decal distance.
- Subtexture: a random quarter of the texture, 0 to 3, or the whole texture with `DODT` flag
  0x8. A quarter's UV is UV × 0.5 + 0.25, moved by 0.5 for quarters 1, 2, and 3.
- Count: one decal per touched collision body whose material matches, and one per piece of
  geometry hit. The game walks the render geometry under the node that owns the struck collision
  body, and skips hidden pieces and decal pieces. An `[Decals]` INI option, on by default, lets
  alpha-blended and alpha-tested geometry get decals; with it off they are skipped. With no
  render geometry under that node, no decal is made. Skinned geometry gets skin decals.
- Limits: decals are made only while decals are on, within the decal distance of the player's
  position, under a per-frame and a total cap. The distance is a `[Display]` setting, 800 by
  default; a decal at exactly that distance is made. Blood and projectile marks share these limits.
  A forced decal skips the distance test. On an actor it also skips the per-frame limit and the
  live total, but not the cap per actor. The blood on a body that the player hits is a forced
  decal; blood on the ground and on walls is not.
- Spacing: a new decal is refused when its squared distance to an old one is at most
  (max(new width, new height) + old width)² / divisor. The divisor is 16 for projectile and script
  decals. Blood spray and blood on the ground or a wall pass their `IPCT` placement radius
  instead, and a radius of 0 or less turns the rule off. No other reader of the placement radius
  is known. The
  positions are the hit points. Only decals on the same object as the struck geometry count,
  newest first. A refused hit changes nothing else: no old decal is refreshed, and the per-frame
  count does not grow. A forced decal, or the `[Decals]` force-all option (off by default),
  skips the rule.
- Look: `DODT` flag 0x2 alpha-blends the decal and 0x4 alpha-tests it, keeping alpha above 128,
  so 128 itself is thrown away. The colour / 255 goes to the decal. The width, height, and `DODT`
  depth are divided by the struck node's world scale. The decal clips to a box of width and
  height, reaching the depth to both sides of the hit point along the axis, so 2 × depth thick.
  Blood spray and blood on the ground use depth 48. No limit clamps these values. The texture set
  picks the lighting and parallax ([TXST](../formats/land.md#txst)). `DODT` flags `0x10` to `0x80`
  are never read.
- Angle: the `IPCT` angle threshold is in degrees. Its cosine, floored at 0.01, is shared by every
  world decal; it is 0.25 before the first one. A triangle is kept when the dot of its face normal
  with the axis is above the cosine times the normal's length. Each vertex gets the alpha
  max(0, (dot(vertex normal, axis) − cosine) / (1 − cosine)).

## Skin decals

With `[Decals] bSkinnedDecals` on, a hit on an actor puts its decal on the actor instead of on
the ground:

- The decal rides the body bone whose origin is nearest the hit point, and faces out from
  that bone. Weapon, shield, quiver, camera, magic, arrow, and root nodes are not body bones.
  The bone moves with the animation, so a mark on a forearm follows the arm.

- `[Decals] uMaxSkinDecals` limits the live skin decals, 100 by default. `[Display]
  iMaxSkinDecalsPerFrame` limits those placed in one frame, 25 by default, and a `[Decals]`
  setting, `uMaxSkinDecalPerActor`, limits them per actor: 25 in the program, and 60 in the
  installed `Skyrim_Default.ini`. `bDecals` off also turns them off.
Vanilla footstep `IPCT` records have a dust model and no decal, so steps leave no marks.
