---
type: File Format
title: Relationships (RELA, ASTP)
description: RELA record layout - the two NPC_ sides, the rank, the secret flags, and the
  association type - plus ASTP titles and scripted ranks.
tags: [format, plugin, records, relationships, actors, dialogue]
---

# Relationships (RELA, ASTP)

A `RELA` record links two actor bases and says what they are to each other. It has a rank
from lover to archnemesis, a secret flag, and an optional link to an `ASTP` record. An
`ASTP` record names the kind of link in words, for example `Spouse`, `ParentChild`, or
`JarlHousecarl`. It has four titles (male and female, for each side) and a family flag.

Hostility and the dialogue conditions `GetRelationshipRank` and `HasAssociationType` read
these records. See [factions](factions.md) for the related faction records.

Reference: xEdit `dev-4.1.6`, `Core/wbDefinitionsTES5.pas`, `wbRecord(RELA, 'Relationship', ...)`
and `wbRecord(ASTP, 'Association Type', ...)`.

## Fields

`RELA`:

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `DATA` | 16 bytes | Everything else, below |

`ASTP`:

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `MPRT` | zstring | Male parent title |
| `FPRT` | zstring | Female parent title |
| `MCHT` | zstring | Male child title |
| `FCHT` | zstring | Female child title |
| `DATA` | uint32 | Flags. `0x01` is a family link |

The titles are plain zstrings, not lstrings. xEdit calls them `wbString`. So they are the
same in every language.

## RELA DATA

| Offset | Type | Field |
| --- | --- | --- |
| 0 | FormID | Parent: an `NPC_` or null |
| 4 | FormID | Child: an `NPC_` or null |
| 8 | uint16 | Rank |
| 10 | uint8 | Unknown. Always 0 in vanilla |
| 11 | uint8 | Flags. `0x80` is secret |
| 12 | FormID | Association type: an `ASTP` or null |

"Parent" and "child" are only the names of the two ends. The association type says what the
link is: family, courtship, work, or rivalry. A `Spouse` link also has a parent and a child.

A null side means no actor. A record with only one side cannot describe a pair.

## Rank

The stored value counts up from the friendliest rank. `GetRelationshipRank` counts down
from +4.

| Stored | Name | `GetRelationshipRank` |
| --- | --- | --- |
| 0 | Lover | +4 |
| 1 | Ally | +3 |
| 2 | Confidant | +2 |
| 3 | Friend | +1 |
| 4 | Acquaintance | 0 |
| 5 | Rival | -1 |
| 6 | Foe | -2 |
| 7 | Enemy | -3 |
| 8 | Archnemesis | -4 |

A pair without a record has the rank 0 too, so no condition can tell it from Acquaintance.
[`GetLowestRelationshipRank`](../scripting/condition-functions-world.md#relationships) can: it
reads only records.

There is one rank for a pair of bases. It holds in both directions, so it does not matter which side
is the parent.

## The secret flag

The game reads bytes 8 to 11 as one number, with the secret flag as its highest bit. That is `0x80`
of the byte at offset 11. xEdit also names bit 6 of the `RELA` record header Secret. Vanilla data
does not agree: 7 records set the `DATA` bit, 6 set the header bit, and `JulienneTasius` sets only
the `DATA` bit.

A new rank from a script keeps the secret bit. Rank 0 clears it.

## ASTP titles

Either side may have no titles. A symmetric link such as `Courting` has only parent titles
(`Boyfriend`, `Girlfriend`). `Spouse` has the same titles on both sides (`Husband`, `Wife`), so
it reads the same from either end.

## Scripted ranks

`RELA` gives the rank the author set between two bases. The Papyrus function
`Actor.SetRelationshipRank` changes it at runtime. A scripted rank wins over the record.

## Vanilla counts

On the five masters plus the Creation Club plugins of a stock install: 673 `RELA` records
and 20 `ASTP` records, all decode. Every `RELA` names both sides, and no pair appears twice.
430 `RELA` records link an `ASTP`, and every link resolves. 10 `ASTP` records are family
links.

Ranks: ally 257, friend 152, confidant 89, acquaintance 68, lover 50, rival 48, foe 8, enemy
1, archnemesis 0.

The 20 association types: `AuntUncle`, `BossEmployee`, `BusinessPartners`, `Conspirators`,
`Courting`, `Cousins`, `FavorTarget`, `GrandAuntUncle`, `GrandparentGrandchild`,
`GreatGrandparentGreatgrandchild`, `InLawAuntUncle`, `InLawBrotherSister`,
`InLawGrandparentGrandchild`, `InLawParentChild`, `JarlHousecarl`, `JarlSteward`,
`MasterAssistant`, `ParentChild`, `Siblings`, `Spouse`.
