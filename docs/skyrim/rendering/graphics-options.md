---
type: Game Behaviour
title: Graphics options
description: The base game's preset files and graphics keys, and the game's own rules for dynamic resolution
  and motion blur.
tags: [engine, settings, graphics, launcher]
---

# Graphics options

## Where the options come from

The list is every key that the install's `Low.ini`, `Medium.ini`, `High.ini`, and `Ultra.ini`
set, read from the install root of Skyrim SE 1.6.1170 on 2026-10-09: 35 keys, in the
sections `Display`, `TerrainManager`, `LOD`, `Grass`, `General`, `ImageSpace`, and `Decals`.
The key meanings follow the UESP wiki's Skyrim INI settings pages.

- A key whose name starts with `b` is a switch; the others are numbers.
- A preset sets every key its file has.

## Two options of the game

- `bLensFlare`: the game's sun flare comes from a weather's lens flare record, and no vanilla
  weather names one ([post effects](post-effects.md#lens-flare)).
- `bUse64bitsHDRRenderTarget`: in the game it picks a 16-bit float target over an 11/11/10 float
  one ([image space](image-space.md)).

## Picture features

Behaviour described from a clean-room read of the game's shaders and of `SkyrimSE.exe`
1.7.104.0 on 2026-11-06 (behaviour only).

- Dynamic resolution. Off by default. Under 30 ms a frame, after 5 frames in a row, each axis
  grows by 0.03; over 32 ms it shrinks by 0.07 at once. By default only the width shrinks, to at
  least 0.7 of the full size, in steps of 4 pixels.
- Full-screen motion blur. The game has no blur by per-pixel motion: its only motion vectors
  feed temporal anti-aliasing. The motion and radial blurs it has come from image space
  modifiers ([image space](image-space.md)).
