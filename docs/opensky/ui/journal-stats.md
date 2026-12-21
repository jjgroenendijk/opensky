---
type: Subsystem
title: Journal stats page
description: How OpenSky fills the journal's Stats page and which stats it counts.
tags: [engine, ui, journal]
---

# Stats page

This page adds to the [journal](journal.md). The movie's page is on [the Skyrim
page](../../skyrim/ui/journal-stats.md).

OpenSky calls `updateStats` once per open, right after the movie starts, and sets `bUpdated` so the
page does not ask again. It splits the list at the group ends the Skyrim page names.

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

The quest type's stat is
the one its name gives: main quests count "Main Quests Completed", Dawnguard quests (type 10)
"Dawnguard Quests Completed", and so on. Every other stat stays 0 until a script counts it.

The bounty of each hold, and the shared one of the Orc strongholds, follows the crime stats while it
is above 0.

The four "Favorite" rows show a name instead of a count: the weapon, the spell, the school, and
the shout the player used most, or "None"
([general stats](../../skyrim/progression/statistics.md#favourites)).
