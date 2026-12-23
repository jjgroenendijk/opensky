---
type: Subsystem
title: Perk sky
description: How OpenSky draws the star field behind the skills menu, and where it reads the settings.
tags: [engine, menus, progression, perks, nif]
---

# Perk sky

The game's sky is described on [the Skyrim page](../../skyrim/ui/perk-sky.md).

OpenSky draws the sky as a
[menu scene](../rendering/menu-scene.md).

OpenSky does not draw the three unused meshes.

## Star and line states

OpenSky treats the line fades as unused and does not play them.

## The turn

- The ring turns while the left or right key is held, so the skill changes over time and
  not once per press. The turn starts and stops with the menu's direction events. A press
  and a release between two frames count as one frame.
- Behind a tree or a question the ring stands still on the selected skill.
- One frame turns the ring by at most 0.25 seconds of speed. A frame that would pass the
  next anchor after the release stops there.

## Camera

- OpenSky samples `CameraIntro` at its fraction and puts the ring camera at
  `CameraPosition`. It does not call `StartCameraAnimation`. The 300 ms glide to the ring's
  centre is linear.

- The movie's root rests on its `FadedOut` frame. On open, OpenSky plays the root's `FadeIn`
  label; the fade ends on the frame that calls `SetFadedIn`. The time the game starts the fade
  is not known ([unverified values](../unverified-values.md)).
- On close, the movie's text goes at once. The sky then plays `CameraOutro` (0.633 s),
  which drops `CameraPosition` back to z = -3000, and the menu leaves when it ends. Keys
  do nothing during the move.

## Where the numbers come from

OpenSky reads each `fStats` setting from the load order when a plugin sets it. Otherwise it
uses the default on the [Skyrim page](../../skyrim/ui/perk-sky.md).

## Commands

- `openskycli nif <path> --sequences` reads the anchors and sequences of the sky mesh.
