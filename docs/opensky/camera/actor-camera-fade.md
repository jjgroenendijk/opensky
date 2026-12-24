---
type: Subsystem
title: Actor fade near the camera
description: "How OpenSky follows the camera actor fade: the bodies it publishes, the pivot and target, and the camera modes that start or hold fades."
tags: [engine, camera, rendering, actors]
---

# Actor fade near the camera

The game's rules are on [the Skyrim page](../../skyrim/camera/actor-camera-fade.md).

OpenSky follows the rule, with these choices:

- Each frame, every living actor near the sweep but the ridden mount publishes its bodies: its
  ragdoll's bone capsules where its animation holds them, so riders who share one root on a cart
  stay apart. An actor without a ragdoll publishes its movement capsule. A hull body becomes the
  sphere around its points.
- A bone body's node bound is taken as the body's own bound: half its length plus its radius. A
  movement capsule's bound is half its height.
- The pivot is the player's feet plus the third-person pivot height. The target is the player's
  movement capsule, and its height is the capsule height.
- The sweep goes to where the camera wanted the eye. Its blocker is looked for only while an actor
  is near, because it only decides which actor fades.
- Every loaded actor is at the high process level. Each frame the actors with the Invisibility actor
  value or an `Actor.SetAlpha` publish both numbers, and the same step that runs the camera fade
  multiplies them in.
- An actor counts as drawn while the sphere around its posed bones, which also culls it, is in the
  view. The player's own rigs always count. A scene without the actor's model restarts its drawn
  alpha.
- A seated player measures from the seat idle's head bone.
- Third person starts fades; first person holds them; the free camera and a loading screen
  freeze them.

## Invisible actors

An actor with a running Invisibility effect publishes a refraction strength beside its numbers, and
its drawn alpha stays at 1 ([refraction](../../skyrim/camera/actor-camera-fade.md#refraction)). The
scene pass leaves its lit shapes out. After the first-person arms, the scene pass splits. The lit
shapes draw into the bend image, against the depth that the scene stored, and a fullscreen draw
reads a copy of the picture and moves it.

A debug view draws an invisible actor as any other actor. `state frame` lists the strengths under
`actorRefraction`.

## State

`state frame` lists the faded actors under `actorCameraFade`, with how far each is drawn faded.
