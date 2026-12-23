---
type: Game Behaviour
title: Loading screens
description: How a loading screen covers a door transition, how long it holds, and how the game draws its
  scene, lights, mist, and movie.
tags: [engine, ui, streaming]
---

# Loading screens

A door to another cell replaces the whole scene. While the new cell builds, the game shows a
loading screen: a slowly turning object on a dark background, with a tip below it. The record
and how a screen is picked are on the [loading screen records](../formats/loading-screens.md)
page.

## Timeline

The game's load door, in seconds:

```mermaid
gantt
    dateFormat x
    axisFormat %S.%L s
    section Normal load door
    Wait                       :0, 10
    Fade to black, 0.4 s       :10, 410
    Load, as long as it takes     :410, 1410
    Black, 1.5 s               :1410, 2910
    Fade in, 1.0 s             :2910, 3910
    section Automatic door
    Fade to black, 0.5 s       :0, 500
    Load, as long as it takes     :500, 1500
    Black, 1.5 s               :1500, 3000
    Fade in, 1.0 s             :3000, 4000
```

When the player uses a door, the view first
fades to black: a normal door waits 0.01 seconds, then fades over 0.4 seconds; an automatic
door fades over 0.5 seconds with no wait. The fade is linear.

In the game, the screen holds as long as the load takes. There is no limit, and a load never fails
because of its time. The black hold
of 1.5 seconds and the fade in of 1.0 second after it are the game's values
(see [timing](#timing)).

The game fades to opaque black before the teleport, and moves the player only once the fade is
done ([the load door fade](../world/doors.md#the-load-door-fade)). The fader is a full-screen
rectangle whose opacity changes linearly. A fade that starts while another is part way
continues from the current opacity, and its hold counts from the start of the earlier fade, so
the new hold can be shorter or none. The door fade never checks the destination, so a door
inside the same cell fades the same way. No loading screen shows when the target is in the same
interior cell, or in the same worldspace at 4096 units or less (flat distance). The black, the hold,
and the fade in still run. Example: a door that leads 3000 units away in the same worldspace shows
only the black.

The black hold and the fade in after a load run only while the overlay is still open when the
load ends. Control returns when the fade in ends.

`Skyrim.esm` has 298 `LSCR` records. 221 have no conditions. The others use
`GetInCurrentLoc` for a screen tied to a place, `GetRandomPercent` below 3, 5, 8, 15, 20, or 50
for a rare screen, and `GetStage`, `GetStageDone`, `GetQuestCompleted`, or
`GetVMQuestVariable` for a screen tied to a quest. The game picks at random among the screens
whose conditions pass. A door tests them with the destination's location as the player's current
location.

## A failed door transition

A door move has no special "failed" case. The end of a load always runs after a queued move, also
when the move goes nowhere. When the linked door cannot be found, the move has no cell and no
worldspace. Nothing loads, no loading screen shows, no message shows, and the player is not moved.
The load end still holds the black for 1.5 s and then fades in over 1.0 s, at the old place.

One case has no end: during the fade, the used door itself goes away or loses its link. Then no
move is queued, and nothing removes the black. The link is also tested before the fade starts, so
this needs a change in that short time. A [random door](../world/random-doors.md) that finds no
target fails before the fade, with no cover.

## The game's scene

The game draws the screen as a small scene of its own, apart from the world. The world's
weather, fog, and light do not reach it.

### Camera

The camera does not depend on the model's size. It stands at a fixed point, (-50, 600, 80), and
looks at (-50, 0, 0), so it looks along -Y and a little down. The near plane is 15 units and the
far plane 20480.

The field of view value is 75, but the projection does not read it as degrees. The horizontal
half-width of the view is `0.75 × tan(fov × π / 1200)`. The vertical half-height is that value
times the screen's height divided by its width. Example: at 75, `tan(0.196) = 0.199`, so the
half-width is 0.149 and the full view is about 17 degrees wide. This narrow view is why a model
fills the screen from 600 units away.

The `MOD2` path replaces the camera position. The game plays the path's `CameraPath` sequence
and reads the world position `p` of its `CameraPathNode`. The camera then stands at
`(-50 - p.x, 600 - p.y, 80 + p.z)`: X and Y are subtracted, and Z is added. The camera's
rotation is the node's world rotation times the base look-at rotation. The path time is the
seconds since the path was loaded, and the first pose is taken at 0.001 seconds. The sequence
in the file decides whether the path loops or stops at its end.

Each of the five vanilla path meshes holds one `NiCamera` under a `CameraPathNode`, with 60
seconds of translation keys and no rotation. The keys start 250 to 300 units back for the four
zoom paths, and 25 back and 35 up for `LSCameraPanDown01`, and they reach about zero at 30
seconds.

Example: `LSCameraPanDown01` loops over 60 seconds. Its node moves from (0, -25, 35) to
(0, 0, 0) at 30 seconds and back. So the camera moves from (-50, 625, 115) to (-50, 600, 80),
and back.

### Model

The model stands at the scene origin.

```mermaid
flowchart TD
    A[Base rotation: 180 degrees about Z] --> B{Model has an inventory marker?}
    B -- yes --> C[Use the marker's X, Y, Z rotation instead]
    B -- no --> D[Keep 180 degrees about Z]
    C --> E[Multiply by the RNAM rotation]
    D --> E
    E --> F[Scale by the absolute value of SNAM, or 1 with no record]
    F --> G[Position at XNAM plus an extra offset of 0, 0, 0]
    G --> H{Screen wider than 16:9?}
    H -- yes --> I[Multiply scale and XNAM by 16/9 divided by the aspect ratio]
    H -- no --> J[Draw]
    I --> J
```

- The inventory marker rotation is three unsigned 16-bit milliradians; multiply by 0.001 for
  radians.
- The forward part of `XNAM` is 0 on every vanilla record, and its up part is about minus half
  the model's height. So a model whose origin is at its feet is centred on the view axis.
- `RNAM` is three signed 16-bit whole degrees, turned into radians. The rotation is built as
  `Rx · Ry · Rz`.

### Player input

The player can change the view only while a loading screen shows, not on the main menu logo.

| Input | Effect |
| --- | --- |
| Hold the left mouse button, drag sideways | Turns the model about Z by `pixels × frame seconds × 0.02` radians |
| Hold the left mouse button, drag up or down | Changes the field of view by `pixels × frame seconds × 0.6` |
| Thumbstick X | Turns the model by `-x × 0.45` radians per second |
| Thumbstick Y | Changes the field of view by `-y × 5` per second |

- The turn adds up over time. It is not reset and does not spring back.
- A field of view change is ignored unless the result is strictly between 60 and 95.
- `ONAM` holds the minimum and maximum turn in signed 16-bit degrees, -180 and 180 by
  default. A limit applies only when the minimum is above -180 or the maximum below 180. The
  turn stops exactly at the limit.
- The model does not turn on its own.

### Light

Three lights stand at fixed points in the scene. They do not follow the camera. Each has a
radius, so they act as point lights.

| Light | Position | Colour (RGB) | Radius | Dimmer |
| --- | --- | --- | --- | --- |
| 1 | (-160, 160, 128) | (0.96, 0.96, 0.82) | 1500 | 1.6 |
| 2 | (160, -96, 160) | (0.70, 0.81, 0.80) | 1024 | 3.0 |
| 3 | (128, 160, -96) | (1, 1, 1) | 1024 | 0.1 |

- Only light 1 casts a shadow. The shadow is omnidirectional, with no falloff and a bias of 30.64.
  The bias is a [scaled amount](../rendering/shadows.md#the-depth-bias), not world units. With the
  radius of 1500 it is about 11.5 units along the light's ray.
- The ambient light has one colour for each of the six axis directions (+X, -X, +Y, -Y, +Z,
  -Z). All six are black. So a side that no light reaches is dark.

### Mist

The backdrop is a mist of particles, `meshes\Interface\INTMenuFogParticles.nif`, on black.
Nothing else is drawn behind the model.

- Its effect shader uses the texture `textures\effects\fxsteamthinanim.dds` and the palette
  `textures\effects\gradients\gradsteamthin.dds`, with a base alpha of 0.55.
- It stands at the scene origin, turned -180 degrees about Z.
- Its controllers run on the scene's own time. The model names the general "autoplay" behaviour,
  which plays its sequences:

```mermaid
stateDiagram-v2
    [*] --> AutoPlay: no event needed
    AutoPlay --> AutoLoop: End event, after 0.667 s
    AutoLoop --> AutoFadeOut: StopEffect, no blend
    AutoFadeOut --> [*]
```

| Sequence | Length | Alpha |
| --- | --- | --- |
| `AutoPlay` | 0.667 s | 0 to 0.55 in the first 0.1 s |
| `AutoLoop` | Loops | 0.55 |
| `AutoFadeOut` | 1 s | 0.55 for 0.367 s, then down to 0 at 0.667 s |
| `UVscroll` | 11.667 s | Never played. The behaviour has no state for it, and its alpha keys are all 0 |

The game sends `StopEffect` when the load ends. The scene has a fade-out time of 0 s, so it closes
at its next update, and nobody sees `AutoFadeOut`.

`Skyrim.esm` has a `UILoadscreenMist` sound descriptor (`0009611D`, UI category, not looping,
`UI_LoadScreen_Mist_01.wav`). No record, no movie, and no part of the game refers to it, so
the game does not play it.

### Timing

- The model appears at once; its fade-in lasts 0.0001 seconds.
- After the load, the game holds the black overlay for 1.5 seconds from the end of the load,
  then fades the world in from black over 1.0 second. Both are INI values, not game settings in
  `Skyrim.esm`.
- The loading movie runs 30 frames at 30 frames per second. Its fade-in starts at frame 2 and
  its fade-out at frame 21, so the text fades in over about 0.63 seconds and out over about
  0.33 seconds.

The scene draws through the image space that the `LSIS` default object names, in place of the
world's image space. In
`Skyrim.esm` that is `LoadScreenIS` (`0FF9DB`):

| Term | Value |
| --- | --- |
| Saturation, brightness, contrast | 0.75, 0.9, 1.0 |
| Tint amount | 0 |
| Bloom scale, threshold, blur radius | 3.0, 0.7, 7 |
| Eye adaptation strength | 0 |

So the scene shows slightly greyed and dimmed colours, with a strong bloom on bright parts.

## The loading movie

The tip and the level meter come from the game's own movie, `interface\loadingmenu.swf`.

- The menu clip is `/Menu_mc`, class `LoadingMenu`. It holds `LoadingText` inside
  `LoadingTextFader`, and the level meter `LevelMeterRect`.
- `FadeInMenu` calls `GameDelegate.call("RequestPlayerInfo")` and
  `GameDelegate.call("RequestLoadingText", [], this, "SetLoadingText")`, then plays the root
  clip's `fadeIn` label. The text answer goes to `SetLoadingText(text)`. The fader clip calls
  `refreshLoadingText` again at the end of its own fade, so the movie asks for a tip more than
  once. Each answer is a [tip not shown yet](../formats/loading-screens.md#selection); when none is
  left, no new text comes.
- `SetLevelProgress(level, percent, show)` writes the level number and fills the meter;
  `percent` runs from 0 to 100.
- `FadeOutMenu` plays the root clip's `fadeOut` label.
