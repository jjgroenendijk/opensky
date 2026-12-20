---
type: Subsystem
title: Sound mix
description: How OpenSky applies the sound category rules: the actions of each default object tag, the duck levels it chose, and the rumble buses.
tags: [engine, audio, mix, menus, dialogue]
---

# Sound mix

The game's sound categories are on [the Skyrim page](../../skyrim/audio/sound-mix.md).

## Default object tags

| Tag | What OpenSky does while it applies |
| --- | --- |
| `PDMC` | In menu mode, fades to silence over `fMenuModeFadeOutTime`, then pauses. Fades back in over `fMenuModeFadeInTime` |
| `PIMC` | Pauses at once in menu mode |
| `PDLC` | Pauses while a loading screen shows |
| `SFDC` | Falls to `SoundCategoryMix.dialogueDuckLevel` during a conversation |
| `NDSC` | The same as `SFDC`, so other actors' speech is quieter than the speaker's |
| `MDSC` | Falls to `SoundCategoryMix.musicDuckLevel` during a conversation, over `fMusicDuckingSeconds`, and comes back over `fMusicUnDuckingSeconds` |
| `SMSC` | Silent while the skills menu is open |
| `DDSC` | Nothing: the speaker stays at full level |

OpenSky reads them through the same INI chain as the LOD settings, so a user's `Skyrim.ini`
wins. The `SFDC` and `NDSC` fades use the music seconds.

[WARNING] How far music and the dialogue sounds duck is not in the data. The two levels are
OpenSky's values, and the fade timing of `SFDC` and `NDSC` is borrowed from the music duck.
Both are in the [unverified values](../unverified-values.md).

## A sound with no descriptor

Music tracks and the dialogue voice files have no `SNDR`. They take the category their kind maps
to: music takes `MDSC`, the conversation's speaker `DDSC`, and any other voice `NDSC`.

## Rumble

OpenSky takes each bus level as the sum of every rumbling sound's send times the level
the listener hears of it now; how the game feeds a send into its bus was not traced. While the
world is paused the motors stop.

[WARNING] How a sound's send feeds the bus, and when the weapon rumble plays, on every blow or
only on some, are OpenSky's reading. Both are in the
[unverified values](../unverified-values.md).

## Reading it

`state frame` shows `soundMix`: the inputs (`menuMode`, `loading`, `dialogue`, `submerged`,
`statsMenu`), the `menuLevel`, `dialogueLevel`, and `musicLevel`, the level and pause of
each role's category, and `menuValues`, the audio menu value of each category by its editor ID.
`debug setting audio.category.AudioCategoryMUS=0.2` sets one.
