---
type: Game Behaviour
title: Menu movies, movie playback, and graph variables seen in the reference game
description: How the game's menu movies find a click target, the flags of its movie playback
  function, why the console cannot play an impact effect, and how it stores graph variables.
tags: [reference, ui, bink, impact, behavior]
---

# Menu movies, movie playback, and graph variables seen in the reference game

## Menu movies

The movie finds the target under the cursor once per frame. A stage point is in the movie's own
pixels; at the default 1280 x 720 window it is the same as the window point.

## Playing a movie

The `Game.PlayBink` script function has four flags. In order they are interruptible, mute the
other sound, mute the music, and letterbox. They default as the script does: `0|1|1|1`.

## Impact effects

The console cannot run Papyrus `PlayImpactEffect`.

## Behaviour graph variables

The game stores every variable as one word, so read the field that matches the variable's type.
