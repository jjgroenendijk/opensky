---
type: Subsystem
title: Magic menu
description: How OpenSky fills the magic menu movie.
tags: [engine, magic, effects, actors, alchemy]
---

# Magic menu

The movie's fields are on [the Skyrim page](../../skyrim/ui/magic-menu.md).

## Magic menu

On the first write with rows, OpenSky opens the panel with `ShowItemsList`, as the inventory does
([inventory navigation](inventory-menu.md#navigation)). `openskycli menu magic` fills the movie with
a made-up spell list and prints how many tab and spell rows it drew, and the texts on the spell
card.

The card text is HTML. `MagicDescriptionText` puts the game's font markup around each filled-in
tag, and the movie passes the text to `SetText` with `true` as the second argument. A
`<global=EditorID>` tag reads the running value of the global, so a value a script set shows too.

The recharge is the recovery time of the last unlocked word, or of the first word when none is
unlocked, times the player's Shout Recovery Mult. Which word the game uses is not confirmed
([unverified values](../unverified-values.md)). The movie also reads `soulSpent` on the
After the player spends a dragon soul, OpenSky sends the shout's card again with `soulSpent` set.
