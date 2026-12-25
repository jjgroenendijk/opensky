---
type: Game Behaviour
title: Movies
description: How the game plays Bink movies: the startup logo before the main menu and Papyrus
  Game.PlayBink, the colours it draws, its sound and muting rules, and skipping.
tags: [engine, movie, bink, menus, rendering, audio]
---

# Movies

The game plays a Bink movie in two places: the Bethesda logo, `BGS_Logo.bik`, before the main
menu, and any movie a script starts with
[`Game.PlayBink`](https://ck.uesp.net/wiki/PlayBink_-_Game). The file layout is in
[Bink](../formats/bink.md).

## Drawing

The game asks the Bink library for RGB pictures and passes no matrix or range. The picture is studio
range widened to full range. No vanilla movie tells BT.601 and BT.709 apart.

The game draws the decoded RGB picture as it is. The frame goes into 256 by 256 tiles of plain
8-bit textures, not sRGB textures, and a pass-through shader draws them straight to the screen
after a clear. No gamma step, brightness, contrast, tint, image space, or HDR tone mapping
touches it. So a frame on screen has the colours of the decoded file.

With `abLetterbox` true the movie fits the screen width and is centred from top to bottom. With
it false the movie fits the screen height and is centred from side to side.

### A late picture

The movie loop asks the Bink library whether the next picture is due. When it is not, the loop waits
1 ms and asks again. When it is, the loop decodes exactly one picture and draws it.

The game never skips a picture, and it never pauses or moves the sound for one. A picture that
decodes too late is still shown. The next ones follow at once, with no wait, until the pictures have
caught up with the sound. The movie ends after its last picture, not at the end of its sound.

## Sound

The movie's sound plays at the file's own level. No volume slider, category, or mute changes it,
the master volume included.

`abMuteAudio` pauses the master sound category while the movie plays, the same pause a menu
uses, with a fade time of 0. The game raises each shorter fade to 100 ms. For a sound in that
category, or in a category below it:

1. It gets 40 dB quieter in 100 ms, in a straight line in decibels.
2. Then it pauses.
3. A sound that starts during the movie starts 40 dB quieter and is paused at once. So the player
   does not hear it before the movie ends.
4. After the movie, each sound goes on 40 dB quieter and rises to its normal level in 100 ms.

One kind of sound cannot pause: an envelope loop that was told to stop and now plays its end part.
It plays on, 40 dB quieter, until it ends. The loop kind is in `SNDR` `LNAM`
([sound records](../formats/sound.md)). An envelope loop that still loops pauses like any
other sound. A sound with no category plays on.

The game runs the movie in its own loop, so the world does not update until it ends.

`abMuteMusic` pauses the music: the playing track fades out over 500 ms and ends, and the music
type stays the current one. When the movie ends, the type plays its tracks again. Pauses nest, so
the music returns only when every pause has ended. Audio comes back first, then music. Both flags
default to true ([PlayBink - Game](https://ck.uesp.net/wiki/PlayBink_-_Game)), and the startup
movies use both.

With both flags false, a movie changes no other sound. Nothing lowers the other sound by a fixed
amount while a movie plays.

## Skipping

An interruptible movie ends on a new press of Activate: E on the keyboard and A on a gamepad, or
the key the player bound to it. A press that started before the movie does not count. Escape,
other keys, and mouse buttons do not skip, unless the player bound them to Activate.

The startup movies are a comma-separated list. Each one is interruptible, and a skip while the
game still loads in the background ends the rest of the list. A movie that is not interruptible
plays to its last frame.
