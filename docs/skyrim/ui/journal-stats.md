---
type: Game Behaviour
title: Journal stats page
description: How the journal movie's Stats page gets its categories and values.
tags: [engine, ui, journal]
---

# Stats page

This page adds to the [journal](journal.md).

The Stats page is `/QuestJournalFader/Menu_mc/StatsFader/Page_mc`. On load it builds six
categories: General, Quest, Combat, Magic, Crafting, and Crime. When the page first opens and
its `bUpdated` is false, it calls `updateStats` with the callback `PopulateStatsList`. That
function reads its arguments in fours: the stat name without its `$`, the value, the category
index, and one value it does not read. It appends, so it must be called once per open.

The stats are the misc stats `Game.QueryStat` reads. The names come from the Creation Kit page
<https://ck.uesp.net/wiki/QueryStat_-_Game>, which lists 104 of them. The page does not give
categories. The list runs in the six groups' order: General ends at
"Mauls", Quest at "Questlines Completed", Combat at "Bunnies Slaughtered", Magic at "Souls
Trapped", Crafting at "Wings Plucked", and Crime holds the rest.

`Game.IncrementStat` and `Game.QueryStat` change and read any of them. Persuasions, Bribes, and
Intimidations stay 0 until a script counts them in the game. The same holds for Side Quests
Completed and Nirnroots Found: completing a side quest (type 8) raises only Quests Completed, and
picking a nirnroot raises neither. A miscellaneous quest (type 6) does not raise Quests Completed.
The quest types 1 to 5, 7, and 9 to 11 raise Quests Completed and the stat of their type.

What raises each stat in the game is on [General stats](../progression/statistics.md).
