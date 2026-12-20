---
type: Game Behaviour
title: AS2 input and events
description: "Which key codes the game sends to a menu movie, how CLIK focus groups and the platform work, and how a gamepad plays the game."
tags: [engine, swf, actionscript, ui, scaleform, input]
---

# AS2 input and events

## Keys the game sends

The game sends a movie key events, never navigation names. The movie's own script turns the codes
into `NavigationCode` values. The keys bound to the menu controls become these codes, whichever
device pressed them:

| Menu control | Key code |
| --- | --- |
| Up, Down, Left, Right | 38, 40, 37, 39 |
| Accept | 13 |
| Cancel | 9 |
| Page Up, Page Down | 33, 34 |

A press sends key down, and a release sends key up. A held direction repeats as key down: the first
repeat comes 0.5 seconds after the press, then one about every 0.1 seconds. While the journal is
open, the two times are 0.2 and 0.075 seconds. A key bound to a menu control is not also sent with
its own code, so one press never arrives twice.

A keyboard key that no menu control binds goes through with its own code. Of those, only Backspace,
Delete, and the arrow keys repeat when held: after 0.3 seconds, then every 0.05 seconds. A gamepad
button that no menu control binds arrives as a code from 96 to 107. That is the only sign of the
device: the event carries no field that says keyboard or gamepad.

Each mouse wheel notch is a wheel event at the cursor, with a delta of +1 up and -1 down.

## Focus groups

CLIK's `UIComponent.focused` setter reads `Selection.numFocusGroups` and
`System.capabilities.numControllers`, then calls `Selection.setFocus` once per controller. GFx adds
these fields; Flash has none of them. The game does
not set the controller count, so a menu reads GFx's default of one controller, with or without a
gamepad. That controller is in focus group 0, and each focus change calls the `Selection`
listeners' `onSetFocus(old, new, 0)`.

## The platform

A gamepad shows only in the platform. `SetPlatform` gets 1, PC with a gamepad, while a gamepad is
connected and the `$360 Controller` row is on, and 0 otherwise. Its second argument is always
false. The last input does not matter: a key press with a gamepad connected keeps the gamepad
art. The movie gets `SetPlatform` when it starts, and again when the first gamepad connects or
the last one goes.

`Shared.ButtonChange` sets `PLATFORM_PC` to 0 and `PLATFORM_PC_GAMEPAD` to 1. A gamepad is active
when one is present and turned on in the settings. The game sends the call when a movie loads, right
after `InitExtensions`, and again to every open menu when a gamepad connects or leaves. In the same
step, a menu that shows the cursor shows it with 0 and hides it with 1.

## Menu buttons

The menu buttons follow the install's `interface\controls\pc\controlmap.txt`: in "Menu Mode", Accept
is A (`0x1000`), Cancel is B (`0x2000`), the D-pad is Up, Down, Left, and Right (`0x0001` to
`0x0008`), and the left stick (`0x000b`) moves too; in "Item Menus", XButton is X (`0x4000`) and
YButton is Y (`0x8000`). The codes are the XInput button masks.

### Gamepads in the world

Outside a menu a gamepad plays the game. The control map's gamepad column binds each
`Main Gameplay` row, as the keyboard column does: A activates, B opens the Tween menu, X readies
the weapon, Y jumps, the left bumper sprints, the right bumper shouts, the right trigger attacks,
the left trigger blocks, the left stick button sneaks, the right stick button switches the view,
Back waits, Start opens the journal, D-pad up and down open the favourites, and D-pad left and
right use favourites 1 and 2. A button press is the same action a key press is, through the same
locks. A trigger counts as pressed above 5 % of its travel.

Each stick has a radial dead zone: below 25 % of the travel it reads 0, and from 97 % it reads 1,
with a straight line between. A radial dead zone keeps a diagonal's direction.

The left stick moves, added to the move keys, and ends Auto-Move. The direction is free, and the
speed is a share of run speed that follows this curve, a straight line between the points:

| Push | 0 | 0.2 | 0.7 | 0.9 | 1 |
| --- | --- | --- | --- | --- | --- |
| Share of run speed | 0 | 0.1 | 0.5 | 0.9 | 1 |

So a small push walks, and there is no separate walk or run step.

The right stick turns the view. Each frame:

1. A small push on the other axis is taken away: each axis loses up to 0.15 of the other
   axis's push, and the rest is scaled back to 0 to 1.
2. The push length m becomes 0.115141 m - 0.382666 m² + 2.02865 m³ - 0.754499 m⁴. This is
   close to a cube: half a push turns at about a sixth of full speed.
3. While the stick is pushed all the way, the speed grows in a straight line to 2.5 times over
   0.92 s, at the default sensitivity.
4. The result is multiplied by the sensitivity, 0.66672 by default and 0.4445 to 1.5556 in all.
5. A full yaw turns π radians a second times that; a full pitch turns 0.5625 × 3 radians a
   second times that.

At the default sensitivity a full push turns about 121 degrees a second at first, and about 302
after the ramp. Invert Y flips the pitch.

The Gameplay row `$360 Controller` turns gamepad reading on or off; off, the game reads no gamepad,
not even in a menu. `$Vibration` turns the rumble on or off. Both take their defaults from the
install's `SkyrimPrefs.ini`, `bGamepadEnable` and `bGamePadRumble`.
