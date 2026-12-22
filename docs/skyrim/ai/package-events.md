---
type: Game Behaviour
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
- **Change.** A different package is about to replace the package. A package that already completed
  gets this event too when another one replaces it. A pick of the same package gives no event.

The order at a replacement is: the change event of the old package, the old package goes, the new
one is set, and its begin event.

Each event does up to three things, and the first two come from the `PACK` record
([events](../formats/packages.md#events)):

1. It plays the event's idle, with the idle's own conditions. The condition target is the
   package's target. Only an actor near the player plays it, and not a dead actor or one in
   furniture.
2. The actor says the event's topic. A `DIAL` gives the first of its lines whose conditions
   pass. A topic subtype goes through the normal pick for that subtype. The line has no
   listener.
3. A script event and a fragment run, as described below.

The begin event also applies the ignore combat flag. No event draws or puts away a weapon: the
[weapon flags](../formats/packages.md#weapon-flags) act at other moments.

A package can carry Papyrus fragments in its `VMAD` (flag 0x01 begin, 0x02 end, 0x04 change).
Each fragment gets the actor as `akActor`. Layout: [VMAD](../formats/vmad.md). The same three
moments queue `OnPackageStart(akNewPackage)`, `OnPackageEnd(akOldPackage)`, and
`OnPackageChange(akOldPackage)` on the actor's own scripts.

`GetOwningQuest()` in a package fragment answers the package's owner quest, `PACK` `QNAM`. The
end fragments of the `MQ101` cart patrols set the stages that unload the carts this way.
