---
type: Subsystem
title: Footstep sounds
description: How OpenSky plays the player's footsteps from the behavior graph's own foot events.
tags: [engine, audio, footsteps, behavior-graph, walk-mode]
---

# Footstep sounds

The game's rules for footsteps are on [the Skyrim page](../../skyrim/audio/footstep-sounds.md).
The player's footsteps have no step timer.

## The route

Once per frame:

1. As each fixed step runs, the fired events of the third-person graph are queued. Only that graph
   feeds the queue. Both graphs run the same clips and fire the same events, so reading both would
   play every step twice.
2. The audio update reads the queue and passes the names to the footstep player, with the gait of
   the footstep list and the capsule's feet position. The queue is read even outside walk mode and
   with no player attached, so an unread queue cannot flush all at once when audio is turned on. The
   whole update is skipped while the world is paused, and a paused frame fires nothing, so the two
   agree.
3. Each name is offered to that gait's list in each footstep set, and whatever resolves plays. The
   graph fires many other names, from combat and magic. Those cost one string compare and are
   dropped.

## Which sound

The ground material under the capsule is passed along too, to the impact table.

The footstep sets come from every part of the built third-person body. A worn part has already
removed the skin part it covers there, so boots end the barefoot set with no extra check.

The speed in the gait rule is the speed the walk rule planned for the last fixed step. An NPC sends
the gait of its footstep list with its walk each frame.
