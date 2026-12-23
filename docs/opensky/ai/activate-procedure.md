---
type: Subsystem
title: Activate procedure
description: "How OpenSky runs the Activate procedure of an AI package: the count kept outside the procedure, furniture seating, and the activation index."
tags: [engine, ai, packages]
---

# Activate procedure

The game's rules are on [the Skyrim page](../../skyrim/ai/activate-procedure.md).

- Number to Activate is counted anew at each start of the procedure, so a tree that repeats uses
  the target again.
- The walk to an ordinary target ends 300 units across and 200 units in height from its origin. A
  light and a map marker add their own reach. The walk follows a target that moves, and is planned
  again when the target is far enough from the walk's goal.
- The actor turns to the target, plays the activate action, waits 1.0 s, and activates it.
- An actor target gets no action and no wait. The actor tries it on each update until one try
  succeeds, and the count does not matter. A target that is sitting down or getting up is made to
  stand first. The player is only waited for.
- A furniture target seats the actor in one of its markers. The use is counted once the actor sits.
- With a count left the actor activates the next entry of its object list from where it stands,
  without the action and the wait. It passes over an entry that has no place in the loaded cells.
- Each loaded cell's activate children are indexed once, so an activation does not walk every
  loaded reference.
