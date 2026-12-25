---
type: Subsystem
title: Dragon riding
description: How OpenSky flies a ridden dragon to a map marker, speaks its order lines, limits
  Switch Target, and checks the spells a dragon rider may cast.
tags: [engine, actors, riding]
---

# Dragon riding

The game's rules are on [the Skyrim page](../../skyrim/world/dragon-riding.md).

A world-map fast travel while the ridden dragon flies starts a trip instead of the teleport. The
trip keeps one point that the dragon's flight circles. It waits at the marker `00039102`, then
moves toward the destination at the game's rate. Its loading factor counts the references the
cell streamer still has queued. In the recovery step the point snaps back to the player.
`openskycli game state mount` shows the trip's stage and point.

The land order, calling it off, a lock with no candidate, an accepted or rejected target, and the
arrival make the dragon say its line through the dialogue system. Calling a landing off starts
the 3 s land timer. The order tests the player's [place to get off](riding.md#getting-off) beside
the dragon in the air, and the dismount starts when the dragon lands.

Switch Target steps through
