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

Example: a plate in a house has no owner and no zone, so it takes the cell's owner, the person who
lives there. A door in the same house skips step 3.

- An actor owner matches the actor's own base.
- A faction owner matches a member whose rank is at least the reference's required rank. A
  reference with no required rank lets any member use it. The rank a script gave counts before the
  rank in the `NPC_` record.
- For the player and a faction owner, membership alone is enough, so the required rank is
  not checked.
- Only the reference's own rank requirement is checked, never one for the cell or the zone.

### Friends let the player take cheap things

A friend lets the player take an item from their faction's property without theft, up to a gold
value. UESP [Skyrim:Disposition](https://en.uesp.net/wiki/Skyrim:Disposition): "item value only
works on items that belong to that person's faction, not items that are owned by that person".
The value comes from the friend's relationship rank toward the player:

| Rank | Setting | Vanilla gold |
| --- | --- | --- |
| 1 Friend | `iFavorFriendValue` | 25 |
| 2 Confidant | `iFavorConfidantValue` | 50 |
| 3 Ally | `iFavorAllyValue` | 100 |
| 4 Lover | `iFavorLoverValue` | 500 |

The rank is the one the pair held when it first reached Friend, because "the item value is only
evaluated once; meaning if you first become a friend, then later become an ally, the item value will
remain at 25". The friend must still rank the player Friend or higher and still belong to the owning
faction. With several such friends, the highest allowance counts. An item worth more is theft as
before.

Becoming friends also forgives earlier thefts. UESP
[Skyrim:Crime](https://en.uesp.net/wiki/Skyrim:Crime): "When your disposition raises with someone,
they will often let you take things from their home. If you had previously stolen any of these
items, they will also have their stolen status removed from your inventory." So each theft from a
faction owner records the item and count. Once a friend of that faction covers the item's value,
those copies lose the stolen flag, and the record goes.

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
calls it a "Special Crime". Only the first seen change costs gold: "The bounty is only incurred
for the first witnessed transformation" (UESP [Crime](https://en.uesp.net/wiki/Skyrim:Crime)).
UESP does not say whether "first" is per hold or for the whole game. The "Werewolf
Transformations" stat is the change script's own count. See [beast forms](../actors/beast-forms.md).

A crime by the player that costs gold shows a HUD notice: the gold, the `sAddCrimeGold` words
"bounty added to", and the crime faction's name. A paid fine or a served sentence shows the cleared
bounty with `sRemoveCrimeGold`, "bounty removed from". The settings hold only the words.

The prices come from the record, not from game settings. On the local install the settings that
start with `iCrime` are two, `iCrimeGoldStealHorse` (100) and `iCrimeGoldWerewolf` (1000), and
neither prices the first four. `CrimeFactionWhiterun`'s `CRVA` reads "murder 1000, assault 40,
trespass 5, pickpocket 25, steal multiplier 0.5000, escape 100, werewolf 1000". UESP's bounty table
gives the same numbers.

| Crime | Bounty | Source |
| --- | --- | --- |
| Theft | Item value x steal multiplier, rounded down | `CRVA`, and UESP "Half of the stolen item's value, rounded down" |
| Assault | `CRVA` assault (40 in Whiterun) | `CRVA`, and UESP "Assault ... 40" |
| Murder | `CRVA` murder (1000) | `CRVA`, and UESP "Murder ... 1000" |
| Trespass | `CRVA` trespass (5) | `CRVA`, and UESP "Trespassing ... 5" |
| Werewolf change | `CRVA` werewolf (1000) | `CRVA`, and UESP "Shapeshifting ... 1000" |

A faction with the "Use Defaults" flag ignores its own `CRVA` and charges the default prices.
The Creation Kit's Category:Settings page gives them: `iCrimeGoldMurder` 1000,
`iCrimeGoldAttack` 40, `iCrimeGoldTrespass` 5, `iCrimeGoldPickpocket` 25, `fCrimeGoldSteal`
0.5, `iCrimeGoldEscape` 100, and `iCrimeGoldWerewolf` 1000. The install sets only the last two,
so the others fall back to the wiki's values. A setting a plugin does set wins.

Rounding down makes a one-gold item free. Nothing adds a minimum. A faction with no `CRVA`
charges nothing, but the crime is still counted.

Faction flags control the charge. `trackCrime` must be set. The ignore bit for the crime
(`ignoreStealing`, `ignoreAssault`, `ignoreMurder`, `ignoreTrespass`) must be clear. A faction
with `doNotReportCrimesAgainstMembers` does not charge a crime against one of its members: a placed
actor in the faction, the faction itself, or an `NPC_` base whose own `SNAM` list (through its
template chain) names the faction. The bit names and values are from xEdit's `wbFACT` `DATA` flags
([factions](../formats/factions.md)).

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

Crafting uses up stolen components before honest ones. UESP says an item fully used up in crafting
loses its stolen mark.

## Assault and murder

Assault is the first hit on an actor that was not already hostile. UESP: "Self-defense against an
unprovoked assault is legal and not considered a crime".

UESP: "if you kill an NPC ... after attacking them and
making them hostile, you can be simultaneously guilty of both assault and murder". A bandit that
attacked first is not a murder victim.

UESP goes on: "if your attack is a one-hit kill then you will only be charged with the latter".

## Trespass

UESP "Skyrim:Crime": an owner who sees the player in a private place first warns them, and charges
the trespass if they stay 30 seconds. The setting `iTrespassWarnings` is 2. The CK wiki
"Category:Settings" describes `fAITrespassWarningTimer` (5 s) as the "Time before an NPC will call
the guards when the player is trespassing in their home"
(<https://ck.uesp.net/wiki/Category:Settings>). `fWarningTimer` is 5 s; the wiki names no use for
it. The first witness also speaks its trespass line (`DIAL` subtype `TRES`) when one passes its
conditions. The grace period runs on real seconds.

The cell's flags change this (UESP "Skyrim Mod:Mod File Format/CELL"):

- A Public Area cell (`DATA` flag `0x20`), such as an inn, is never trespass.
- An Off Limits cell (record header flag `0x20000`) charges at once, with no warning.

### Opened by the owner

A shop is open while its owner has unlocked its doors. When an NPC unlocks or locks a load door it
owns, which has a lock and leads to another cell, both cells behind the door are marked opened or
closed. A cell with no owner keeps no mark. The owner does this:

- when a package with "At Package Start Unlock Doors" (`0x40`) starts;
- when a package with "On Package Change Unlock Doors" (`0x80`) ends and the next starts;
- when a package runs the UnlockDoors or LockDoors procedure;
- when the owner leaves and locks the doors behind it.

A key or a lockpick does not open the cell. The mark also clears when a script changes the cell's
owner, and a script's `Cell.SetPublic` makes the cell public. Source: a clean-room read of the
game's behaviour.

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

LockDoors first looks for a stranger in the NPC's cell. A stranger is alive, does not own the
cell, and the NPC sees them now or saw them in the last 5 seconds. With one there, the NPC warns
them, unlocks the doors instead, and tries again on the next update. A Public Area cell skips
this. Source: a clean-room read of the game's behaviour.

## Lockpicking

UESP "Skyrim:Lockpicking": a seen success or a seen broken pick on an owned lock is a crime, and it
costs the trespass price, 5 gold. A broken pick that is seen also closes the lockpicking window.
The perk entry point `Mod Lockpicking Crime Chance` (86) scales the chance that a seen pick is
reported. Quick Hands sets it to 0, so nothing is reported.

## Crime stats

The journal's Stats page counts "Items Stolen", "Assaults", "Murders", "Trespasses", "Total
Lifetime Bounty", "Largest Bounty", "Locks Picked", and the jail stats ([jail](jail.md)). The names
are the Creation Kit's `QueryStat` list. A crime counts whether or not it was seen; the bounty
stats count only gold that was charged.

A caught [pickpocket](pickpocket.md) is a pickpocket crime with the target as witness. It
costs the `CRVA` pickpocket price, 25 in vanilla, instead of the steal multiplier times the value.
