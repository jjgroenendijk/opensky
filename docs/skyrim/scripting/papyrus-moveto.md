---
type: Game Behaviour
title: MoveTo
description: Where ObjectReference.MoveTo puts the player, another actor, or an object, when the move happens, and what the player sees.
tags: [engine, papyrus, actors, cells]
---

# MoveTo

`ObjectReference.MoveTo(akTarget, afXOffset, afYOffset, afZOffset, abMatchRotation)` puts a
reference at another one. A target of `None` gives an error and moves nothing. The call waits in a
queue, and a save keeps the queue.

## The player

**Place.**

- The offsets are added along the world axes. The rotation of the target does not turn them.
- With `abMatchRotation` true the player takes the heading of the target. With false the player
  keeps the present heading. In both cases the stored X and Y angles become 0, so the look is level.
- When the target is an item in a container, the destination is the container.
- Outdoors, a place below the ground is raised to 32 units above the terrain. Then the player is set
  down on the floor.
- The rules are the same in one cell, in another cell, and for a cell that is not loaded. The game
  loads the place in the same step.

**Time.** When the queued call runs, it only stores the wanted move and returns. The real move is
the first thing in the next frame. Until then a script still reads the old position.

**What the player sees.**

- There is no fade.
- There is a loading screen, except when the target is in the same interior, or in the same
  worldspace and at most 4,096 units away horizontally.
- The player leaves a horse or furniture at once. The horse does not come along.
- The call moves no followers.

A dead player is not moved, and the call gives an error.

**Furniture as the target.** After the placement the player is put into the furniture at once, with
no walk-in, also after a short move in the same place. The target's base must be a `FURN` (beds are
included). The target must be enabled and not deleted, its 3D must be ready, and it must have a free
place. With no free place the player stands at the target's position. The furniture is not
activated. Whether the sleep menu opens for a bed is not known.

## Other actors

- The offsets and the heading follow the same rules as for the player. X becomes 0, and [Y
  stays](../actors/actor-tilt.md#the-stored-angles-of-an-actor).
- The actor moves when the queued call runs, not in the next frame.
- It leaves furniture first, and it is never put into furniture at the target.
- In an attached cell the actor stands there with its 3D. Else it loses its 3D and is stored there.
- Its AI starts again. The game does not set it down on the floor.
- The scripts can get [`OnLocationChange`](papyrus-world.md#change-of-location), in one case twice.

## Objects

- With `abMatchRotation` true an object takes all three angles of the target. With false it keeps
  its own.
- An enabled object is disabled before the move and enabled after it.
- A running [TranslateTo move](papyrus-translation.md#what-other-calls-do-to-a-running-move) is most
  likely not cancelled.
- An item reference in a container is taken out of it.
- Trees, plants, furniture, and similar fixed things from a plugin give an error and do not move.
  References made in play can always move. Explosions can never move.
