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
| `TSSC` | Its sounds start at a pitch that follows the speed of time |
| `DDSC` | Nothing: the dialogue partner's voice stays at full level |

OpenSky reads them through the same INI chain as the LOD settings, so a user's `Skyrim.ini`
wins. The `SFDC` fade uses the music seconds.

[WARNING] How far music and the dialogue sounds duck is not in the data. The two levels are
OpenSky's values, and the fade timing of `SFDC` is borrowed from the music duck.
Both are in the [unverified values](../unverified-values.md).

## Pitch and level of one play

`SoundPlay` draws the [rate and level of each play](../../skyrim/audio/sound-mix.md#pitch-and-level-of-one-play)
from the descriptor's `BNAM`. Every sound with a descriptor passes it: effects, footsteps, impacts,
and interface sounds. The draw happens when the sound is asked for, before its file is loaded.

- A placed sound takes its rate on the player node, which allows 0.5 to 2. This keeps one-shots on
  their shared nodes. What is left of the rate goes into the sample rate of the PCM.
- A flat sound takes the whole rate in the sample rate, because only the environment node reads the
  node's rate.
- The level is part of the source's gain.

Example: rate 0.46 gives a placed sound a node rate of 0.5 and 0.92 times its sample rate.

The time factor of `TSSC` is the speed the world runs at: slow time, the bow zoom, and the kill
camera.

## A sound with no descriptor

Music tracks and the dialogue voice files have no `SNDR`. They take the category their kind maps
to: music takes `MDSC`, the conversation's speaker `DDSC`, and any other voice `NDSC`. A line in the
player's head and a line of a speaker that is no actor have [no
category](../../skyrim/audio/sound-mix.md#voices-with-no-category), so only the master volume changes
them.

## Voices

`VoiceMix` applies the [highlighting of near
voices](../../skyrim/animation/lip-sync.md#what-stops-a-line). Each frame it gets every playing
voice with the listener's distance to the speaker's feet and the seconds it has left. A near voice
in its last half second no longer turns the others down, but it keeps its own level to the end. A
voice that starts while a near one plays starts turned down, with no fade.

When a talking actor becomes the dialogue partner, `VoiceMix` moves its share from `NDSC` to `DDSC`.
In between, the voice sounds with a part of each category's level. A line the partner starts later
is in `DDSC` from its first moment.

`AudioCoordinator` gives each voice a `VoiceStanding`: the feet of the actor that speaks, whether it
belongs in `DDSC`, and whether it has no sound category at all. A talking object and a line in the
player's head have no feet there and no category. The player's own flat voice is in `DDSC`, like the
partner's.

## Rumble

OpenSky takes each bus level as the sum of every rumbling sound's send times the level
the listener hears of it now; how the game feeds a send into its bus was not traced. While the
world is paused the motors stop.

[WARNING] How a sound's send feeds the bus, and when the weapon rumble plays, on every blow or
only on some, are OpenSky's reading. Both are in the
[unverified values](../unverified-values.md).

## Reading it

`state frame` shows `soundMix`: the inputs (`menuMode`, `loading`, `dialogue`, `submerged`,
`statsMenu`), the `menuLevel`, `dialogueLevel`, `musicLevel`, `timePitch` (the pitch multiplier of
`TSSC`), and `otherVoicesLevel` (the voices that are not near), the level and pause of each role's
category, and `menuValues`, the audio menu value of each category by its editor ID.
`debug setting audio.category.AudioCategoryMUS=0.2` sets one.
