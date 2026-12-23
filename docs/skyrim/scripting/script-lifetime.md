---
type: Game Behaviour
title: Script instance lifetime
description: When the scripts of a reference start, which events a cell load and a move send, and what an unload, a delete, a reset, or a trip through an inventory does to a script.
tags: [engine, papyrus, events, cells, inventory]
---

# Script instance lifetime

An instance is one script attached to one object, with its own variables and state. Which scripts an
object has is on [VMAD](../formats/vmad.md). The scripts of a quest are on [Papyrus quest
scripts](papyrus-quests.md).

## When an instance starts

- **Persistent reference.** It is always in memory, also when its cell never loaded. Its scripts
  attach when the game data is made ready, at a new game or a load.
- **Non-persistent reference.** Its scripts attach when the game reads the references of its cell
  into memory. This is before the cell attaches and before any 3D exists.

When the 3D joins the world, the game asks for the attach again, which does nothing when the
instance exists. `OnInit` is queued while the instance is made, so it is queued before every other
event of that instance. It runs again after a [cell reset](../world/cell-reset.md#scripts), and at
each start of a quest for the [quest and alias scripts](papyrus-quests.md#instances).

### The order in a new game

1. **The data loads, before the main menu.** Scripts on persistent references, quests, and aliases
   get their instances, and `OnInit` is queued. No script code runs in the main menu.
2. **The player chooses New Game.** The character-start quest `MQ101` fills its aliases at once.
3. **The first script update after that.** The waiting `OnInit` calls run in queue order. The player
   has no cell yet. A long queue can take more than one frame. The order between persistent
   references and quests is not known.
4. **`MQ101` starts up.** Its `OnInit` and start-up fragments run. The `MoveTo` in the fragment asks
   for the first placement of the player.
5. **The start of a later frame, in one step under the loading screen.** The [start-game
   pass](../quests/story-manager.md#start-game-pass) fills the start-game quests in data order. Then
   the player is placed in the cell, and waiting quest starts run. The game waits until the actors
   have loaded. Then one quest update queues the `OnInit` of the start-game quests and runs their
   start-up stages.
6. **The next script update.** The `OnInit` code of those quests runs, after the player's first
   placement.

So an alias that fills in the start-game pass sees a player who is not in a cell yet. After a return
to the main menu, all script objects are made again, and `OnInit` is queued again. With a test start
directly in a cell, the pass also runs just before the placement.

## Cell load and unload

An unload frees the reference, but its instance stays. It keeps its variables, state, and
registrations, and its timers go on. When the cell loads again, the game finds the old instance, and
`OnInit` does not run again.

| Step | Event | Rule |
| --- | --- | --- |
| The cell attaches, first pass | `OnCellAttach` | To every reference of the cell, also a disabled one |
| The cell attaches, second pass | `OnLoad` | Per reference, when its 3D is set. A disabled one gets none |
| All queued models of the cell are done | `OnCellLoad` | Once for each attach |
| The cell detaches | `OnCellDetach`, then `OnUnload` | Per reference. `OnUnload` comes when its 3D is removed |

Models load in the background. So the order `OnCellAttach`, `OnLoad`, `OnCellLoad` is normal, but it
is not guaranteed for each reference.

`OnAttachedToCell` and `OnDetachedFromCell` do not come at a load or an unload. They come only when
a reference moves between two cells and exactly one of the two is attached.

When the player goes into an interior, the exterior cells detach, and so does the persistent cell of
the worldspace. When the player goes to another worldspace, the old persistent cell detaches and the
new one attaches. Each persistent reference left behind gets `OnCellDetach`, and `OnUnload` when it
had 3D. Its instance stays, and its timers, waits, and other events go on.

### A reference that appears in an attached cell

| Case | Events, in order |
| --- | --- |
| `PlaceAtMe`, or a reference that a quest creates | `OnInit`, then `OnLoad` when the 3D is ready |
| A dropped item | `OnContainerChanged`, then `OnLoad`. `OnInit` only when a new instance was made |
| `Enable()` on a reference that started disabled | `OnLoad` only |

None of these gets `OnCellAttach` or `OnAttachedToCell`. A disabled reference had its `OnInit` when
its cell was read, and its `OnCellAttach` when the cell attached.

## A waiting call

What an unload of the cell does to a call that waits:

| Call | What happens |
| --- | --- |
| `Utility.Wait` | It goes on |
| `PlayAnimationAndWait` | It ends at once and returns `false` |
| A registered animation event | The script gets `OnAnimationEventUnregistered` with the source and the event name, and the registration is gone |
| `TranslateTo` | The call itself does not wait. The move stops while the cell is not attached. When the cell keeps its data, the move most likely goes on from the same point when the 3D is back, and `OnTranslationComplete` comes at the end. When the data is unloaded, the [move is gone](papyrus-translation.md#no-3d-cells-and-menus). The unload sends no event |

`PlayAnimationAndWait` on an actor is an error and returns `false`. On an object with no 3D it does
not wait, and returns whether the animation started. `TranslateTo` on a reference with no 3D or no
cell gives an error and `OnTranslationFailed`.

A call that waits for a quest to start or stop has no time limit ([calls while a quest is
stopping](../quests/start-and-stop.md#calls-while-a-quest-is-stopping)).

**`Delete()` during the wait.** The waiting function goes on. The instance ends only when the game
really destroys the reference. Then its registrations end, its object and array variables become
`None`, and its numbers and strings keep their values. Later calls on the object fail. A persistent
reference from a plugin is not taken apart in this way.

**A cell reset during the wait.** Each script is marked for a reset, which waits until no function
holds that script's lock. A waiting call gives up the lock, so the reset can happen during the wait.
The variables go back to their defaults, the properties are set again, and `OnInit` runs, then
`OnReset`. The waiting function then goes on and sees the new values.

## A scripted item

A scripted item has one instance, and the instance moves with it: from the reference in the world to
the inventory, between holders, and back to a reference at a drop. Its variables, state, timers, and
filters go with it. In an inventory the copy has a [number](../formats/vmad.md#inventory-items), and
the instance belongs to that number.

| Action | What happens, in order |
| --- | --- |
| Pick up | The item gets a number, and the instance moves to the inventory item. Then `OnContainerChanged(new holder, None)` |
| Move to another holder | The item gets a new number, and the instance moves. `OnContainerChanged(new, old)` on the item, `OnItemRemoved` on the old holder, `OnItemAdded` on the new one |
| Sell | `OnSell(seller)` on the item, then the events of a move |
| Drop | The instance moves to the reference. Then `OnContainerChanged(None, old holder)` |
| Equip or unequip | `OnObjectEquipped` or `OnObjectUnequipped` on the actor, then `OnEquipped` or `OnUnequipped` on the item |
| Used up, or removed with no target | No event for the item. The holder gets `OnItemRemoved`. The registrations end, and the instance ends |

A script on the item does not keep the item's reference alive after a pick-up. A running update
timer does, and so does a script variable that holds the reference.

- `AddItem` of a placed reference keeps the instance too. Its registrations and its line of sight
  checks move along.
- Tempering or enchanting most likely keeps the state, because only adding and removing change a
  number.
- Which copy a crafting recipe takes when it uses up an item is not known.
- A save keeps the number on the item and the state of the instance.

### When the instance is made

The instance is made when the copy gets its number, and `OnInit` follows as for every new script.
One step of the game gives a number to each single copy of a scripted item that has none. It runs
when the inventory of a holder is first set up, and when the holder loads.

| Case | Result |
| --- | --- |
| Contents of a record, leveled lists, merchant chests | All copies get numbers when the step runs for the holder |
| The outfit of `SetOutfit`, and items given at death | The step runs right after |
| `AddItem` of 1 | The copy gets its number at once |
| `AddItem` of several | [Not settled](#stacks) |
| A holder that was never loaded or opened | No numbers and no instances |

When all numbers of a container are used, a new copy most likely gets none, so it has no instance of
its own. No error text is known.

### What self is in an inventory

`self` is an `ObjectReference` that stands for "copy number N in container C".

- Its variables, properties, own functions, and registrations work.
- When the item came from a **persistent** placed reference, that reference still exists, hidden.
  The `ObjectReference` functions work on it.
- For every other item there is no reference. The call returns `None`, 0, or false, and the script
  log says "Unable to call <function> - no native object bound to the script object, or object is of
  incorrect type".

Example: a ring that came by `AddItem(RingBase)` calls `self.GetBaseObject()` in `OnEquipped`. The
result is `None`, and the log gets the line above.

### Stacks

- The items from the record of a container or an actor get one stack and one instance per scripted
  unit.
- Units with different instances never join into one stack. Plain copies, with no number, stay in
  the plain stack.

**`AddItem` of several units** is not settled. There are two accounts, and neither is confirmed in
the running game:

1. **One number.** The call makes one stack with one instance for all units. A later `AddItem` of
   the same base never joins that stack. It makes its own stack, with its own instance and `OnInit`.
2. **One number for each copy.** A stack never shares a number. `AddItem` of 5 makes one numbered
   copy at once and four plain ones. The four get numbers of their own the next time the step above
   runs. Only the copy that gets a number leaves the plain stack.

Items without a script join as normal in both. By the first account, this happens to a stack of
several units with one instance:

| What happens | Who keeps the instance | The other units |
| --- | --- | --- |
| Some units are taken, moved, or dropped | The taken units, with variables and timers | No script: no events, no `OnInit` |
| Some units are used up or removed | It goes with the removed units and ends | No script |
| The whole stack is moved | It moves with the stack | None are left |
| One unit is equipped | The stack splits into a worn unit and the rest, and both share the one instance | They still have it |

`OnEquipped` goes to the shared instance. The stack is not split at the equip when the count is 1,
for ammunition, and for some thrown weapons. A unit that is taken later from the units without a
script brings no instance along. When it is dropped in the world, its new reference gets a new
instance and `OnInit`.

The game sets up the items from the record again when the holder's 3D loads, and it then counts a
scripted stack as one unit. What this does to an `AddItem` stack of several units is not known.

By the second account a plain copy has no instance, so nobody hears `OnEquipped` for it.
