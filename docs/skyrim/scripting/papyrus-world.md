---
type: Game Behaviour
title: Papyrus world events and waits
description: What the game's Papyrus runtime does with waits, latent calls, script attach, and the events a world change raises.
tags: [engine, papyrus, streaming, save]
---

# Papyrus world events and waits

## Waits

`Utility.Wait` does not count time in a menu, and `Utility.WaitMenuMode` does
([WaitMenuMode - Utility](https://ck.uesp.net/wiki/WaitMenuMode_-_Utility)).

`Utility.Wait` counts real time, not game time, so the timescale does not change it. A wait of 0 or
less resumes at once, and the longest wait is 86,400 s.

## Latent calls

A script that changes its state after
an external call races with its next event, and a `GotoState` before the call guards it.
A thread unlocks its object during a latent call (Creation
Kit wiki, "Threading Notes (Papyrus)"). Example: `CritterSpawn` waits in a loop in `OnLoad` for as
long as its cell is loaded, and its `OnCellLoad` still runs.

## Script attach

`OnInit` fires once ever per instance.

A reference runs the `VMAD` scripts of its base object as well as its own. The flags value of each
reference entry decides how a script of the same name combines with the base's. For example, 1 adds
the reference's property values to the base's script, and 3 stops both. The full rules are in
[VMAD](../formats/vmad.md#header-and-scripts). The base can be any record type, such as `ACTI`,
`ARMO`, or `LIGH`. An actor's base is its `NPC_` after the template rule for scripts ([actor
resolution](../actors/actor-resolution.md)). The game's attach order is not fixed by the data.

## Player, furniture, and spell events

After a save loads, each script on the player, alias scripts included, gets `OnPlayerLoadGame`. A
change of the player's location queues `OnLocationChange(akOldLoc, akNewLoc)` on the player's
scripts, with `None` for the wilderness. A finished fast travel queues
`OnPlayerFastTravelEnd(afTravelGameTimeHours)` on the player's scripts, with the game hours the trip
took.

An actor that a package seats in furniture gets `OnSit(akFurniture)`, and `OnGetUp(akFurniture)`
when it stands up. Every completed
cast, fire-and-forget or the start of a concentration spell,
queues `OnSpellCast(akSpell)` on the caster's scripts. Sources: the Creation Kit wiki pages
"OnSit - Actor", "OnGetUp - Actor", and "OnSpellCast - ObjectReference".

## Combat events

A change of an actor's combat state queues `OnCombatStateChanged(akTarget, aeCombatState)`, with 0
for not fighting, 1 for fighting, and 2 for searching.

## Item events

A holder with scripts gets these events when its inventory changes:

- A count that went up queues `OnItemAdded(akBaseItem, aiItemCount, akItemReference,
  akSourceContainer)`. A count that went down queues `OnItemRemoved` with `akDestContainer` last.
- An item that became equipped queues `OnObjectEquipped(akBaseObject, akReference)`, and one that
  stopped queues `OnObjectUnequipped`.

A script with an inventory event filter hears `OnItemAdded` and `OnItemRemoved` only for an item
the filter names, directly or through a form list.

## Reference events

- A change of the open flag queues `OnOpen(akActionRef)` or `OnClose(akActionRef)`.
- A change of the locked flag queues `OnLockStateChanged()`.
- A take queues
  `OnContainerChanged(akNewContainer, akOldContainer)`.

Sources: the Creation Kit wiki pages
[OnOpen](https://ck.uesp.net/wiki/OnOpen_-_ObjectReference),
[OnLockStateChanged](https://ck.uesp.net/wiki/OnLockStateChanged_-_ObjectReference), and
[OnContainerChanged](https://ck.uesp.net/wiki/OnContainerChanged_-_ObjectReference).

One move sends its events in a fixed order: `OnContainerChanged` on the item, `OnItemRemoved` on the
old container, `OnItemAdded` on the new one ([script item
natives](../items/inventory-state.md#what-removeitem-accepts)). A scripted item in an inventory has
its own script instance ([inventory items](../formats/vmad.md#inventory-items)).

A scripted item that `AddItem` makes from a base form gets `OnContainerChanged(new container, None)`,
and then the container gets `OnItemAdded`. An item that is destroyed in a container gets nothing. The
first contents of a container, and the pieces of an outfit, send no event.

`UnequipItem`, `UnequipAll`, and `UnequipItemSlot` send `OnObjectUnequipped` on the actor and then
`OnUnequipped` on the item, for each piece that comes off. When nothing comes off, no event is sent.

- `UnequipItem` takes the worn copy in the right hand or on the body, then the one in the left hand.
  `None`, and a form that cannot be worn, are errors.
- `UnequipAll` takes off every worn item, ammunition and the torch included, and then the spell in
  each hand.
- `UnequipItemSlot` takes off only armour that covers the slot.
