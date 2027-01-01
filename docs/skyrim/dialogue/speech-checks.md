---
type: Game Behaviour
title: Speech checks
description: The bribe price and the intimidation check behind GetBribeSuccess and
  GetIntimidateSuccess, and their game settings.
tags: [engine, dialogue, conditions, speech]
---

# Speech checks

A dialogue line can offer a bribe or an intimidation. Its conditions `GetBribeSuccess` (654)
and `GetIntimidateSuccess` (655) decide whether the player succeeds. Both formulas come from
UESP "Skyrim:Speech" (<https://en.uesp.net/wiki/Skyrim:Speech>).

## Bribe

```text
morality = Morality * fBribeMoralityMult + 1
base     = NPC level * fBribeNPCLevelMult + player level
           - (player Speech - NPC Speech - 100) * fBribeSpeechcraftMult
bribe    = round(base ^ fBribeCostCurve * fBribeScale * morality)
```

The UESP formula has unbalanced brackets. `GetBribeSuccess` is 1
when the player carries at least the bribe times the "Mod Bribe Amount" perk entry point
(46) in gold.

## Intimidation

```text
player scariness = player level * (1 + max(-1, (player Speech - NPC Speech) / 100))
                   ^ fIntimidateSpeechcraftCurve
NPC scariness    = NPC level * fIntimidateConfidenceMult<Confidence>
```

The "Mod Player Intimidation" perk entry point (43) multiplies the player's scariness.
`GetIntimidateSuccess` is 1 when the player is scarier than the NPC. Confidence is the
actor value 1: 0 Cowardly, 1 Cautious, 2 Average, 3 Brave, 4 Foolhardy.

## Game settings

`Skyrim.esm` sets only `fBribeCostCurve` (1.4), `fBribeScale` (0.5), and
`fBribeSpeechcraftMult` (0.1). A setting the load order does not hold falls back to the game's
built-in default from the [CK settings list](https://ck.uesp.net/wiki/Category:Settings):

| Setting | Default |
| --- | --- |
| `fBribeMoralityMult` | 1 |
| `fBribeNPCLevelMult` | 0.1 |
| `fIntimidateSpeechcraftCurve` | 1.5 |
| `fIntimidateConfidenceMultCowardly` | 0, so a coward always yields |
| `fIntimidateConfidenceMultCautious` | 0.5 |
| `fIntimidateConfidenceMultAverage` | 1 |
| `fIntimidateConfidenceMultBrave` | 1.5 |
| `fIntimidateConfidenceMultFoolhardy` | 100, so a foolhardy NPC is all but fearless |

## The mark

A successful check changes nothing by itself: it sets no mark and moves no gold. The script of the
dialogue line does both, through `FavorDialogueScript`.

| Function of `FavorDialogueScript` | What it does |
| --- | --- |
| `Bribe` | With enough gold: takes it, then calls `SetBribed` |
| `Intimidate` | Calls `SetIntimidated` |
| `ArrestPersuade` | Calls `SetBribed`, so a persuaded guard counts as bribed |
| `Persuade` | Sets no mark |

An actor holds one mark at a time, bribed or intimidated. `SetBribed(true)` and
`SetIntimidated(true)` set their own kind and start the time again. `false` takes the mark away,
whichever kind it is.

The mark has a last date, which is the day after it was set, and it holds through that day. So it
lasts between 24 and 48 hours. Example: a bribe on the 17th at 13:00 ends at midnight after the 18th.
The game adds 1 to the day number and does not step to the next month, so a mark of a month's last
day ends at the first midnight.

`IsBribed`, `IsIntimidated`, and the conditions `IsBribedbyPlayer` (402) and `IsIntimidatedbyPlayer`
(116) are true for their own kind until the mark ends.

A won check teaches Speech ([skill advancement](../progression/skill-advancement.md)).
