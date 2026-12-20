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

The tree places most game sounds under these categories. For example, the voices sit under
`AudioCategoryVOCGeneral`, whose parent is `AudioCategoryPausedDuringMenu`, so speech holds
still in a menu. The interface sounds sit under `AudioCategorySFX` and keep playing.

The four seconds come from `Skyrim_Default.ini` `[Audio]`: `fMusicDuckingSeconds=6.0`,
`fMusicUnDuckingSeconds=8.0`, `fMenuModeFadeOutTime=3.0`, and `fMenuModeFadeInTime=1.0`.

## Rumble

A sound shakes the controller when its output model (`SOPM`) sets Allows Rumble and its
descriptor's `LNAM` sends some of its level to the motors ([sound](../formats/sound.md)).
Behaviour described from a clean-room read of `SkyrimSE.exe` 1.7.104.0 on 2026-11-06 (only the
behaviour was reported, no code). The game meters two rumble buses, one per motor, and sets both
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
