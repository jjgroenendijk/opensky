---
type: Game Behaviour
title: Crime and bounty
description: Ownership and who may use a thing, which crime faction answers for a place, the crimes and their prices, witnesses, stolen goods, trespass, and how owners lock doors.
tags: [game, crime, factions, inventory]
---

# Crime and bounty

A take that reaches someone else's property is theft. Theft that someone sees costs gold. The
goods stay marked as stolen whether anyone saw or not. What guards then do is on the
[guards and arrest](guard-response.md) page.

## Ownership

The data needs the cell step. UESP: "an item's name that appears in red text means that the item
is owned and picking it up is stealing" ([Skyrim:Crime](https://en.uesp.net/wiki/Skyrim:Crime)).
Every crate in Belethor's shop reads as owned, but has no `XOWN` of its own. On the local install
the cell `WhiterunBelethorsGeneralGoods` has one `XOWN`, and Breezehome, the house the player
buys, has none.

### Ownership in the game

An actor uses only its own owner. Any other reference takes the
first owner found:

1. Its own owner.
2. For a door with a teleport link: the owner of the door at the other end.
3. Except for activators, doors, and furniture: the owner of the encounter zone. That is the
   reference's own zone, else the cell's zone, else the worldspace's zone. The default zone does
   not count.
4. The cell's owner.

Doors, activators, and furniture take neither the zone's owner nor the cell's owner, so they skip
steps 3 and 4.

Example: a plate in a house has no owner and no zone, so it takes the cell's owner, the person who
lives there. A door in the same house does not.

- An actor owner matches the actor's own base.
- A faction owner matches a member whose rank is at least the reference's required rank. A
  reference with no required rank lets any member use it. The rank a script gave counts before the
  rank in the `NPC_` record.
- For the player and a faction owner, membership alone is enough, so the required rank is
  not checked.
- Only the reference's own rank requirement is checked, never one for the cell or the zone.

### What is a theft

