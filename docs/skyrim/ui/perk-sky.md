---
type: Game Behaviour
title: Perk sky
description: The 3D star field behind the skills menu - the dome, each skill's stars and lines, and the camera - and the game's numbers for it.
tags: [engine, menus, progression, perks, nif]
---

# Perk sky

Behind the [skills menu](skills-menu.md) movie the game draws a 3D sky: a dome
of stars and nebulas, the eighteen constellations, and a star for every perk with lines
between them. The movie draws only the text on top.

## Meshes

| Mesh | Holds |
| --- | --- |
| `meshes\interface\intperkskydome.nif` | the dome, the constellation art `cImage00` to `cImage17`, the ring anchors `Point00` to `Point17`, and `CameraPosition` |
| `meshes\interface\intperkstars01.nif` | one perk star: a star quad and two glows under a billboard node |
| `meshes\interface\intperkline01.nif` | one line: a beam quad along +Y to the `BeamEnd` node, 56.2 units long |

The install has three more interface meshes that look as if they belong here. The game
does not load them:

| Mesh | Holds | Why it is unused |
| --- | --- | --- |
| `meshes\interface\intstatmenustars.nif` | a separate star field with its own `CameraPosition`, and mage, warrior, and thief art; no sequences | no plugin and no string in `SkyrimSE.exe` names it |
| `meshes\interface\intskillstoperktransitioneffect.nif` | a particle cloud with `FadeIn`, `Loop`, and `FadeOut` | only the art object `INTSkillsToPerkTransitionObject` (`ARTO` 05D47A) names it, and only the visual effect `INTSkillsToPerkTransitionEffect` (`RFCT` 05D47B) names that. No record, no default object, and no form ID in `SkyrimSE.exe` points at the effect |
| `meshes\dlc01\interface\intvampireperkskydome.nif` | the vampire lord's dome | it shows the vampire lord perk tree, which needs the player to transform first |

The skills menu's own paths sit together in the executable's string table:
`Interface/INTPerkSkydome.nif`, `Interface/INTPerkStars01.nif`, and
`Interface/INTPerkLine01.nif`, with `CameraIntro`, `CameraOutro`, `cImage%02i`, and
`Point%02i` nearby. Only names were read, never code.

- The anchors `Point00` to `Point17` sit on a flat ring of radius 99.3 at height -0.07.
  `Point00` is at (0, 99.3); each next point is 20 degrees further clockwise, seen from
  above.
- The constellation art `cImage<n>` sits over `Point<n>`, about 92 units out and 0 to
  35 units up. So a tree grows up (+Z) from its anchor.
- `CameraPosition` is at (0, 0, -3000). Its rotation turns the Gamebryo camera's view
  axis (+X) to +Y, so the camera looks at `Point00` with +Z up.
- `CameraIntro` (0.633 s) moves `CameraPosition` from z = -3000 to z = 0.14, the ring
  centre. `CameraOutro` moves it back. `Idle` (118.7 s, looping) turns the star layers
  slowly and holds `CameraPosition` at -3000.

## Star and line states

The star mesh has a looping sequence per state and a transition into it:

| State | When | Played on entry |
| --- | --- | --- |
| `Locked` | no parent perk is owned | |
| `Unlocked` | the perk has no parent, or a parent is owned | `Unlock` |
| `Owned` | the first rank is owned | `Own` |
| `Selected` | the tree page has this box selected | `Select`; `Deselect` on leaving |

`Unlock` and `Own` carry `SoundPlay` text keys, so a purchase sounds as in the game. A line
is `Unlocked` once its lower perk is owned, else `Locked`.

`intperkline01.nif` also has `LockedFadeIn`, `LockedFadeOut`, `UnlockedFadeIn`, and
`UnlockedFadeOut`. They take the beam's alpha between its state's value and 0.2 over
0.667 s. No string in `SkyrimSE.exe` names them, and the stars have no such fades.

The scale tracks make an owned star 3.8 times the size of a locked one.

## Layout

A star's place, in the frame of its skill (+X right, +Y out to the anchor, +Z up):

```text
x = (centre - gridX) * fStatsStarXIncrement
y = -(fStatsStarZInitialOffset + gridY * fStatsStarZIncrement * rowScale)
z = gridY * fStatsStarYIncrement * rowScale
```

`gridX` and `gridY` are the `AVIF` grid place plus its offsets (`XNAM` + `HNAM`,
`YNAM` + `VNAM`). `centre` is the middle of the tree's lowest and highest column, so each
tree stands over its anchor. The frame turns by 20 degrees per ring slot, and the star sits
at the slot's anchor plus this offset. A line runs from a perk's star to each star it
connects to.

The `fStatsStar` settings work in a frame that faces the camera: its +X runs to the
left and its +Z toward the camera. So a higher column sits further left, the bottom row
stands 5 units in front of the anchor, and the -9 depth step leans the tree back.

Every tree is drawn on the ring, not only the open one, as in the game.

## Camera

- On the ring the camera stands at the `CameraPosition` node. It looks at the world place of the
  selected skill's `Point<n>` anchor plus `fStatsSkillsLookAt`, added in world axes.
- `fStatsRotationSpeedMax` is in seconds per radian, so 0.5 gives at most 2 radians a second.
  `fStatsRotationRampTime` is in milliseconds of real time. The speed goes from the present speed
  to the greatest one by `sin(π/2 × time / 2000)`.
- When the key is let go, the ring turns on in the same direction to the next anchor. It slows by
  the part of the 20-degree slot that is left.
- In a tree the camera stands at the place of the selected star plus `fStatsStarCameraOffset`, added
  in the tree's own frame: the root at the anchor, +X left, +Y up, and +Z to the camera. It looks at
  the star's world place plus `fStatsStarLookAt`, added in world axes.
- The move into a tree, and between two stars, takes 1000 ms by `(1 − cos(π t)) / 2`. The move back
  to the ring takes 1000 ms by `sin(π t / 2)`.

- On open, a clock gives the fraction through `CameraIntro`. The movie also has a
  `StartCameraAnimation` that would drive the fraction through `MoveCamera`, but no movie code
  calls it and `SkyrimSE.exe` holds no string that names it.

- The field of view is `fStatsCameraFOV`, used as the vertical angle.

The perk names in the movie's `PerkNamesA` are the stars' places on screen, sent again
each frame the camera moves.

## Where the numbers come from

`Skyrim.esm` stores four of the settings: `fStatsCameraFOV` 50, `fStatsStarXIncrement` 5,
`fStatsStarYIncrement` 15, and `fStatsStarZIncrement` -9. The game binary names the others,
and its built-in defaults are listed on the Creation Kit wiki
(<https://ck.uesp.net/wiki/Category:Settings>).

| Setting | Binary default |
| --- | --- |
| `fStatsStarScale` | 0.15 |
| `fStatsLineScale` | 0.1175 |
| `fStatsStarZInitialOffset` | 5 |
| `fStatsCameraNearDistance` | 1 |
| `fStatsRotationSpeedMax` | 0.5 |
| `fStatsRotationRampTime` | 2000 |
| `fStatsSkillsLookAt` | (0, 0, 5) |
| `fStatsStarCameraOffset` | (0, -8, 0) |
| `fStatsStarLookAt` | (0, 0, 1) |

The CK wiki marks that page as incomplete, so the defaults are a community dump, not a
specification.
