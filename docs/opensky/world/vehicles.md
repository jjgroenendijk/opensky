---
type: Subsystem
title: Vehicles
description: How OpenSky links a reference to another - a cart towed by a horse, a rider on a cart or on a horse - and how the rest of the engine sees the rider.
tags: [engine, papyrus, actors]
---

# Vehicles

The game's rules are on [the Skyrim page](../../skyrim/world/vehicles.md). A vehicle is a reference
that carries another reference.

Each frame, after the idles and the packages, the vehicle pass computes every follower's pose from
its carrier's live pose. A chain works through the same pass: a rider follows the cart, and the
cart follows the horse. A link that would make a loop is refused. A chain deeper than 8 links gives
no pose, because only a loop in plugin or script data can make one.

## Towing

OpenSky does not build the six bodies of the game's tow rig. It moves
the cart as a trailer on a tow line that has play, and wheels that have friction:

- `TetherToHorse` moves a standing horse as the Skyrim page says.
- The link keeps the horizontal distance from the cart's origin to the horse's origin.
- Each frame the cart moves along the line from where it was toward the horse. So the cart trails
  the horse's path and cuts corners, and a horse that turns on the spot does not swing the cart
  sideways.
- The cart has its own speed along that line. The shaft tip may move at most 8 units either way
  from the link's distance. Inside that play the line is slack, and at its end the horse drags or
  stops the cart. So a cart stays where it is until a starting horse has gone 8 units, and then
  follows 8 units further back. Wheel friction slows a free cart by half of gravity, and holds a
  standing cart on a slope of up to about 27 degrees. A horse that slows down as a horse does
  keeps the line stretched, so the cart stops with it and does not roll on
  ([what the game shows](../../skyrim/world/cart-tow-rig.md#the-lag-in-the-game)).
- The front axle, where the cart's origin is, always points at the horse, because the hitch
  cannot move across its line ([what the code
  adds](../../skyrim/world/cart-tow-rig.md#what-the-code-adds)). The body trails it: the rear
  axle follows the front one along the line between them, as a towed trailer does. So in a curve
  the front axle swivels against the body, by at most 40 degrees, the limit of the game's
  turntable hinge.
- Before the wheels are known, or for a cart with one axle, the cart's +Y axis, the way its
  shafts point, turns to face the horse. Plugins do not place every cart on its horse's line.
  `MQ101Cart1Ref` and `MQ101Cart1HorseREF` share the yaw 6.062, but the horse stands about
  36 units left of the cart's axis. The hitch moves the horse onto that axis.
- The cart rests on the ground under its wheels. A wheel is a mesh node whose name starts with
  `Wheel`. In `meshes\furniture\prisonercarriage\prisonercarriage01.nif` (read on the install)
  `WheelFrontLeft` and `WheelFrontRight` sit at y 0, under the `FrontBar` node, and
  `WheelBackLeft` and `WheelBackRight` sit at y -215. So the cart's origin is on the front
  axle. The model's bounds start at z 0, so each wheel touches the ground below its centre at
  z 0.
- Each frame the ground under every wheel is sampled. A plane is fitted to those points by least
  squares, then raised until no wheel is below the ground. The cart's origin goes onto that
  plane, and its up axis turns to the plane's normal. So it pitches on a slope or a change of
  slope, and rolls on a side slope. On twisted ground one wheel can lift a little, as it would
  for a real four-wheel cart.
- Until the model has loaded, or for a model with fewer than three wheels, the origin rests on
  the ground below it and the cart tilts with the slope between itself and the horse.
- The ground is the highest of the terrain and the static collision below a point 128 units
  above the cart or the horse, so a bridge or a paved road counts and a roof above does not.
  The carts and horses in a link are not ground. Without ground the cart keeps its height
  relative to the horse.

[WARNING] The wheel friction has no source.

## Wheels

OpenSky places the cart by its own ground queries and turns the wheels by distance, as below.

A towed cart whose mesh has wheel nodes turns its wheels as it rolls. The cell build gives such a
cart its own copy of the mesh, with each wheel's shapes bound to its node, the way an animated
object is drawn ([object animation](../animation/object-animation.md)). Each wheel turns about the
model's X axis by the distance it rolled forward, divided by its radius. As in the game, the radius
is that of the wheel's collision hull: the mean distance of the hull's points from the hinge axis,
with the 3.5-unit convex shell ([the cart's
bodies](../../skyrim/world/cart-tow-rig.md#the-carts-bodies)). For the prisoner carriage this is
about 55.4 at the back and 47.0 at the front, so a back wheel turns once per about 348 units rolled
and a front wheel once per about 295. A wheel without collision uses the height of its node's
centre.

Each axle counts how far it rolled and how far it turned. A wheel rolls its axle's distance, plus
its side offset times the turn, so the outer wheel of a curve rolls further than the inner one.

The `FrontBar` node, with the front wheels and the shafts below it, swivels about its own origin
by the angle between the front axle and the body.

## Collision

A towed cart's collision moves with the cart. The prisoner carriage's collision has several rigid
bodies joined by hinge constraints, so OpenSky's dynamic world does not simulate it. Instead the
cell build takes the collision of every vehicle follower out of the static set. Each collision query
places those shapes at the follower's live pose, moved from the pose the build placed them at.

A horse is not blocked by the cart it pulls, and a rider by the cart it sits on. Every rider, and
every actor linked by any chain of links to a towed cart, walks with a collision query that leaves
out the moving collision of the towed carts in its own group. Another group's cart still blocks it,
so at Helgen the second cart's horse stops behind the first cart, where both horses' patrols lead:
marker `000BB976` from stage 20, and `000BB97B` from stage 22 ([opening cart
ride](../../skyrim/world/opening-cart-ride.md#the-routes)). A static-pathing patrol has full
collision, so it meets the carts that are not its own. A rider moves with its seat, so it cannot
drift into a cart. A mounted escort's horse is neither, so a cart blocks it, with the front and back
of its long body ([character shapes](../physics/character-shapes.md)). The cart's own ground search
also leaves it out. A seated player does not walk, so the cart cannot push the player out of the
seat.

A cart that rolls into a standing actor shoves it ahead ([contact with other moving
bodies](../../skyrim/physics/character-contacts.md#contact-with-other-moving-bodies)). A standing
actor does no collision work of its own, so each frame the streamer tests the actors near a moving
cart, and starts a slide for one that overlaps it. The slide moves the actor out by the nearest side.

When a follower leaves its carrier, it rests at its last pose. Until its cell is rebuilt, its
collision stays at that pose; after the rebuild it is static again.

## Riders

Until the horse's skeleton loads, the rider sits on the horse's root.

A rider whose body
loads after it was put on the horse still needs its riding clip, so OpenSky plays it again when
the body arrives.

The player mounts and steers a horse through the mount coordinator ([riding](riding.md)).

## Where the rest of the engine sees a rider

A rider's vehicle pose is its live pose. Every system that asks where an actor is reads it: the
dialogue camera and the speaker's position, the AI packages, combat, perception, and magic. So a
rider talks from its seat, not from where it was placed.

## Drawing

A follower that is not the player is drawn with a delta matrix: its live pose times the inverse of
the placement the cell build drew. The renderer computes it, because only the built scene knows that
placement. The world state is not enough: a walk or a cell crossing writes a new pose there before
the cell is rebuilt with it. The renderer applies the delta on top of the other instance deltas, and
a vehicle delta wins. The cell build marks every follower as simulated, so its draw instance keeps
its FormID.

The player is not drawn this way. The player's feet are placed at the live pose each frame.

A rider gets no culling rule of its own: its skinned bounds follow the posed bones, so the seated
body stays inside them ([actor culling](../../skyrim/rendering/actor-culling.md#vehicle-riders)).

A follower is drawn by one cell. When its pose enters another loaded cell, it moves into that cell
and the old cell is rebuilt without it, so it does not vanish when the old cell unloads. For the
frames until the rebuild lands, the old cell still draws it, from its old placement.

Only a cell build that knows the tow link draws a towed cart at its live pose. A script tether,
such as the one in the opening ride, so makes its cell's rebuild urgent: it goes before the first
loads of the cells around it. Without that, the rebuild waited behind every first load, and on a
slow machine the riders sat on no cart for up to a minute.

## Leaving a vehicle

OpenSky takes any actor off its vehicle on that event.

From `ExitCartBegin` OpenSky holds the rider at the seat pose it had then, with the seat's
heading only, and moves its root by the motion table's offset and turn at the clip's current
time, in that pose's frame, with its height. [WARNING] No ground test runs during the clip. The
cart is stopped by then, so the start pose does not move.

At `ExitCartEnd` the rider keeps the pose its clip reached. From the next frame it falls: an NPC
through the same movement that carries a knocked-back actor, and the player through the walk
controller. The player's view then faces the way the clip turned the body.

A rider whose exit idle plays without a live graph leaves at the same time. OpenSky reads from
the graph which of the clip's triggers leave the state: an event that a transition of the exit
state, or of a state that holds it, fires on, or a global wildcard in any of the actor's
behaviour files. The idle ends at the first such trigger, and `ExitCartEnd` goes out then. For
seat B that is 9.0 s into the 11.0 s clip.

An exit idle with no motion-table
travel is OpenSky's fallback case. Then the rider stands where the clip left its `NPC COM [COM ]`
bone, read on the last frame before the event, at the ground height there, and turns the way that
bone faces, compared with the bind pose, where the body faces +Y.

The player stands at that point too. Its body bone comes from the exit idle's clip, because the
player's body has no clip playback of its own.

### An NPC gets off a horse

A seated rider runs no behaviour graph: it plays the rider clip of the horse's gait. The dismount
clip needs the graph, so getting off takes these steps:

1. The horse stops, and the rider's graph starts. It is stepped at any distance from the player,
   because only the clip's exit event ends the ride.
2. `HorseEnterInstant` puts the graph in `HorseRider_State`, from which it takes `HorseExit`, or
   `HorseExitSwim` when the horse swims.
3. The clip takes the rider's place over from the saddle, and the
   [pair](../animation/paired-animations.md) starts, in one frame. This runs after the idles and
   before the graphs, so no frame draws the seated pose in the wrong place. The place counts from
   where the horse stood when the clip began. The rider keeps its last place while its graph plays no
   paired clip.
4. On `HorseExitOut` the link ends and the rider falls, as after a cart.

When the graph cannot run or refuses the clip, the rider is off at once. The packages of the rider
and the horse ask each frame how far the ride is, so a dismount that a script starts holds their
walks too.

## Saving

A save keeps each rider with what it rides in the `RIDE` chunk
([save chunks](../formats/save-player-chunks.md#ride-rides)). The world state component `vehicleLink`
of a towed cart is not written. After a load a script's vehicle is linked at once. An NPC takes its
saddle when the NPC is loaded. The player takes it when the mount's model and both behaviour graphs
can.

When a follower leaves its carrier, its last pose is kept as a transform override. The follower also
stands there: the walk it made before it got on no longer counts as where it is.

A passenger that a script tied to a vehicle and that is knocked down stops sitting, but its link
stays until `SetVehicle(None)` or the end of the exit clip.

## Commands

- `openskycli pex` reads the scripts that call `SetVehicle`.
