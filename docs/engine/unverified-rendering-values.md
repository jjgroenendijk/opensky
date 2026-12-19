---
type: Reference
title: Unverified rendering values
description: Every rendering value and rule OpenSky chose without a source, with the page that
  explains it.
tags: [engine, rendering, verification]
---

# Unverified rendering values

The rendering rows of the [unverified values](unverified-values.md) page, which says how the
rows are used.

| Value or rule | OpenSky's choice | Page |
| --- | --- | --- |
| A one-entry ARMA skin swap list | Swaps nothing; the `NAM0`/`NAM1` set stays | [armour](../formats/armor.md#skin-texture) |
| Frame rate while the window is minimised | 20 frames a second, simulation only, no draw | [graphics options](graphics-options.md) |
| Far particle systems | Stepped in the update bands, waiting at most 1/15 s | [update bands](update-bands.md#systems-that-use-the-bands) |
| Grass near lists | The draw distance plus 1,024 units, built again after the camera moves 512 to 1,024 units | [update bands](update-bands.md#grass) |
| Actor camera fade bodies | A bone body's node bound is half its length plus its radius; a movement capsule's bound is half its height; a hull is the sphere around its points | [actor camera fade](actor-camera-fade.md#opensky) |
| Indirect light blur weights | A Gaussian of deviation 7 / 3 over the 15 taps | [post effects](../rendering/post-effects.md#indirect-light) |
| Far shadow cascade reuse | A far cascade map kept while it covers its slice, at most 2 or 4 frames, 0.25 degrees of sun turn, 10% wider fit | [shadows](../rendering/shadows.md#far-cascade-reuse) |
| Particle lifetime and limits | OpenSky's policies | [particles](../rendering/particles.md) |
| Interface HTML text lines | A line's height and baseline come from the field's own font and size, whatever size its `<font>` tags set | [SWF text](../formats/swf-text.md#html-text) |
| Interface filters | A shadow, glow, or blur of 1.5 pixels or more draws 8 copies on an ellipse of half the blur, which together reach 0.99 alpha; the shadow alpha is the colour alpha times the strength, at most 1 | [SWF render layer](../rendering/swf-layer.md#filters-and-blend-modes) |
| Interface line strokes | A line thinner than 20 twips (one pixel) draws 20 twips wide; round caps and joins step until the arc strays at most 1 twip; overlapping pieces of a translucent line blend twice | [SWF shapes](../formats/swf-shapes.md#strokes) |
| Lightning bolt between sequences | A sequence that leaves the generation unset keeps the bolt, its tree, and its track values; at most 2,048 quads per bolt tree | [particles](../rendering/particles.md#lightning) |
| Ribbon texture direction | U along the band for strips | [particles](../rendering/particles.md#ribbons) |
| Particle sequence switch | A played sequence restarts the controllers it feeds from 0; others keep the default sequence's keys | [particles](../rendering/particles.md#sequences) |
| Thin-feature hold stillness | The weight falls to 0 as a pixel's motion grows to 0.125 output pixels, because MetalFX already blends a moving pixel | [upscaling](../rendering/upscaling.md#the-hold) |
| Thin-feature hold change | The history gives way as a gamma channel steps from 0.02 to 0.08, and is always clamped to the 3×3 | [upscaling](../rendering/upscaling.md#the-hold) |
| Reactive mask cover | A particle writes its alpha; an additive one its brightness times its alpha | [upscaling](../rendering/upscaling.md#reactive-mask) |
| Cell music in the music list | The cell's music type sits below every scripted, combat, and special type, whatever its priority | [music](music.md#crossfades) |
| Music duck ramp | Ducking and unducking ramp the gain linearly over 1 s and 4 s, not linearly in dB | [music](music.md#crossfades) |
| Nested music palettes | A child palette's children join the outer palette's layer; nesting stops at 4 levels | [music](music.md#playlists) |
| Precipitation box placement | Particles fixed in the world, wrapped into the box ahead of the camera; centre offset turned in the ground plane; rain streak twice size X wide, longer by size Y at each end; snow half size the mean of X and Y; a record in both weathers of a change drawn once at the larger density | [precipitation](../rendering/precipitation.md#the-box) |
| Strip particle order | One band through the particles in birth order | [particles](../rendering/particles.md#ribbons) |
| Mesh particle size | The particle size scales the pool mesh | [particles](../rendering/particles.md#mesh-particles) |
| Billboard minimised turn (modes 0, 3) | Shortest turn of own +Z to the target, from nif.xml's "minimized rotation" | [NIF sequences](../formats/nif-sequences.md#billboard-nodes) |
| Billboard shadow | A rigid shape below a billboard casts no sun shadow | [scene drawing](../rendering/scene-drawing.md#billboard-shapes) |
| Image space modifier weights | Two constants; at most 16 at once | [image space](../rendering/image-space.md) |
| Radial blur shape | 8 taps reaching `strength` percent to the centre; radius as a share of centre-to-corner; centre in 0-1 screen units | [image space](../rendering/image-space.md#blur-effects) |
| Room lighting blend start | A loaded interior starts in its camera room without a blend; the light direction blends as a vector; fog with one side missing switches at half | [placed references](../formats/placed-references.md#room-lighting) |
| Shadow lights at once | 4 nearest the camera, skipped past 4,096 units outside the sphere; 512-texel faces | [shadows](../rendering/shadows.md#point-light-shadows) |
| Point shadow planes and bias | Near plane 8 units; 2-unit normal offset, times the `XLIG` depth bias | [shadows](../rendering/shadows.md#point-light-shadows) |
| Water rings | Closed-form crests; 8 rings of 3 s; wading ring every 48 units at strength 0.4, under 150 units deep; floors 8, 4, 0.2 | [water](../rendering/water.md#displacement-and-rain) |
| Flow map plugin folder | The first plugin in the load order whose folder has the cell's file | [water](../rendering/water.md#flow-maps) |
| Fade camera factor | The view's vertical angle over 65 degrees stands for the game's field of view over 80 | [graphics options](graphics-options.md#reference-fade) |
| Light fade default | Lights fade from 3500 to 4000 units when the cell gives no light fade distances | [lighting](../formats/lighting.md) |
| Light choice order | A draw keeps the 7 reaching lights that cover it most | [surface shading](../rendering/surface-shading.md#lights) |
| Water sky reflection | Exterior water without a cube map reflects the far fog colour | [water](../rendering/water.md#surface) |
| Water sun visibility | The sun's share above the horizon; interior water has no sun | [water](../rendering/water.md#surface) |
| Water without the scene copy | A path of 0.7 x fog far, and straight-alpha blending by the colour chain's shares | [water](../rendering/water.md#depth) |
| Rain ripple placement | The ripple mesh stands unturned and unscaled 5 units above the activator, dimmed only by the current weather | [water](../rendering/water.md#where-opensky-differs) |
| Surface shading strength, tiling, refraction rate | OpenSky's values | [surface shading](../rendering/surface-shading.md) |
| Reference fade timing | A distance dissolve from value 0.7 to 0.3 for the timed 2 s and 1.2 s fades | [graphics options](graphics-options.md#reference-fade) |
| `BSLODTriShape` level counts | Prefixes when falling, else runs | [NIF](../formats/nif.md#nitrishape) |
| Rain occlusion depth range | 6,000 units above the camera to 4,000 below, straight down | [precipitation](../rendering/precipitation.md#roof-occlusion) |
| Water screen-space reflection march | 24 steps from 24 units, each 1.25 times longer | [water](../rendering/water.md#screen-space-reflections) |
| Water screen-space reflection length fade | Zero at one screen of distance | [water](../rendering/water.md#screen-space-reflections) |
| Directional material overlay | Drawn inside the shape, lit by the shape's terms; texture frame across the direction, with world y as its first axis | [surface shading](../rendering/surface-shading.md#directional-materials) |
| Skin decal size and per-actor cap | At most 16 units; past 25 on one actor the oldest goes, rather than the new one being refused | [decals](../rendering/decals.md#skin-decals) |
| Decal specular strength | A decal with specular on adds the sun colour times the highlight, at full strength, with no gloss map | [decals](../rendering/decals.md#where-opensky-differs) |
| Shallow projectile decal | A shot that meets the surface at a cosine of 0.2 or less lays its decal flat on the surface instead of stretching it along the shot | [decals](../rendering/decals.md#where-opensky-differs) |
| Sky gradient heights | Horizon colour at 0 degrees, sky-lower at 17.5, sky-upper from 35 | [celestial sky](celestial-sky.md#drawing) |
| Depth of field target focus ring | 8 points 5 percent of the screen from the centre; the centre weight times 8 against them | [post effects](../rendering/post-effects.md#focus-on-the-view-centre) |
| Character light luminance | Eye adaptation luminance as the scene value `L` | [surface shading](../rendering/surface-shading.md#character-light) |
| Camera far plane | 350,000 units: the LOD reach plus half a level-32 block; the game's own far plane is not known | [coordinates](../decisions/coordinates.md#nearfar-planes-at-skyrim-scale) |
| Terrain split distance | `fSplitDistanceMult` scales the level 4, 8, and 16 reach; level 32 keeps `fBlockMaximumDistance` | [graphics options](graphics-options.md) |
| Large reference LOD hidden per block | The game's per-cell rule is not known | [distant LOD](distant-lod.md#large-references) |
| Ambient occlusion fade | Fades out between 2,048 and 4,096 units from the camera | [post effects](../rendering/post-effects.md#ambient-occlusion) |
| Ambient occlusion blur edge | A tap 5 percent nearer or farther than the pixel counts for nothing | [post effects](../rendering/post-effects.md#ambient-occlusion) |
| Eye adaptation quarters | the four quarter values blend linearly between the quarter centres; checked with capture pairs only | [image space](../rendering/image-space.md#hdr-tone-mapping) |
| `VOLI` field scales | cell 64 × size; drift 4 × wind along X; fall 64 × falling; noise fade over 150 units above the camera; near plane 15; fallback values for interiors | [post effects](../rendering/post-effects.md#volumetric-light) |
| Indirect light depth pyramid | Each level a point sample of the top-left pixel of its square | [post effects](../rendering/post-effects.md#indirect-light) |
| Volumetric light jitter | The slice sample moves through 8 even steps of a slice, one per frame | [post effects](../rendering/post-effects.md#volumetric-light) |
| Volumetric light blur | The occlusion's 7-tap depth-aware blur | [post effects](../rendering/post-effects.md#volumetric-light) |
| Hit blur target centre | Half the attacker's scaled capsule height above its feet, as for spell art, not its model bounds centre | [image space](../rendering/image-space.md#where-opensky-differs) |
| Depth of field ramp | Full at the range as a camera distance, strength clamped to 0 to 1 | [post effects](../rendering/post-effects.md#where-opensky-differs) |
| `IMGS` `DNAM` blur code | High half of float `2 + 4n`; radius `n / 2`, odd `n` is No Sky | [image spaces](../formats/image-spaces.md#depth-of-field) |
| Lens flare pattern | 5 ghosts, strength 0.6 times sun alpha and weather Sun Glare, 9 visibility taps | [post effects](../rendering/post-effects.md#lens-flare) |
| Water UV density | 2 quads per repeat | [scene drawing](../rendering/scene-drawing.md) |
| Clear colour under water | OpenSky's choice | [Metal 4 renderer](../rendering/metal4-renderer.md) |
| Light flicker curves, period unit, slow factor | OpenSky's values | [lighting](../formats/lighting.md) |
| Texture scroll rate with no period | OpenSky's rate | [NIF materials](../formats/nif-materials.md) |
| Controller threshold | 0.5 | [NIF controllers](../formats/nif-controllers.md) |
| Path bank sign and bend measure | Rolls with the turn's sign; bend is heading change per unit length | [NIF controllers](../formats/nif-controllers.md#node-controller-rules) |
| Particle modifier readings | Items marked "inferred" | [NIF particles](../formats/nif-particles.md) |
| Rotation extra data | Read as thousandths of a radian | [NIF extra data](../formats/nif-extra-data.md) |
| Distant LOD level limit | `2 x level1`, capped | [distant LOD](distant-lod.md) |
| First-person shadow rule | OpenSky's rule | [first person](first-person.md) |
| Main menu smoke and start | Placement checked by eye | [main menu](main-menu.md) |
| `RFCT` rotate-to-face flag | Not used | [visual effects](../rendering/visual-effects.md) |
| Local map eye height | 1000 units above the bounds' top, not the game's `fMapLocalHeight`; the view has no shadows or distance fog | [local map](local-map.md#openskys-local-map) |
| HDR display lift | A pixel above white before the tone curve is lifted by `1 + (headroom - 1) * over / (1 + over)`; the game has no HDR display output | [image space](../rendering/image-space.md#hdr-display) |
