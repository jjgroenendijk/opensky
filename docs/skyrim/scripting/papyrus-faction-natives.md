---
type: Game Behaviour
title: Papyrus faction and relationship natives
description: What SetReaction, SetAlly, SetEnemy, the faction rank natives, and SetRelationshipRank write, and what each read returns.
tags: [engine, papyrus, factions, relationships]
---

# Papyrus faction and relationship natives

## Faction reactions

`SetReaction`, `ModReaction`, and `GetReaction` use the modifier number of
[`FACT XNAM`](../formats/factions.md#xnam-relations). They never touch the combat reaction, 0 to 3,
which is the value that [hostility](../ai/hostility.md) reads. So they do not change who is hostile,
with 1 or 3 as little as with any other number.

The Creation Kit wiki says otherwise. Its page names `SetReaction` with the value 3 as the way "for
making them friends" ([SetReaction - Faction](https://ck.uesp.net/wiki/SetReaction_-_Faction)).
Which one is right is not confirmed in the running game. In the 14,302 scripts of the install only
one calls it, in a Creation Club quest about a crab, with the value 1.

| | `SetReaction` | `ModReaction` | `GetReaction` |
| --- | --- | --- | --- |
| Does | Writes the number | Adds to the number | Returns the number |
| Range | Any `Int` is stored | Any `Int` | |
| No relation yet | Makes one with a neutral combat reaction. 0 makes none | Makes one with the amount | Returns 0 |
| The result is 0 | Removes the relation when its combat reaction is neutral | Removes the whole relation, its combat reaction too | |
| The amount is 0 | | Does nothing | |
| Returns | Nothing | Nothing | `Int` |

Only one direction changes, and the change is saved. `None` logs "Cannot set the faction reaction
towards a None faction" or "Cannot modify a faction's reaction towards a None faction".
`GetReaction(None)` returns 0 with no text.

Example: `BanditFaction.SetReaction(GuardFaction, 1)` stores the number 1. Bandits and guards behave
as before. `SetEnemy` changes that.

**`SetAlly` and `SetEnemy`** write the combat reaction in both directions. `SetAlly` writes ally,
and a side whose `Bool` is true gets friend. `SetEnemy` writes enemy, and a side whose `Bool` is
true gets neutral. The modifier number stays. All loaded actors and the player forget their
[stored reactions](../ai/hostility.md#aggression-draws-the-weapon). The change is saved. With
`None`, both log "Cannot be an ally of a None faction".

**`SetPlayerEnemy`** sets or clears the mark "the player is an enemy" on the faction. A set mark
ends after 24 game hours, except in [some factions](condition-functions.md#factions-and-crime). It
is saved.

## Faction ranks

An actor with a Unique base stores its ranks on the base record, and the player is Unique. Any other
actor stores them on the reference. Both are saved. A rank is one signed byte. Whether the actor is
loaded makes no difference.

| Call | Member | Not a member |
| --- | --- | --- |
| `ModFactionRank` | Adds. A sum below 0 becomes 0. Above 127 it wraps to a negative number. A rank that is already below 0 does not change | Nothing |
| `SetFactionRank` with 0 or more | Sets it | Joins with that rank |
| `SetFactionRank` with -1 | Leaves the faction | Stores -1, and is still no member |
| `SetFactionRank` below -1 | Stores it | Stores it |
| `AddToFaction` | Nothing | Joins at rank 0 |
| `RemoveFromFaction` | Leaves | Stores -1, and is still no member |
| `RemoveFromAllFactions` | Leaves all | |

- `IsInFaction` is true for a rank of 0 or more.
- `GetFactionRank` returns the rank, and -2 when the actor was never a member. After a removal, an
  actor that is not Unique returns -1, and a Unique one -2. The player also gets -2 from a faction
  that expelled the player. The [condition](condition-functions.md#factions-and-crime) follows the
  same rule.
- `GetFactionRankDifference` ignores the ranks that scripts gave to an actor that is not Unique.
- With a rank of -2 or lower `IsInFaction` is false, but the reaction rules still count the
  membership. Only exactly -1 is left out. The crime rules treat the factions of the actor that
  would report the same way. To own a door, an actor needs rank 0 or more.
- All changes clear the actor's stored reactions.

`None` logs "Cannot modify the faction rank with a None faction", "Cannot set the faction rank with
a None faction", or "Cannot get the faction rank with a None faction". The last one returns 0.

Example: a member at rank 2 gets `ModFactionRank(F, -5)`. The rank becomes 0, and the actor stays a
member.

**The crime faction.** `RemoveFromFaction` on the actor's crime faction also clears the
[crime faction](papyrus-script-state.md#crime-faction), also when the actor is no member. What it
clears depends on the base:

- A Unique actor loses the one of its record. One that a script set stays and still answers.
- Any other actor loses only one that a script set. The one of its record then answers again, but
  not after an earlier `SetCrimeFaction(None)`.

`RemoveFromAllFactions` leaves the crime faction alone.

## Relationship ranks

`Actor.SetRelationshipRank(akOther, aiRank)` stores one rank for a pair of base records. It counts
in both directions.

- The player uses the `Player` base record.
- Two actors with the same base share one value: the pair of the base with itself.
- A value outside -4 to 4 becomes 0.
- Rank 0 deletes a rank that a script made, or sets the pair of a `RELA` record to 0.
- Loaded or not makes no difference.
- `None` logs "Cannot set relationship rank with a None actor". `GetRelationshipRank(None)` logs
  "Cannot determine relationship rank with a None actor" and returns 0.

**In a save.** The rank is saved for the pair of bases. An actor with its own record keeps it, also
when that record uses a template. A leveled actor uses a base that was made for that one reference,
and it gets a new one at each load. The old pair is not found then and is dropped, so the rank is
lost. That the new base has another ID is most likely the reason. The Creation Kit wiki also says
that the rank of such an actor is lost
([SetRelationshipRank - Actor](https://ck.uesp.net/wiki/SetRelationshipRank_-_Actor)). Its faction
ranks are kept, because they are on the reference.

**At once**, when the rank changes:

- The first actor forgets its reaction to the second, and its next detection check runs at once.
- The quest event for a changed relationship rank is sent.
- With the player at Friend or better, the player can use things of the NPC's factions that allow
  friends of members.
- A running fight does not stop.
- No direct change for a follower or a dialogue is known. Conditions just read the new rank.

**A limit with the player.** The reaction of an NPC to the player uses the rank only when the NPC's
base is Unique. For any other NPC it counts as 0. Between two NPCs there is no such test. Example: a
common bandit gets rank 3 with the player. He stays hostile, because his base is not Unique.

`GetHighestRelationshipRank` and `GetLowestRelationshipRank` read the `RELA` records that are tied
to the actor's base, each with its present rank. With none, the result is 0. A pair that a script
made never counts, also not after a load.
