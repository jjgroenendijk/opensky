---
type: Game Behaviour
title: NPC riding
description: When an NPC gets on its horse for a package, the test it has to pass, the walk to the horse, and what a static patrol does.
---

# NPC riding

The packages Travel, Patrol, Follow, Escort, and Wander have an input "Ride Horse if possible?". It
is only a wish. When the test below fails, the package goes on on foot, with no message and no
event.

An NPC gets on in two ways: straight into the saddle when its model loads, or by a walk to the horse
when a step wants a path. Both use the same test.

## The test

All of these must hold:

1. The NPC does not ride already, does not get on or off, and is not disabled or deleted.
2. There is a horse. It is the `XHOR` link of the NPC's placed record
   ([placed references](../formats/placed-references.md)). `SetVehicle` with an actor replaces it,
   and `SetVehicle(None)` does not clear it.
3. The horse has a [mount keyword](riding.md#who-can-be-mounted), is alive, does not fly, and has no
   rider. No script is about to move it.
4. Both are in the same space. When one is in an interior, both must be in the same interior cell.
   Outdoors both must be in the same worldspace. A child worldspace that uses the land of its parent
   counts as the parent.
5. The straight distance is at most 3000 units, height included. The number is built in.
6. A mount without `ActorTypeHorse` also needs the perk entry point Allow Mount Actor (91).

The test does not ask whether the horse is disabled, is loaded, fights, or belongs to somebody else,
or whether a path leads to it.

An NPC with no usable link takes the first other horse at the High
[process level](../ai/ai-process-levels.md) that passes the test and that the NPC owns. A faction
that owns the horse counts when the NPC has the rank for it. A horse with no owner does not count.

## When the model loads

Each time the model of an NPC loads, the present step of its package can put it on the horse at
once, with no clip. The step is a Travel, a Patrol, a Follow, or an Escort. A Wander does not do it.
The NPC must be at the High or Middle-high level. The tie to the saddle waits until both models are
loaded.

This does not happen when:

- the NPC is dead, a ragdoll, knocked down, or in combat that its package does not ignore;
- the NPC is in the player's own cell and no loading screen is up;
- the NPC itself has just walked into this space, such as through a load door. This skips one load;
- a save is being loaded ([saving and loading](riding.md#saving-and-loading)).

When the player goes through a load door into an interior, it happens once the player has arrived.

## When a step wants a path

Below the Middle-high level the NPC is on the horse at once, and the horse walks the path. At High
and Middle-high the NPC walks to the horse:

1. A seated NPC stands up first.
2. The horse stops. The goal is the mount offset of its race, for `HorseRace` 63.479 units to the
   left of the horse. The two count as getting on for at most 8 seconds from here.
3. A package of the game lies on top of the NPC's own package: walk, mount, end. The walk goes round
   the horse's body.
4. The NPC has arrived within `fAIMarkerDestinationRadius` (50) of the goal, measured flat. The path
   ends facing the clip's way, within `fFurnitureMarkerAngleTolerance` (10 degrees).
5. When the walk fails, the NPC is put on the goal, from any distance.
6. A drawn weapon is put away. The NPC stands exactly on the goal, and the
   [mount clip](riding.md#mounting-and-dismounting) plays.
7. The package of the game ends, and the horse walks the NPC's own package from its present step.

A Patrol on the navmesh runs the test at the start of each leg. The other steps run it each time
they ask for a new path. No timer runs it, and nothing watches a horse that comes near.

## Static patrols

A patrol with static pathing never reads the input while it walks. An NPC on foot walks the curve on
foot, however near its horse stands. A rider stays on, also when the input is false, and the horse
walks the curve. Only the load of the model can put the NPC on the horse.

The first marker must be in the NPC's own space. Otherwise the NPC stands still, and the patrol does
not end.

Example: Hadvar rode to Helgen and then walked into the keep. There a scene ends, and the static
patrol `MQ101HadvarPatrol4` is the only package left. It has the input on, but the horse and the
first marker are in Tamriel. Hadvar stands still in the keep, on foot. Outside again, Hadvar walks
the curve on foot.
