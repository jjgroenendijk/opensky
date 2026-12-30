---
type: Subsystem
title: Riding
description: Values OpenSky chose for riding without a source, and how it holds the mount while ridden.
tags: [engine, player, animation]
---

# Riding

The game's riding rules are on [the Skyrim page](../../skyrim/world/riding.md).

## Steering

The mount runs through a second locomotion bridge.

[INFO] The drain rule for a horse and the meter swap are OpenSky's reading; no source states
them.

The mount is taken from its AI packages and its graph runner while ridden, and given back on
the dismount. A mount that dies or unloads drops the rider at once.

## Getting off

The game's rules are in [the player gets
off](../../skyrim/world/riding.md#the-test-before-the-player-gets-off). OpenSky does it in these
steps:

1. `MountCoordinator` turns the race's offsets into the place, and `DismountRoom` tests it with the
   player's capsule. The land has no collision shape, so its slope under the feet stands in for it.
2. A blocked place returns `refuseDismount`, which plays the failed sound of the use key.
3. A drawn weapon goes away first, for at most 3 seconds. Then the clip starts on both graphs.
4. The clip moves the player, as it does an
   [NPC](vehicles.md#an-npc-gets-off-a-horse). The third-person view stays on the saddle.
5. At the exit event the player is put where its `NPC COM [COM ]` bone is. When the land is higher
   there than the player's root, the player is put on the land.

Getting on uses the same step 4, until the player sits in the saddle.

A living player or NPC whose mount dies is taken off and falls as a ragdoll with no push.

## Travel

The game's rules are on [travel on a mount](../../skyrim/world/mount-travel.md). `MountTravelRule`
decides which horse goes where. The cell of the mount can unload before the arrival cell is there,
so the ride pauses:

1. `MountWorldAdapter` keeps the ride as a `SavedRide` and takes the player off without a clip.
2. The mount moves to the arrival point, and then the player moves.
3. The player is put back in the saddle once the mount stands in the arrival cell. The ride of a
   loaded save waits in the same way.

A save during the pause names the ride, so loading it puts the player back on the mount.

## The view of a rider

`RideView` holds the mount's own zoom and the blend back to the view from before the ride. The
picture of the blend is drawn from a copy. The player's own camera waits behind it, so the rules
that read the camera never see a place between the two views. A save is refused until the blend
ends.

## Values OpenSky chose

- [INFO] The camera eye sits the player's standing eye height above the saddle.
- [INFO] A dragon rider locks the nearest actor within 7500 units
  ([combat assist](../../skyrim/combat/assist.md#flying-mount-lock)); Switch Target looks 60 degrees
  off the view centre. A driven actor slower than 0.5 units per second
  stands. For a race without mount data, the place that must be free is 50 units left of the
  mount and 65 above its feet. All are OpenSky's values.
- [INFO] A wall that the player's body touches in the saddle refuses the dismount only when the way
  to the place goes into it. What the game does with a body that starts in a wall is not known.

The game's value for the mount's body and the camera is in [the Skyrim
page](../../skyrim/world/riding.md).
