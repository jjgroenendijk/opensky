---
type: Subsystem
title: Grab
description: How OpenSky grabs, holds, and drops a loose object or a body.
tags: [engine, physics, havok, player, input]
---

# Grab

The game's rules are on [the Skyrim page](../../skyrim/physics/grab.md).

- The "Grab objects" setting on the launcher's settings page turns the grab on or off.
- A tap of Activate on a grabbable object activates it as before. Only a hold of 0.2 seconds
  grabs.
- An object is held by the body whose collider lies at the hit, else by its heaviest one. Each body
  of an [object with joints](dynamic-bodies.md#objects-with-joints) knows the mass of the first
  body of its model, which may be a fixed one that is not in the dynamic world. A dead actor is
  held by the ragdoll body nearest to the grabbed point.
- The "Grab living actors" setting is the game's "grab the living" option, and is off by default. A
  living actor is held by the body nearest to the grabbed point, where its animation holds that
  body. Its animation goes on, so the hold does not move it.
- What touches a held body comes from the contacts of its last physics step. A ragdoll meets a loose
  object as a placed shape, so its mass is found by the reference of that shape.
- `openskycli game debug grab <ref>` turns the view to a reference and grabs it, and
  `state grab` shows the hold ([game commands](../tools/game-commands.md)). The hold point is
  ahead of the view, so without the turn a reference off the crosshair is past the stretch
  limit at once. The hold lasts until `debug grab` with no reference or a press of Activate.
