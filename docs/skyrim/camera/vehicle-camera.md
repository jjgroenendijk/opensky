---
type: Game Behaviour
title: Camera on a vehicle
description: How the player's camera moves while the player rides a cart as a passenger - where the eye is, why the view bobs with the cart, the cart view mode, the seated look limits - and how the game forces the view while the player gets out.
tags: [engine, camera, player, vehicles]
---

# Camera on a vehicle

This page covers the player's view while the player is a cart passenger: in the opening ride of
`MQ101` and in the paid carriage ride. How the player gets on and off is on the
[vehicles](../world/vehicles.md) page. A horse rider is different; see [the horse](#the-horse).

In the game the first-person view bobs up and down with the cart while it rolls. When
the player gets out, the view turns back toward the seat's facing and levels out without the
player's input.

## Where the eye is

The first-person eye is the world pose of the node `Camera1st [Cam1]` of the first-person
skeleton (`meshes\actors\character\_1stperson\skeleton.nif`). In the bind pose it is a bone under
`NPC Root [Root]` at (0, 0, 120.5). It is not the head bone, and it is not a fixed offset from the
cart.

While the player has a vehicle link, the game sets both of the player's skeleton roots, the
third-person one and the first-person one, to the transform of the cart's physics body every
update:

- The position is the body's position in physics units times 69.99125, the game's unit scale.
- The rotation is the body's whole rotation: heading, pitch, and roll.
- There is no offset, no filter, and no smoothing.
- The player's reference takes that position and the heading. So the body cannot turn on its own.

The player's update first sets both roots to the reference's position and heading, with no tilt.
The vehicle link then writes the whole body pose over that, before the bones get their world poses.
So the eye's place is fixed in the cart, apart from the clip's own small motion. Its rotation is
not, because of [the cart view mode](#the-cart-view-mode).

The seat position comes from the first-person seat C clips. They hold the root still, apart from
a fixed 3 degree turn, and move `Camera1st` to about (-43.8, -104, 187.6) from the root. The
first-person graph has only seat C, so the player always rides there
([vehicles](../world/vehicles.md#how-an-exit-state-ends)).

## Why the view bobs

The bob has two sources, and neither has a number of its own:

- The cart's physics body. Its bounce and sway on the road reach the eye through the root, with
  every axis; [the cart view mode](#the-cart-view-mode) then changes the rotation. The wheel hulls
  and the ground make that motion
  ([how the cart moves up and down](../world/cart-tow-rig.md#how-the-cart-moves-up-and-down)). The
  view takes the body's pose at the end of the last physics step, with no interpolation, so at a
  frame rate other than 60 it judders too ([the physics
  step](../world/cart-tow-rig.md#the-physics-step)).
- The first-person seat C clips. They move `Camera1st` about all three of its axes.

The seat C clips, decoded from the install:

| Clip | Length | `Camera1st` motion |
| --- | --- | --- |
| `CartPrisonerCIdle`, `CartPrisonerCSway` | 9.13 s, 275 frames at 30 a second, looping | About 0.75 units up and down, 1.8 forward and back, and 0.8 sideways; pitch over about 2.7 degrees (0 to -2.8 in the sway), roll over 3 to 4 degrees (-1.9 to 2.3), yaw over 1.4 to 1.9 degrees |
| `CartPrisonerCExit` | 11.43 s | The height goes from 187 up to 217 and down to 158; the view turns about 180 degrees, and the pitch reaches 35 degrees either way |

The idle and the sway make one slow swell of about 9 s, with gentler wobbles of 1 to 3 s on it.
The camera rises over the first 2.5 s, falls until about 5 s, rises a little near 6 s, and falls
again until 9 s. The cart's own motion adds to this.

Nothing else adds to it:

- The game has no head-bob setting and no made-up view bob.
- The camera shake does not run. It starts only from a `CameraShake` graph event or the script
  shake call, and the cart states fire neither.
- The first-person position spring, which smooths steps on foot, is off while the player has a
  vehicle link ([the spring](#the-first-person-spring)). So is the first-person camera collision.

## The cart view mode

The game splits the eye node's world rotation into three angles, adds the
[seated yaw offset](#looking-around-while-seated) and the player's look pitch, and builds a
rotation again. The node's +Y is forward, +Z up, and +X right. Neither mode reads the player's
heading or the cart's own angles.

In the normal mode the angles are heading, pitch, and roll. The build uses the same order and signs
as the split. With no look input the view is the node's own rotation, so it is fixed in the cart.

In the cart mode the build is not the reverse of the split. With `U`, `F`, and `R` the node's up,
forward, and right axes in the world:

```text
a = atan2(U.north, U.up) + look pitch        plus is down
b = asin(U.east)
c = atan2(F.east, R.east) + yaw offset       plus is clockwise

right   = ( cos b,          0,      sin b         )
forward = ( sin a * sin b,  cos a,  -sin a * cos b )
up      = ( -cos a * sin b, sin a,  cos a * cos b )

then each (x, y, z) becomes (x cos c + y sin c, y cos c - x sin c, z)
```

The split takes the two tilts about the world's own axes, outside the heading. The build puts them
inside the heading, so they turn with the view, and it turns the sign of `b` round. With no look
input this gives:

- The forward axis goes down by `U.north`.
- The right axis goes up by `U.east`.

A level node gives a level view with the right heading. A tilted one gives a view that is not fixed
in the cart, and the compass heading of the slope decides how it turns. On a road that goes down
by the slope `s` toward the heading `T`, the up axis leans down the road, so `U.north` is
`sin s * cos T` and `U.east` is `sin s * sin T`. For a level eye that looks along a road with a
slope of 19 degrees:

| Road goes down toward | Forward axis | Right axis | In the picture |
| --- | --- | --- | --- |
| North, 0 | 19 degrees down | Level | The same as a view fixed in the cart |
| East, 90 | Level | 19 degrees up | The trees lean 19 degrees, top to the right |
| South, 180 | 19 degrees up | Level | The view looks up while the cart goes down |
| 306, the road above Helgen | 11 degrees down | 15 degrees down | The trees lean 15 degrees, top to the left |

On that road above Helgen the front board of the cart also rises to the right.

The clip's own tilt goes through the same build. It points `Camera1st` 4 to 6 degrees down, so the
view has a small tilt on a flat road too.

The mode is one global flag:

- Starting the idle `IdleCartPrisonerCIdle` sets it. Starting `IdleCartPrisonerCExit` clears it.
  Any actor that starts one of these idles does this, not only the player. In `MQ101` a prisoner
  in cart 1 also plays the C exit, which clears the flag.
- The [quick exit](../world/vehicles.md#the-quick-exit), `IdleCartExitInstant`, is not one of these
  idles, so its name does not clear the flag.
- It is not saved, and loading a game does not reset it.
- It acts only while the player has a vehicle link and the view is first person.

## Looking around while seated

The body heading follows the cart, so horizontal look is a yaw offset on top of the eye node. The
view therefore turns with the cart.

- While the looking control is on, the offset gains 0.1 radians × look x once in each player
  update. Look x is the same value that [turns the view on foot](player-camera.md#look-input). The
  offset stays where the player leaves it; it does not spring back.
- This gain has no frame time in it, so a higher frame rate turns the seated view faster. For the
  mouse, look x is counts × sensitivity × 0.02 ÷ frame time. On foot the frame time cancels out;
  seated it does not. The table is for one count at the default sensitivity. A stick with look x = 1
  turns the seated view 0.1 radians a frame, 6 radians a second at 60 frames a second.

| Frames a second | One mouse count on foot | One mouse count seated |
| --- | --- | --- |
| 30 | 0.045 degrees | 0.043 degrees |
| 60 | 0.045 degrees | 0.086 degrees |
| 120 | 0.045 degrees | 0.172 degrees |

- While a script has the looking control off, the offset moves back to 0 at 2.0 radians a second
  (about 115 degrees a second) and stops at exactly 0.
- Every frame the offset is clamped to the limit either way. The limit is the global
  `SittingAngleLimit`, in radians, when it is above 0, and 90 degrees otherwise.
- When the player's sit state is not 3, the offset is 0 at once.
- `Game.SetSittingRotation(deg)` writes the offset directly, in degrees. The clamp applies on the
  next frame ([furniture](../world/furniture.md#papyrus)).

`Skyrim.esm` sets `SittingAngleLimit` to 0.0. Both rides raise it to 2.618 (150 degrees) while
the player sits: `MQ101` in its stage fragment `Fragment_4`, and `CarriageSystemScript` in
`RideInCart`. `MQ101` `Fragment_227` and `CarriageSystemScript` `StopRiding` set it back to 0.

Vertical look is the player's look pitch, added to the eye node's pitch. While the sit state is 1
to 4, the pitch is held between 90 degrees up and 40 degrees down. The 40 is a game setting that
`Skyrim.esm` does not set. Both limits are relative to the eye node in the normal mode, so to the
cart and the clip, and to the angle `a` in the cart mode.

While a fade overlay is open, the game drops player input, except while the player has a vehicle
link. So in the opening the player can look around during the fade in.

- The overlay is the `Fader Menu`. Only whether it is open counts, not its alpha. A script fade
  (`Game.FadeOutGame`), a loading screen or load door, the skills menu, Sleep (not Wait), the
  world map, and fast travel open it ([fade overlay](../ui/fade-overlay.md)). It is open during the
  wait before a fade starts, too. It stays open and black for the whole time the skills menu
  is open, and fades in over 0.5 s when that menu closes.
- Dropped input is gone, not queued. The move and look values drop to zero when the input is
  dropped. A key held through the fade acts again only on a new input event after the fade.
- The vehicle link is only the one Papyrus `SetVehicle` or the console sets. Riding a horse or
  sitting in furniture does not count. The cart exit clears the link.
- With the link, all player control input passes, not only look. Other control disables, such
  as `DisablePlayerControls` or the sitting angle limit, still apply.
- The hotkeys, the Favorites menu, and the keys that open menus (Tween, journal, inventory,
  magic, map, wait) stay blocked during a fade, also with the link. The fade never
  blocks the console, quick save, and quick load. The vehicle link does
  [refuse a quick load](../ui/system-menu.md#which-rows-can-be-chosen).
- The fade and its wait run on the real frame time, also while the game is paused.
- A fade with a duration of 0 or less never runs, so the overlay stays open, and input stays
  blocked, until a later fade with a positive duration ends. A fade out of that kind leaves the
  frame clear, and a fade in leaves it covered.
- A script fade out with a positive duration closes the overlay at its end, so the colour
  clears at once.

## Third person

The game does not stop Toggle POV on a cart, but both rides stop it: `MQ101` `Fragment_4`
disables camera switching, and `CarriageSystemScript` disables it and forces first person twice.
On a horse or a dragon the camera states swallow the key's release, so the view does not switch
there, and a flying mount blocks the switch outright
([player camera](player-camera.md#camera-modes)).

If third person is reached anyway, it is the normal third-person camera:

- Its rotation is the look pitch, the body heading plus the orbit offset, and a roll of 0. So it
  turns with the cart but takes neither its pitch nor its roll.
- Its pivot follows the body, which moves with the cart body, so it bobs with the cart's height.
- The cart view mode and the seated yaw offset do not apply. The sit pitch limits do.

## On a chair or a bed

A seat that the player activates starts the furniture camera, a third-person view. It also takes a
player out of first person. A keyword of the furniture record decides how long it lasts:

| Furniture | Furniture camera |
| --- | --- |
| No camera keyword, such as a chair or a bench | Until the sit-down animation ends. Then the earlier view comes back |
| `FurnitureForce3rdPerson`, such as a throne, a lever, a mining marker, or a cart seat | Until the stand-up animation ends |
| `FurnitureForce1stPerson`, the two execution blocks | Never. The view goes to first person |
| A workbench | Never. The normal third-person view is used |
| A bed that opens the sleep menu | Never |

The player [cannot save](../ui/system-menu.md#which-rows-can-be-chosen) while the furniture camera
is on. So a player who sits still on a common chair can save.

## Getting out

The exit takes the view out of the player's hands. Both rides disable the looking control before
the exit: `MQ101` in `Fragment_209`, `CarriageSystemScript` in `StopRiding`. Then the script plays
the player's exit idle, `IdleCartPrisonerCExit` in `MQ101`.

```mermaid
sequenceDiagram
    participant S as Script
    participant G as First-person graph
    participant C as Camera
    S->>C: looking control off
    Note over C: yaw offset runs back to 0 at 2 rad/s
    S->>G: IdleCartPrisonerCExit
    Note over C: cart view mode off, the view is fixed to the eye node at once
    G->>C: ExitCartBegin, HeadTrackingOff, ZeroOutCameraPitch
    Note over C: roots leave the cart body, the clip's root motion moves the body
    Note over C: look pitch blends to 0 over 0.75 s, pitch input ignored
    Note over C: the eye follows Camera1st through the clip's 180 degree turn
    G->>C: ExitCartEnd
    Note over C: link and sit state cleared, yaw offset 0 at once
    Note over C: pitch limits back to 90 either way, spring and collision back
    S->>C: looking control on
    Note over C: free control again
```

The forced turn the player sees is the yaw offset running back to 0 while the clip turns the body
about 180 degrees. There is no separate camera drive: the eye is still `Camera1st`.

The quick exit sends no `ZeroOutCameraPitch`, so it does not level the look pitch.

`ZeroOutCameraPitch` blends; it does not snap. With the look pitch `p0` when the event arrives and
`t` the time since then, grown each frame by the frame time times the game's time ratio (1 in
normal play):

```text
u     = t / 0.75
w     = 3u^2 - 2u^3
pitch = p0 * (1 - w)      until t >= 0.75, then exactly 0
```

The 0.75 s is a game setting default. During the blend the look pitch input is ignored and the
sit clamp still applies. The event leaves the yaw alone. A pitch of 0 is level with the eye node,
not with the world horizon. While the animation pitch override (`CameraOverrideStart`) is on, it
wins over the blend; the cart states do not start it.

Worked example: the player looks 30 degrees down and 150 degrees left when the looking control
goes off. The yaw offset reaches 0 after 2.618 / 2.0 = 1.31 s. When `ZeroOutCameraPitch` arrives,
the pitch is 15 degrees down after 0.375 s (u 0.5, w 0.5), 3.1 degrees down after 0.6 s (u 0.8,
w 0.896), and level at 0.75 s. The seat C exit clip runs 15.67 s, so both settle long before the
player stands.

Free control comes back only when a script turns the looking control on again:
`CarriageSystemScript` in `NotifyOnCartExit`, and `MQ101` in `Fragment_227`.

## Graph events that move a camera

These events come from the response maps in `meshes\responses\`. The cart states fire only the
idle events, `AnimObjectUnequip`, `ExitCartBegin`, `ExitCartEnd`, the `HeadTracking` events, and
`ZeroOutCameraPitch`.

| Event | What it does | Fired in the cart |
| --- | --- | --- |
| `ZeroOutCameraPitch` | The pitch blend above | Yes |
| `CameraOverrideStart`, `CameraOverrideStop` | From the camera's own actor only: in first person the look pitch follows `Camera1st`'s pitch every frame, and input is ignored | No |
| `PitchOverrideStart`, `PitchOverrideEnd` | First person only: stops the arm pitch scaling | No |
| `StartAnimatedCamera`, `StartAnimatedCameraDelta`, `EndAnimatedCamera` | Hand the view to an animated node of the third-person skeleton | No |
| `CameraShake` | The camera shake | No |
| `StopHorseCamera` | The horse camera | No |

## The first-person spring

On foot the first-person eye trails the body a little, so a step does not jerk the view. The
third-person camera has no such spring. Between frames the game keeps three things: the trailing
point, which is the body's position plus the last offset; the velocity of that point in the world;
and a weight from 0 to 1. Each frame, with the frame time `dt`:

```text
gap        = trailing point - body position now
offset.xy  = weight * (gap.xy * 0.0001^dt + 0.4 * dt * velocity.xy)
offset.z   = weight * (gap.z  * 0.001^dt  + 0.6 * dt * velocity.z)
eye        = world place of the camera bone + offset
velocity   = (offset - gap) / dt          the trailing point's own movement
```

- When the gap is longer than 300 units, the offset and the velocity become 0 and the eye jumps to
  the body. When `dt` is 0 or less, the velocity is 0.
- The weight changes by 1.5 a second, so a full fade takes 2/3 of a second. It falls while the
  trailing point moved faster than 500 units a second in the last frame, in all three axes together.
  It also falls while the player rides a mount, has a vehicle link, is moved by packages after
  `SetPlayerAIDriven(true)`, or something else overrides the camera. Otherwise it rises.
- The weight is a part of the stored offset, so it acts again in each frame. A weight of 0.5
  shrinks the offset to much less than half over several frames.

Other camera defaults in the game program: the hold delay before Toggle POV goes to third person
is 0.25 s (`f1st3rdSwitchDelay`), the hold time before the third-person hold mode starts is 0 s
(`fTogglePOVDelay`), and the first-person and world [fields of view](field-of-view.md) are both 80.

## The horse

A horse rider has no vehicle link, so the root sync and the cart view mode do not apply. There is no
first-person view on a horse: the [horse camera](../world/riding.md#the-camera-on-a-horse) is always
used, and neither Toggle POV nor a script changes that. The look limits are on the page
[riding](../world/riding.md#steering).

A script can force first person on a dragon. The eye is then the world place and the whole rotation
of `Camera1st [Cam1]`. The rider hangs from the saddle node with nothing between them, so the whole
motion of the dragon reaches the eye. The [spring](#the-first-person-spring) fades out in 2/3 of a
second, and the seated yaw offset applies.
