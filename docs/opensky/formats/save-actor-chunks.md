---
type: Save Format
title: OpenSky save chunks — actors
description: Payload layouts of the AVAL, AVDM, AVOV, DETH, CBTS, DLGS, DLGT, AEFF, ECHG, SPLB, PRKS,
  PLVL, PLGD, PTRN, FCTN, RELS, RELF, CRIM, STOL, TMPR, ICPY, CRVG, CPOT, INGK, FAVS,
  ENCK, PKRN, PKFN, PKUN, and PKTR chunks in an .osav save.
tags: [format, save, world-state, actors, magic, crime]
---

# OpenSky save chunks: actors

These chunks hold actor state in an `.osav` file. The container, the key and cell encodings,
and the error rules are on [OpenSky save](save.md). The rules listed on
[save chunks: world and scripts](save-world-chunks.md) apply here too: a
uint32 entry count first, no chunk when empty, sorted entries, and checked counts.

A common rule: the save stores what the session did, not what the records say. Anything the
records can give again (maximum values, hostility, offered topics) is worked out again on
load. So a save made with a different load order follows the new records.

## AVAL: actor values

One entry per actor whose health, magicka, or stamina is not full: key, cell, then float32
health, magicka, and stamina (current values). Maximums are not stored; they come from the
RACE, CLAS, and NPC_ records ([actor values](../progression/actor-values.md)). A value that is
negative or not finite becomes 0. Minimum entry size: 20 bytes.

## AVDM: imported damage

One entry per actor an imported Skyrim save left damaged: key, cell, then float32 health,
magicka, and stamina damage, each 0 or more. The actor value runtime takes it off the actor's
derived maximums until it first writes the actor's values, and then drops it
([ESS import](../saves/ess-import.md)). A value that is negative or not finite becomes 0.
Minimum entry size: 20 bytes.

## AVOV: actor-value overrides

One entry per actor with any of the 164 actor values changed: key, cell, uint32 value count,
then value records in ascending index order:

| type | field | notes |
| --- | --- | --- |
| int32 | index | vanilla actor-value table index |
| float32 | baseOffset | distance from the base the records give |
| float32 | permanent | permanent modifier |
| float32 | damage | damage modifier, never positive |

`baseOffset` is a distance, not a value, so a changed race or level moves the base and the
session's change stays on top. The temporary modifier is not stored: the magic effect that
made it makes it again (`AEFF`), and storing both would double every buff.

`AVOV` replaced an older tag, `AVGN`, which stored absolute values. The shapes are the same
and the meanings differ, so a new tag was needed. An `AVOV` entry needs an `AVAL` entry for the
same actor; without one it is dropped. An index outside the table is dropped. Sizes: 12
bytes minimum per entry, 16 per record.

## DETH: deaths

| type | field | notes |
| --- | --- | --- |
| key, cell | | the actor |
| uint8 | isDead | non-zero when dead |
| uint8 | wasLooted | non-zero once the corpse was searched |
| uint8 | present | non-zero when a resting transform follows |
| bytes | resting | position, rotation, scale as in an `RDLT` transform |
| uint8 | cut | 0 none, 1 cut off, 2 only the decapitation armour (gore off); any other value fails the load |
| string | severed node | when the cut is 1: the node, such as `NPC Head [Head]` |
| uint8 | present | non-zero when the cut head's resting transform follows |
| bytes | head resting | position, rotation, scale as in an `RDLT` transform |

A corpse that was still falling has no resting transform, so it does not reload in the air.
The same holds for a cut head. Minimum entry size: 13 bytes.
Only the root transform is stored, not the bone pose. A reloaded corpse lies in the rest pose
([ragdoll](../physics/ragdoll.md)).

## CBTS: hostility

Key, cell, and a uint8: 0 neutral, 1 hostile. An actor made neutral again is still written,
or it would reload angry. An unknown byte reads as neutral, so a newer build can add a
value. Whether the player is in combat is not stored; it follows from which actors are
hostile and alive ([combat](../combat/loop.md)). Minimum entry size: 9 bytes.

## DLGS: dialogue

