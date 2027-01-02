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

### The horse of an NPC without a link

An NPC that has no link at all, and whose own model is loaded, looks for a horse it owns. An NPC
whose linked horse fails the test does not look, and stays on foot.

The search takes the first horse in the list of actors at the High
[process level](../ai/ai-process-levels.md), not the nearest one, for which all of these hold:

- it has the keyword `ActorTypeHorse`;
- it has no rider and nobody is getting on it;
- it is in the same space, at most 3000 units away;
- the NPC owns it: the owner of the horse's own reference is the NPC, or a faction in which the NPC
  has the needed rank. A script can set this owner. The owner of the cell does not count, and a
  horse with no owner does not count.

The search gives one horse, and the whole test then runs on it. So a dead horse that comes first
hides a living one behind it. The horse can be the linked horse of somebody else.

## When the model loads

Each time the model of an NPC loads, the present step of its package can put it on the horse at
once, with no clip. The step is a Travel, a Patrol, a Follow, or an Escort. A Wander does not do it.
A Travel that has ended still counts, because the last step of a package stays its present step. An
NPC that is still [linked to its horse](riding.md#a-ride-far-from-the-player) sits without a test.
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
and Middle-high the NPC walks to the horse. A package of the game lies on top of the NPC's own
package meanwhile: walk, mount, end.

1. A seated NPC stands up first.
2. The horse drops its path. The goal is the mount offset of its race, for `HorseRace` 63.479 units
   to the left of where the horse stands now. The goal does not move later.
3. The NPC walks [round the horse's body](#the-walk-round-the-mount), at the preferred speed of its
   own package. Without one it walks. It puts a drawn weapon away on the way, unless its package
   holds the weapon drawn.
4. The NPC has arrived within `fAIMarkerDestinationRadius` (50) of the goal, measured flat. The path
   ends facing north, within `fFurnitureMarkerAngleTolerance` (10 degrees), however the horse
   stands.
5. When the walk fails for the first time, the NPC is put on the goal, from any distance. There is
   no second try. An NPC that is within 50 of the goal at the start does not walk: it is put on the
   goal.
6. The NPC stands exactly on the goal. When its weapon is still out, it puts it away, and waits for
   the end of that clip with no time limit. Then the
   [mount clip](riding.md#mounting-and-dismounting) plays. From its first frame the clip gives the
   NPC its place and direction beside the horse, so an NPC that faced another way turns at once.
7. The package of the game ends, and the horse walks the NPC's own package from its present step.

A Patrol on the navmesh runs the test at the start of each leg. The other steps run it each time
they ask for a new path. A path that is kept, or that the walk itself plans again, does not run it.
No timer runs it, and nothing watches a horse that comes near.

A knockdown or a paralysis takes the NPC off its horse
[at once](riding.md#off-at-once). After the get-up the step asks for a path of its own, and the test
runs.

### The walk round the mount

The path request holds three hard [avoid zones](../ai/path-fitting.md#the-circles) along the mount's
body, so the path goes round its nose or its tail. W and L are the full width and length of the
mount's box times its scale, each at least 32. Every zone has radius W and cost W:

- one at the place of the mount;
- one (L - W) ÷ 2 in front of it, and one as far behind it, along its heading. Without these when L
  is at most W.

All three are at the height of the mount's feet. They are made once. They do not move with the
mount, and a walk that is planned again keeps them. The mount itself is [left out of the actor
checks](../ai/navigation.md#actors-that-a-walk-leaves-out). Its body still stops the NPC until the
clip starts, and it does not step aside. A path that ends more than 50 units from the goal is not
used.

Example: a horse of scale 1 is 63.64 wide and 206.58 long. The zones have a radius of 63.64, and the
outer two are 71.47 from the middle. For a person with a path radius of 22, the circles are 90.64.
The goal is 63.479 to the left, inside the middle circle. That one becomes soft, and the path ends
through the point of the circle straight out from the goal.

### What can happen during the walk

The horse is held only from the start of the clip. Before that it keeps its own package, and walks
on when that package wants a new path. The test does not run again.

| Event | Result |
| --- | --- |
| The horse moves away | The NPC walks to the old goal. The clip then puts it beside the horse, from any distance |
| Somebody else gets on the horse | The NPC walks to the goal. The package of the game ends there with no clip, and the NPC goes on on foot |
| The horse dies, which needs more than those 8 seconds | The NPC walks to the goal and stands there |
| The NPC gets another package | The NPC first gets on, and does the new package from the saddle |
| The NPC starts to fight | The walk ends at once, unless the NPC's package ignores combat |

The two count as [getting on](riding.md#time-limits) for 8 seconds from the start of the walk. In
that time nobody else can take the horse, and [neither of them can die](mount-death.md). The walk
goes on after it.

A horse that is not loaded, or is disabled, is a goal like any other. No clip plays then, and the
NPC counts as its rider. The tie to the saddle waits until the horse's model loads.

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
