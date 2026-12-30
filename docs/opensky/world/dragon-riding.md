---
type: Subsystem
title: Dragon riding
description: How OpenSky carries out the orders of a ridden dragon and limits Switch Target.
tags: [engine, actors, riding]
---

# Dragon riding

The game's rules are on [the Skyrim page](../../skyrim/world/dragon-riding.md).

The orders of the rider are one pure value: the travel point, the order that waits for it, and the
flight mark. The mount coordinator steps it before the dragon flies, and turns an order that is
carried out into a landing or a flight. The loading factor reads the queue of the cell
streamer.

OpenSky does not run the three riding packages of `DLC2TameDragon`. It picks the course by the same
conditions, and a change of course plans a new path. The orbit marker is a point of the ride and not
the placed reference. It starts where the player gets on.

`openskycli game state mount` shows the waiting order, the flight mark, the travel point, and the
orbit marker.

The orders, a lock with no candidate, and an accepted or rejected target make the dragon say its
line through the dialogue system. The player's [place to get off](riding.md#getting-off) is tested
beside the dragon in the air when the land order is carried out, and the dismount starts when the
dragon lands.

Switch Target steps through the living actors within 60° of the view.