One entry per `INFO` that was said: the INFO key and a uint32 said count. No cell, because an
INFO is a base record. A count of 0 is never written and is dropped on read. The offered
topics are not stored ([dialogue](../dialogue/runtime.md)). Minimum entry size: 11 bytes.

## DLGT: dialogue reset days

One entry per said `INFO` with a reset time: the INFO key, a uint32 speaker count, then per
speaker its key and a float64 `GameDaysPassed` day, in key order. A non-finite day is dropped,
and so is an entry `DLGS` does not name. Without the chunk, a line does not wait for its reset
time. Minimum entry size: 11 bytes; one speaker: 15 bytes.

## AEFF: active magic effects

Key, cell, uint32 effect count, then effects:

| type | field | notes |
| --- | --- | --- |
| uint64 | sequence | per-actor application number, ascending |
| uint32 | sourceKind | 0 potion, 1 ingredient, 2 spell, 3 enchantment |
| key | sourceRecord | the ALCH, INGR, SPEL, or ENCH |
| key | effect | the MGEF |
| optional key | caster | presence byte, then the key |
| uint32 | mode | 0 held modifier, 1 paid over time, 2 held with no timer, 3 paid with no timer |
| uint8 | detrimental | 1 when the magnitude is taken off |
| float32 | duration | seconds, from `EFIT` |
| float32 | taperWeight | the `MGEF` taper weight, 0 for none |
| float32 | taperCurve | the `MGEF` taper curve |
| float32 | taperDuration | seconds the effect goes on after `duration` |
| float32 | elapsed | seconds since it started |
| uint32 | endMark | `0xFFFFFFFF` when the end of its cast ends the effect, else 0 |
| uint8 | asleep | 1 while the conditions of the entry fail |
| optional key | stackKeyword | the no-stack keyword |
| uint32 | valueCount | records that follow |
| bytes | values | per record: int32 index, float32 magnitude, float32 applied |

`elapsed` is stored, not the time left, so a reloaded effect shows the same total duration.
`applied` is how much of the temporary modifier each effect owns, so the modifier is rebuilt from it
([magic](../magic/active-effects.md)). No cast goes on after a load, so an effect with the end mark
ends in the first step. A value that is not the mark means no mark. Instant effects are not stored;
their result is already in `AVAL` and `AVOV`. An unknown `sourceKind` or `mode` is `invalidValue`. An
effect with no duration or no values is dropped. Sizes: 12 bytes minimum per entry, 62 per effect,
12 per value.

## ECHG: enchanted items

Key, cell, then a uint32 charge count with charge records (uint32 item FormID, float32 charge
left), then a uint32 worn count with groups (uint32 item FormID, uint32 sequence count, then
uint64 `AEFF` sequence numbers). All lists ascend.

The item is its base FormID, as in `INVN`. So two copies of one enchanted weapon share one
charge ([magic](../magic/item-enchantments.md)). The worn groups say which `AEFF`
effects each worn item owns, so taking it off removes them. A charge that is negative or not
finite becomes 0. A sequence that names no effect removes nothing. Sizes: 16 bytes minimum
per entry, 8 per charge, 8 minimum per worn group, 8 per sequence.

## SPLB: spellbooks

One entry per actor with a changed spellbook: key, cell, then

| type | field | notes |
| --- | --- | --- |
| uint32 + keys | known | the spells the actor knows |
| uint32 + keys | readBooks | the spell tomes already read |
| optional key | leftHand | presence byte, then the readied spell |
| optional key | rightHand | presence byte, then the readied spell |
| uint32 + pairs | spentPowers | per pair: the power's key and an int32 game day |

A spent power's day says when it can be used again ([spellcasting](../magic/spellcasting.md)). A
cast in progress is frame state and is not saved. Every list is sorted, so an unchanged
spellbook writes the same bytes. Sizes: 21 bytes minimum per entry, 7 per key, 11 per spent
power.

## PRKS: perks

Key, cell, uint32 perk count, then one key per owned perk. Ranks come from the perk's `NNAM` chain,
and perk abilities are built again on load, so neither is stored ([perks](../progression/perks.md)).
A perk the load order no longer has is kept, so removing a plugin keeps progress. Sizes: 12 bytes
minimum per entry, 7 per key.

## PLVL: player level progress

