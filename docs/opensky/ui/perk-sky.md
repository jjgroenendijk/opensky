---
type: Subsystem
title: Perk sky
description: How OpenSky draws the star field behind the skills menu, and which of its numbers OpenSky picks.
tags: [engine, menus, progression, perks, nif]
---

# Perk sky

The game's sky is described on [the Skyrim page](../../skyrim/ui/perk-sky.md).

OpenSky draws the sky as a
[menu scene](../rendering/menu-scene.md).

OpenSky does not draw the three unused meshes.

## Star and line states

OpenSky treats the line fades as unused and does not play them.

## Layout

`rowScale` is 0.43. No setting names it. It was measured on four vanilla screenshots of
the tree view on UESP (Archery, Block, Speech, and Smithing, such as
<https://images.uesp.net/9/9d/SR-perktree-Archery.jpg>):

- Archery, Block, and Speech all show a higher column further left, by their line graphs.
  Smithing does not fit any linear layout. Its `AVIF` winner is `Update.esm`, so the
  screenshot most likely shows an older tree.
- Each star was matched to its perk, then projected with OpenSky's tree camera and fitted
  to the screenshot with a scale and a shift. The best fit is a tree that leans back
  with `rowScale` 0.43: about 6 px off on 300 px wide images. A tree that leans forward
  is 19 px off, and a flat one 12 px.
- The fit sees only the ratio of the up step to the across step. The across step of 5
  keeps a tree about as wide as its constellation art.

## Camera

- OpenSky samples `CameraIntro` at
  that fraction and lifts the camera by `CameraPosition`. It does not call `StartCameraAnimation`.

- The movie's root rests on its `FadedOut` frame. On open, OpenSky plays the root's `FadeIn`
  label; the fade ends on the frame that calls `SetFadedIn`. The time the game starts the fade
  is not known ([unverified values](../unverified-values.md)).
- On close, the movie's text goes at once. The sky then plays `CameraOutro` (0.633 s),
  which drops `CameraPosition` back to z = -3000, and the menu leaves when it ends. Keys
  do nothing during the move.

## Where the numbers come from

OpenSky reads each setting from the load order when a plugin sets it. Otherwise it uses the binary's
default where its meaning in OpenSky's frame is known, and its own value where it is not:

| Setting | Binary default | OpenSky value | Why |
| --- | --- | --- | --- |
| `fStatsStarScale` | 0.15 | 0.15 | the binary's default |
| `fStatsLineScale` | 0.1175 | 0.1175 | the binary's default |
| `fStatsStarZInitialOffset` | 5 | 5 | the binary's default; the screenshot fit is better with it |
| `fStatsCameraNearDistance` | 1 | 1 | the menu scene's near plane |
| `fStatsRotationSpeedMax` | 0.5 | 0.5 turns per second | the binary's default: 0.5 turns is the 180 degrees a second seen on footage |
| `fStatsRotationRampTime` | 2000 | 250 ms | read as milliseconds; 2000 would turn one slot in 0.67 s, against the 0.2 s seen |
| `fStatsSkillsLookAt` | (0, 0, 5) | (0, 100, 10) | the binary's vectors are relative to a point that is not known |
| `fStatsStarCameraOffset` | (0, -8, 0) | (0, 45, 12) | a full tree fills the screen height |
| `fStatsStarLookAt` | (0, 0, 1) | (0, 95, 15) | |

## Commands

- `openskycli nif <path> --sequences` reads the anchors and sequences of the sky mesh.
