---
type: Game Behaviour
title: Perk sky
description: The 3D star field behind the skills menu - the dome, each skill's stars and lines, the camera, and how the next skill or star is chosen - and the game's numbers for it.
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
  35 units up.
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

The stars of a tree are direct children of its `Point<n>` node. The tree has no turn, scale, or
offset of its own. `Point<n>` is turned only about the vertical axis, by 20 degrees × n, clockwise
seen from above, and its scale is 1. In its frame +X is to the right, +Y is outward from the ring's
centre, and +Z is up. A star's place in this frame is:

```text
x = (highest column / 2 - (XNAM + HNAM)) * fStatsStarXIncrement
y = (YNAM + VNAM) * fStatsStarYIncrement
z = fStatsStarZInitialOffset - (YNAM + VNAM) * fStatsStarZIncrement
```

`XNAM` and `YNAM` are the column and the row of the perk in the `AVIF` tree, and `HNAM` and `VNAM`
are its offsets.

- The highest column is the largest `XNAM` of all stars that have a perk. The offsets and the lowest
  column do not count.
- With the numbers of `Skyrim.esm`, x is 5 units a column. A higher column stands further left,
  because the column is subtracted.
- Each row stands 15 units further outward and 9 units higher. The Z increment is -9 and is
  subtracted. There is no row scale.
- The bottom row stands 5 units above the anchor.

Example: `Point00` is at (0, 99.34, -0.07) and holds the Enchanting tree, whose highest column is 3.

| Star | Column, row | Offset | World place |
| --- | --- | --- | --- |
| The first star | 2, 0 | 0, 0 | (-2.5, 99.34, 4.93) |
| `FireEnchanter` | 3, 1 | -0.22, 0.2 | (-6.4, 117.3, 15.7) |

A line runs from a perk's star to each star it connects to. Every tree is drawn on the ring, not
only the open one.

## Camera

The camera's up direction is always world +Z, so there is no roll. The field of view is
`fStatsCameraFOV`, used as the vertical angle.

- **Opening and closing:** the camera takes the place of the `CameraPosition` node in each frame.
  The opening starts when the three sky meshes are loaded. The game's own clock then runs
  `CameraIntro`, and the opening ends at the last key of that sequence.
- The movie's two `MoveCamera` calls do not drive the opening. Nothing calls the movie's
  `StartCameraAnimation`, which leads to both. A `MoveCamera` call only sets the fraction of a glide
  between two places, and the node's place is written over it in each frame of the opening.
- **On the ring:** after the opening, the camera glides in 300 ms to (0, 0, 0) and stays there. It
  looks at the world place of the selected skill's `Point<n>` anchor plus `fStatsSkillsLookAt`,
  added in world axes. That is about 2.8 degrees up.
- **In a tree:** the camera stands at the selected star plus `fStatsStarCameraOffset`, (0, -8, 0) in
  the frame of `Point<n>`. So it is 8 units in front of the star, on the side of the ring's centre.
  It looks at the star's world place plus `fStatsStarLookAt`, added in world axes. That is about 7.1
  degrees up.
- The move into a tree, and between two stars, takes 1000 ms by `(1 − cos(π t)) / 2`. The move back
  to the ring takes 1000 ms by `sin(π t / 2)`.

Example, for the first star of the Enchanting tree above:

| | World place |
| --- | --- |
| Star | (-2.5, 99.34, 4.93) |
| Camera | (-2.5, 91.34, 4.93) |
| Look-at point | (-2.5, 99.34, 5.93) |

The perk names in the movie's `PerkNamesA` are the stars' places on screen, sent again
each frame the camera moves.

### Turning the ring

`fStatsRotationSpeedMax` is in seconds per radian, so 0.5 gives a greatest speed of 2 radians a
second. `fStatsRotationRampTime` is in milliseconds of real time.

```mermaid
stateDiagram-v2
    [*] --> Still
    Still --> Held: a direction key
    Held --> Held: the other direction / new ramp from the present speed
    Held --> Released: key up
    Released --> Held: a direction key / new ramp from the present speed
    Released --> Still: speed below 0.01 radians a second
    Still --> Tree: Accept or up
    Held --> Tree: Accept or up / speed becomes 0
    Released --> Tree: Accept or up / speed becomes 0
```

**Held.** The speed is `start + (target − start) × sin(π/2 × t / 2 s)`. The start is the present
speed, and the target is 2 radians a second in the direction of the key. A stick only has to pass
0.2; how far it is pushed does not change the speed.

**Released.** The ring turns on in the same direction to the next anchor. Each frame:

1. The limit is 2 radians a second × the part of the 20-degree slot that is still left, from 1 to 0.
2. A speed above the limit is cut to the limit at once.
3. A speed below the limit is multiplied by 1.3. So a short tap speeds up first, and this depends on
   the frame rate.

**The end.** The turn ends when the speed falls below 0.01 radians a second. That is 0.1 degrees
before the anchor. The ring does not snap to it and stays that little bit short.

**The selected skill** is always the nearest anchor. So it changes half-way, 10 degrees past an
anchor, both while the key is held and after the release.

Example: the ring turns at full speed one way, and the player presses the other way. It stands still
after about 0.67 s, and is at full speed the other way after 2 s.

### Opening a tree

Accept, up, or stick up opens the tree of the selected skill at once, also while the ring turns.
Past the half-way point that is already the next skill. The ring does not turn on to the anchor
first. The camera glides from its present direction to the star, in the normal 1000 ms.

Accept is ignored during the opening, during the 300 ms glide after it, and during the 1000 ms glide
from a tree back to the ring.

On entering a tree, the star nearest the ring's centre is selected. This is normally the bottom
star.

## The next star in a tree

A direction key picks the next star by its place on the screen. The perk's column and row only
decide where the star stands. Right, left, up, and down are the camera's own directions. A higher
column stands further left, so left goes towards higher columns.

The stars of the open tree are projected straight onto a flat plane at right angles to the camera's
view, without perspective. For each star except the selected one, take the line from the selected
star to it. The game uses the length of this line, and its angle from the key's direction:

1. A star at 45 degrees or more is never chosen.
2. Stars under 25 degrees win over all others. Among them, a star joined to the selected one by a
   perk line wins over one that is not joined. The line may run either way. Then the nearest star
   wins.
3. When no star is under 25 degrees, the smallest angle wins. Lines and distance do not count here.

In rare cases the order of the stars changes the result: a joined first star counts as "a joined
star was found" even when its angle is from 25 to 45 degrees.

Example: the selected star has two stars above it. One is joined, 20 degrees to the left, 25 units
away. The other is not joined, straight above, 15 units away. Up selects the joined one.

When the open tree has no star to choose, the game tries the same rule on one neighbour tree: the
next skill on the ring for right, and the previous skill for left, up, and down.

```mermaid
flowchart TD
    K[Direction key] --> A{A star fits in the open tree?}
    A -- yes --> S[Select it]
    A -- no --> B{A star fits in the neighbour tree?}
    B -- yes --> N[Open that skill and select the star]
    B -- no --> D{Down?}
    D -- yes --> R[Back to the ring]
    D -- no --> X[Nothing happens]
```

One press gives one step. The key or the stick must return to rest before the next step. A step is
accepted while the camera still glides between two stars.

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
