---
type: Subsystem
title: Papyrus world reads
description: How OpenSky answers the natives that read where things are, what a base record holds, and who an actor talks to.
tags: [engine, papyrus]
---

# Papyrus world reads

The game's rules for these natives are on [the Skyrim page](../../skyrim/scripting/papyrus-world-reads.md).

## Places and base records

These natives read state the engine already keeps. A native without the data it needs fails with a
reason, so the script gets the default value and the tally names the cause.

The wiki does not say how the game treats the location
itself, so `HasCommonParent` follows OpenSky's reading: a location is not its own parent.

OpenSky applies the scale, because a scaled reference
covers a scaled box. The bounds come from the record index that keywords use, so a base type
outside that index, such as `STAT`, fails.

## Actors

`Faction.SetReaction` stores the reaction like the one `SetEnemy` stores.

`Game.GetPlayersLastRiddenHorse` answers with the horse the vehicle runtime last saw the player mount.

## Radius searches

The searches follow these rules:

- The closest search breaks a tie in distance by reference order, so a run repeats.
- The random search draws from the script random stream, which a seed makes repeatable.
- A list search matches any base in the form list's direct entries.

## Stack traces

The interpreter adds the stack, because only it knows the callers. Each line names a
script and the instruction it was on.

## Interior fog

The change lives in the renderer, beside the lighting it was made from. When the scene
gets other lighting, such as after a move to another cell, the cell's recorded fog draws
again. The game's rule for how long a change lasts is not documented, so OpenSky keeps it
only while the cell stays loaded. A cell without recorded fog shows the new fog only after
`SetFogPlanes` gives it a far plane.

## User logs and the HUD toggle

`TraceUser` writes `name: text` to the native log.

## Casters, causes, controllers, and Gamebryo sequences

### SetActorCause

OpenSky stores the same three values. When `ProcessTrapHit` lands and the trap has a cause, the
hit counts as that actor's. With the player as the cause, `GetFriendHit` counts it, the friend
and ally allowances apply, and the victim may turn on the player, as for the player's own blow.

### PlayGamebryoAnimation

In OpenSky the mesh's own controllers are its "Idle", and a script plays one other sequence over
them. The ease-in raises the sequence's weight in a line from 0 to 1. Only a placed mesh that
already runs node controllers can play one. A mesh that runs a behaviour graph, or that has no
controller, counts as having no controller.

### UsingGamepad and ShakeController

A Mac is never a Steam Deck, so OpenSky answers true when the 360 Controller setting is on and a
pad is connected.

In OpenSky each motor runs at the
larger of this strength and the [sound rumble](../audio/sound-mix.md#rumble).
