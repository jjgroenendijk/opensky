---
type: Game Behaviour
title: Activation pick
description: How the use key finds the object under the crosshair, with the sphere cast, the
  collision layers it meets, the exact and the fuzzy test, and a camera inside a shape.
tags: [engine, interaction, collision]
---

# Activation pick

This page tells how the game chooses the object that the use key acts on. What the object then
offers is on the [interaction page](interaction.md).

## The cast

The game finds the target with one sphere cast along the view direction of the world camera. The
sphere has a radius of 16 units. The cast skips the player's own body. The start point depends on
the view:

| Camera | Start point |
| --- | --- |
| First person | The position of the first-person camera |
| Third person, on a horse or dragon, bleedout | That position, plus the sideways and upward part of the over-the-shoulder offset, turned with the camera |
| Furniture and other special views | That position alone |

The zoom and the forward part of the offset are not used, so zooming out does not shorten the
reach.

| Reach | Cast length | Activate limit |
| --- | --- | --- |
| Normal | 180 | 180 |
| A telekinesis effect is active | the larger of 180 and the telekinesis range | 180 |
| Commanding a follower | 2,100 (`fFavorRequestPickDistance`) | 2,100 |
| The target's race is "extra large" (dragons, giants, mammoths) | as above | 500 |

All values are in game units, and game settings control the 16, 180, and 500. The telekinesis
range is 15 feet, at 22 units per foot, so 330 units; perks change it. A loose physics object
past the activate limit but inside that range becomes the telekinesis target only, and the
activate target is then none. The [distance table](#the-distance) says what each test measures.

The limit of 500 does not lengthen the cast. So it matters only while a telekinesis effect makes
the cast longer than 180 units.

Only physics collision can be hit, so an object without collision is never picked. A trigger volume
can be hit too, when it has a shape and lies on a layer that the pick meets.

## The layers it meets

The cast has its own collision layer (44). Before each pick, the game sets the list of layers that it
meets. The list is fixed in the program, and the collision layer record for layer 44 in `Skyrim.esm`
has no effect here. The line of sight of the fuzzy test uses the same list.

| Meets | Does not meet |
| --- | --- |
| static (1), animated static (2, door leaves), transparent (3), clutter (4), weapon (5), projectile (6), biped (8), trees (9), props (10), terrain (13), trap (14), non-collidable (15), ground (17), portal (18), small debris (19), transparent small animated (28), character controller (30), dead biped (32), biped without controller (33) | unidentified (0), spell (7), water (11), trigger (12), cloud trap (16), large debris (20), acoustic space (21), actor zone (22), projectile zone (23), gas trap (24), shell casing (25), transparent small (26), invisible wall (27), ward (29), stair helper (31), 34 to 47, and every layer from 48 up |

The pick ignores the "no collision" mark on a body: the layer alone decides.

## Clickable volumes

An activator can be only a box or a sphere (`XPRM`). On layer 15 it is a clickable volume, such as
`PlayerBookShelfClickTrigger` or `MannequinActivateTrig`. The game data holds 388 of them, and 387
have a name.

- It wins only through the fuzzy test, because it has no drawn model.
- A box without rotation is a region without a shape, so no cast ever meets it, on any layer.
- Normal triggers are on layer 12 or 22. They play no part, and they block no line of sight.
- The name is tested only on the winner. So a volume without a name on a met layer can take the
  place of a real object. The data holds two: `MQ204HrothgarPushbackTRIG` (layer 3) and
  `DLC1VQ01PuzzleControllerScriptTrigger` (layer 15).
- The box of a `CollisionMarker` is a fixed body, not a volume. Its layer is its `XTRI`, or 3
  without one.

## The two tests

```mermaid
flowchart TD
    A[Sphere cast: every hit, sorted by distance] --> C{Kind of body}
    C -- "clutter, weapon, a static mesh in a MOPP tree, CollisionMarker" --> D[Ray against its collision shape, for up to 10 bodies]
    C -- anything else --> E[Ray against its drawn 3D, for up to 10 references]
    D --> F[Nearest exact hit]
    E --> F
    F --> G{Valid target?}
    A --> H["Fuzzy test: hits not on static, terrain, ground, or portal layers"]
    H --> I[Smallest side distance to the centre line, with a clear line of sight]
    G -- no --> J[Fuzzy winner, if valid]
    G -- yes --> K{Fuzzy winner differs?}
    I --> K
    I --> J
    K -- same object --> L[Keep it, with the shorter distance]
    K -- fuzzy is a carryable item, exact is not --> M[Fuzzy winner]
    K -- otherwise --> N[Exact hit]
```

A hit body maps to its scene node, and the game walks up the node parents to the placed reference
that owns them. So a hit on a moving door leaf targets the door. A hit is skipped when any node on
that path is hidden, or when a perk's "Filter Activation" entry point refuses the object.

The fuzzy test is on by default; a game setting turns it off. Its line-of-sight check runs for at
most 5 candidates. It is how a door behind a wall's edge can still be targeted: the wall is the
nearest exact hit, it is not valid, and the door wins through the fuzzy test when no collision shape
lies on the line to its contact point. The fuzzy test also leaves out the controller body of a
sitting or sleeping actor, and a projectile without a body. The reach limit is applied last, to the
winner only: when the winner is too far, no second object is tried. Carryable items are weapons,
armour, books, notes, scrolls, ingredients, potions, misc items, apparatus, ammunition, keys, soul
gems, and lights marked carryable.

Refused targets: an object with an empty display name, any static or static collection, and a light
that cannot be carried. An actor that sits or sleeps in furniture with marker flag bit 25 is refused
too ([hidden sitters](furniture.md#hidden-sitters)). A moveable static is not refused here. Disabled
and deleted references have no collision, so the cast cannot reach them. Dead actors are valid
targets.

## Which shape the exact test meets

The exact test never takes the hit of the sphere as it is. It sends a thin ray along the view
direction against one of two things:

| Tested by | When |
| --- | --- |
| The collision shape of that body | The body is on the clutter layer (4) or the weapon layer (5); or on the static layer (1) with a MOPP tree (`bhkMoppBvTreeShape`, the search tree around a triangle mesh) as its outermost shape; or its base is `CollisionMarker` (`000021`) |
| The [drawn model](#the-test-against-the-drawn-model) of the whole reference | Every other case, such as a body on the static layer with a convex hull, a box, or a list of shapes |

The record type plays no part, except for `CollisionMarker`.

An object that its own ray misses blocks nothing. The test goes on through every hit of the cast,
and the nearest exact hit wins. It is not skipped when it has no use: a wall that the ray hits
leaves the exact test without a target.

Example: the wall piece `WRShIntStrDoor01` has a doorway. Its collision is one convex hull on the
static layer, which also fills the doorway. Its drawn model has no triangle there. So the ray passes
through the doorway, and the exact test finds the door behind it.

Terrain belongs to no reference and has no exact test `[likely]`.

## The line of sight of the fuzzy test

The line runs from the start point of the cast to the point where the sphere touched the candidate.
It is tested against collision shapes, not against the drawn model, on
[the layers of the cast](#the-layers-it-meets). So terrain, a hull over a doorway, and a clickable
volume all block it. It is clear when it meets nothing, or when its nearest hit is the candidate. In
the example above, the hull blocks the line to the door. The player has to aim at the door itself,
and the 16 units beside the line do not help.

## A shape around the start point

The start point can lie inside a shape, for example when the player stands in a doorway that the
hull of the wall piece fills.

| Shape around the start point | The thin ray and the line of sight | The sphere |
| --- | --- | --- |
| Convex hull | Leave it without a hit | Does not meet it |
| Box | Leave it without a hit | Meets it at the nearest point of its nearest face |
| Sphere | Leave it without a hit | Meets it at the surface point straight out from the centre through the start point |
| Triangle mesh | Hit its triangles from inside | Meets each triangle within 16 units |

Each part of a list of shapes follows its own row `[likely]`. The fuzzy test uses only the contact
point. So a player inside a clickable box can use it while the nearest face is the best candidate.
Hits at the start point come before all others in the list, sorted by their distance.

## The distance

| Winner | Distance, from the start point |
| --- | --- |
| Exact, drawn model | To the triangle that the ray hits, or to the centre of the sphere of a skinned shape |
| Exact, collision shape | To the point where the thin ray hits the shape |
| Fuzzy | To the point where the sphere touched the object |
| The same object in both tests | The shorter of the two |

The cast length does not cut the ray against the drawn model. The reach limit is still tested.

The game stores the position of the target as the start point plus the view direction times this
distance. So for a fuzzy winner it is a point on the centre line, and not the contact point.

## Actors

- The sphere cast meets an actor in two ways: its character controller body (layer
  `L_CHARCONTROLLER`), or one of its ragdoll hit bodies (layer `L_BIPED`).
- The exact test for an actor is a ray against its [drawn model](#the-test-against-the-drawn-model),
  not against a collision shape.
- An actor hit that fails the exact test can still win the fuzzy test: one of its collision bodies
  lies within 16 units of the centre line, and the line of sight is clear.
- So a horse can be picked anywhere on its body: head, rump, or legs. The distance of an exact hit on
  it is the distance to the centre of a sphere, not to its skin.
- A race with flag `0x40000` puts its hit bodies on `L_BIPED_NO_CC` (33). The cast meets that layer
  too, so a living dragon can be picked at its head or a wing. These races are the dragons, the
  wisps, the ice wraiths, the swarms, and the magic anomaly ([race data](../formats/race-data.md)).
- The reach is the same as for any object: 180 units, with the limit of 500 above for an "extra
  large" target race.

## The test against the drawn model

A shape without a skin is tested triangle by triangle, where its node is now. Both sides of a
triangle count, and the texture's transparency does not, so an empty part of a leaf card is a hit. A
sword, a shield, or a quiver on an actor is such a shape when its mesh has no skin. A hit on it is a
hit on the actor.

A skinned shape is tested by a bounding sphere, never by its triangles. This holds for every object,
not only for an actor:

- The sphere is the smallest one around the spheres of all the shape's bones, with the bones where
  they are now. So it follows the present pose.
- The ray must cross the sphere or start inside it, and the centre must not lie behind the start
  point.
- The hit distance is the distance from the start point to the centre of the sphere. So a wall
  nearer than the centre wins, also when a part of the sphere is in front of the wall.

The pick walks the node tree and leaves out, with everything below it:

- a hidden node or shape;
- one whose bounding sphere has a radius of 0;
- one whose sphere centre is farther from the start point than its radius plus the cast length.

All children of a switch node are tested, unless they are hidden.

The whole model of the reference is tested, and not only the node whose body was hit. An object
without triangles has no exact hit here, so it can only win through the fuzzy test.

## When the pick runs

The target is picked again in each player update, every frame, not only after the view moves.
The "Filter Activation" test runs on each hit the pick considers. While a pausing menu is open
the update is skipped, and the old target and prompt stay. The HUD hears only when the target or
the telekinesis target changes.

While the activate control is disabled, as by a script during the opening cart ride, the pick does
not run. Each update clears it: no activate target, no telekinesis target, no position. The same
happens when the camera is not in first or third person. So no prompt shows while activation is
off.
