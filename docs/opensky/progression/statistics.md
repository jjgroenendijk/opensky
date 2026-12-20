---
type: Subsystem
title: General stats
description: How OpenSky counts the stats of the journal's General Stats page where the game's rules leave a choice.
tags: [journal, stats, ui]
---

# General stats

The game's rules for each stat are on [the Skyrim page](../../skyrim/progression/statistics.md).

Which stats OpenSky counts so far is on [journal](../ui/journal-stats.md). Some rules
on the Skyrim page leave a choice, and OpenSky reads them like this:

- A kill counts only when the player is the killer. The victim's `ActorType*` keywords, on its
  race or its base, pick the stats: `ActorTypeNPC` is People, `ActorTypeAnimal` Animals,
  `ActorTypeUndead` Undead, `ActorTypeDaedra` Daedra, and `ActorTypeDwarven` Automatons.
  `ActorTypeCreature` counts as Creatures only without the animal and undead keywords. So a
  victim with both the Daedra and the creature keywords raises both stats.
- A location counts on Dungeons Cleared the first time it clears, whether its last boss dies or a
  script calls `Location.SetCleared`.
- Skill Increases rises once for each level a skill gains, training included.
- A forge craft raises Weapons Made or Armor Made by the made item's type; jewellery is armour.
  A cooking craft raises Potions Mixed. A temper raises Weapons Improved or Armor Improved.
- A brew at an alchemy lab raises Potions Mixed or Poisons Mixed once, whatever number of potions
  it makes.
- Eating food raises Food Eaten, and drinking a potion Potions Used. The food flag on the `ALCH`
  record tells them apart. Drinking a poison raises nothing. Eating an ingredient raises
  Ingredients Eaten. Putting a poison on a weapon raises Poisons Used.
- Gold the player takes from the world, a container, or a body raises Gold Found by the amount.
  Gold from a sale, a reward, or a script does not. Most Gold Carried takes the player's gold after
  each such take and each trade, when it is higher.
- Each buy and each sell with a merchant raises Barters, whatever the number of items.
- Opening a container that is not a body raises Chests Looted, each time.
- Each hour the player sleeps or waits in the rest menu raises Hours Slept or Hours Waiting.
- A word of power counts on Words Of Power Learned the first time the player knows it, and on Words
  Of Power Unlocked the first time it is unlocked, by a dragon soul or by `Game.UnlockWord`.
- Each shout raises Times Shouted, at any length. A soul a soul trap puts in a gem raises Souls
  Trapped. A soul gem that recharges a weapon raises Soul Gems Used. Each enchanted item raises
  Magic Items Made.
- A harvest raises Ingredients Harvested by the number of ingredients it gives, so the Green Thumb
  perk counts twice. A harvested `Nirnroot` also raises Nirnroots Found.
- A book counts the first time the player reads it. A skill book raises Skill Books Read, and any
  other book, a note or a spell tome too, raises Books Read. A tome that teaches a new spell also
  raises Spells Learned. A spell from a script does not count.
- A clock move that passes midnight sends one day-passed event: a frame, a step of the rest
  menu, fast travel, or a jail term. Setting the clock, as a load or a script's set time does,
  sends none.
- `Game.TeachWord` counts Shouts Learned for each shout with the word that the player could not
  use before: no `AddShout`, not on the player's record, and no other word of it known.
- A tie between two favourites goes to the one used last. A weapon counts on each melee swing
  and each bow or crossbow shot; a staff does not count. Scrolls do not count for Favorite
  Spell.
