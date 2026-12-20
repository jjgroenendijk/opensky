---
type: Subsystem
title: Movies
description: How OpenSky plays Bink movies across the decoder, the menu stack, the renderer, and the
  audio engine.
tags: [engine, movie, bink, menus, rendering, audio]
---

# Movies

The game's rules for movies are on [the Skyrim page](../../skyrim/ui/movies.md).

## How a movie plays

1. The movie player opens a menu named `BinkMovie` that pauses the world. The CK wiki says the
   game, Papyrus included, is frozen while a movie plays; the paused world gives the same result.
   The name is OpenSky's own: the game plays movies outside its Scaleform menus.
2. One `@concurrent` load reads the file, frames it, and decodes the whole sound track to PCM. The
   logo's sound is about 7 seconds, so a whole-track decode costs little memory.
3. The video decodes on the shared asset load queue. A Bink frame builds on the one before it, so
   the decoder decodes every frame in order, and stays 3 frames ahead of the frame due.
4. The clock starts when the first picture is ready. The sound starts on the same frame.
5. Each frame shows the newest decoded picture that is due. When the decode falls behind, the
   picture holds and then jumps forward; the sound never waits.
6. After the last frame's time, or a skip, the menu closes and the waiting caller continues: the
   title menu opens, or the `Game.PlayBink` call returns.

## Drawing

The renderer draws the picture after the menus and before the developer UI, so it covers
everything. The three planes upload as 8-bit textures, one set per frame in flight, so an upload
never changes a texture the GPU still reads. The shader turns YCbCr into RGB with the BT.601
matrix and turns the result into linear colour for the sRGB target.
OpenSky keeps BT.601, libavcodec's default for this decoder.

## Skipping

Closing the window ends any movie. `openskycli game debug skipbink` ends any movie.

## Decode

A slow decode drops pictures but keeps the sound on time. The game's player is not documented.
