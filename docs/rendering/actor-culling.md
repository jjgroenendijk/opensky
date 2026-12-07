---
type: Subsystem
title: Actor culling
description: How the game decides whether an actor is drawn - bounding spheres per node and per
  shape, skinned spheres built from the posed bones, the whole-actor test, occluders, distance
  fade, shadows, and vehicle riders.
tags: [rendering, culling, actors, skinning]
---

# Actor culling

Culling skips the objects the camera cannot see. This page describes how the game culls an
actor: a character with a skeleton, body, head, and armour. Behaviour described from a
clean-room read of `SkyrimSE.exe` 1.7.104.0 on 2026-12-07 (only the behaviour was reported, no
code).

## Bounding spheres

Every bound the game tests for an actor is a sphere: a world centre and a radius. Box shapes
exist in the engine, but they belong to placed world objects and room volumes.

- The test walks the actor's scene graph from the top. The root is tested first, then each node
  below it, then each shape. Each has its own world sphere.
- A sphere is culled when it lies wholly outside one of the six frustum planes: its signed
  distance to the plane is at most minus its radius.
- When a parent sphere lies wholly inside a plane, its children skip that plane.
- When a node is culled, nothing below it is drawn.
- An object with a world radius of 0 is not tested and not drawn, unless its mesh is marked
  "always draw". A hidden object is skipped.
- A node's world sphere is the smallest sphere that holds the spheres of all its children. The
  children are merged in order, and a child with radius 0 is left out. A hidden child still
  counts.

## Skinned shapes

A skinned shape's world sphere is rebuilt from the bones each time its world bound updates. It
is not the bind-pose bound stored in the mesh.

1. Each bone of the skin has its own bounding sphere in that bone's space. This is the per-bone
   bounding sphere in the skin data ([NIF skinning](../formats/nif-skinning.md)).
2. Each bone's sphere is moved by the bone's current world transform. The centre is turned,
   scaled, and moved. The radius is multiplied by the bone's world scale.
3. The bone spheres are merged into one sphere with the same merge as a node's sphere, starting
   from the first bone's sphere. A bone with no world transform is skipped.
4. The result goes back into the skin's root space through the skin's overall transform, and the
   shape's own world transform then places it. For a normal actor shape these two steps cancel,
   so the bound is the world sphere around the posed bones.

No padding is added. Only the bones the shape's skin lists are used, and all of them are used.
A shape with the "fixed bound" mesh flag and a radius above 0 keeps its world bound. A shape
without a skin uses its stored model sphere, moved by its world transform.

When a scene graph update reaches a shape, it updates the shape's world transform first and its
world bound second. A node updates its children first, then merges their spheres into its own.
The camera cull runs later, in the frame's render setup, so it uses this frame's bounds. The
update itself has no distance or update band check.

Not confirmed: whether the animation writes the pose before the actor's scene graph updates in
the same frame, and whether far or unseen actors skip the update.

## The whole-actor test

Actors in the high-detail process list get one extra test first. Their root's sphere, the merge
of the whole actor, is tested against the camera frustum. An INI option, on by default, turns
this test on.

- When the root sphere is outside, the whole actor is skipped.
- When it is inside, the root is not tested again, and the node and shape tests run as above.
- The result is kept per actor. A culled actor skips some later work, such as foot IK. Systems
  such as head tracking read whether the actor is on screen.

Other actors get only the scene graph test.

## Other culls

- Occluders: after the whole-actor test, the root sphere is tested against the occlusion planes
  and boxes placed in the world. This runs only while the actor's fade is at least 0.00001. An
  actor hidden behind them is culled.
- Rooms and portals: inside rooms with portals, each sphere is also tested against the portal
  views that can be seen ([room and portal culling](room-portal-culling.md)).
- Distance fade: the actor's root fade node fades by the distance from the camera to the centre
  of the root's world sphere. Each fade type has start and end distances from INI settings. The
  fade moves toward its target over time, and at 0 the actor is not drawn. The fade does not
  depend on where the camera looks.
- There is no screen-size cull and no GPU occlusion query for actors.

## Shadows

Shadow casting tests the same world spheres in the same way, against the light's volume: a
frustum for a spotlight, paraboloid volumes for a point light, and the sun's own shadow map
volumes. It ignores the camera's whole-actor test, so an actor outside the view still casts a
shadow when its spheres reach the light's volume. The focus shadow list is built from the actors
the camera did not cull ([shadows](shadows.md)).

## Vehicle riders

`SetVehicle` with a vehicle that is not an actor seats the rider. Each update, the rider's root
takes the vehicle's physics body transform, or the vehicle node's world transform when there is
no body, with no offset ([vehicles](../engine/vehicles.md#riders)). The rider's seat idle then
moves the body away from that root.

A rider gets no culling rule of its own. Its skinned spheres follow the posed bones, so its body
stays inside them wherever the seat puts it. The root and node spheres, merged from those
spheres, move with it.

## In OpenSky

- Each skinned mesh keeps its bones' spheres from the skin data. After the frame's poses are
  applied, the spheres of an actor's skinned meshes merge into one sphere in the actor's
  placement space: the game's root sphere.
- Every draw of the actor is culled by that sphere, placed where the actor is drawn now. The
  draw passes test boxes, so the sphere is tested as the box around it. This box holds a
  little more than the sphere, so it never culls what the game draws.
- There is no separate test per node or per shape. Those tests only skip parts of an actor
  that is partly in view, so they change the cost, not the picture.
- Until an actor's first pose, and for an actor whose meshes carry no bone spheres, it is
  culled by one cube around its root, as [actor resolution](../engine/actor-resolution.md#assembly)
  describes.
- A weapon or other attachment is never culled, and a cut head is never culled.
- A rider `SetVehicle` seats, other than the player, is drawn at scale 1 while it rides.
- Not done: the whole-actor test's per-actor result for other systems, the occluder test, and
  the INI option.
