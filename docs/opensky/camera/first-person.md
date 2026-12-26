---
type: Subsystem
title: First person
description: How OpenSky runs the first-person arms: two graphs on one bridge, the eye anchor, which rig draws, the depth range, the field of view, and equipment.
tags: [engine, animation, behavior, player, rendering, camera]
---

# First person

The game's first-person rules are on [the Skyrim page](../../skyrim/camera/first-person.md).

So OpenSky runs the first-person set as a peer of the third-person one.

## Two graphs, one bridge

The [movement bridge](../animation/locomotion-graph.md) holds an optional first-person graph beside
the third-person one. It sends every variable write, every event, and every update to both, in the
same order, in the same fixed step. The two share only the read-only decode. Node state is keyed per
instance, so neither can see the other's clip phase or crossfade. Both get the same input. Neither
leads the other.

Root motion from the first-person graph is dropped. The third-person graph is the one source of
movement ([walk mode](../world/walk-mode.md)). A second graph moving the player would double every
step.

The clip lookup must stay in the `_1stperson\animations\` folder.

## Anchoring the rig

OpenSky does the same. Each frame the eye is the published first-person pose's `Camera1st`, on the
body's root: the feet turned to the view's yaw on foot, or the seat's root on a vehicle, in
furniture, or on a mount. The eye then trails on the spring, which a vehicle link, a mount, or
`SetPlayerAIDriven(true)` fades out. The arms rig is hung from that eye through the bone,
`eyeMatrix * cameraBone.inverse`. So the bone lands exactly on the eye and the look pitch tips the
arms. A rig with no camera bone, or a singular one, uses the reference height of 120.5 units.

The root carries the first-person scale: the player's
[height](../../skyrim/actors/actor-resolution.md#height), but never more than 1. A Breton woman
(0.95) looks from 114.5 units and has smaller arms. A High Elf man (1.08) looks from 120.5 units.
The third-person body takes the full height scale.

## Which rig draws

One function decides the whole table, so a mode never disagrees with itself:

| Camera mode | Body drawn | Body casts shadow | Arms drawn | Arms cast shadow |
| --- | --- | --- | --- | --- |
| First person | No | Yes | Yes | No |
| Third person | Yes | Yes | No | No |
| Free fly | Yes | Yes | No | No |

Exactly one rig is drawn in each player mode. The shadow rule is OpenSky's own, because vanilla's
shadow pass is in its renderer and cannot be read from the install. The body casts in first person,
because a player with no shadow looks like a bug. The arms never cast, because they are the same
limbs the body already casts. A second copy at the eye would double the shadow.

The dialogue camera hides the arms. It draws the body only in third person: in first person its eye
is just behind the head, so the body stays hidden ([player camera and body](player-camera.md)).

## Depth

So OpenSky chooses its own answer.

The arms are drawn last, with the same projection and pipelines as everything else, into a viewport
whose depth range is squeezed to `[0, 0.02]`. The viewport transform is linear and keeps order, so
depth within the arms is unchanged: a hand behind a forearm stays behind it. Against the world,
every arm fragment is nearer than any world fragment further than `nearPlane / (1 - 0.02)`. With the
10-unit near plane that is about 10.2 units, well inside the capsule, so no world geometry can reach
it.

Two other ways were rejected:

- A second pass with a cleared depth buffer gives the same result, but costs an encoder and a
  full-screen depth clear every frame.
- Turning off the depth test breaks the arms hiding their own parts, which is the one thing they
  need.

The arms are never culled. Their mesh bounds are the bind pose, below the eye, and a drawn weapon's
clip lifts the hands out of them. The arms are always beside the eye, so a cull test would save
nothing. For the same reason, texture streaming counts their textures as seen from distance 0, so
they load at full detail.

## Field of view

The view starts at the game's default, 50.5 degrees vertical
([field of view](../../skyrim/camera/field-of-view.md)). A developer setting changes the first-person
view from 30 to 120 degrees vertical. It applies to the whole frame, not only the arms. The rig that
is shown gives the change from the player's clips, and `state view` prints the result.

## Equipment

The arms are built by the same actor assembly as the body, from the same resolved appearance, placed
on the first-person rig. So a runtime equipment change reaches them with no second resolution.

OpenSky follows both rules. A part outside the race's `BOD2` slots is left out with the reason
`notInFirstPersonSlots`.
