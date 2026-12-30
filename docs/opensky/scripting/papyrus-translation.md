---
type: Subsystem
title: Papyrus translation
description: How OpenSky draws, places, collides, and saves a reference that TranslateTo or a spline
  move carries.
tags: [engine, papyrus, rendering]
---

# Papyrus translation

`TranslateTo`, `SplineTranslateTo`, and `SplineTranslateToRefNode` move a reference over time. The
path, the speed, the turning, the events, and the effect of other calls are on [the Skyrim
page](../../skyrim/scripting/papyrus-translation.md).

`TranslateToRef` and `SplineTranslateToRef` are not natives. They are script functions in
`ObjectReference` that call the natives with the position and angles of the target, so they run
through the VM.

## How the move is drawn

A transform write to the world state rebuilds the cell of the reference. That is too slow for every
frame. So the script bridge keeps each running move itself and publishes the drawn poses. The
renderer turns each pose into a delta from the built placement, the same way it draws carts and
physics bodies ([dynamic body drawing](../physics/dynamic-body-drawing.md)). The world state gets
one transform write, when the move ends or stops.

The cell is not built with that write at once. Until it is, the bridge still publishes the last
pose. Without it, the object would be drawn at its old place for a few frames.

A moved actor is not drawn through these poses. The actor movement places it each frame, so its
walk ends and the AI knows its place.

While a move runs, `GetPositionX`, `GetAngleZ`, `GetDistance`, and the other script reads see the
live pose.

## Collision

The cell build marks each shape of a keyframed body and keeps the speed limits of the body with it.
While the reference moves, collision checks leave out the built copy of these shapes and use a copy
at the live pose. The shapes of a fixed body have no mark, so they stay behind.

The moved copy also carries the velocity and the turning speed of the move. The contact solver uses
the velocity of the surface at the contact point, so a platform lifts, carries, and turns the loose
bodies on it. A body at rest is not checked for contacts, so a moving shape wakes the bodies near
it first.

## Saves

The `TRNS` chunk keeps every value on the Skyrim page, and also the present rotation, because a cap
can hold it back ([save chunks](../formats/save-world-chunks.md#trns-scripted-moves)). The move goes
on once a resident cell holds the reference.
