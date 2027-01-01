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
   has no cell yet. A long queue can take more than one frame. A script cannot trust any order
   between objects. At the first start of the program the quests come first, in data order, then
   worldspaces, cells, and persistent references, and the alias scripts last [likely]. After a
   return to the main menu the order is mixed.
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
| The cell detaches | `OnCellDetach`, then `OnUnload` | Per reference. A disabled one gets `OnCellDetach`, but no `OnUnload`, because it has no 3D to remove |
| `Delete()` on a loaded reference | `OnUnload` | The 3D goes at once. No `OnCellDetach`. A disabled one gets nothing |

`OnCellLoad` skips a deleted reference.

**Who hears them.** Each of these events goes to the scripts of the reference, then to the scripts of
each alias that holds it at that moment, then, for an actor, to the scripts of each running magic
effect. `OnAttachedToCell`, `OnDetachedFromCell`, `OnContainerChanged`, and the item events go the
same way.

- `OnLoad` and `OnUnload` are sent only when the reference or its base has a script, or an alias holds
  the reference. So an effect script alone on an actor hears neither.
- An alias that fills when its reference is already loaded gets no late event. It hears the next one.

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
| `TranslateTo` | The call itself does not wait. The move stops while the cell is not attached. When the cell keeps its data, the move goes on from the same point when the cell is fully attached again, even before the 3D is back, and `OnTranslationComplete` comes at the end. When the data is unloaded, the [move is gone](papyrus-translation.md#no-3d-cells-and-menus). The unload sends no event |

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
| Pick up | The item gets a number, and the instance moves to the inventory item. Then `OnContainerChanged(new holder, None)`. The 3D goes after that, so the item's script gets no `OnUnload`, but an alias on the reference does |
| Move to another holder | The item gets a new number, and the instance moves. `OnContainerChanged(new, old)` on the item, `OnItemRemoved` on the old holder, `OnItemAdded` on the new one |
| Sell | `OnSell(seller)` on the item, then the events of a move |
| Drop | The instance moves to the reference. Then `OnContainerChanged(None, old holder)` |
| Equip or unequip | `OnObjectEquipped` or `OnObjectUnequipped` on the actor, then `OnEquipped` or `OnUnequipped` on the item |
| Used up, or removed with no target | No event for the item. The holder gets `OnItemRemoved`. The registrations end, and the instance ends |

A script on the item does not keep the item's reference alive after a pick-up. A running update
timer does, and so does a script variable that holds the reference.

- `AddItem` of a placed reference keeps the instance too. Its registrations and its line of sight
  checks move along.
- Tempering and enchanting work on the first copy of the chosen menu row. A numbered copy keeps its
  number and its state. When the row has only plain units, the improved unit has no number until the
  [step below](#when-the-instance-is-made) runs again.
- A recipe, `RemoveItem`, and `DropObject` by base form take plain units first, then the separate
  copies, the newest first. The barter menu, the container menu, and a drop from the inventory menu
  have [a rule of their own](../items/inventory-state.md#the-copy-a-menu-takes).
- A save keeps the number on the item and the state of the instance.

### A move of several units

The events come in separate sets:

1. The plain units go first, in one step: one `OnItemRemoved` and one `OnItemAdded` with the whole
   count, and no `OnContainerChanged`. Only a drop sends one, to the new reference and its aliases
   [likely].
2. Then each separate copy has its own set, in the order the copies go: `OnContainerChanged`,
   `OnItemRemoved`, and `OnItemAdded`, with the count of that copy. A copy that a menu or a script
   names goes before the plain units.

The item reference in these events is the persistent placed reference that the copy came from, and
`None` for every other copy and for plain units. At a drop it is the new reference in the world.

Example: a holder gives away 5 rings of one kind, 3 plain and 2 numbered. The old holder gets
`OnItemRemoved` three times, with the counts 3, 1, and 1.

### When the instance is made

The instance is made when the copy gets its number, and `OnInit` follows as for every new script.

- **At `AddItem`.** One call makes one numbered copy at once, with one instance, for any count. The
  other units join the plain stack, with no number and no instance. It is the same for the player
  and for a holder that is not loaded. A second call makes its own numbered copy.
- **In the step that gives numbers.** For each scripted item, the step takes the number of units
  minus the number of numbered copies. It makes that many new copies of one unit, each with its own
  number, instance, and `OnInit`.

Example: `AddItem` of 5 makes one numbered copy and four plain units. The next step gives the four
their own numbers.

| When the step runs | For whom |
| --- | --- |
| A reference is read from data or created | Its first contents, such as a record, a leveled list, or a merchant chest |
| Its 3D joins the world, at a load and at `Enable` | Every holder, the player too |
| Its inventory loads from a save, or is reset | Every holder |
| Right after `SetOutfit`, and when death items are given | The actor |

The step does the units from the holder's record first and the units added in play second. It takes
the numbered record copies away again in the second part, so some added units can stay plain.
Example: 1 unit from the record and an `AddItem` of 3 give 3 numbers for 4 units. The first part
counts the units that the record lists, also when some of them were taken away. So a holder can get
more numbers than it has units.

A holder that was never loaded or opened has no numbers and no instances, but for the copies that
`AddItem` gave it.

**All numbers used.** A container has the numbers 1 to 65,535, and a new copy takes the lowest free
one. When none is free, the copy gets the number 0, and its scripts are attached to the container
itself [likely]. No error text is written.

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

Units with different instances never join into one stack. Plain units, with no number, stay in the
plain stack. A plain unit has no instance, so nobody hears `OnEquipped` for it. When it is dropped
in the world, its new reference gets a new instance and `OnInit`.

One number covers a whole stack of several units in two cases only:

- the added units bring an owner, or a condition below full, as a leveled list entry with owner data
  does;
- a placed reference that is itself a stack is picked up or added.

The units of such a stack share one instance:

| What happens | Who keeps the instance | The other units |
| --- | --- | --- |
| Some units are taken, moved, or dropped | The taken units, with the number, the variables, and the timers | No script: no events, no `OnInit` |
| Some units are used up or removed | It goes with the removed units and ends | No script |
| The whole stack is moved | It moves with the stack | None are left |
| One unit is equipped, tempered, or enchanted | The stack splits into that unit and the rest, and both share the one instance | They still have it |

`OnEquipped` goes to the shared instance. The stack is not split at the equip when the count is 1,
for ammunition, and for some thrown weapons.

The step that gives numbers counts such a stack as one copy. So a stack of N units gets N - 1 extra
numbered copies, and the stack keeps its count.

## A load

The game first clears all instances and attaches the scripts of the loaded records again, with their
properties. Then it reads the save over them. Variables are matched by name. The rule is the same
for the scripts of quests, references, aliases, and effects.

| Change between the save and the load | Result |
| --- | --- |
| A variable or property is new | It keeps the value of the fresh instance: the plugin's property value, or the script's start value |
| A variable is gone | Skipped, with a [log line](papyrus-log.md#script-data-from-a-save) |
| A variable has another type | Skipped, with a log line. It keeps its fresh value |
| The script file is gone | No instance is made, and variables of that type are cleared, with log lines |
| The file is there, but the record no longer has the script | The instance is made from the save and attached |
| The form or reference of an instance is gone | The instance is made, with no log line. Nothing reaches it through its object |
| A value names an instance that the save does not hold | `None`, with a log line |
| A value of a waiting call cannot be restored | The whole [chain of calls](papyrus-log.md#a-chain-that-does-not-come-back) is thrown away |

- An object that is not in memory at the load has no fresh instance from its record. A new property
  then has the script's start value. [likely]
- Registrations and waiting calls of an effect script are saved under the actor and the number of the
  effect, and they come back with it. They are lost when the effect cannot load: its spell or the
  effect in it is gone, its archetype changed, or the actor is gone.
- An effect that its conditions kept inactive at the save has no instance, so nothing is kept.
- **A variable that names an active effect** is saved as the actor and the number of the effect on
  that actor. The saved effects keep their numbers, so the variable names the same effect again.
  When the effect did not come back, calls on the variable fail. [likely]

**Gear.** The first test is the same for every actor, the player too: when the body already shows
any worn item, nothing is put on and no event comes. A forced refresh skips this test. For an NPC
whose body shows nothing, the time of the build decides:

| The body is built | The NPC |
| --- | --- |
| While the load runs, and the save holds a changed inventory for it | Keeps the saved gear, with no event |
| While the load runs, without one | Is dressed and equipped from its record |
| After the load, living | Is dressed again: the gear is taken off, picked, and equipped, worn enchantments are cast again, and `OnObjectEquipped` is sent |
| After the load, dead with a changed inventory | Is left as it is |