- **From a container.** Only the container's own verdict counts, tested once when it opens. When the
  player may not take from it, each copy without an owner gets the container's owner as its mark,
  but gold and ammunition do not. One theft is reported for the total when the menu closes. Putting
  an item back does not lower the total. The total is the value of each copy without a mark, or with
  the container's owner as its mark. A copy marked with another owner, or with the player, adds
  nothing, but each take adds at least 1. When the player may take from it, nothing in it is a
  theft, also an item that is marked as somebody else's. One friend in the owner faction is [enough
  for that](#friends-let-the-player-take-cheap-things).
- **From the world.** The player may take a thing that is the player's own, that belongs to a
  faction the player is in, or that a friend in the owner faction allows. An allowed take removes
  the owner.
- **From a dead body.** It is never a theft. The item keeps its mark.
- **An owned plant.** Harvesting is a theft. A plain ingredient gets the plant's owner as its mark
  and gives one report. A leveled harvest gives one report for each item, and no mark.
- **By a follower.** The item gets no mark, and the player is charged. Another NPC that takes a
  thing that is not its own keeps the mark, and no crime is reported.

A loaded victim that sees a theft can warn the player instead of adding a bounty, when the player is
in no scene. That happens at most twice in one game. A second theft on the same day is a full crime
at once. Horses and leveled harvests have no warning.

### Friends let the player take cheap things

A friend lets the player take a thing of their faction that lies in the world without theft, up to a
gold value. A value equal to the limit is still allowed. The base value of one item counts. The
stack, tempering, and added enchantments do not. For a potion or another magic item without a value
of its own, it is the calculated value. The limit comes from a friendly relationship rank toward the
player:

| Rank | Setting | Vanilla gold |
| --- | --- | --- |
| 1 Friend | `iFavorFriendValue` | 25 |
| 2 Confidant | `iFavorConfidantValue` | 50 |
| 3 Ally | `iFavorAllyValue` | 100 |
| 4 Lover | `iFavorLoverValue` | 500 |

For a place owned by a faction, the game keeps a counter of friends for each faction. The counters
exist only for factions with the "can be owner" flag (`0x8000`). A `RELA` record does not add to
them: only a script that sets the relationship rank between the player and an NPC does. On such a
change the old rank is taken off, when it was Friend or higher, and the new one is added, for each
faction the NPC is in at that moment. The **lowest** friendly rank present in the faction decides.
So a faction with one Friend and one Lover allows 25 gold. A thing in the world worth more is theft
as before.

**Containers.** The limit does not count for a container that the faction owns. The game asks for
the gold value of the container itself, which has none. So one friend of any rank makes everything
in it free. Example: with one Friend, the player may take an item worth 5,000 from a faction chest,
and it is no theft.

The menu's steal mark on a row is a separate test. It does compare the value of one item, with
tempering and enchantment. The owner is the item's own owner, else the container's. So in that chest
an item worth 200 shows the mark, but taking it is no crime. The mark is not used for pickpocketing
or for a dead body. For an NPC owner, the mark does count the NPC's relationship with the player,
with the same limits. So a cheap thing in the chest of a friend shows no mark, but taking it is a
theft.

For a cell owned by an NPC, the game reads the relationship itself. A `RELA` record of `Skyrim.esm`
that says Friend or higher counts, and so does a change by a script. No record means acquaintance,
0. For a thing owned by an NPC, friendship does not help: taking it is theft.

Becoming friends does not forgive an earlier theft. Nothing is rewritten when a rank changes, and no
bounty goes. But the game tests "stolen" each time it shows an item
([owners of a copy](../items/item-copies.md#owners)). So once a friend in the owning faction covers
the value, the copies of that faction stop showing as stolen. They keep the owner mark, and show as
stolen again when the friendship is lost.

### A jail escape

An escape is only a price that is added to the bounty. The game makes no crime for it, so no witness
reports it, and no guard [takes it](reports.md#the-crimes-a-guard-takes).

## Which crime faction answers for a place

A cell names its location with `XLCN`. A location names its crime faction with `FNAM`. Almost no
location has one: it is set at the hold, and places inside inherit it by following `PNAM`
upward. On the local install:

```text
WhiterunBelethorsGeneralGoodsLocation  PNAM -> WhiterunLocation      (no FNAM)
WhiterunLocation                       PNAM -> WhiterunHoldLocation  (no FNAM)
WhiterunHoldLocation                   FNAM -> CrimeFactionWhiterun
```

The first `FNAM` found on the way up wins. A `PNAM` loop stops at a location already visited
([locations](../formats/locations.md)). UESP: "Bounties are tracked separately for each of Skyrim's
nine holds and you will only incur a bounty in the hold in which you commit a crime."

A chain with no `FNAM` has no crime faction. That is a real answer: a dungeon or a road belongs
to no one, which is why killing a bandit on the road costs nothing.

## The crimes

The crimes are theft, pickpocketing, assault, murder, trespass, a jail escape, and a seen werewolf
or vampire lord change. The `FACT` `CRVA` field prices each one.

Bounty text names them with the string settings `sCrimeTypeSteal`, `sCrimeTypePickpocket`,
`sCrimeTypeAttack`, `sCrimeTypeMurder`, `sCrimeTypeTrespass`, `sCrimeTypeEscape`, and
`sCrimeTypeWerewolf`. A faction's "ignore pickpocket" flag skips a pickpocket; no flag skips an
escape. The ledger counts each kind, the werewolf change too.

The change is a crime only when somebody sees it. `Game.SendWereWolfTransformation` "has an
actor in high who can detect the player call a werewolf crime against the player"
(<https://ck.uesp.net/wiki/SendWereWolfTransformation_-_Game>). The Creation Kit's Crime page
calls it a "Special Crime". Each call charges the crime faction of its first witness once, and a
later call can charge again. The faction is the one a script set on the witness, else the one of its
`NPC_` record. A witness with neither gives the charge to the owner of its own placed reference
(`XOWN`), which is almost never set on an actor:

- a faction: the crime faction of its first living, conscious member with full AI processing, less
  than 10,000 units from the player;
- an NPC: that actor's crime faction, else the one of its `NPC_` record.

The owner of the cell is not used. With no owner either, no faction gets a bounty and no message
shows. The call still ends at that witness: it asks no other one, even when one with a crime faction
stands near, and the crime still counts. The "Werewolf
Transformations" stat is the change script's own count. See [beast forms](../actors/beast-forms.md).

### The notice

A crime by the player that costs gold shows a HUD notice in the same step: the gold of this crime,
the `sAddCrimeGold` words "bounty added to", and the crime faction's name. Example: "40 bounty added
to Whiterun". A paid fine or a served sentence shows the cleared bounty with `sRemoveCrimeGold`,
"bounty removed from". The settings hold only the words.

- The same text does not show again within 5 seconds. The gold is still added.
- A faction without a name leaves the end of the text empty.
- `ModCrimeGold`, `SetCrimeGold` and `SetCrimeGoldViolent` show no notice.

### The prices

The prices come from the record, not from game settings. On the local install the settings that
start with `iCrime` are two, `iCrimeGoldStealHorse` (100) and `iCrimeGoldWerewolf` (1000), and
neither prices the first four. `CrimeFactionWhiterun`'s `CRVA` reads "murder 1000, assault 40,
trespass 5, pickpocket 25, steal multiplier 0.5000, escape 100, werewolf 1000". UESP's bounty table
gives the same numbers.

| Crime | Bounty | Source |
| --- | --- | --- |
| Theft | Item value x steal multiplier, rounded down, at least 1 | `CRVA`, and UESP "Half of the stolen item's value, rounded down" |
| Assault | `CRVA` assault (40 in Whiterun) | `CRVA`, and UESP "Assault ... 40" |
| Murder | `CRVA` murder (1000) | `CRVA`, and UESP "Murder ... 1000" |
| Trespass | `CRVA` trespass (5) | `CRVA`, and UESP "Trespassing ... 5" |
| Werewolf change | `CRVA` werewolf (1000) | `CRVA`, and UESP "Shapeshifting ... 1000" |

A faction with the "Use Defaults" flag ignores its own `CRVA` and charges the default prices.
The Creation Kit's Category:Settings page gives them: `iCrimeGoldMurder` 1000,
`iCrimeGoldAttack` 40, `iCrimeGoldTrespass` 5, `iCrimeGoldPickpocket` 25, `fCrimeGoldSteal`
0.5, and `iCrimeGoldEscape` 100. A setting a plugin does set wins. The werewolf price has no
default: the game never reads `iCrimeGoldWerewolf`, so the price stays the one in the `CRVA`, or 0.

A theft costs at least 1 gold when the multiplier is not 0. A `CRVA` that is too short to hold a
value gives 0 for it. So a 12-byte `CRVA` has a steal multiplier of 0, and a theft costs 0. Such a
faction also cannot be chosen as the faction of a witness that charges a theft. A faction with no
`CRVA` charges 0 for every crime, a pickpocket too, but the crime is still counted. Such a faction
still arrests and attacks on sight. In vanilla only `MS08AlikrFaction` has no `CRVA`.

Faction flags control the charge. `trackCrime` must be set, but the
[script alarms](script-alarms.md) do not test it. The ignore bit for the crime
(`ignoreStealing`, `ignoreAssault`, `ignoreMurder`, `ignoreTrespass`) must be clear. A faction
with `doNotReportCrimesAgainstMembers` does not charge a crime against one of its members: a placed
actor in the faction, the faction itself, or an `NPC_` base whose own `SNAM` list (through its
template chain) names the faction. The bit names and values are from xEdit's `wbFACT` `DATA` flags
([factions](../formats/factions.md)).

## Crimes of a follower

A follower is an actor with the teammate mark.

| What the follower does | Who is charged |
| --- | --- |
| Steals | The player, as if the player stole |
| Picks a lock, or uses or damages an owned object | The player |
| Murders | The player. The killer is swapped at the kill |
| Assaults | The follower. The alarm and the reaction go against it. The player pays no gold |
| Walks into a private cell | Nobody. This test is made only for the player |
| Pickpockets | Cannot happen. It exists only in the player's menu |

The crime still needs witnesses, as for the player. A theft by an NPC that is not a teammate makes
no crime.

## Witnesses

UESP: "If you are caught doing an illegal action by a witness you will incur a bounty ...
Successfully sneaking while committing a crime will prevent you from being detected."

A unique NPC who likes the player can let a crime pass. It then does not count as a witness. The
favour test and its numbers are on the [placed
references](../formats/placed-references.md#how-the-game-uses-the-reference-extras) page, under
`XFVC`. A trespass costs 5 gold, so at Speech 100 it costs 2 points, and a confidant (rank 2) lets
it pass.

The count moves either way. UESP: "Regardless of whether a crime is witnessed, the Statistics tab
on the menu keeps track of all your criminal activities". An unseen crime adds a count, no gold,
and a stolen mark.

Crafting and brewing use up [plain copies before stolen
ones](../items/crafting.md#which-copies-are-used-up). The made item is clean in every case.

## Assault and murder

Assault is the first hit on an actor that was not already hostile. UESP: "Self-defense against an
unprovoked assault is legal and not considered a crime".

UESP: "if you kill an NPC ... after attacking them and
making them hostile, you can be simultaneously guilty of both assault and murder". A bandit that
attacked first is not a murder victim.

UESP goes on: "if your attack is a one-hit kill then you will only be charged with the latter".

## Trespass

UESP "Skyrim:Crime": an owner who sees the player in a private place first warns them, and charges
the trespass if they stay 30 seconds. The setting `iTrespassWarnings` is 2; it is not in
`Skyrim.esm`. The CK wiki "Category:Settings" describes `fAITrespassWarningTimer` (5 s) as the "Time
before an NPC will call the guards when the player is trespassing in their home"
(<https://ck.uesp.net/wiki/Category:Settings>). `fWarningTimer` is 5 s; the wiki names no use for
it. The first witness also speaks its trespass line (`DIAL` subtype `TRES`) when one passes its
conditions. The grace period runs on real seconds.

The cell's flags change this (UESP "Skyrim Mod:Mod File Format/CELL"):

- A Public Area cell (`DATA` flag `0x20`), such as an inn, is never trespass.
- An Off Limits cell (record header flag `0x20000`) charges at once, with no warning.

### Who owns a cell

The first of these that gives an answer wins. It is the same inside and outside:

1. The cell's own owner. An owner set by a script counts.
2. The owner of the encounter zone. The game looks at the zone of the loaded cell, then at the zone
   the cell record names. For an exterior cell only, it then looks at the zone of the worldspace.
3. The default zone, or no zone, gives no owner.

The location's owner has no part.

### Who may be there

There is no trespass when the cell has no owner, is public, or was
[opened by its owner](#opened-by-the-owner). Otherwise an actor is allowed when one of these holds:

- The actor's own reference has an owner: an NPC owner is used in place of the actor, and a faction
  owner must be the same as the cell's owner.
- The cell's owner is an NPC, and the actor has the same base. For the player it is enough that the
  relationship with that NPC is Friend or higher.
- The cell's owner is a faction, and the actor's rank in it is at least the rank the cell asks. No
  rank on the cell means 0.
- The cell's owner is a faction, and the player has at least one friend in it, by the
  [counter of friends](#friends-let-the-player-take-cheap-things).

### Opened by the owner

A shop is open while its owner has unlocked its doors. When an NPC unlocks or locks a load door it
owns, which has a lock and leads to another cell, both cells behind the door are marked opened or
closed. A cell with no owner keeps no mark. The owner does this:

- when a package with "At Package Start Unlock Doors" (`0x40`) starts;
- when a package with "On Package Change Unlock Doors" (`0x80`) ends and the next starts;
- when a package runs the UnlockDoors or LockDoors procedure;
- when the owner leaves and locks the doors behind it.

A key or a lockpick does not open the cell. The mark also clears when a script changes the cell's
owner, and a script's `Cell.SetPublic` makes the cell public.

### Owners lock and unlock

Each of these ways uses the same test for a door:

- the NPC is alive;
- the reference is a door with lock data, its own or, for a load door, the linked door's;
- the door has an owner, its own or, for a load door, the linked door's; the cell's owner does
  not count;
- the owner is the NPC's base, or a faction the NPC is in at the door's rank. A faction owner
  counts only on a load door.

A load door's linked door is locked or unlocked with it. The doors need not be loaded or near the
NPC. Which doors a way reaches:

- The UnlockDoors and LockDoors procedures reach every such door in the cell of the procedure's
  location. The location's radius is not used. A location outdoors reaches no door, and the
  procedure still ends.
- The two package flags reach the doors within 5000 units of the NPC: in an interior only its own
  cell, outdoors every loaded cell.

A LockDoors run from a package works on doors only, in the interior cells of the package's place.
Outdoors it ends at once. The NPC must be alive.

Before it locks, the NPC looks for a stranger among the actors it detects. This step is skipped
when the cell is public, when the package has no warning option, or when the cell already has its
"warned to leave" state. A stranger is another actor that:

- is in the same cell;
- is not dead, dying, unconscious, or knocked down;
- does not own the cell and is not a friend of the owner;
- is detected now, or was lost less than 5 seconds ago;
- would be an enemy if the NPC were more aggressive.

With a stranger there, the NPC unlocks the doors instead, marks the cell, and gets the package that
warns the stranger. It also waits while the detection data of a candidate is not ready. Without a
stranger it locks each door once and ends.

The warning option is the second input of the LockDoors procedure, a Bool that the vanilla templates
call "Warn Before Locking?". A procedure without the input warns. The NPC must also be at the High
[AI process level](../ai/ai-process-levels.md).

The warning package has no time limit: the NPC goes after the stranger inside the cell. It ends when
the stranger leaves the cell, dies, or is disabled or deleted, when the NPC leaves the cell, when
the cell loses its "warned to leave" state, or when something more urgent such as combat takes over.
The NPC then looks for a stranger again.

The "warned to leave" mark is on the interior cell, not on the player. While it is set, the player
cannot wait or sleep there. It has no timer, and it goes in one of these ways:

- The warning package ends.
- The last owner in the cell leaves it. The owner's doors are locked and the mark goes. An owner is
  an NPC that owns the cell, or that is in the cell's owner list.
- An owned load door of the cell is locked or unlocked by its owner, or by a script or the console
  as the owner. This clears both cells of the door.

An owner that still sees a stranger unlocks the doors first and sets the mark after that. So the
mark stays until the stranger is gone.

## Lockpicking

UESP "Skyrim:Lockpicking": a seen success or a seen broken pick on an owned lock is a crime, and it
costs the trespass price, 5 gold. A broken pick that is seen also closes the lockpicking window.
The perk entry point `Mod Lockpicking Crime Chance` (86) scales the chance that a seen pick is
reported. Quick Hands sets it to 0, so nothing is reported.

## Crime stats

The journal's Stats page counts "Items Stolen", "Assaults", "Murders", "Trespasses", "Total
Lifetime Bounty", "Largest Bounty", "Locks Picked", and the jail stats ([jail](jail.md)). The names
are the Creation Kit's `QueryStat` list. The bounty stats count only gold that was charged. A
murder by the player counts whether or not it was seen. An assault by the player counts only when
it was [reported](violent-crimes.md#when-it-counts-as-reported) or the victim detected the player.

A caught [pickpocket](pickpocket.md) is a pickpocket crime with the target as witness. It
costs the `CRVA` pickpocket price, 25 in vanilla, instead of the steal multiplier times the value.
