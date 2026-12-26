---
type: Game Behaviour
title: Field of view
description: What the game's field of view number means at each window shape, its defaults, and how sprinting, blocking, the bow zoom, and the Tween Menu change it.
tags: [engine, camera, animation]
---

# Field of view

The game has one field of view number for the world and one for the first-person arms. This page
says what the number means, and what changes it.

## What the number means

The number is the horizontal angle, in degrees, of a 16:9 window. The game turns it into a vertical
angle, which is then the same at every window shape:

```text
tan(vertical / 2)   = tan(number / 2) * 0.5625
tan(horizontal / 2) = tan(vertical / 2) * width / height
```

So a wider window shows more at the sides, and a narrower one less. The top and the bottom of the
picture do not move. At the default of 80:

| Window | Horizontal | Vertical |
| --- | --- | --- |
| 16:9 | 80.0 | 50.5 |
| 16:10 | 74.1 | 50.5 |
| 4:3 | 64.4 | 50.5 |
| 2560 x 1080 | 96.4 | 50.5 |

Some interface scenes have their own rule, such as [the loading screen](../ui/loading-screens.md).

## The two numbers

| Number | Default | Draws | Near plane |
| --- | --- | --- | --- |
| World | 80 | The world, also in first person | 15 units |
| First person | 80 | The arms and what they hold, and nothing else | 5 units |

Both defaults are in the game program. No INI file and no plugin of the install sets them. The arms
are drawn after the world, by a second camera at the same place, into the nearest hundredth of the
depth range. So a wall never cuts into them. Both cameras have the same far distance.

The console's `fov` takes the world number and then the first-person default. It changes the world
and the arms at once. Without a second number the first-person default becomes 75, and the arms
take it when the camera is next reset, such as after a menu with its own camera. 0 means 75, and a
number above 160 becomes 160.

## What changes it

In each frame the game adds an offset in degrees to both numbers. The offset is the height, the
local Z, of the bone `Camera Control` in the player's skeleton. First person reads the first-person
skeleton. The third-person, horse, and dragon views read the third-person one. So the player's
clips change the view, and the change blends in and out with the pose.

| Action | First person | Third person |
| --- | --- | --- |
| Sprint, unarmed | +7.4 | +9; +6.3 for a woman |
| Sprint with a weapon, or magic | +7.9 | +9 |
| Sprint with a bow | +6.75 | +9 |
| Sprint with two weapons or a staff | +6.9 | +9 |
| Sprint with a torch | +5.2 | +9 |
| Horse sprint | | +10; +9 in its jumps |
| Block, shield bash | −5 | 0 |
| Whirlwind Sprint | +15 | Not known |
| Walk, run, sneak, jump, ride in a cart | 0 | 0 |

Dialogue, the kill camera, furniture, and a knockdown have no number of their own. A camera that
does not read the bone keeps the last offset. The [Tween Menu](../ui/tween-menu.md#camera) adds up
to 10 degrees.

## The bow zoom

The zoom is an additive layer over the bow poses. Its clip holds −50 degrees on `Camera Control`,
and the layer's weight `a` goes from 0 to the zoom amount. The amount is `Mod Bow Zoom`, over the
sight value of the bow. In vanilla only Eagle Eye sets it, to 0.6. So a full zoom adds −30: 80
becomes 50, which is 29.4 degrees vertical. It works in first and third person.

The target is the amount while [the zoom runs](../combat/archery.md#bow-zoom), else 0. In each
frame:

```text
ease    = 1 - cos(1.57 * a), held between 0.1 and 1
a      += 40 * (target - a) * ease * dt, held between 0 and 1
offset  = -50 * a
```

At 60 frames a second the zoom is half in after 0.18 s and 90% in after 0.35 s. On the way out half
is gone after 0.08 s and 90% after 0.47 s. When the shot ends, `a` is 0 at once.

## What reads it

- The fade distances and the level of detail use the world number with its offset, over 80
  ([object fade](../rendering/object-fade.md)). The 80 is fixed, and the window's shape plays no
  part. At full zoom the factor is 50 / 80, so things fade out 1.6 times farther away.
- The [look pitch](player-camera.md#look-input) slows by the same factor while it is below 1. So a
  block and a zoom slow it.
