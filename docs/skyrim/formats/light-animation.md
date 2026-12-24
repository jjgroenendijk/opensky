---
type: File Format
title: Light animation
description: How the flicker and pulse flags of a LIGH record change a light's brightness and place each frame
tags: [format, plugin, lighting]
---

# Light animation

A `LIGH` record can flicker or pulse. The animation changes the brightness of the light and moves it
a little. It uses three values of `DATA` ([lighting records](lighting.md)): the flicker period, the
intensity amplitude, and the movement amplitude. The player's held torch follows the same rules.

## Flags

| Flag | Effect | Records in the game's data |
| --- | --- | --- |
| `0x008` flicker | The flicker below | 194 |
| `0x040` flicker slow | None. The light is steady | 11 |
| `0x080` pulse | The pulse below | 48 |
| `0x100` pulse slow | The same pulse as `0x080`, not a slower one | 0 |

With several flags, flicker wins over pulse, and two pulse flags give one normal pulse. No record of
the game sets two of them.

## Phases

A light keeps up to three phases, `a`, `b`, and `c`. They are angles in radians. They start when the
light is created: `a` and `b` at 0, and `c` at `16 / radius^2`, which is close to 0. So no light
has a random start.

Each frame a phase grows by `frame time × period × r`. The number `r` depends on the kind:

| Kind | `a` | `b` | `c` |
| --- | --- | --- | --- |
| Flicker: a new random number each frame, for each light and phase | 1.1 to 13.1 | 1.2 to 13.2 | 1.3 to 19.3 |
| Pulse | 1 | Not used | Not used |

A phase above 2π then loses 2π, once per frame.

The period is a speed: a larger period is a faster light. It is clamped to 0 to 1 when the record
loads. With period 1, a pulse takes 2π = 6.28 s. With period 0 the phases stand still.

## Brightness and movement

`fade` is the light's dimmer without animation, and `h` is half the intensity amplitude. `M` is the
movement amplitude.

Flicker:

```text
wave   = (sin(1.3 b + 0.65) + 1) × (sin(1.1 a + 1.87) + 1) / 12 + 0.2 × sin(3 c + 0.9)
         clamped to -1 to 1
dimmer = fade × (1 - h + h × wave)
m      = M / 2 × sin(a + 1.7) × sin(b + 0.5)
offset = (m × sin(a + 1.7), m × sin(b + 0.5), m × sin(c + 0.3))
```

Pulse:

```text
dimmer = fade × (1 - h + h × cos(a))
offset = (M × cos(a), M × sin(a), M × sin(a) × cos(a))
```

- The dimmer changes only the colour of the light, never its radius.
- The amplitudes and the dimmer have no limits. `MiddenTreoyBlueLightPulse` has fade 1 and intensity
  amplitude 5, so its dimmer runs from 1 down to -4.
- The offset is in the frame of the node that holds the light. So the reference's rotation turns the
  offset, and the reference's scale multiplies it.

Example: `Torch01` has fade 1.35, intensity amplitude 0.5, and movement amplitude 10. Its wave stays
between -0.2 and 0.533. So its dimmer moves between about 0.95 and 1.19, and the light moves at most
5 units on each axis.

Example: `IceCandleLight01` pulses with period 0.3333, intensity amplitude 0.2, movement amplitude 1,
and fade 1. So `h` is 0.1, and a full pulse takes 2π / 0.3333 = 18.85 s:

| Time | `a` | Dimmer | Offset |
| --- | --- | --- | --- |
| 0 s | 0 | 1.0 | (1, 0, 0) |
| 4.71 s | π / 2 | 0.9 | (0, 1, 0) |
| 9.42 s | π | 0.8 | (-1, 0, 0) |
| 14.14 s | 3π / 2 | 0.9 | (0, -1, 0) |

## When it runs

- A placed light animates only while its reference is less than 1024 units from the player. Past that
  it stays lit and holds its last brightness and place.
- It also runs while the light is out of view.
- The player's held torch has no distance limit.
- While a script fades a light in or out, a value from 0 to 1 takes the place of the dimmer, and the
  animation waits.
