---
type: Subsystem
title: Journal stats page
description: How the journal's Stats page gets its categories and values.
tags: [engine, ui, journal]
---

# Stats page

This page adds to the [journal](journal.md).

The Stats page is `/QuestJournalFader/Menu_mc/StatsFader/Page_mc`. On load it builds six
categories: General, Quest, Combat, Magic, Crafting, and Crime. When the page first opens and
its `bUpdated` is false, it calls `updateStats` with the callback `PopulateStatsList`. That
function reads its arguments in fours: the stat name without its `$`, the value, the category
index, and one value it does not read. It appends, so OpenSky calls it once per open, right
after the movie starts, and sets `bUpdated` so the page does not ask again.

The stats are the misc stats `Game.QueryStat` reads. The names come from the Creation Kit page
<https://ck.uesp.net/wiki/QueryStat_-_Game>, which lists 104 of them. The page does not give
categories. The list runs in the six groups' order, so OpenSky splits it there: General ends at
"Mauls", Quest at "Questlines Completed", Combat at "Bunnies Slaughtered", Magic at "Souls
Trapped", Crafting at "Wings Plucked", and Crime holds the rest. The page leaves out the
ten per-hold bounties, which is OpenSky's reading.

The stats are saved in the `MSTS` chunk. OpenSky counts these:

| Stat | Counted when |
| --- | --- |
| Quests Completed, and the quest type's own stat | A journal quest is completed the first time |
| Misc Objectives Completed | An objective of a misc quest is completed the first time |
| Locations Discovered | A map marker is discovered |
| Dungeons Cleared | A location clears |
| Skill Increases | A skill gains a level |
| Training Sessions | A trainer trains the player |
| Diseases Contracted | The player catches a disease |
| People, Animals, Creatures, Undead, Daedra, and Automatons Killed | The player kills an actor of that type |
| Weapons Made, Armor Made, Weapons Improved, Armor Improved | The player crafts or tempers one |
| Potions Mixed, Poisons Mixed | The player brews one, or cooks food |
| Food Eaten, Potions Used, Ingredients Eaten, Poisons Used | The player eats, drinks, or uses one |
| Gold Found, Most Gold Carried | The player picks up gold, or carries more than before |
| Barters, Chests Looted | The player trades, or opens a container |
| Hours Slept, Hours Waiting | The player rests |
| Words Of Power Learned, Words Of Power Unlocked, Times Shouted | The player learns, unlocks, or shouts |
| Souls Trapped, Soul Gems Used, Magic Items Made | The player traps a soul, recharges, or enchants |
| Ingredients Harvested, Nirnroots Found | The player harvests a plant |
| Books Read, Skill Books Read, Spells Learned | The player reads a book the first time |
| Locks Picked | The player picks a lock |
| Pockets Picked, Items Pickpocketed | The player pickpockets |
| Total Lifetime Bounty, Largest Bounty, Fines Paid | A bounty is placed or paid |
| Times Jailed, Days Jailed, Jail Escapes | The player is jailed, serves, or escapes |
| Items Stolen, Horses Stolen, Assaults, Murders, Trespasses | The player commits the crime |
| Days Passed, Days as a Vampire, Days as a Werewolf | The clock passes midnight |
| Mauls, Bunnies Slaughtered | The player kills in beast form, or kills a rabbit |
| Critical Strikes, Sneak Attacks, Backstabs | The player lands a critical hit or a sneak attack |
| Weapons Disarmed, Dragon Souls Collected | The player disarms an actor, or gains a dragon soul |
| Shouts Learned, Shouts Unlocked, Shouts Mastered | A script teaches or unlocks a word, or a soul unlocks a shout's last word |

`Game.IncrementStat` and `Game.QueryStat` change and read any of them. The quest type's stat is
the one its name gives: main quests count "Main Quests Completed", Dawnguard quests (type 10)
"Dawnguard Quests Completed", and so on. Every other stat stays 0 until a script counts it, as
Persuasions, Bribes, and Intimidations do in the game too.

The four "Favorite" rows show a name instead of a count: the weapon, the spell, the school, and
the shout the player used most, or "None"
([general stats](statistics.md#favourites)).

What raises each stat in the game is on [General stats](statistics.md).
