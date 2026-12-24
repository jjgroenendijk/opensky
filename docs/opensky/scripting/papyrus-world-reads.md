---
type: Subsystem
title: Papyrus world reads
description: How OpenSky answers the natives that read where things are, what a base record holds, and who an actor talks to.
tags: [engine, papyrus]
---

# Papyrus world reads

The game's rules for these natives are on [the Skyrim
page](../../skyrim/scripting/papyrus-world-reads.md).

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

`Game.GetPlayersLastRiddenHorse` answers with the horse the vehicle runtime last saw the player
mount.

`GetDialogueTarget` reads one remembered actor per speaker. A line said to an actor sets it, and
the start of a random conversation gives the first speaker its partner. It holds while the speaker's
line lasts, while a playing scene holds the speaker, and while its random conversation runs. The
speaker of the player's conversation always answers the player.

## Say

`Say` first finds out how near the speaker is. An actor with a loaded body speaks with its own
mouth, whatever the flag says. While it still talks, a new `Say` is dropped ([the
rule](../../skyrim/animation/lip-sync.md#what-stops-a-line)). An actor without one is silent, or
plays its line without a place when the flag is set. The stored death of an actor counts too, so a
dead one that is not loaded stays silent. A line without a place skips the speaker's position, its
output model, and the wait for the lips. It lets an older line of the same speaker play on.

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

### InterruptCast

Both hands and the voice lose their spell. A shout that has not fired runs its steps to the end,
says its words, fires nothing, and starts no recovery. A power
[applies at once](../magic/spellcasting.md#abilities-and-powers), so its caster never holds a spell
to clear. A cast from a reference that is not an actor also applies at once, so there is no caster
to interrupt.

### SetActorCause

OpenSky stores the actor and its position on the reference, and a save keeps them. The cause of a
hazard or an explosion is not saved, because no save keeps these.

When `ProcessTrapHit` lands and the trap has a cause, that
actor is the attacker for the victim's reaction, and the hit goes to the crime rules as an assault.
The damage itself keeps no attacker. With the player as the cause, `GetFriendHit` counts the hit
and the friend and ally allowances apply. An NPC as the cause gets no allowance and no bounty; the
alarm decides who fights it.

A shot of `Weapon.Fire` carries no cause, so nobody answers for its hit. When the shot explodes, the
explosion reads the cause of the object that fired it at that moment. An explosion of `PlaceAtMe`
has the one that the script sets on it before the hit, and one of a destruction stage takes that of
the broken object. A hazard with a cause is cast by that actor. The hits of an explosion
then follow the same rules, and its sounds are the cause's detection events. `OnHit` never gets the
trap ([traps](../../skyrim/physics/traps.md#the-cause-of-a-trap)).

An object that dealt the last blow is no killer: the death goes to the story, the kill counts, and
`OnDeath` with None. The crime rules remember that the last blow had no killer, so the death is no
murder when the player struck the victim earlier.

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
