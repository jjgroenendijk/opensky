---
type: Subsystem
title: Graphics options
description: The launcher's Graphics page - which options OpenSky applies, the texture memory rule, and where
  each value lives.
tags: [engine, settings, graphics, launcher]
---

# Graphics options

The base game's keys and presets are on [the Skyrim page](../../skyrim/rendering/graphics-options.md).

The Graphics page shows the options of the base game first, then OpenSky's own GPU
features. Every value lives in the player settings file, which the game reads when it
starts. OpenSky never writes an INI file ([INI settings](../core/ini.md)).

## Where the options come from

The values are read at runtime and are never copied into the repository or a test fixture.

- The default of an option is its value in the layered INI files of the install, so a
  player's own `SkyrimPrefs.ini` shows through. Without an install the default is OpenSky's
  safe terrain fallback, or 0.
- A preset sets every key its file has, and it sets the texture quality on the Asset
  Optimisation page: Ultra keeps the original textures, High, Medium, and Low pick the
  quality of the same name ([asset cache](../core/asset-cache.md), "Texture quality").
- When the settings match no preset file, the preset menu reads Custom.

## What OpenSky applies

Each row is an option OpenSky applies, and how. A preset file sets most of them, and the
player's own `SkyrimPrefs.ini` shows through as the default.