One entry per actor past level 1: key, cell, then uint32 level, float32 banked experience,
uint32 perk points, uint32 owed attribute picks, uint32 skill increases this level, and a
uint32 count of int32 attribute picks made. A pick is the actor value index of health,
magicka, or stamina; any other index is dropped. The points a pick gave live in `AVOV`.
Every field is clamped on load ([character leveling](../progression/character-leveling.md)). Sizes:
31 bytes minimum per entry, 4 per pick.

`PLVL` entries have no length, so a new field cannot be appended without breaking older
readers. New progress fields go in sibling chunks instead, merged onto the `PLVL` entry of
the same key. A key with no `PLVL` entry gets a fresh progress that holds only that value.

## PLGD: legendary skills

Key, uint32 row count, then rows of int32 skill index and uint32 count: how often the skill
was made legendary ([skills menu](../ui/skills-menu.md)). A row whose index is not a skill
is dropped. Sizes: 11 bytes minimum per entry, 8 per row.

## PTRN: training sessions

Key, then a uint32: the training sessions bought since the last level-up. Minimum entry
size: 11 bytes.

## FCTN: factions

Key, cell, uint32 membership count, then memberships: the FACT key and an int8 rank. The rank
is signed as the `NPC_` `SNAM` rank is (xEdit `itS8`), and vanilla uses negative ranks. A
repeated faction keeps its last rank. The memberships keep the order the actor joined them in,
because the [vendor walk](../items/vendor-factions.md) reads them in that order. A faction that
the load order no longer has is kept,
because removing a plugin must not delete progress. Hostility is not stored here
([combat](../combat/loop.md)). Sizes: 12 bytes minimum per entry, 8 per membership.

## RELS: relationships

Key, cell, uint32 override count, then overrides: the other actor's key and an int8 rank, 4
down to -4. The rank is the signed `GetRelationshipRank` number, not the `RELA` `DATA` word
([relationships](../actors/relationships.md)). A rank outside -4 to 4 is kept. Both actors of
a pair store the row. Sizes: 12 bytes minimum per entry, 8 per override.

## RELF: relationship favour

Key, uint32 row count, then rows: the other actor's key and an int8 rank. The rank is the one the
pair held when it first reached Friend (1) or higher. The item allowance reads the current rank
instead ([crime](../crime/bounty.md)). A sibling of `RELS`, because `RELS` overrides have a fixed
layout. A row with no `RELS` override is dropped on load. Sizes: 11 bytes minimum per entry, 8 per
row.

## CRIM: crime

Key, cell, uint32 row count, then rows:

| type | field | notes |
| --- | --- | --- |
| key | faction | the crime faction |
| int32 | gold | bounty; never negative |
| uint32 x 7 | counts | theft, pickpocket, assault, murder, trespass, escape, werewolf |

The counts are read by position, so a build that adds a crime kind reads it as 0 from an
older file. Counts are stored beside the gold because a crime nobody saw adds a count but no
gold ([crime](../crime/bounty.md)). A negative value becomes 0. A faction the load order no
longer has is kept. Sizes: 12 bytes minimum per entry, 39 minimum per row.

## STOL: stolen goods

Key (the owner), uint32 row count, then rows of uint32 item FormID and int32 stolen count.
No cell. `STOL` is applied after `INVN`, because it splits the totals `INVN` holds. A row
for an owner with no inventory is dropped, and a stolen count above the total is cut to the
total. Sizes: 11 bytes minimum per entry, 8 per row.

## TMPR: tempered copies

Key, cell, uint32 item count, then per item: uint32 FormID, uint32 level count, and one
int32 quality level per improved copy, in the order the copies came. Items ascend. A level of 0 or
less is dropped. More levels than the owner holds copies is kept; a reader uses only as
many levels as there are copies ([crafting](../items/crafting.md)). An older build skips the
chunk and every copy reads plain. Sizes: 12 bytes minimum per entry, 8 per item, 4 per level.

## ICPY: item copies

