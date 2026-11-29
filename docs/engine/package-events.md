---
type: Subsystem
title: Package events
description: When a package begins, ends, and changes, and what each event does to its actor.
tags: [engine, ai, packages, papyrus]
---

# Package events

A package is picked as [package schedules](package-schedules.md) describes.

A package has three events:

- **Begin.** The package becomes the running package after a pick chose it. A package that a
  scene action gives the actor begins the same way.
- **End.** The package's procedure completes.
- **Change.** A different package is about to replace the package before it completed, or a
  reset or a new pick changes it.

Each event does up to four things, and the first three come from the `PACK` record
([events](../formats/packages.md#events)):

1. It plays the event's idle, with the idle's own conditions. The condition target is the
   package's target. Only an actor near the player plays it, and not a dead actor or one in
   furniture.
2. The actor says the event's topic. A `DIAL` gives the first of its lines whose conditions
   pass. A topic subtype goes through the normal pick for that subtype. The line has no
   listener.
3. The weapon flags apply ([flags](../formats/packages.md#flags)).
4. A script event and a fragment run, as described below.

A package can carry Papyrus fragments in its `VMAD` (flag 0x01 begin, 0x02 end, 0x04 change).
Each fragment gets the actor as `akActor`. Layout: [VMAD](../formats/vmad.md). The same three
moments queue `OnPackageStart(akNewPackage)`, `OnPackageEnd(akOldPackage)`, and
`OnPackageChange(akOldPackage)` on the actor's own scripts.

OpenSky runs the begin event when a package's tree starts and the end event when its machine
completes. A failed machine runs no end event. It runs the change event whenever the actor
leaves the package, whether it completed or not: another package replaced it, its scene or
alias let the actor go, or a fight, a conversation, or death paused its tree. An actor that
unloads leaves its package with no change event.

OpenSky applies the weapon flags at the events only. A package with weapon drawn draws at its
begin event, and its end or change event sheathes. A package with weapons unequipped sheathes
at its begin event. An actor in combat keeps its weapon. An actor in furniture draws only
after the package changes.

`GetOwningQuest()` in a package fragment answers the package's owner quest, `PACK` `QNAM`. The
end fragments of the `MQ101` cart patrols set the stages that unload the carts this way.
