---
type: Subsystem
title: Actor culling
description: How OpenSky culls an actor: one sphere merged from the skinned meshes' bone spheres.
tags: [rendering, culling, actors, skinning]
---

# Actor culling

The game's rules are on [the Skyrim page](../../skyrim/rendering/actor-culling.md).

- Each skinned mesh keeps its bones' spheres from the skin data. After the frame's poses are
  applied, the spheres of an actor's skinned meshes merge into one sphere in the actor's
  placement space: the game's root sphere.
- Every draw of the actor is culled by that sphere, placed where the actor is drawn now. The
  draw passes test boxes, so the sphere is tested as the box around it. This box holds a
  little more than the sphere, so it never culls what the game draws.
- Until an actor's first pose, and for an actor whose meshes carry no bone spheres, it is
  culled by one cube around its root, as [actor resolution](../actors/actor-resolution.md#assembly)
  describes.
- A weapon or other attachment is never culled, and a cut head is never culled.
- A rider `SetVehicle` seats, other than the player, is drawn at scale 1 while it rides.
