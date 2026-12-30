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

`Utility.Wait` counts real time, not game time, so the timescale does not change it. For `Wait` and
`WaitMenuMode`, a wait of 0 or less resumes at once, and the longest wait is 86,400 s.
`WaitGameTime` has no such limit.

## Latent calls

A script that changes its state after an external call races with its next event, and a `GotoState`
before the call guards it. A thread unlocks its object during a latent call (Creation Kit wiki,
"Threading Notes (Papyrus)"), also one on self. All calls that do so are on
[threads and locks](papyrus-threads.md#which-calls-release-the-lock). Example: `CritterSpawn` waits
in a loop in `OnLoad` for as long as its cell is loaded, and its `OnCellLoad` still runs. What an
unload, a delete, and a reset do to a waiting call is on
[script instance lifetime](script-lifetime.md#a-waiting-call).

## Script attach

When an instance starts, when `OnInit` runs, and which events a cell load sends are on [script
instance lifetime](script-lifetime.md).

A reference runs the `VMAD` scripts of its base object as well as its own. The flags value of each
reference entry decides how a script of the same name combines with the base's. For example, 1 adds
the reference's property values to the base's script, and 3 stops both. The full rules are in
[VMAD](../formats/vmad.md#header-and-scripts). The base can be any record type, such as `ACTI`,
`ARMO`, or `LIGH`. An actor's base is its `NPC_` after the template rule for scripts ([actor
resolution](../actors/actor-resolution.md)). The game's attach order is not fixed by the data.

## Player, furniture, and spell events

After a save loads, each script on the player, alias scripts included, gets `OnPlayerLoadGame`. A
finished fast travel queues `OnPlayerFastTravelEnd(afTravelGameTimeHours)` on the player's scripts,
with the game hours the trip took.

An actor that a package seats in furniture gets `OnSit(akFurniture)`, and `OnGetUp(akFurniture)`
when it stands up. Every completed
cast, fire-and-forget or the start of a concentration spell,
queues `OnSpellCast(akSpell)` on the caster's scripts. Sources: the Creation Kit wiki pages
"OnSit - Actor", "OnGetUp - Actor", and "OnSpellCast - ObjectReference".

### Change of location

Every actor gets `OnLocationChange(akOldLoc, akNewLoc)`, not only the player. The scripts of the
actor's aliases and magic effects hear it too. Objects do not get it.

- The game compares the location before and after each time it changes the actor's cell or
  worldspace. There is no timer, and no test for loaded, disabled, dead, or flying. So an unloaded
  actor that a package moves gets the event, and so does an actor that `MoveTo` moves.
- The location is that of the cell. An exterior cell with none of its own uses the location that the
  worldspace gives for that place. An actor with no cell uses its last position in its worldspace,
  and else the [`XLCN`](../formats/placed-references.md#other-refr-and-achr-fields) of its record.
- Any two different `LCTN` records count, so a move from a location to its parent or child sends the
  event.
- `None` means the wilderness.
- The first cell of an actor that `PlaceAtMe` makes sends no event.

A teleport of an actor other than the player, such as by `MoveTo`, sends the event twice, with the
same arguments, when all of these hold: the actor has a loaded cell, the start and the target are in
the same outdoor worldspace, and their locations differ. The second event comes directly after the
first. A move of an actor in an unloaded place, or between worldspaces, or into, out of, or between
interiors sends one.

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

## Placing a projectile

`PlaceAtMe` with a `PROJ` base launches a real projectile from the calling reference. The heading is
that reference's z rotation and the pitch its x rotation, and the speed is that of the record. It has
no shooter, weapon, ammunition, or spell. The script gets the reference of the new projectile.

## Reference events

- A change of the open flag queues `OnOpen(akActionRef)` or `OnClose(akActionRef)`.
- A change of the locked flag queues `OnLockStateChanged()`.
- A take, a move between containers, and a drop queue `OnContainerChanged(akNewContainer,
  akOldContainer)`. The order of the events of each action, and `OnSell`, are on [a scripted
  item](script-lifetime.md#a-scripted-item).

Sources: the Creation Kit wiki pages
[OnOpen](https://ck.uesp.net/wiki/OnOpen_-_ObjectReference),
[OnLockStateChanged](https://ck.uesp.net/wiki/OnLockStateChanged_-_ObjectReference), and
[OnContainerChanged](https://ck.uesp.net/wiki/OnContainerChanged_-_ObjectReference).

One move sends its events in a fixed order: `OnContainerChanged` on the item, `OnItemRemoved` on the
old container, `OnItemAdded` on the new one
([script item natives](../items/inventory-state.md#what-removeitem-accepts)). A scripted item in an
inventory has its own script instance ([inventory items](../formats/vmad.md#inventory-items)). That
instance gets `OnContainerChanged`, `OnEquipped`, `OnUnequipped`, and `OnSell`. The containers get
`OnItemAdded` and `OnItemRemoved`, and the actor gets `OnObjectEquipped` and `OnObjectUnequipped`.

A scripted item that `AddItem` makes from a base form gets `OnContainerChanged(new container,
None)`, and then the container gets `OnItemAdded`. With several units, only the [numbered
copy](script-lifetime.md#when-the-instance-is-made) has an instance that hears it. An item that is
destroyed in a container gets nothing. The first contents of a container, and the pieces of an
outfit, send no event.

`UnequipItem`, `UnequipAll`, and `UnequipItemSlot` send `OnObjectUnequipped` on the actor and then
`OnUnequipped` on the item, for each piece that comes off. When nothing comes off, no event is sent.

- `UnequipItem` takes the worn copy in the right hand or on the body, then the one in the left hand.
  `None`, and a form that cannot be worn, are errors.
- `UnequipAll` takes off every worn item, ammunition and the torch included, and then the spell in
  each hand.
- `UnequipItemSlot` takes off only armour that covers the slot.
