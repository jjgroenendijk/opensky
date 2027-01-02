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

`TetherToHorse` moves a standing horse as the Skyrim page says, and links the cart to it. From then
on OpenSky simulates the bodies of the game's tow rig ([cart tow rig](cart-tow-rig.md)). The
vehicle pass steps them, with the horse's `HorseSpine2` bone of this frame, and the cart takes the
pose of its carriage body. So nothing places the cart by a ground query: its wheels stand on the
terrain and the static collision, and they meet walls, gates, and the carts of other links.

A cart stays where it stands until its model has loaded. So does a model that is no cart, one
without a front bar on a turntable hinge. A cart with no horse is part of the cell's static
collision.

## Wheels

A towed cart whose mesh has wheel nodes draws each moving part where its body is. The cell build
gives such a cart its own copy of the mesh, with the shapes of each wheel and of the `FrontBar`
bound to their node, the way an animated object is drawn ([object
animation](../animation/object-animation.md)). Each frame a part moves from its place in the model
to the place of its body, in the cart's own frame.

## Collision

The cell build takes the collision of every vehicle follower out of the static set. Each collision
query gets the shapes of a simulated cart where its bodies are. A follower without bodies has its
shapes at its live pose, moved from the pose the build placed them at.

A horse is not blocked by the cart it pulls, and a rider by the cart it sits on. Every rider, and
every actor linked by any chain of links to a towed cart, walks with a collision query that leaves
out the moving collision of the towed carts in its own group. Another group's cart still blocks it,
so at Helgen the second cart's horse stops behind the first cart, where both horses' patrols lead:
marker `000BB976` from stage 20, and `000BB97B` from stage 22 ([opening cart
ride](../../skyrim/world/opening-cart-ride.md#the-routes)). A static-pathing patrol has full
collision, so it meets the carts that are not its own. A rider moves with its seat, so it cannot
drift into a cart. A mounted escort's horse is neither, so a cart blocks it, with the front and back
of its long body ([character shapes](../physics/character-shapes.md)). The cart's own bodies
leave it out too. A seated player does not walk, so the cart cannot push the player out of the
seat.

A cart that rolls into a standing actor shoves it ahead ([contact with other moving
bodies](../../skyrim/physics/character-contacts.md#contact-with-other-moving-bodies)). A standing
actor does no collision work of its own, so each frame the streamer tests the actors near a moving
cart, and starts a slide for one that overlaps it. The slide moves the actor out by the nearest
side.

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
   where the horse stood when the clip began. The rider keeps its last place while its graph plays
   no paired clip.
4. On `HorseExitOut` the link ends and the rider falls, as after a cart.

When the graph cannot run or refuses the clip, the rider is off at once. The packages of the rider
and the horse ask each frame how far the ride is, so a dismount that a script starts holds their
walks too.

## Saving

A save keeps each rider with what it rides in the `RIDE` chunk
([save chunks](../formats/save-player-chunks.md#ride-rides)). The world state component
`vehicleLink` of a towed cart is not written. After a load a script's vehicle is linked at once. An
NPC takes its saddle when the NPC is loaded. The player takes it when the mount's model and both
behaviour graphs can.

When a follower leaves its carrier, its last pose is kept as a transform override. The follower also
stands there: the walk it made before it got on no longer counts as where it is.

A passenger that a script tied to a vehicle and that is knocked down stops sitting, but its link
stays until `SetVehicle(None)` or the end of the exit clip.

## Commands

- `openskycli pex` reads the scripts that call `SetVehicle`.