Written only for an owner whose last distinct copy is gone, or with a copy that holds more than a
level: a soul, a charge, a made enchantment, a name, a poison, quest text data, an owner, a
reference, an outfit, or the chosen mark ([item copies](../items/item-copies.md)). Key, cell, uint32
item count, then per item: uint32 FormID, uint32 copy count, and per copy an int32 level, a uint8 soul,
and a uint8 flags byte. Flag 1 adds a float32 charge, flag 2 a uint32 enchantment FormID, flag 4 the
name as a string, and flag 8 a uint32 poison FormID and an int32 doses left. Flag 16 marks the
chosen copy and adds nothing. Flag 32 adds the quest text data: the uint32 `MESG` FormID or 0, the
uint32 quest FormID, and the uint32 run. A save from before flag 32 has none, and its carried books
show their text as written. Flag 64 adds the owner: a uint32 `NPC_` or `FACT` FormID and the uint32
middle word of `COED`. Flag 128 adds the reference the stack was: a key and an int32 count. All
eight flags are now in use.

After the last owner comes the outfit part, only when a copy has an outfit: a uint32 count, then per
mark four uint32 values. They are the place of the owner in this chunk, the item's FormID, the place
of the copy in that item's list, and the `OTFT` FormID. An older build does not read this part, and
a save without it has no marks. A mark that names a missing copy is skipped.

