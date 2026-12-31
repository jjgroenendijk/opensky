---
type: Subsystem
title: Furniture
description: How OpenSky seats the player and package actors in chairs and beds - which seat an actor takes,
  arriving, standing up, and the furniture natives.
tags: [engine, furniture, packages, papyrus]
---

# Furniture

The game's rules are on [the Skyrim page](../../skyrim/world/furniture.md). One ledger of seats
serves the player and package actors, so two actors never share a seat.

## Which seat an actor takes

The ledger picks a free seat by these rules, in order:

- A switched-off seat, a seat held by another actor, and a keyed seat the actor lacks the
  keyword for are never taken.
- A keyed seat the actor has the keyword for comes first.
- A seat of the wanted animation type comes next: sleep for a Sleep package, sit for a Sit
  package. The player and `debug sit` want no type.
- Among equal seats, the one nearest the actor wins.

Example: on `ExecutionerChoppingBlock`, the prisoner gets the marker with no keyword.
The keyword rule is OpenSky's reading of the record.

A package reserves its seat when its procedure starts, before the actor walks there. Leaving
the package frees the seat, even when the actor never sat down.

## Arriving at the seat

OpenSky builds the furniture part of this:

- A walk to a seat that gives up inside the furniture radius counts as arrived. The radius is
  the larger of the furniture radius and the radius the package asks for. A walk that reaches
  the end of its path arrives as before.
- The walk leads to the [entry point](../../skyrim/world/furniture.md#the-entry-point), which
  `PackageMovement` asks for each time it makes the path. The step waits while the motion of an
  entry clip loads.
- At the entry point, the actor turns to the heading its entry clip starts with. The clip starts
  when the turn left is inside the furniture angle.
- The player and a flying dragon do not turn first.
- An NPC's behaviour graph hears that the walk stopped before the entry idle reaches it. An
  entry raised while the graph still walks waits for the update after `moveStop`, because the
  walk states do not take it.

`openskycli gmst` prints the two settings.

## Sitting down and standing up

The seated pose is the root below the seat's point, at the furniture's own height, facing the
marker heading plus the reference's own z rotation. The marker itself sits on the seat, but the
furniture clips put the root on the floor. During the entry clip, `FurnitureCoordinator` places the
actor with the same clip motion a path animation uses, and corrects it onto the seated pose. The
player starts on the entry point and an NPC where it stands.

Dropping the marker's own z offset is OpenSky's reading of the clip data; no source states the rule.
`openskycli nif <mesh>` prints a mesh's markers.

The entry side and the entry idle are planned when the walk's path is made
(`IdleCoordinator.planFurniture`): of the allowed sides whose `ActionActivate` idle passes, the one
with the nearest entry point. An actor with no plan, such as the player, gets both when it sits
down. The idle runtime then plays the entry idle
([idles](../animation/idle-runtime.md)), and the actor's scripts get `OnSit`. An NPC also
activates the seat, so the seat's scripts get `OnActivate`. The player's own activation already
sends that event. When a package seats the AI-driven player, as in the
opening's walk to the chopping block, the package sends it instead. The block's script waits
for that event before the scene goes on.

In first person the eye is the first-person pose's `Camera1st`, on the seat's root, as on a [cart
seat](vehicles.md) ([first person](../camera/first-person.md#anchoring-the-rig)). The seat holds the
player while no clip plays, because a walking step there would drop the player and the graph would
leave the seat state. On sitting down, the first-person view turns the way the seat faces.

An exit clip without motion data leaves the actor
`FurnitureSeat.standDistance` (48 units) out on the entry side, or on the root for the up
side.

A sit package that starts while the actor already sits in furniture the package accepts ends
that step at once. The actor stays seated, with no stand-up, no new entry idle, and no event.
This holds on every package check, for a package from a scene action or an alias alike.
Furniture the new package does not accept makes the actor get up through its exit idle first,
then walk to the new seat. An actor that cannot play the exit, such as one with no 3D, goes
straight to the exit point. Nothing sends a seat idle again while the actor stays seated: when
an idle a script played ends, the behaviour graph goes back to the seat loop.

OpenSky tells a script idle apart from the seat's own clip. It moves a seated actor by the root
motion of the script idle, keeps it seated, and stands it where that idle left it.

OpenSky reads both response files and acts on their furniture lines. An entry whose graph sends no
sit event reads sit state 3 when its entry clip is over. While an actor sits or rides, the player's
controller pushes no loose object and is carried by none, and `state furniture` reports the layer,
the group, and the two switches. OpenSky reads the controller's flag as "collides with nothing", and
gives a seated actor the group of its furniture, else of its vehicle. OpenSky starts an entry at sit
state 2, so every change away from state 0 turns the seated collision on.

OpenSky keeps the seat of a package that ends while its actor sits. When the next package starts,
a sit or activate step that reserves that same seat skips its walk, and the actor stays seated.
Any other next package gets the actor up through its exit idle first. With no next package, the
actor gets up on the next package pass. [WARNING] Only a procedure that runs when the package
starts can keep the seat; a seat step later in the tree gets the actor up first.

A teleport or a cell change that takes the seated or rising player more than 256 units from
the seat, or unloads the furniture, also ends the seat, without an exit idle.

The launcher's "Sit in furniture" switch turns the feature off. Then a chair does nothing, and
a Sit or Sleep package actor stands at its seat.

A mesh's `FNPR` marker list is not read: OpenSky reads the mesh.

`SetSittingRotation` does nothing in third person, as on the wiki page.

## Checking it in the game

`openskycli game debug sit [<ref>] [--furniture <ref>]` seats the player or an NPC in the
given furniture, or in the nearest loaded one with a free seat. `debug stand [<ref>]` gets it
up. `state furniture [<ref>]` reads an actor's sit state, seat, entry side, and position, or
a piece of furniture's markers with their point, root, and holder.
