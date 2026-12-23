---
type: Game Behaviour
title: Papyrus spell natives
description: Why Spell.Cast is latent while its effect applies at once, and the casting source numbers.
tags: [engine, papyrus, magic]
---

# Papyrus spell natives

## Latent casts

`Spell.Cast` and `Spell.RemoteCast` are on the wiki's [Latent
Functions](https://ck.uesp.net/wiki/Category:Latent_Functions) list, so the script that calls them
waits until the call returns. The cast itself still applies at once, as the cast page says: "This
function casts the spell instantaneously." So a script that casts and then reads `HasMagicEffect`
sees the effect. The other natives here are delayed: they return on the next frame ([native
timing](papyrus-threads.md#when-a-native-returns)).

## Casting sources

Casting sources are xEdit's `wbCastingSourceEnum`: 0 Left, 1 Right, 2 Voice, 3 Instant. The wiki's
`EquipSpell` page uses the same numbers.
