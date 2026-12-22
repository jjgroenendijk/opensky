---
type: Game Behaviour
title: Sound mix
description: How the sound categories set each sound's level - static volumes, the menu fade and pause, the dialogue duck, the loading pause, and the under-water mute.
tags: [engine, audio, mix, menus, dialogue]
---

# Sound mix

Every sound descriptor (`SNDR`) names a sound category (`SNCT`). The categories form a tree
under `_AudioCategoryMaster`, like the busses of a mixing desk
([Sound Category](https://ck.uesp.net/wiki/Sound_Category)). A sound's level is the product of
what each category on the way to the root does to it.

## What a category does

- **Static volume.** `VNAM` is a level from 0 to 1. The install uses 1.0, 0.9, and 0.7. For
  example, `AudioCategoryMUS` is 0.7 and `_AudioCategoryMaster` 0.9, so music plays at 0.63
  before the player's sliders.
- **Mute when submerged.** `FNAM` flag 0x01. The category is silent while the camera is under
  water. In the install `AudioCategoryMuteSubmerged`, `AudioCategoryAMB`, and
  `AudioCategoryAMBr` have it.
- **Menu value.** The audio menu's slider for a category with the show-in-menu flag
  ([sound records](../formats/sound.md#menu-values-and-audiomenu)). Every other category keeps 1.0.

A category's level is its own `VNAM` times its menu value times its parent's level, up to the
root. The master slider is applied on top of that. For example, music in
`AudioCategoryMUS` plays at 0.7 × 0.5 (its default slider) × 0.9 (`_AudioCategoryMaster`) =
0.315, times the master slider. The pause and fade levels below chain through the parents in the
same way.

The default objects (`DOBJ`) name the categories with a rule. The record is merged per tag over
all plugins, because the Survival Mode plugin replaces `DefaultObjectManager` with only its own
seven entries.

| Tag | Meaning |
| --- | --- |
| `PDMC` | Pause During Menu Category (Fade) |
| `PIMC` | Pause During Menu Category (Immediate) |
| `PDLC` | Pause During Loading Menu |
| `SFDC` | SFX To Fade In Dialogue Category |
| `NDSC` | Non-Dialogue Voice Category |
| `MDSC` | Music Sound Category |
| `SMSC` | Stats Mute Category |
| `DDSC` | Dialogue Voice Category |
| `TSSC` | Time sensitive sound category |

The tree places most game sounds under these categories. For example, the voices sit under
`AudioCategoryVOCGeneral`, whose parent is `AudioCategoryPausedDuringMenu`, so speech holds
still in a menu. The interface sounds sit under `AudioCategorySFX` and keep playing.

The menu fade takes its seconds from `Skyrim_Default.ini` `[Audio]`: `fMenuModeFadeOutTime=3.0` and
`fMenuModeFadeInTime=1.0`.

## The dialogue menu

Only the player's dialogue menu turns other sounds down. A conversation between two NPCs does not.

- When the menu opens, the `SFDC` and the `NDSC` category both go down by 9 dB, a level of 0.355,
  over 1.5 s.
- When it closes, both go back to their full level over 1.0 s.
- The three numbers are INI defaults built into the game. The install's INI files do not set them.
- Music does not go down. Music only goes down under another [music type](music.md).
  `fMusicDuckingSeconds=6.0` and `fMusicUnDuckingSeconds=8.0` in `Skyrim_Default.ini` belong to
  that.

Example: a waterfall that plays at 0.8 in the `SFDC` category plays at 0.28 after 1.5 s.

How nearby voices turn other voices down is on the
[lip sync](../animation/lip-sync.md#what-stops-a-line) page.

A new voice line starts at once at the level of its own group: the dialogue category for the player
and the player's partner, near or far for everybody else. Only a line that already plays fades when
its group changes: over 1 s to or from the dialogue category, and over 0.5 s between near and far.
Example: an NPC is in the middle of an idle line when the player starts to talk to that NPC. The line
moves to the dialogue category over 1 s.

## Voices with no category

Two kinds of voice have no sound category:

- A `Say` in the player's head by an actor below the high AI level. A high-level speaker ignores the
  flag, so its line is a normal voice at its place.
- A line of a talking object, such as an activator that is no actor.

Such a voice is neither near nor far. It turns no voice down, and nothing turns it down: not a near
voice, and not the dialogue menu. Only the master slider changes its level. The voice slider and the
volumes of the categories do not. A normal voice at the default sliders has 0.9 × 0.8 × 0.9 = 0.648
before distance, so a voice with no category is about 3.8 dB louder.

A line in the player's head always uses the 2D default output model `SOMDialogue2D`, even when the
line names its own. A talking object without the flag uses the line's own model, or else
`SOMDialogue3DDefault`, and fades with distance from the object.

A high-level actor whose line has a 2D output model still counts as near or far by the distance from
the actor to the listener.

## Pitch and level of one play

Every play of a sound descriptor (`SNDR`) uses the values of its `BNAM`
([sound records](../formats/sound.md#sndr)).

The playback rate is `1 + (shift + random) / 100`:

- `shift` is the frequency shift. `1 + shift / 100` is limited to 0.1 to 2.
- `random` is drawn evenly between minus and plus the frequency variance, once at each start. A
  loop keeps its rate on every turn.
- The rate is multiplied by the pitch multiplier of the category and of each parent. These are 1
  unless a script or slow time changes them.
- The rate is a plain ratio, not semitones: 1.1 plays the file 10% faster and higher. The final
  ratio is at most 2. There is no lower limit: a variance as large as the fixed part can bring the
  rate to 0 or below. The sound then plays so slowly that it is silence. No vanilla record does this.

The level adds up in decibels:

```text
level = 20 * log10(volume product) - static - random - fades - distance
gain  = 10 ^ (level / 20)
```

- The volume product is the master slider, the volume the play asked for, and the static volume and
  menu value of each category up to the root. It is at most 1.
- `static` is the static attenuation.
- `random` is drawn once for each play, from 0 up to but not including the decibel variance, in
  steps of 0.01 dB. It only makes a sound quieter.
- `distance` is 20 * log10 of the distance curve's value. It is measured again about every 65 ms.
- The level is limited to -100 dB to 0 dB. A muted sound, or one past its greatest distance, is at
  -100 dB. A loop past its greatest distance stops, and starts again back in range.

Example: `FSTStoneRunLSD` has shift 10, frequency variance 8, decibel variance 6, and static
attenuation 3.08 dB. Its rate lies between 1.02 and 1.18, and it is 3.08 to 9.07 dB quieter.

There is no limit on the number of voices and no stealing. Each play gets its own voice. When the
audio system cannot make one, the new sound does not play, and the running ones go on.

Voice lines and music tracks are files with no `SNDR`. They play at rate 1, with no random part and
no static attenuation.

Slow time sets the pitch multiplier of one category, the default object `TSSC`, which is
`AudioCategoryNPCKillMove` in vanilla. The value is the global time multiplier times the kill
camera's time factor, set again only after a change of more than 0.05. The bow zoom of Steady Hand
and the Slow Time shout both change the global time multiplier, so both count. All 31 vanilla
sounds of that category are kill move sounds; every other sound keeps its pitch. A sound that
already plays keeps its rate, and the new multiplier counts from its next start.

## Rumble

A sound shakes the controller when its output model (`SOPM`) sets Allows Rumble and its
descriptor's `LNAM` sends some of its level to the motors ([sound](../formats/sound.md)).
The game meters two rumble buses, one per motor, and sets both
motors every frame:

```text
adj   = fAudioRumblePowerAttackAdj (0.15) during a player power attack, else 0
small = L_small ^ max(fAudioRumbleSmallExponent (0.4) - adj, 0.01)
big   = L_big   ^ max(fAudioRumbleBigExponent (0.5) - adj, 0.01)
```

Each motor then passes a dead zone and a lerp range; their defaults (0, and 0 to 1) leave the
value as it is. So the rumble follows the sound's level as it plays and lasts as long as the
sound. The big motor plays on the left handle and the small one on
the right.

A blow from the player's weapon plays the weapon's Rumble tab: the left motor strength on the
big motor, the right on the small one, for the tab's seconds ([items](../formats/item-records.md)).

Every rumble follows the Gameplay page's Vibration switch, like a shout's
([shouts](../magic/shouts.md#rumble)).
