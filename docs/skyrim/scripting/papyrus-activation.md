---
type: Game Behaviour
title: Papyrus activation and world natives
description: What activation does to the activate children of a reference, what a script's Activate
  does to each kind of object, how Enable and Disable fade, and what Delete removes.
tags: [engine, papyrus, interaction, runtime-state]
---

# Papyrus activation and world natives

## OnActivate

Every activation, from the use key, a script, or an NPC's package, then activates the target's
resident `XAPR` activate children. The one exception is the player activating furniture: that
activation skips the children. For each child, the delay its `XAPR` entry stores for this parent
decides when:

- a delay of 0 or less activates the child at once, with the parent as the activator;
- a delay above 0 queues the parent. Each later update adds the frame time and activates every
  child whose delay has passed, again with the parent as the activator. The parent leaves the
  queue when all its children are done.

`OnActivate` is not sent for an activation without an activator, or while the NPC that activates is
in its door fade.

An ash pile or goo pile passes the original activator to its children instead of itself. Activating
such a pile activates the dead actor it belongs to. A child with "parent activate only" refuses any
activator that is not one of its parents, player or NPC. [Traps](../physics/traps.md) has the
details.

`AttachAshPile` puts the pile on the ground under the actor. It looks for the ground from 32 units
above to 256 units below, and turns the pile to fit the ground. The pile's physics body is fixed in
place, and the player cannot grab it. The pile, and an actor that has a pile, are not usable corpses.
The link between the two is no linked reference, so `GetLinkedRef` does not see it.

## OnTrigger

While an actor stays inside a trigger volume, `OnTrigger(akActionRef)` repeats "approximately two
times a second" ([OnTrigger](https://ck.uesp.net/wiki/OnTrigger_-_ObjectReference)).

## World natives

A script's `Activate` does not read the player's Activate control lock: a script can activate a door
for the player while the controls are locked.

`Activate(akActivator, abDefaultProcessingOnly)` does what a use by that activator does:

| Object | Result |
| --- | --- |
| Ordinary door | Opens or closes, for the player and an NPC |
| Load door | Opens, fades, then moves the activator, the player included |
| Locked door | A key unlocks it. Without a key, the player gets the lockpicking menu and an NPC is refused |
| Item | The activator picks it up, player and NPC alike |
| Furniture | The player uses it. For an NPC nothing happens, and the call returns false |
| Static | Nothing; the call returns false |

`Activate(None)` is an error and returns false.

`abDefaultProcessingOnly` skips exactly two things: the `OnActivate` event and the
`BlockActivation` test. The destroyed test, the name test, "parent activate only", the activate
children, and the object's own action stay. The children always get normal processing.

A call with an activator, `Activate(actor, true)` included, runs these steps. The first one that fits
ends it:

1. An ash or goo pile passes the call on to its dead actor, with the flag.
2. While the player gives a follower a command, the use goes to the command.
3. A destroyed object is refused, but an actor is not tested. Then come the name test, the
   inaccessible door, and "parent activate only".
4. Without the flag, `OnActivate` is sent, and an object with blocked activation stops here. Both are
   also left out while the activator is in its door fade. The block does not count when the player
   activates the furniture that the player uses now, so the player can always leave it.
5. An NPC plays the object's interaction animation, when the model has one and the base does not
   ignore it. If it cannot, the call is refused.
6. An idle marker or a static is refused.
7. The activate children are activated, except when the player uses furniture.
8. The object's own action runs, the lock first. When it succeeds, invisibility and etherealness on
   the activator end.

The flag is not kept through a lock. After a key or a lockpicking success the game starts a new,
normal activation, so `OnActivate` is sent again and `BlockActivation` counts.

On an object with blocked activation and without the flag, `OnActivate` is sent, nothing else
happens, and the call returns false. Example: a gate has `BlockActivation(true)`. A script's
`Activate(player)` only sends `OnActivate`. In that event the script calls `Activate(player, true)`,
and the gate opens with no second `OnActivate`.

The order of the tests is on the [interaction](../world/interaction.md#refused-activations) page. The
call returns:

| Case | Returns |
| --- | --- |
| Refused, or blocked | false |
| The player is giving a follower a command | true, and the use goes to the command |
| The lockpicking menu opens | false |
| Nameless activator, used by the player | false |
| Nameless activator, used by an NPC | The result of its own action, normally true |
| An NPC takes an item | true, but false for a light that cannot be carried |
| An NPC opens a container or an ordinary door | true |
| A loaded NPC uses a load door | false, although it goes through |
| An NPC uses furniture | false |
| The player uses a load door | true |
| Furniture refuses the player with a message | true |

A perk's choice menu belongs to the use key. A script's `Activate` never opens it.

## Enable and Disable

| | Fade | When the object changes |
| --- | --- | --- |
| `Disable(true)` | Out over 2.0 s | Disabled, without collision, at the end |
| `Enable(true)` | In over 1.2 s | Enabled at the start, with collision once its model loads |

- One frame adds at most 0.1 of the fade. The fade advances only while the object is drawn. After
  5 s the call ends anyway.
- A light uses its own fade, about 0.2 s at 60 frames per second.
- `Enable` and `Disable` return when the fade is done, or on the next step without a fade.
  `EnableNoWait` and `DisableNoWait` return at once. So does a call for the state the object is
  already in.
- The call is an error, and does nothing, for an object with an enable parent, an explosion, or a
  temporary object.
- The opposite call cancels a running fade and goes on from the share that is shown, at the speed of
  its own fade. Example: `Enable(true)` on an object that is 40 % shown takes 0.6 × 1.2 = 0.72 s.
- An actor's fade also goes on from the present amount. A fade-out that starts at 0 first jumps to 1,
  and a fade-in that starts at 1 or more first jumps to 0.

Example: a script calls `Disable(true)` on a barrier in view. For 2 s the barrier fades and still
blocks the way. Then it is disabled, the way is free, and the call returns.

## Delete

`Delete` marks the object as deleted. Its model and collision go at once. The player cannot be
deleted.

A reference made in play is later erased, once no script variable, alias, or similar holds it. Until
then only its record lives on. A reference from a plugin is never erased and stays marked as
deleted.

## Open states

`SetOpen` and `GetOpenState` read the open state as 1 (open), 2 (opening), 3 (closed), or 4
(closing).
