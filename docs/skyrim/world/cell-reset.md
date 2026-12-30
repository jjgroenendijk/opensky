---
type: Game Behaviour
title: Cell reset
description: When a cell the player left returns to its plugin state, what resets, and what is kept.
tags: [engine, world-state, papyrus]
---

# Cell reset

A cell the player left long enough ago returns to its plugin state when the player enters it
again. Source: the Creation Kit wiki page "Cell Reset"
(<https://ck.uesp.net/wiki/Cell_Reset>).

## When a cell resets

When a cell stops being resident, the game stores the game hour on the player, one entry per
cell. When the cell next joins the world for the first time, the entry is used up. The cell
resets when the time away is more than:

| Case | Setting | `Skyrim.esm` value |
| --- | --- | --- |
| The cell's location is not cleared | `iHoursToRespawnCell` | 240 (10 days) |
| The cell's location is cleared | `iHoursToRespawnCellCleared` | 720 (30 days) |

A location is cleared when a script called `SetCleared` on it (the `cleared` flag of
[script state](../scripting/papyrus-script-state.md)). The location is the cell's `XLCN`. The game
also clears a location when its bosses die ([cleared locations](../quests/cleared-locations.md)).

**A cell with an encounter zone** uses the clock of the zone and not its own. The zone keeps the
hour at which the player left it. When the player enters any cell of the zone after more than 240
hours, or 720 when the location of the zone is cleared, the zone notes this hour as its reset. A
cell of the zone resets when the player left the cell before that hour.

Example: the player leaves one room of a dungeon at hour 100 and the dungeon at hour 120. They come
back at hour 350. The dungeon was away for 230 hours, so nothing resets, not even the room.

The zone is the cell's own, else the worldspace's. The parent worldspace is not asked. The "no zone"
record stops the search, and the cell then uses its own clock.

A cell does not reset when its encounter zone (`CELL XEZN`) has the ECZN "Never Resets" flag
(`DATA` flags bit 0x01). For an exterior cell the zone of the worldspace is `WRLD XEZN`.

## What resets

For each reference in the cell, the game drops these runtime changes: death, actor values,
combat state, inventory, open state, lock, deletion, position, relocation, harvest, and
tempered copies. So a creature respawns with full health, a container refills, a door shuts, a
taken item is back, and a harvested plant grows back
([interaction](interaction.md#grow-back)). A refilled container holds plain copies
again, so the quality of the tempered copies left in it is gone.

A reset does not lock a load door again. Only a door with no teleport link is locked again. A quest
item changes what happens to an inventory ([quest items](#quest-items)).

These are kept, as the wiki lists:

- The enable state.
- A reference created at runtime, such as one from `PlaceAtMe`.
- A reference with the REFR or ACHR header flag 0x40000000 ("No Respawn").
- An actor whose base has no ACBS "Respawn" flag (bit 0x08).
- A container whose base has no CONT "Respawns" flag (`DATA` flags bit 0x02). A plain chest
  keeps what the player put in it.

A reference with its own encounter zone, different from the cell's, follows its own zone. A dead
actor counts by the hour it left the loaded area itself.

| Actor at a reset | Result |
| --- | --- |
| Dead, due, respawns | Alive at its editor place |
| Dead, due, Starts Dead | Stays dead, with a new inventory |
| Dead, due, does not respawn | Removed |
| Dead, not due, gone from the loaded area for more than 24 game hours, not Starts Dead | The body is removed |
| Alive, does not respawn | Nothing changes |

The two removals leave out an actor that is a quest object, holds a quest item, or started disabled.
A reference from a plugin that a script deleted comes back when it passes the respawn test [likely].

When the reset resurrects an actor with a Unique base (`ACBS` flag 0x20), the death count of that
base goes down by 1, also when the actor was alive. An actor is resurrected when its base respawns
or when a levelled actor is picked again, and it does not Start Dead. The [timed
respawn](../actors/timed-respawn.md) of a dead actor outside the loaded area does the same, by its
own rules: its time counts from when the actor left the loaded area, it leaves the actor where the
body lies, and it sends no `OnReset`. A dead actor that does not respawn is only removed, so its
count stays.

## Quest items

A quest item here is one that a quest alias holds. A container or actor that holds one still
resets: its lock, state, and so on reset as normal. Only the inventory is different:

- With a quest item inside, only the items that came from leveled lists are removed and rolled
  again. Everything else stays, also the quest item.
- Without one, the whole inventory is dropped and built again from the record.

A dead actor that does not respawn, or a dropped item made at runtime, is not removed when it is a
quest object or holds a quest item. Example: a chest holds a quest letter and gold from a leveled
list. After a reset the letter is still there, and the gold is rolled again.

## A script reset

Papyrus `Cell.Reset` flags a cell, interior or exterior, loaded or not. The cell resets on
its next load, whatever the clock and the encounter zone say
(<https://ck.uesp.net/wiki/Reset_-_Cell>). Leaving the cell again keeps the flag. This reset also
deletes references made at runtime, unless a quest needs them.

## A script reset of one actor

Papyrus `Reset` on an actor does not look at the respawn flags, the encounter zone, the clock, or
quest items. The script waits until the game has done these steps:

1. A levelled actor goes back to its original base record.
2. Its 3D is taken away, and the actor is resurrected, also when it is alive.
3. It goes to its editor position, rotation, and cell, when it is persistent or its editor cell is
   loaded. Otherwise it stays where it is.
4. In a loaded cell its 3D loads again.

The resurrect step clears the death state and lost limbs. It heals the Health damage and no other
value. An [ash pile](../scripting/papyrus-activation.md#ash-piles) stays, and it keeps its link to
the actor: using the pile uses the living actor. Enabling or disabling the actor does the same to
the pile in the same call. When the actor fades out, both are disabled at the end of its fade. The
pile carries a mark that says it is the pile, so this goes from the actor to the pile and never
back. A script must remove the pile. A cell reset that resets or removes the actor does disable and
delete the pile. The resurrect step ends the effects of spells, powers, potions, and scrolls;
abilities, diseases, and worn enchantments stay. It ends bleedout and sets the ground tilt to 0. It
removes the crimes against the actor, reported or not, and its anger and alarm. When no other crime
is left, the faction's "player is an enemy" mark goes too; the bounty stays. It builds the inventory
and the outfit again from the record, so extra items and tempered copies are gone. It has no step
that ends the combat of a living actor. A Unique base (`ACBS` flag 0x20) has its death count lowered
by 1 at every `Reset`, also when the actor lives. The count has no lower limit: a unique actor that
never died reads -1 after one `Reset` and -2 after two. Any other base keeps its count. The disabled
state, factions, relationship ranks, script values, keywords, and links stay.

With a target:

- A living actor gets steps 1 and 2, and then only the target's X, Y, and Z. Its cell, worldspace,
  and rotation do not change, so a target in another cell gives a wrong place.
- A dead actor moves to the target's position and cell, and is then resurrected. A body with 3D
  first fades out in 0.5 s from its present opacity, and the script does not wait for the fade. The
  actor moves at the next AI update after opacity 0, and the new body fades in over 0.5 s. When the
  actor leaves the High level during the fade, because the player went through a load door for
  example, its next update does the rest at once, with no fade.

A save during that fade out keeps the resurrect and loses the move. After the load the body lies
dead at its old place, and a moment later it stands up alive there, not at the target. The save
holds the waiting reset, the opacity, and the direction of the fade, so the fade goes on from there.
The target does not come back to the waiting reset. Example: the
console command `recycleactor <target>` on a dead bandit does the same fade, resurrect, and move. A
save made in the same frame loads with a living bandit at the old place. This was tested with the
command only, not with a script's `Reset`.

When the body's cell is not loaded after the load, the reset is done at once, with no fade, and most
likely at the old place too. One rare case can most likely differ: a present package that is not
made from a template and has one target reference of its own. The game may then take that reference
as the target. For an actor without a waiting reset, a load turns a fade out into a fade in.

A second `Reset` can come during the fade. With a target, the fade goes on and only the target
changes. Without one, the actor is resurrected at once at its editor place, and fades in from its
present opacity.

An actor that Starts Dead (`ACHR` header flag 0x200) is not resurrected. It keeps its inventory and
only moves. Its body fades too.

| | Cell reset | Papyrus `Reset` |
| --- | --- | --- |
| Needs a base that respawns | Yes | No |
| Actor values | All changes are cleared | Only the Health damage |
| Starts Dead actor | Gets a new inventory | Only moves |
| Sends `OnReset` | Yes | No |

## Scripts

A reset reference's scripts start again with fresh variables. `OnInit` runs again, then `OnReset`
(<https://ck.uesp.net/wiki/OnReset_-_ObjectReference>). The wiki says the order of `OnReset` and
`OnCellLoad` is undefined. The reset of a script waits until no function holds its lock. A waiting
call gives up the lock, so the reset can happen [during the
wait](../scripting/script-lifetime.md#a-waiting-call).
