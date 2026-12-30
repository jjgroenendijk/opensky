---
type: Game Behaviour
title: Travel on a mount
description: What happens to a horse, a ridden dragon, and the player's last ridden horse at a map fast travel, a load door, and a move by a script or the console.
tags: [game, actors, riding, travel]
---

# Travel on a mount

This page belongs to [riding](riding.md) and [dragon riding](dragon-riding.md). The rules of the trip
itself are on [the world map](../ui/world-map.md#fast-travel).

## Fast travel on a horse

The horse comes along and the ride goes on when the trip stays in the *same space*. That is so in one
of these cases:

- The player's last ridden horse is in the destination's worldspace.
- There is no such horse, or it is in an interior, and the player travels inside one worldspace.

The steps, in order:

1. The travel time passes.
2. The last ridden horse is forgotten when it is dead or the player may not use it.
3. In the same space the ridden horse leaves its cell, and the rider stays on it. Otherwise the rider
   is taken off at once, with no clip.
4. The player moves to the arrival point and takes its heading. The cells there load.
5. The last ridden horse moves when it is not the ridden one
   ([below](#the-last-ridden-horse)).
6. The ridden horse moves to the same point, height, and heading.

When it is not the same space, the last ridden horse goes to the horse marker of the destination.
Without a last ridden horse, the ridden one goes there. Without a marker it stays behind.

A destination that is not loaded, the crosshair, and a theft change nothing for the ridden horse.
Because the last ridden horse decides, a player on a stolen horse is taken off when their own horse
is in another worldspace, also on a trip inside one worldspace.

## Fast travel on a dragon

A dragon in the air arrives 1,000 units above the arrival point and cruises.

- It keeps its own heading.
- Its combat ends, and it picks its packages again.
- The orbit marker moves to the arrival point before the player does.
- An order that waits is kept. The travel point jumps onto the player, so the order is carried out at
  the next update. A landing then tests the place at the destination.
- `IsFlyingMountFastTravelling` (733) does not change.

The map refuses the trip on a dragon that stands, is perched, or is injured. `Game.FastTravel` has no
such test. It puts the dragon at the marker as it does a horse, without the 1,000 units.

## The last ridden horse

The last ridden horse of a player on foot comes along too. It must be alive, and the player must be
allowed to use it by the normal owner test. The player must start and arrive outdoors. The distance
to the horse does not matter.

| Destination | Where the horse goes |
| --- | --- |
| The location of the arrival point has a horse marker (`LCTN` `NAM0`) | To the marker, with its heading. This works from another worldspace too |
| No marker, same space | 128 units to the right of the arrival point, at the same height and heading |
| No marker, another worldspace | It stays behind |

The parent locations are not searched for a marker. 13 vanilla locations have one: Whiterun,
Solitude, Windhelm, Riften, Markarth, Falkreath, Riverwood, Rorikstead, Dragon Bridge, the College of
Winterhold, Fallowstone Cave, Hag's End, and the vampire castle of Dawnguard.

An automatic door also sends the last ridden horse to the horse marker of the location the player
leaves. Any other door does not. An arrest that moves the player takes the rider off at once and does
the same for the place the player leaves.

## Doors

A load door is refused while the player rides, whether it leads outdoors or indoors. Nobody gets off
or moves. The fail sound plays and no message shows, and the door has no prompt while the player
rides. An [automatic door](doors.md#automatic-doors) is refused with its message. A load door refuses
an NPC on a mount too.

## Scripts and the console

`MoveTo`, `SetPosition`, and the console's `coc` move a riding player alone. There is no dismount
first, and the mount is not moved.

- [likely] When the mount is still loaded, the tie to the saddle puts the player back on it at the
  next update.
- When the mount is no longer loaded, the tie ends. [unknown] When and where the player gets off then.
