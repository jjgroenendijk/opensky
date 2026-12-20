---
type: Subsystem
title: Activate procedure
description: "How OpenSky runs the Activate procedure of an AI package: the count kept outside the procedure, furniture seating, and the activation index."
tags: [engine, ai, packages]
---

# Activate procedure

The game's rules are on [the Skyrim page](../../skyrim/ai/activate-procedure.md).

OpenSky counts Number to Activate for as long as the actor holds the package. The count is kept
outside the procedure, so a tree that starts again sees the activations already made. Example:
`ActivateSpecialFurniture` is a Sequence with the repeat flag round one Activate. After Torolf
activates the rail, the Sequence starts again, finds the count spent, and ends the package.

- A furniture target seats the actor in one of its markers. The procedure counts one and succeeds
  once the actor is sent to sit, and the actor stays there.
- An ordinary target waits 1.0 s at the target, then activates it.
- A procedure that starts with a count of 0 or less succeeds at once, without a walk. The game
  page gives the count test only after an activation; this start rule is OpenSky's.
- Each loaded cell's activate children are indexed once, so an activation does not walk every
  loaded reference.