Then comes the script part, only when a copy has a [script key](../items/item-copies.md#scripts): a
uint32 count, then per mark the same three places and the key. The outfit count is written before it,
even when it is 0.

The same owner also gets a `TMPR` entry with its levels, so an older build keeps the quality. On
load `ICPY` is merged after `TMPR` and replaces that owner's state. An entry with no item is kept on
load: it says that every copy of the owner is plain. Sizes: 12 bytes minimum per entry, 8 per item,
6 per copy, 16 per outfit or script mark.

## CRVG: violent crime gold

Key, uint32 row count, then rows of the faction key and int32 violent gold. A bounty has a
violent part and a non-violent part. `CRIM` holds the sum; the non-violent part is the sum
minus this value. An older build skips `CRVG` and reads all gold as non-violent. Only rows
with a violent part are written. A violent part above the total is cut to the total, and a
row for a faction with no `CRIM` row is dropped. Sizes: 11 bytes minimum per entry, 11 per
row.

## PKRN: places in packages

Key, cell, a uint8 flight (0 for an actor that does not fly, 1 for a dragon on the ground, 2 for one
in the air), and a uint8 package flag. When the flag is 1 the package follows: its uint32 `PACK`
FormID and three lists, each with a uint32 count first.

| List | Row |
| --- | --- |
| running steps | uint32 tree node, uint32 patrol marker, uint8 walks back, uint8 waits, uint8 timer flag, float32 seconds when the flag is 1 |
| branches that go on in the next update | uint32 tree node, uint32 child |
| failed steps that run again | uint32 tree node |

Tree nodes count from 0 in the order of the package record. The place is used only when the actor
picks the same package after the load
([packages in a save](../ai/package-schedules.md#in-a-save)). A save without this chunk starts every
package again. Sizes: 10 bytes minimum per entry, 11 minimum per step, 8 per branch, 4 per failed
step.

## PKFN: what a Find found

For each package in `PKRN` with a filled object list: the key, a uint32 list count with the lists,
and a uint32 step count with rows of uint32 tree node, uint32 place in the list, and uint32 things
taken. A list is the uint8 data input that holds it and a uint32 count, then its rows:

| Type | Field |
| --- | --- |
| key | the thing, or its holder |
| uint32 | FormID of the item in the holder, 0 for a thing in the world |
| uint32 | count |
| uint8 | where the thing is: a `PackageFind.Place` |

A load leaves out a row with a place this build does not know. Sizes: 15 bytes minimum per entry, 5
minimum per list, 16 minimum per row, 12 per step.

## PKUN: walks of unloaded actors

For each package in `PKRN` whose actor was in no loaded cell, the key, then:

| Type | Field |
| --- | --- |
| place | where the actor stood when the package began |
| uint8 | walk flag. When it is 1: a place for the goal, a float32 radius, a uint32 point count, and per point a place and a uint8 that is 1 behind a load door |
| uint8 | update flag. When it is 1: a float64 with the game second of the actor's last update |
| uint8 | 1 when the actor runs |

A place is a cell, the worldspace as a string (empty in an interior), three float32 coordinates, a
float32 radius, a uint8 flag with a float32 heading, and a uint8 reference flag. When that flag is
1, a key, a uint8 `PackagePlaceReference.Kind`, and one more flag with a heading follow. The path has
only the points still ahead. With none, the search had not run at the save, and the actor's first
update after the load asks for it. Sizes: 35 bytes minimum per entry, 25 per place, 26 per point.

## PKTR: trees of packages

For each package in `PKRN` the key, a uint32 number of nodes in the tree, a uint8 that is 1 when the
package is completed, and a uint8 that is 1 when its tree is over. Lists follow, each with a uint32
count first:

| List | Row |
| --- | --- |
| Sequences | uint32 tree node, uint32 present child |
| Simultaneous branches | uint32 tree node, and a list of the uint32 children that run |
| Random branches | uint32 tree node, and a list of the uint32 children that ran since the shuffle |
| steps that succeeded and stay | uint32 tree node |
| steps that are done for now | uint32 tree node |
| waiting children that never ran | uint32 tree node |
| waiting steps | a running step as in `PKRN` |
| barrages of a UseWeapon | uint32 tree node, uint32 barrages done, uint32 attacks left |
| sandboxes | see below |

A sandbox has these fields. An activity is the text of its `SandboxActivity` case.

| Type | Field |
| --- | --- |
| uint32 | tree node |
| uint8 | activity flag. When it is 1: the activity as a string (empty on the walk to its place), float32 length and float32 rest in game hours, the use of the seat as a string, a uint8 flag with a seat, and a uint8 flag with a marker |
| list | what the actor picks from: a uint8 that is 0 for a seat and 1 for a marker, and that object |
| float32 | the real seconds the list still serves |
| list | the keys of the objects without weight |
| list | an activity as a string and its uint32 weight |
| uint8 | flag with a float64: the game hour of the last count |
| uint8 | flag with a float64: the day of the meals |
| uint8 | flag with a float64: the start of the last meal or night that made the actor pick |
| list, list | the meals and the nights: float64 start and float64 end, in game hours |

A seat is a key, a uint32 index, a uint32 animation type, and a uint8 that is 1 for special
furniture. A marker is a key and three float32 coordinates. A save without this chunk goes on with
the running steps only. Sizes: 49 bytes minimum per entry, 32 minimum per sandbox.

## CPOT: created potions

Key (the player), cell, uint32 potion count, then per potion: uint32 FormID, the name as a string
(uint16 length and UTF-8 bytes), a uint8 poison flag, an int32 value, uint32 effect count, and per
effect the uint32 `MGEF` FormID, float32 magnitude, uint32 area, and uint32 duration. Potions
ascend by FormID. The FormIDs are in mod index `0xFF` from `0xFF800000` up. After a load, each
potion goes back into the item index, so a carried potion keeps its name and effects
([alchemy](../items/alchemy.md)). Sizes: 12 bytes minimum per entry, 15 minimum per potion, 16 per
effect.

## INGK: known ingredient effects

Key (the player), cell, uint32 row count, then rows of uint32 `INGR` FormID and a uint8 with bit
`n` set when effect `n` is known, for the four effects of an `INGR`. Sizes: 12 bytes minimum per
entry, 5 per row.

## FAVS: favourites

Key (the player), cell, uint32 item count, then uint32 FormIDs in the order they were marked, then
a uint32 hotkey count with rows of a uint8 slot (1 to 8) and a uint32 FormID. Slots ascend. A
decoder drops a repeated item, a slot outside 1 to 8, and a hotkey for an item that is not a
favourite ([inventory menu](../ui/inventory-menu.md#favourites-and-hotkeys)). Sizes: 16 bytes
minimum per entry, 5 per hotkey.

## ENCK: enchanting

Key (the player), cell, uint32 known count and that many base enchantment keys, then a uint32 made
count and per made enchantment: uint32 FormID, the name as a string, float32 capacity, float32 cost
per use at the maker's skill, uint32 base count, and per base its key and a float32 power. Made
enchantments ascend by FormID, from `0xFF600000` up ([enchanting](../items/enchanting.md)). Sizes:
16 bytes minimum per entry, 18 minimum per made enchantment, 11 minimum per base.