| Option | How OpenSky applies it |
| --- | --- |
| `fBlockLevel0Distance`, `fBlockLevel1Distance`, `fBlockMaximumDistance`, `fTreeLoadDistance` | The terrain and tree LOD distances ([terrain](../world/terrain.md)) |
| `uGridsToLoad` | The side of the full-detail cell grid ([cell streaming](../world/cell-streaming.md#the-desired-grid)). No preset sets it, so a preset leaves it unchanged |
| `uLargeRefLODGridSize` | The side of the grid where large references keep their full model; the object LOD hides theirs ([distant LOD](../world/distant-lod.md#large-references)). 11 by default |
| `fSplitDistanceMult` | Scales the distances where terrain and object LOD blocks split into the finer levels 4, 8, and 16. The level 32 reach stays at `fBlockMaximumDistance`. 0 keeps 1 |
| `bDecals`, `uMaxDecals`, `iMaxDecalsPerFrame` | Decals on, the most decals kept, and the most placed in one frame; the rest of that frame's decals are dropped ([impacts and decals](decals.md)) |
| `bSkinnedDecals`, `uMaxSkinDecals`, `iMaxSkinDecalsPerFrame` | A hit on an actor marks the actor, not the ground; the mark moves with it. The most kept and the most placed in one frame ([skin decals](decals.md#skin-decals)) |
| `fShadowDistance` | How far from the camera shadows reach outdoors, of the sun and of lamps. 0 keeps the game's 8000 units. The low shadow quality caps the sun's at 3000 |
| `iShadowMapResolution` | The width and height of each cascade slice: a power of two from 512 to 16384. A change builds a new map while the game runs |
| `iNumFocusShadow` | Up to 4 actors nearest the camera get a sharp sun-shadow map of their own ([shadows](shadows.md#focus-shadows)). 0 draws none |
| `bEnableImprovedSnow` | Snow ground, [snow meshes](../../skyrim/rendering/surface-shading.md#snow-meshes), and snow directional materials get the rim sheen and sparkles ([terrain](../world/terrain.md#snow-ground)) |
| `bEnableProjecteUVDiffuseNormals` | A static's directional material (`STAT` `DNAM`) draws its textures: a single-pass one the shared projected maps, an overlay its saved texture; off, the single-pass colour ([surface shading](surface-shading.md#directional-materials)) |
| `bUsePrecipitationOcclusion` | A top-down depth view around the camera hides each rain or snow drop under a roof ([precipitation](../sky/precipitation.md#roof-occlusion)). Off lets rain fall through roofs |
| `bToggleSparkles` | The glint of sparkle-snow shapes (shader type 14) ([surface shading](surface-shading.md)). Both it and the "Snow and ice sparkle" switch must be on |
| `fLODFadeOutMultActors`, `fLODFadeOutMultItems`, `fLODFadeOutMultObjects` | Scale how far a placed reference is drawn ([reference fade](#reference-fade)). The base record of the reference picks [the value](../../skyrim/rendering/object-fade.md#the-multiplier). A faded reference casts no shadow. 0 never fades |
| `fGrassStartFadeDistance` | Grass starts to thin out at this distance, and is gone at the distance / 0.7, inside 512 to 16384 units. 0 keeps OpenSky's 8192-unit grass reach |
| `fMeshLODLevel1FadeDist`, `fMeshLODLevel2FadeDist` | Past the first distance from the camera a `BSLODTriShape` instance draws its coarsest level, inside the second its finest, and between them the middle one ([NIF](nif.md#nitrishape), [game world effects](../../skyrim/rendering/game-world-effects.md#mesh-detail-levels)). Trees use the game's own 2844 and 2048 in place of the two options. No distance is below the sun shadow distance. 0 never switches. Such meshes stay on the CPU cull path, which writes the instances grouped by level. A level change cross-fades over 1 second: a coarser level draws the first part of the finer level's index list, so the instance draws the coarser level whole and the finer level's extra triangles dissolve out, or in, by the screen-door fade. A change that turns back runs the rest of the way in reverse. A shape not drawn for more than 20 frames takes its new level at once, as in the game. Shadows keep full detail. |
| `bIBLFEnable` | The image-based lens flare: bright pixels blurred along each screen axis and added to the frame ([post effects](post-effects.md#image-based-lens-flare)) |
| `bScreenSpaceReflectionEnabled` | Water and lit surfaces with a reflection mask reflect the scene, by a ray march through the depth copy ([water](water.md#screen-space-reflections), [post effects](post-effects.md#screen-space-reflections)) |
| `bSAOEnable` | Screen-space ambient occlusion in the image-space composite ([post effects](post-effects.md#ambient-occlusion)) |
| `bVolumetricLightingEnable`, `iVolumetricLightingQuality` | Sun shafts from a march through the sun cascades; quality 0, 1, or 2 takes 8, 16, or 32 steps ([post effects](post-effects.md#volumetric-light)) |
| `bDoDepthOfField` | Blurs what lies past the image space's `DNAM` focus distance ([post effects](post-effects.md#depth-of-field)) |
| `bLensFlare` | Shown and saved ([post effects](../../skyrim/rendering/post-effects.md#lens-flare)) |
| `iRadialBlurLevel` | The radial blur of an image space modifier takes 5, 13, or 21 taps for 0, 1, or 2. `Skyrim_Default.ini` sets 2 ([image space](../../skyrim/rendering/image-space.md#blur-effects)) |
| `bFXAAEnabled` | FXAA smooths edges in the image-space composite ([post effects](post-effects.md#fxaa)) |
| `bUseTAA` | With the render scale off, runs the MetalFX temporal scaler at 100 percent, which anti-aliases ([upscaling](upscaling.md#the-render-scale)). A chosen render scale wins |
| `bUse64bitsHDRRenderTarget` | Shown and saved. OpenSky always draws into a half-float target in linear sRGB ([image space](image-space.md)) |

Every preset key is in this table. A key added later without a system is shown, saved, and
disabled, with one line that says why it does nothing yet. So a player sees what the game would
change, and an option that starts to work only needs its reason removed.

## Reference fade

[Object fade](../../skyrim/rendering/object-fade.md) has the game's rule: the distances, the
multiplier by the base record, and the timed fade in and out. OpenSky runs it on both culling
paths, and draws nothing once a fade out ends. A fading object is drawn with the screen-door
pattern: whole pixels go, a few more in each frame.

Both paths also work out the [surface
detail](../../skyrim/rendering/object-fade.md#surface-detail) of each instance from the bounds
of its whole model. They write the lost share of the highlight into the instance's transform,
and the mesh shader scales the highlight and the reflection by the rest. OpenSky's default field
of view stands for the game's 80.

## Actor fade near the camera

An actor the camera comes too close to fades out with the screen-door pattern. The
[actor camera fade](../camera/actor-camera-fade.md) page has the rule.

## Picture features the game does not have

The game's rules are on [the Skyrim page](../../skyrim/rendering/graphics-options.md).

- Per-pixel motion blur. The game has none, so OpenSky leaves it out too.

## OpenSky's own groups

- Upscaling: render scale, the MetalFX upscaler, and frame interpolation.
- Rendering: ray-traced sun shadows, mesh shader grass, the
  [character light](../../skyrim/rendering/surface-shading.md#character-light),
  [indirect light](post-effects.md#indirect-light), GPU culling, shallow water depth,
  [terrain normal maps](../world/terrain.md), impact effects,
  [HDR tone mapping](image-space.md), the
  [HDR display](image-space.md#hdr-display) option, and the
  [pipeline cache](pipeline-cache.md).
- Texture memory: "Full detail only near the camera" is
  [texture streaming](texture-streaming.md), and "Memory for close-up detail" is
  its budget. Automatic follows this Mac's GPU memory.
- Window: a frame rate cap of 30, 60, or 120 frames a second. The cap holds the live frame
  pacing to the chosen rate; Off follows the display. Full screen is on the Launch page.
  While the window is minimised, the game draws nothing and runs its rules at 20 frames a
  second, a rate OpenSky chose, so the GPU rests. On a 2026-12-19 measurement this took GPU
  use from 99% to 3% and the app's CPU use from 110% to 37%.

## Command line

`openskycli graphics status` prints the matching preset and each option.
`openskycli graphics preset <name>` writes a preset into the settings file, so a benchmark
run can compare presets without the app ([CLI](../tools/cli.md)).
