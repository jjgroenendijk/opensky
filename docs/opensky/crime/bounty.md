---
type: Subsystem
title: Crime and bounty
description: How OpenSky finds an owner, which crime faction answers for a place, and how it reports and reverts a crime.
tags: [engine, crime, factions, inventory, runtime-state]
---

# Crime and bounty

The game's rules are on [the Skyrim page](../../skyrim/crime/bounty.md).

A take that reaches someone else's property is theft. Theft that someone sees costs gold. The
goods stay marked as stolen whether anyone saw or not.

## Ownership

Ownership answers one question: does this actor own, or may it freely use, that reference?

The first match wins:

1. The owner a script set on the reference with `SetActorOwner` or `SetFactionOwner`, including
   no owner ([script state](../scripting/papyrus-script-state.md#ownership)).
2. The reference's own `XOWN`.
3. For a door with a teleport link: the `XOWN` of the door at the other end, loaded or not.
4. Except for actors, activators, doors, and furniture: the owner of the encounter zone (`ECZN`).
   That is the reference's own `XEZN`, else the cell's, else the worldspace's. The zone's rank is
   not checked.
5. Except for the same kinds: the owner a script set on the cell it stands in with
   `Cell.SetActorOwner` or `Cell.SetFactionOwner`, including no owner. OpenSky names an exterior
   cell by its grid, so the loaded scene gives the `CELL` record the script named.
6. Except for the same kinds: the `XOWN` of the cell it stands in.
7. No owner.

Example: a plate with no owner stands in a cell whose encounter zone is owned by a faction. Taking
it is theft from that faction, even when the cell itself has no owner. A door in the same cell with
no owner of its own is nobody's, so picking its lock is no crime.

Trespass uses another order for the player's cell: steps 5 and 6, then the cell's encounter zone.
Example: a quest script calls `SetFactionOwner(None)` on a house cell with no zone; the house is
then free to enter, and its unowned chests free to take.

The rules do not merge. A chest in an owned shop that names its own owner belongs to that owner
only.

`XOWN` names either an `NPC_` or a `FACT`, and nothing in the field says which. So it is found by
lookup: a link the load order has a `FACT` for is a faction owner, and anything else is an actor
owner. A link that resolves to nothing is still an actor owner, not "no owner". Reading a broken
owner as free would make a shop lootable the moment a plugin went missing.

Who may use it:

- An actor owner matches on the `NPC_` base, because that is what `XOWN` names. Every `ACHR` from
  that base is the owner. The player has no base record here and matches none.
- A faction owner matches a member at or above the rank in `XRNK`. With no `XRNK`, the rank is 0,
  the lowest rank vanilla uses, so any member may use it. A negative rank, which vanilla writes for
  "a member the rank titles do not name", does not meet a rank 0 requirement.
- The player needs only membership in an owning faction. The required rank is not checked.

The answer is one of: no owner, permitted, forbidden. Only forbidden is theft.

OpenSky follows this order. An actor takes no owner from a place, so what the player loots from a
body is never stolen. Only a script-set owner counts for an actor.

The friend allowance looks at each actor whose rank a script set to Friend (1) or higher and who
belongs to the owning faction now. The lowest of those ranks sets the allowance, and a `RELA`
record's rank does not count. A faction without the "can be owner" flag gives no allowance. Example:
friends at ranks 4 and 1 in one faction give the allowance of rank 1. Each relationship row also
keeps the first friendly rank, which a save stores in `RELF`; the allowance does not read it.

A theft from a faction owner records the item and count. Once a friend of that faction covers the
item's value, those copies lose the stolen flag, and the record goes.

## Which crime faction answers for a place

No default is used. A broken `FNAM` link also stops the walk. Skipping past it would charge the
wrong hold.

## The crimes

OpenSky takes the first actor that detects the player as the witness of a werewolf change. OpenSky
puts its gold in the violent half, beside murder, which costs the same. The ledger keeps a werewolf
count per crime faction, and a change seen when that count is above 0 is recorded with no gold. Per
crime faction is OpenSky's reading of "first".

The order of gold, words, and faction in the HUD notice is OpenSky's reading.

Rounding down makes a one-gold item free. Nothing adds a minimum. A `CRVA` too short to hold a
steal multiplier (the field came in a later record version) uses a multiplier of 1, so the full
value is charged. Zero would make every theft from that faction free, which is the worse error.
A faction with no `CRVA` charges nothing, but the crime is still counted.

A theft from something `XOWN` gives to an `NPC_` has a base record as its victim, not a placed
actor. The faction check then reads the factions of the actors placed from that record, with the
changes scripts made. When the session has none of them, it reads the record's own list.

## Witnesses

Successfully sneaking while committing a crime will prevent you from being detected." The
[perception pass](../ai/detection.md) already answers that every step. So crime does not compute
detection again. It takes the observer pairs that reached "detected", and drops dead observers.
A suspicious observer has not seen a crime. Charging on suspicion would make sneaking pay off at
random.

Picking up an owned item, picking a lock, and the werewolf change ask the narrower stealth meter
test. `StealthTestWitnesses` answers it: the crime counts as seen only when an actor on the meter,
or the unique person who alone owns the thing, detects the player. The rule is on the [script state
page](../../skyrim/scripting/papyrus-script-state.md).

With no perception pass, the answer is "nobody saw". That is the safe side: an unseen theft still
marks the item.

OpenSky starts the favour test from the stolen value for a theft, 1000 for a werewolf
transformation, and the bounty the crime would cost for every other kind.

Spending the stolen copies first in crafting keeps the honest ones.

The gold owed, the counts, and the stolen mark on goods are on the
[bounty ledger](bounty-ledger.md) page.

## Where crimes are reported

Each crime is reported in one call, and a world seam answers the rest: which cell a reference is
in, that cell's `XOWN`, its crime faction, and an item's value. Tests use a fake world.

| Crime | Reported at |
| --- | --- |
| Theft of a loose item | Taking the item, checked before it moves, because after that the reference is gone |
| Theft from a container | Taking from a container session |
| Assault | The one place every landed hit passes, which names both sides |
| Murder | The zero-health check, on the hit that killed the actor |
| Trespass | The world tick, after the warnings and the grace period |
| Lockpicking | A seen success or a seen broken pick on a lock the player may not open |

The session remembers which actors the player hit first, so the second blow in the same fight is not
a second crime.

The same set decides who is charged for a death. The zero-health check knows only that health hit
zero, not who caused it. Charging every death to the player would put a 1000 gold bounty on a
bandit killing a guard, on fall damage, and on a script's `Kill`. So only an actor the player hit
first is a murder victim, with one more case: a teammate that struck first and made the kill.

### Crimes by a follower

| Crime by a teammate | Who answers |
| --- | --- |
| Theft, also through `SendStealAlarm` | The player |
| Picking an owned lock | The player |
| Murder | The player, when the teammate struck first |
| Assault, on command too | The teammate, so it costs the player nothing |
| Trespass | Nobody |

A theft by any other NPC costs nothing.

The hit is reported before the zero-health check sees the death, so the assault is charged first.
The session counts the player's blows on each victim. When the victim dies after one blow, the
assault is taken back: its gold, its open report, and its "Assaults" count. Example: one arrow
kills a Whiterun guard; the bounty is 1000, not 1040. Two blows cost 1040.

## Trespass

OpenSky gives `iTrespassWarnings` warnings (2), spread over the 30 seconds, then charges once. The
charge comes no sooner than `fAITrespassWarningTimer` (5 s) after the last warning. Two warnings are
at least `fWarningTimer` (5 s) apart, and a warning that would come after the grace period is not
given. Using `fWarningTimer` this way is OpenSky's reading. Each warning is a HUD notice in
OpenSky's own words.

The cell's flags change this (UESP "Skyrim Mod:Mod File Format/CELL"), as the Skyrim page lists.

### Who may be in a private cell

The player trespasses in a cell when all of these hold:

- crime reporting is on;
- the cell has an owner: a script's or the cell's own, else its encounter zone's, else the
  worldspace's zone;
- the cell is not a Public Area, and the owner has not opened it (below);
- the player may not be there.

The player may be there when one of these holds:

- the owner is an NPC whose rank with the player is Friend (1) or higher. A rank a script set comes
  first, then the `RELA` record's, then 0. The NPC need not be loaded;
- the owner is a faction the player belongs to at the required rank;
- the owner is a faction in which a script made the player a friend, as for the allowance above.

The same test answers for an NPC in a cell, for the
[warning at the door](#owners-that-lock-their-doors), without the two friend rules. An actor with an
`XOWN` of its own may also be where its owner may be.

The state is checked again every frame, so becoming a friend or joining the faction ends it at once.
Time of day, doors, locks, and whether the owner is home are not checked. Followers never trespass.

### Owners that lock their doors

A living NPC locks and unlocks the doors it owns in its interior. The NPC owns a load door also
through a faction, when its rank there is at least the rank on that door. A door that asks for no
rank opens to any member.

Before it locks them, the NPC looks for a stranger in the cell: the player or an NPC that it detects
now or detected in the last 5 seconds, and that is neither its ally or friend nor allowed in the
cell. It says a Trespass line to the first one and unlocks the doors. It then looks every second
whether that stranger is still alive in the cell. Once it is gone, the NPC looks for the next
stranger, and locks the doors when there is none. The cell keeps the "warned" mark in its script
state until then. A Public Area needs no warning. The perception pass answers what the NPC
detected, so another NPC counts only when that pass checks the pair.

## The reporting chain

A seen crime charges the bounty at once. It then stays open for 30 seconds of real time, as in
[crime reports](../../skyrim/crime/reports.md#killing-the-witnesses). The clock stops while the game
is paused. A crime is not checked in its first second. If every witness is dead inside the window,
the bounty comes off again, and the HUD shows `sWitnessKilled` ("Last witness killed.") and then the
bounty removed. When the window ends, the crime is final and sends `ADCR` once. Killing a witness
after that changes nothing.

Example: the player steals in front of one shopkeeper. Killing the shopkeeper 20 seconds later
removes the bounty. Killing the shopkeeper 40 seconds later leaves it.

The open reports live in the session, not in a save. A loaded save keeps the bounty.

## Crime stats

Melee, archery, and combat all report hits through one function, so a sword and an arrow cannot
disagree about what is a first strike.

## Commands

- `openskycli gmst list iCrime` lists the crime game settings. `openskycli pex-calls IncrementStat`
  lists the vanilla calls to `Game.IncrementStat`.
