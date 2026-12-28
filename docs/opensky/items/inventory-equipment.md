---
type: Subsystem
title: Inventory and equipment
description: The item loop from take to save, why items are only created by grants, how ownership is
  reported, how appearance skips are counted, and how hands are filled.
tags: [engine, inventory, equipment, app-ui]
---

# Inventory and equipment

The game's rules for what an NPC wears, hands, and carry weight are on [the Skyrim
page](../../skyrim/items/inventory-equipment.md).

This page covers how the item systems work together as one game loop: walk to an item, take it,
open a container, move items, equip, buy, sell, drop, save, and load. The parts are on their own
pages:

- item and container records: [item records](item-records.md);
- the inventory component: [runtime state](../saves/runtime-state.md);
- taking and dropping world items: [interaction](../world/interaction.md);
- the menus: [inventory menu](../ui/inventory-menu.md) and [barter](barter.md).

## The loop

Each step is one runtime call.

| Step | What must hold |
| --- | --- |
| Grant | The only step that creates items, and it says so |
| Take | The item enters an inventory. The reference is deleted in its own cell |
| Transfer | Both sides change. The total across them does not |
| Equip | The equipped set is written to the actor's cell. A piece in a used slot replaces the old one |
| Buy | Gold moves one way and the item the other, in one write |
| Sell | The merchant pays less than it charged. Gold is still kept whole |
| Drop | One item leaves the player. One spawned reference appears |
| Save | The whole change set is written, with the key counter |
| Load | A new world state ends up in the same state |

Nothing is created or destroyed after the grant. A container's starting contents come from its
`CNTO` list, which can resolve a leveled list. So the totals are read from the data, not assumed.

A refusal writes nothing. A merchant with no gold still sells. A player who cannot pay keeps
their gold. Equipping an item the owner does not hold is a typed failure, and the equipped set
does not change.

## Stacking

A stack is keyed by the base FormID and the stolen flag, so stolen and honest copies of one item
are two stacks. The menu shows them as one row. A copy can also differ by its temper level, its
trapped soul, its enchantment charge, or an enchantment made at a table. Those live in a separate
list per item ([item copies](item-copies.md)); copies not in the list are plain.

## Grants

A grant is a developer control. The real game has no such thing. The loop needs a known item in
a known inventory before it can move one, and searching the world for one cannot be repeated. A
grant is the plain "add to inventory" call, so it reaches the change log, the dirty counts, and
the save exactly like a taken item.

A grant is refused, with a message, for:

- a count of 0 or less;
- a form no loaded plugin describes. An unknown form has no weight, value, or name, so it would
  add a number the data never gave.

A grant goes to the player or to the open container. A merchant is a container too, so granting
into an open merchant chest adds to its stock.

## Ownership

`XOWN` and `XRNK` are decoded on each reference. For the crosshair target, OpenSky works out
whether taking it would be theft for the player now. This uses the reference's owner, the cell's
owner, and the player's faction ranks. It also shows the bounty if someone sees the take. See
[crime and bounty](../crime/bounty.md).

There are four answers. None is left blank:

- no target;
- a target no one owns: taking it is not theft;
- a target with an owner the player may use: also not theft;
- a target the player may not use, with the faction rank if one is set and the bounty. An owner
  that comes from the cell says so, because the reference itself names none.

A null `XOWN` means no owner. It does not mean "owned by form 0".

## Appearance skips

An equipped piece can take a slot and draw nothing. Without a record of that, it would look the
same as an equip that did nothing. So every skip for every built actor is counted, whether the
actor draws or not, as `ACHR <id>: <reason> (<subject>)`. The cell load summary carries the list.

Only appearance skips are listed. The other skip kinds are about loading files, and the failure
counts already cover those. Mixing them would make a missing NIF look like an appearance choice.

The list is not part of the cell's exact count of drawn and failed items. An actor whose skin
torso is hidden by a cuirass draws correctly and still reports a skip. Counting that as a failure
would be wrong, because it is the outfit working.

The skips for one actor are found by filtering the loaded cells' lists by the prefix `ACHR <id>:`,
with the trailing space. A cell has few actors, and a rebuild rewrites the whole list. A separate
map per actor would be a second structure to keep in step, for no gain.

## What an NPC wears

`InventoryCoordinator.GearRoutine` dresses an NPC. The starting set of an untouched NPC comes from
the same picks: its outfit and its best carried weapon
([carried items](../actors/actor-resolution.md#carried-items)). A reset or respawn drops the stored
inventory, so it gives that set again. An actor whose record places it dead starts with its outfit
and no weapon.

| Moment | Where |
| --- | --- |
| Armour or a weapon that is not bound moves between the player and a teammate | The trade menu, the gift menu, and the script item natives |
| A script adds an item to a living NPC | The script item natives |
| A script takes an item that a loaded NPC wore | `dressWaitingActors`, in the next world tick |
| A teammate is reset | `dressWaitingActors`, in the next world tick |
| A script changes the outfit | `scriptSetOutfit` |
| A cell loads with a living actor that wears nothing | `CellAttachStep.bareActors` |

A pickpocket or a gift from an actor that is no teammate does not run the routine. The actor then
only takes its best remaining weapon when its weapon hand is empty. `RemoveAllItems` runs neither.

A held piece is a copy with the [mark of the outfit](item-copies.md#outfit-marks). An item of the
outfit that came another way is no piece. Example: a guard with a bought steel helmet and no marked
piece gets the whole guard outfit again.

For each run, `TeammateGearScorer` gives each held item its numbers for that actor: the armour
rating with temper, skill, and perks, the skill factor of a weapon, and the gold value. The catalog
then only compares numbers. The items of the actor's own records come first; anything else counts
as given.

## Budgets

The loop adds no budget of its own. The cell build and fly budgets check a cell whose actor wears
a runtime equipped set. With a menu open, every simulation clock moves by zero, so a paused frame
does no animation, audio, or script work.

## Hand occupancy

A weapon whose `ETYP` resolves to nothing takes the right hand and is counted as unresolved. So
a load order with many misses is visible, not quietly plausible.

## Spells in hands

A readied spell fills a hand too, but it does not go through the equipment runtime. Equipment
refuses anything the owner does not hold. That refusal guards against items from nowhere. A
spell is never held: it has no stack, no weight, and no item entry. Widening the refusal for
spells would drop the guard for every other caller.

The spellbook runtime owns readied spells in its own component. The two sides share only the
hands:

- Readying a spell unequips the weapon or shield in that hand.
- After an item is equipped, the spellbook empties every hand a worn item holds.

The slot table keeps `BothHands` and `EitherHand` apart for spells, and still gives the
one fixed answer for weapons. Casting is on the [magic](../magic/active-effects.md) page.

## Carry weight

The check runs every frame,
so dropping an item or raising the actor value lifts the state at once.
