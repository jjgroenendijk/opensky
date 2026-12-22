---
type: Game Behaviour
title: Fade overlay
description: The black overlay the game opens over loads, doors, sleep, the skills menu, the world map, and fast travel, with its times, and how it holds the player's input.
tags: [game, fade, input, loading, menu]
---

# Fade overlay

The game has one fade overlay, the `Fader Menu`. It is a full-screen colour whose opacity changes
linearly. While it is open, the player's input is dropped, unless the player has a vehicle link
([fades and input](../camera/vehicle-camera.md#looking-around-while-seated)). A script opens it with
`Game.FadeOutGame` (fades). The game opens it for the cases
below. Each of these fades is black and fades out to fully opaque.

## The rules every fade follows

- A fade can have a hold: the overlay does not change until that many seconds have passed since
  the fade began. Then it fades linearly over its length.
- A new fade replaces a running one at once. What the old fade would have done at its end is dropped.
- A fade that starts at an opacity between clear and black goes on from that opacity. Its hold counts
  from the start of the earlier fade, so the new hold can be shorter or none. While hold is left, the
  overlay jumps to the new fade's start value: clear for a fade out, black for a fade in. After the
  hold it goes on from the kept progress.
- A fade that starts at exactly clear or exactly black, as during a hold, is a new start. The overlay
  jumps to the new fade's start value, and the full hold and the full fade follow. So a fade in at
  clear jumps to black first, and a fade out at black jumps to clear first.
- A fade out to black stays open at the end. A fade in closes the overlay at its end.
- All times count real frame time, also while a menu pauses the game.

## The cases

| Case | When it opens | Fade out | Then | Fade in |
| --- | --- | --- | --- | --- |
| Load door | The door's "Open" event | 0.01 s hold, then 0.4 s | The move and the load | 1.5 s hold after the load, then 1.0 s |
| Automatic door | The player comes within 350 units, after a mist screen opens | 0.5 s, no hold | The move and the load | As after a load door |
| Any other load, such as a script move | The load starts | None: fully black at once | The load | As after a load door |
| Sleep | The player accepts the hours | 0.7 s, no hold | The hours pass | 0.7 s when the menu closes, no hold |
| Wait | Never | | | |
| Skills menu | The player picks Skills in the Tween menu | 1.0 s, or 0.5 s once the skills backdrop model is loaded | The skills menu opens over the black and stays until it closes | 0.5 s when it closes, no hold |
| Skills menu, Quick Stats key | The player presses the key | 1.0 s always | As above | As above |
| World map, open | The map opens | None: fully black at once | | 0.225 s hold, then 0.525 s |
| World map, close | The player closes the map | 0.375 s, no hold | The map closes | 0.5625 s, no hold |
| Fast travel | The player confirms the travel | 0.5 s, no hold | The map closes with the travel, and its close fade in starts; the load follows | The load's 1.5 s hold and 1.0 s fade, going on from the current opacity |

The door times, the sleep time ("sleep fader time"), the load times, the fast travel time, and the
map's transition speed of 0.75 s are INI values, not game settings in `Skyrim.esm`. The map times
are shares of the transition speed: 0.3 and 0.7 on open, 0.5 and 0.75 on close. The skills menu
times are fixed in the game program.

The game asks for the skills menu as the fade out starts. The Quick Stats key works only when no
menu that pauses the game is open, the player is alive and uses no crafting furniture, and the menu
and fighting controls are free. While the overlay is open, the key does nothing, unless the skills
menu is open.

The sleep fade in runs only while the overlay is still open and the skills menu (for a level up)
is not open or opening. The load fade in runs only while the overlay is still open at the end of
the load. Whether it is still open at the end of a fast travel load was not found.

```mermaid
stateDiagram-v2
    [*] --> Closed
    Closed --> FadingOut: door, sleep, skills menu, map close, fast travel
    Closed --> Black: a load or the map opens
    FadingOut --> Black: fade out ends
    Black --> FadingIn: load ends, menu closes, or the map's open hold ends
    FadingIn --> Closed: fade in ends
    FadingIn --> FadingOut: a new fade out, from the current opacity
```

Example: the player uses Breezehome's front door. The overlay opens, stays clear for 0.01 s,
and is black 0.41 s after the "Open" event. The load runs for 3 s. The overlay then holds black
until 1.5 s after the load, and is clear again 2.5 s after the load, 5.91 s after the door
opened. Player movement and look do nothing for all of that time.
