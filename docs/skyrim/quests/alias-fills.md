---
type: Game Behaviour
title: Quest alias fills
description: The rules of each quest alias fill type - where the reference or location comes from, which tests apply, and what a miss does.
tags: [engine, quests, aliases, conditions]
---

# Quest alias fills

This page belongs to [quest state](state.md), which says when aliases fill and in which order. The
search of a Find Matching Reference alias has its own page, [quest alias search](alias-search.md).
It also holds the [order of the tests](alias-search.md#order-of-the-tests) of every type.

A required alias that its fill type cannot fill stops the start.

## The reuse rule

"Allow Reuse in Quest" (alias flag `0x8`) is tested only by the fill types that pick from a list:
find matching reference, near alias, location alias reference, and find matching location. A pick
that another alias of the quest holds is dropped, and the game picks again. The alias stays empty
only when no candidate is left. The other fill types take a reference or location again without the
flag.

## Reference aliases

### Specific Reference

`ALFR` names the reference. The alias conditions run on it first.

- With "Allow Reserved", a reference that passes them is taken, also when it is deleted.
- Without it, the reference fails when another quest's alias reserves it. A deleted reference fails
  too, except an actor that is [due to
  respawn](alias-search.md#an-actor-that-is-due-to-respawn).

### From Event

The alias fills when the [story manager](story-manager.md) starts the quest: `ALFD` names the event
data member, and `ALFE` must be the event's code. The conditions run on the reference. Of the flag
rules, only the reserved rule applies.

### Unique Actor

`ALUA` names an `NPC_` base. The game fills the alias in these steps:

1. The alias conditions run once, with the player as subject.
2. The game looks for the actor among the unique actors in memory. Every actor whose base has the
   "Unique" flag joins that list when it is set up, and a persistent reference is always in memory.
   A deleted actor fails. The dead, disabled, and reserved rules apply. The destroyed mark is not
   tested.
3. When none is in memory, it searches the unique actor lists (`LCUN` and `ACUN`, without the
   entries that are taken out) of all `LCTN` records, in data order. The first entry with that base
   decides, also when a rule refuses it. The `LCUN` lists name the base of 2,741 of the 2,900
   aliases of this type in `Skyrim.esm`.

Example: no location list in the install names `Ralof` or `Hadvar`. Both are persistent references
with Unique bases, so step 2 finds them.

### Location Alias Reference

`ALFA` names a location alias and `ALRT` a location ref type (`LCRT`). The location alias must come
earlier in the list, as `Helgen` does in `MQ101`.

- The conditions run once, first, with the player as subject. An empty location alias fails.
- The candidates are the references of that type in the location's own `LCSR` and `ACSR` lists.
  Child locations are not searched. The data does not do it either: over all 766 locations of the
  install, each of the 10,806 entries is in exactly one location. Example: the references in the
  Bannered Mare are in the inn's location, not in `WhiterunLocation`.
- At load, the game puts the lists of all plugins for one location together, and `RCSR` takes
  entries out.
- The game compares an entry with its reference only when it sets the reference up in memory, and
  not at the fill. It does so only when the last plugin that holds the reference is not a master
  file, and only in the location that the reference's `XLRL` field names. Without `XLRL` nothing
  changes.
  - For a reference of a master file, the entry gets the present type and place. A reference that is
    deleted or has no location ref type loses its entry. A missing entry is added.
  - For a reference that no master file holds, an entry is added without a search for an old one.
  - An old entry in another location stays. So the reference can be a candidate in both.
- No script can change the type. A save does not hold the lists; each data load builds them again.
- The dead, disabled, reserved, and destroyed rules refuse a candidate unless the alias allows it. A
  dead one can be [due to respawn](alias-search.md#an-actor-that-is-due-to-respawn).
  The fill itself makes no test for a deleted reference.
- The pick is random, each candidate with the same chance.
- Until the real reference loads, a stand-in at the location's map marker takes its place.

Example: two `MQ101CartDriver` entries in `HelgenLocation` fill `ImperialSoldier01` and
`ImperialSoldier02` of the opening.

### External Alias Reference

`ALEQ` and `ALEA` name another quest and its alias. The alias takes the reference that the other
alias holds at that moment. The conditions run on the reference, and none of the flag rules apply.

- The game does not test the state of the other quest. A quest that prepares, starts, or stops
  gives its reference as a running one does. A stopped quest, or one that only waits in the queue,
  has empty aliases, so the fill fails for that reason.
- A miss of a required alias fails the start at once. The fill does not wait for the other quest,
  and nothing tries it again: `Start()` returns `false`, and a story event goes on to the next
  quest of the node. Only the [pass after a load](story-manager.md#start-game-pass) tries a
  start-game quest again.
- While the other quest prepares, its Create Reference alias holds only a stand-in. The fill takes
  it as a success. Most likely the alias is empty later, because no real reference belongs to the
  stand-in. This is concluded from the program and not seen in the game.
- A reference inside a container passes too. The game has no test for it.

`MQ101DragonAttack` takes `Alduin`, `Ralof`, `Hadvar`, and the prisoners from `MQ101` this way.

### Create Reference to Object

`ALCO` names the base and `ALCA` the target. The low 16 bits of `ALCA` name the alias to create at.
Bit `0x80000000` switches "create at" to "create in". `Skyrim.esm` has 630 such aliases: 441 create
at and 189 create in, and 365 of them create an `NPC_`. The Helgen headsman of `MQ101` is one.

- The conditions run once, with the player as subject. None of the flag rules apply. When the target
  alias is empty, this alias is empty.
- A leveled list is rolled during the fill, with the player's level and a count of 1. Only the first
  result is used. An empty roll fails the alias.
- The reference is made after all other alias references are ready and before the start-up stages.
  It is always one reference. It takes the position and angles of the target, also in a cell that is
  not loaded. When making it fails, the alias becomes empty, but the quest still starts.
- "Create in" puts one item into the inventory of a target that is a container or an NPC. The alias
  still holds the reference, so `GetReference()` returns it. With any other target the new reference
  stays placed there.
- "Initially Disabled" is applied last.
- While the quest runs, the reference is held and does not unload. [At the
  stop](start-and-stop.md#references-a-quest-created) it is not deleted.

`ALCL` changes which entry a leveled actor list rolls. The actor is made first, then the value is
stored on it, then the list is rolled again with that value. It counts only for an actor that comes
from a leveled list, directly or through its template. It has no effect on a fixed actor or on an
actor that only scales its level: the level is what the chosen `NPC_` gives. The value stays on
the reference, so a new roll after a cell reset uses it again.

| `ALCL` | Level | Multiplier | Which entries can roll |
| --- | --- | --- | --- |
| 0 | Easy | `fLeveledActorMultEasy`, 0.33 | Every entry at or below the roll level, as with "all levels" |
| 1 | Medium | `fLeveledActorMultMedium`, 0.67 | Only the highest entry level at or below the roll level |
| 2 | Hard | `fLeveledActorMultHard`, 1 | The same as medium |
| 3 | Very hard | `fLeveledActorMultVeryHard`, 1.25 | The next entry level above the roll level, else the highest entry level |
| 4 or more | None | 1 | The list's own "all levels" flag decides |

For 0 to 3, the last column replaces the list's own flag, also in nested lists. With "all levels"
the list's maximum level difference still counts, and a roll level above the highest entry is
lowered to that entry.

The roll level is the encounter level times the multiplier, with the fraction dropped. It is at
least 1 and has no upper limit. Without an encounter zone the encounter level is the player's level.
With a zone that already has a stored level, it is that level. Otherwise:

- Below the zone's minimum level, it is the minimum, unless the zone has "match PC below minimum
  level".
- Else it is $`L = L_\min + (L_\mathrm{player} - L_\min) \cdot m`$, where $`m`$ is
  `fLevelScalingMult`, 1. A zone maximum above 0 limits the result.
- The result is at least 1. The settings `iCalcLevelAdjustUp` and `iCalcLevelAdjustDown` are both 0.

Example: the player is level 20 and there is no zone. Easy rolls at 6, medium at 13, hard at 20, and
very hard at 25.

## Location aliases

Every type leaves out a deleted location.

| Fill type | Conditions | Reserved | Cleared | Reuse |
| --- | --- | --- | --- | --- |
| Find matching location | Yes | Yes | Yes | Yes |
| Specific location (`ALFL`) | No | Yes | No | No |
| Location of a reference alias (`ALFA`) | No | Yes | Yes | No |
| From event | Yes | Yes | Yes | No |
| External alias | No | No | No | No |

The cleared test is the check on [cleared locations](cleared-locations.md#checking-a-location), with
the whole game hour as its stamp.

### Find matching location

The candidates are all `LCTN` records, in data order. For each one the reserved test comes first,
then the cleared test, then the conditions. Their subject is a stand-in object. It has the candidate
as its location, and it stands at that location's world map marker. For a location without a marker
it stays at the marker of the last earlier candidate that has one and that passed the reserved and
cleared tests. Before any such candidate it stands at 0, 0, 0. 347 of the 766 locations have no marker.
`GetInWorldspace`, `GetDisabled`, and `GetDead` answer 0 on it, because it is a plain object with no
cell.

The game splits the matches into a list that is not cleared and a cleared list. It picks at random
from the first list, each with the same chance. It uses the cleared list only when the first one is
empty from the beginning. When the reuse rule empties the first list, the alias stays empty, and the
cleared list is not tried.

### Location from an event

The conditions run on the same kind of stand-in, with the event's location as its location. It is
made new for each fill, so for a location without a marker it stands at 0, 0, 0. The conditions come
first, then the reserved and the cleared test.

### Location of a reference alias

`ALFA` names a reference alias. The alias takes the first of these that applies:

1. For the player, the player's current location.
2. For a reference in a loaded cell, the location of the cell's encounter zone, else that of the
   cell, else, outdoors, that of the worldspace.
3. For a persistent reference outdoors with no cell of its own, the location at its present
   position: that of the exterior cell there, else that of the worldspace, else that of the
   worldspace's encounter zone. The parent worldspace is not asked.
4. Else the reference's own [`XLCN`](../formats/placed-references.md#other-refr-and-achr-fields). It
   does not change when the reference moves.

With a `KNAM` keyword, the location itself is tested first, then its parents, nearest first. Without
one the location itself is taken. No location, no match, or an empty reference alias leaves the
alias empty.

A reference inside a container has no cell, and the location of the container is not used. Its last
position counts when it still belongs to a worldspace's persistent cell. Else its `XLCN` counts.
With neither, the alias stays empty.

## The pass of a new game

During the [start-game pass](story-manager.md#start-game-pass) of a new game, the reserved rule is
off for every quest. After that pass a mark is set, and the save keeps it. So the pass after a load
tests the rule in the normal way.
