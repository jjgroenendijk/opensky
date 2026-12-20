---
type: Subsystem
title: Tween menu
description: How OpenSky drives the Tween menu movie, answers Cancel, holds the blur, and turns the camera.
tags: [engine, menu]
---

# Tween menu

The game's menu and its movie are on [the Skyrim page](../../skyrim/ui/tween-menu.md).

`openskycli game input press tweenMenu` opens the menu as Tab does, and `state menu` reads
`tween`: the highlighted entry, `levelUp`, and whether the close animation runs.

## The movie

In OpenSky, Tab and Esc both reach the engine, not the movie, because in Menu Mode the
controlmap gives both keys to Cancel. OpenSky answers Cancel as the movie answers Tab: it plays the
close animation and shuts the menu when the movie calls `CloseMenu`. Each entry's click area is an
`InputRect` clip at alpha 0 above the entry ([AS2 input](as2-input.md)).

OpenSky also reads a level as waiting while an attribute pick is still owed, because a level is
not finished until its pick is made.

Without the movie, OpenSky draws a text panel: the arrow keys pick the entry that sits that
way, and Enter opens it.

## Blur

OpenSky holds it while the Tween, inventory, or magic menu is open, and stops it when the last of
them closes ([unverified values](../unverified-values.md)). `state frame` lists it under
`imageSpaceModifiers` as `ISMTween`, `held`.

## Camera

OpenSky turns toward where the entry sits: up for Skills, left for Magic, right for Items, and
down for Map ([unverified values](../unverified-values.md)).
