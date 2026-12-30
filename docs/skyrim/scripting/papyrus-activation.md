---
type: Game Behaviour
title: Papyrus activation and world natives
description: What activation does to the activate children of a reference, what a script's Activate
  does to each kind of object, how Enable and Disable fade, and what Delete removes and keeps.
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

### Ash piles

`AttachAshPile` puts the pile on the ground under the actor. It looks for the ground straight down,
from 32 units above the actor's position to 256 units below. Static objects, terrain, ground, water,
and invisible walls stop this line. Animated statics, clutter, props, and trees do not. So a pile
over water lies on the water's surface.

**Ground found.** The pile lies at the point that was hit, and its up direction is the ground normal
(nx, ny, nz). The actor's heading is lost. The first case that fits gives the pile's forward
direction:

| Case | Forward direction | Z angle |
| --- | --- | --- |
| \|nx\| is not larger than \|ny\| and not larger than \|nz\| | West, laid onto the ground plane | -90° |
| \|ny\| is not larger than \|nx\| and not larger than \|nz\| | North, laid onto the ground plane | atan2(-nx·ny, nz) |
| Any other, very steep | Straight down the slope | atan2(nx·nz, ny) |

The other two angles are X = atan2(ny, nz) and Y = -asin(nx). Example: on flat ground every pile has
the angles (0, 0, -90°), so it faces west.

**No ground found.** The pile is still made. It stands upright at the actor's own position, with the
actor's heading.

In both cases the pile's physics body is fixed in place, and the player cannot grab it. The pile,
and an actor that has a pile, are not usable corpses. The link between the two is no linked
reference, so `GetLinkedRef` does not see it.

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

A call with an activator, `Activate(actor, true)` included, runs these steps. The first one that
fits ends it:

1. An ash or goo pile passes the call on to its dead actor, with the flag.
2. While the player gives a follower a command, the use goes to the command.
3. A destroyed object is refused, but an actor is not tested. Then come the name test, the
   inaccessible door, and "parent activate only".
4. Without the flag, `OnActivate` is sent, and an object with blocked activation stops here. Both
   are also left out while the activator is in its door fade. The block does not count when the
   player activates the furniture that the player uses now, so the player can always leave it.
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

The order of the tests is on the [interaction](../world/interaction.md#refused-activations) page.
The call returns:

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
- A light uses [its own fade](#the-fade-of-a-light), about 0.2 s at 60 frames per second.
- `Enable` and `Disable` return when the fade is done, or on the next step without a fade.
  `EnableNoWait` and `DisableNoWait` return at once. So does a call for the state the object is
  already in.
- The call is an error, and does nothing, for an object with an enable parent, an explosion, or a
  temporary object ([texts](#script-log-errors)).
- `IsDisabled` is false during the whole fade of `Disable(true)` and true at its end. For
  `Enable(true)` it is false from the first step.
- `OnLoad` comes when the model is attached, so at the start of `Enable(true)`. `OnUnload` comes
  when the model is removed, so at the end of `Disable(true)`. `Enable`, `Disable`, and `Delete`
  never send `OnCellAttach` or `OnCellDetach`.
- A save during a fade keeps the waiting call: the object, the choice of a fade, and whether a
  script waits. It does not keep how far the fade was. Most likely the object is shown in full after
  the load, and the call ends within 5 s, its time limit.
- The opposite call cancels a running fade and goes on from the share that is shown, at the speed of
  its own fade. Example: `Enable(true)` on an object that is 40 % shown takes 0.6 × 1.2 = 0.72 s.
- An actor's fade also goes on from the present amount. A fade-out that starts at 0 first jumps to
  1, and a fade-in that starts at 1 or more first jumps to 0.

Example: a script calls `Disable(true)` on a barrier in view. For 2 s the barrier fades and still
blocks the way. Then it is disabled, the way is free, and the call returns.

### The fade of a light

A light reference has an amount from 0 to 1. Each script step, once a frame, adds or takes away the
time since the start of the fade, and not the time of the last frame. So the fade speeds up: after
the time T with the frame time d, the change is about T² / 2d.

| Frames per second | Length of the fade |
| --- | --- |
| 30 | About 0.27 s |
| 60 | About 0.18 s |
| 144 | About 0.12 s |

- Only the brightness fades. During the fade it is the amount itself, so the fade value of the
  record is not used, and flicker and pulse stop. The radius and the colour stay.
- `Disable(true)` first sets the amount to 1, also while an `Enable(true)` still runs.
  `Enable(true)` goes on from the present amount, or starts at 0.
- At the end of `Enable(true)` the brightness is 1.0. A light with flicker or pulse goes back to the
  values of its record at the next update. A steady light stays at 1.0 until it is made again.
- Without a fade the change comes on the next script step.
- The call returns when both the light and the model are done, or after 5 s. A light with a model
  goes dark in about 0.2 s, but the reference is disabled only when the 2 s fade of the model ends.
  A light or a model that is not there at the next step counts as done.
- A light that hangs on the model of another object does not fade. It stays bright and goes out with
  the model. [likely]

## Delete

`Delete` marks the object as deleted. Its model and collision go at once. A second `Delete` does
nothing. The player cannot be deleted.

A reference made in play is also marked to be erased. When nothing holds it, a queued step erases it
soon after. When something holds it, it stays, marked as deleted. A reference from a plugin is never
erased and stays marked as deleted.

| Holder | Keeps the reference |
| --- | --- |
| A script variable, a property, or an array element | Yes |
| A local variable, or `self` of a running call | Yes |
| A registration: updates, game-time updates, line of sight, sleep, tracked stats, animation events | Yes |
| A quest alias | Yes |
| A summon, command, or reanimate effect | Yes |
| Only its own script, with no other holder | No |
| The horse that the player last rode, until the player mounts another one | Yes |
| A linked reference | No |
| A form list. The entry then reads as `None`, and the list keeps its length | No |
| The reference list of a location | No |

A follower of the player has no holder of its own. One step of a load also holds the references of
its list. When it lets go: [unknown]. A link to an erased reference gives a script `None`. [likely]

**When the game looks.** It looks when the last holder lets go, in the script work of that frame. It
also looks when the object unloads or its cell detaches. Then it erases the reference when it is
marked and has no model, or when its cell is absent or not loaded. An actor goes one step later.

Example: a script keeps a deleted chest in a property. When the property becomes `None`, the chest
is erased a moment later.

**Calls on a deleted reference that is still held:**

| Call | Result |
| --- | --- |
| `IsDeleted` | True |
| `IsDisabled` | Only the disabled mark. False when the object was never disabled |
| `GetPositionX` | The last stored position |
| Any other method | Still runs, with no special error |

## Script log errors

| Call | Text |
| --- | --- |
| `Disable` | "cannot disable an explosion", "cannot disable an object with an enable state parent", "cannot disable a temporary object" |
| `Enable` | "cannot enable explosions", "cannot enable an object with an enable state parent", "cannot enable a temporary object" |
| `Delete` | "Cannot delete the player", "Cannot delete a None object" |

## Open states

`SetOpen` and `GetOpenState` read the open state as 1 (open), 2 (opening), 3 (closed), or 4
(closing).
