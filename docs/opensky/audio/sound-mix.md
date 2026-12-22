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
| `NDSC` | Holds every voice except the dialogue partner's and the player's flat one; `VoiceMix` sets their levels |
| `MDSC` | Falls to `SoundCategoryMix.musicDuckLevel` during a conversation, over `fMusicDuckingSeconds`, and comes back over `fMusicUnDuckingSeconds` |
| `SMSC` | Silent while the skills menu is open |
| `DDSC` | Nothing: the dialogue partner's voice stays at full level |

OpenSky reads them through the same INI chain as the LOD settings, so a user's `Skyrim.ini`
wins. The `SFDC` fade uses the music seconds.

[WARNING] How far music and the dialogue sounds duck is not in the data. The two levels are
OpenSky's values, and the fade timing of `SFDC` is borrowed from the music duck.
Both are in the [unverified values](../unverified-values.md).

## A sound with no descriptor

Music tracks and the dialogue voice files have no `SNDR`. They take the category their kind maps
to: music takes `MDSC`, the conversation's speaker `DDSC`, and any other voice `NDSC`.

## Voices

`VoiceMix` applies the [highlighting of near
voices](../../skyrim/animation/lip-sync.md#what-stops-a-line). Each frame it gets every playing
voice with the listener's distance to the speaker's feet and the seconds it has left. A near voice
in its last half second no longer turns the others down, but it keeps its own level to the end. A
voice that starts while a near one plays starts turned down, with no fade.

When a talking actor becomes the dialogue partner, `VoiceMix` moves its share from `NDSC` to `DDSC`.
In between, the voice sounds with a part of each category's level. A line the partner starts later
is in `DDSC` from its first moment.

`AudioCoordinator` gives each voice a `VoiceStanding`: the feet of the actor that speaks, and
whether it belongs in `DDSC`. A talking object and a line in the player's head have no feet there, so
they are neither near nor far. The player's own flat voice is in `DDSC`, like the partner's.

## Rumble

OpenSky takes each bus level as the sum of every rumbling sound's send times the level
the listener hears of it now; how the game feeds a send into its bus was not traced. While the
world is paused the motors stop.

[WARNING] How a sound's send feeds the bus, and when the weapon rumble plays, on every blow or
only on some, are OpenSky's reading. Both are in the
[unverified values](../unverified-values.md).

## Reading it

`state frame` shows `soundMix`: the inputs (`menuMode`, `loading`, `dialogue`, `submerged`,
`statsMenu`), the `menuLevel`, `dialogueLevel`, `musicLevel`, and `otherVoicesLevel` (the voices
that are not near), the level and pause of
each role's category, and `menuValues`, the audio menu value of each category by its editor ID.
`debug setting audio.category.AudioCategoryMUS=0.2` sets one.
