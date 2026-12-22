---
type: File Format
title: Loading screen records
description: Skyrim SE LSCR loading screens, their fields, and how the game picks one.
tags: [format, plugin, ui]
---

# Loading screen records

`LSCR` is a loading screen: a model, a tip, and the conditions for showing it. How a screen
shows during a transition is on the [loading screens](../ui/loading-screens.md) page.

Source: xEdit `dev-4.1.6`, commit `9fb0168`,
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
and
[`wbDefinitionsCommon.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsCommon.pas).
All integers are little-endian. Field and size counts were checked on the five masters of the
install with a field census.

## Fields

| Field | Type | Meaning |
| --- | --- | --- |
| `DESC` | lstring | Tip text. A localized plugin keeps it in the `.strings` table, not `.dlstrings` |
| `CTDA` | conditions | When the screen may show |
| `NNAM` | FormID | `STAT` shown behind the text |
| `SNAM` | float | Initial scale |
| `RNAM` | 3 int16 | Initial rotation, degrees |
| `ONAM` | 2 int16 | Rotation offset min and max |
| `XNAM` | 3 floats | Initial translation |
| `MOD2` | zstring | Camera path file |

Header flag 0x400 shows the screen in the main menu.

## Selection

The game picks a screen when the loading menu opens:

1. The candidates are the screens whose conditions pass on the player and that have a model.
   Before a game is loaded, the candidates are the screens with header flag 0x400 instead.
2. A screen with conditions counts as a specific screen. If any specific screen is a
   candidate, the game picks at random among the specific ones only. Otherwise it picks at
   random among all candidates.
3. The chosen screen's tip shows first. Each later tip request from the loading movie picks a
   random screen that gave no tip yet, from all screens that may show, also those without a
   model. So no tip comes twice in one loading screen. When every screen gave its tip, the last
   one stays.

When no candidate has a model, no screen is chosen. The first tip then comes from a specific
screen when there is one, and the later tips from all the others. Each opening of the menu starts
again with all screens: nothing is remembered from the last one.

## On the install

The five masters hold 371 `LSCR` records. Their conditions run on the subject 380 times and
on a reference 4 times. The most common functions are `GetInCurrentLoc` (191) and
`GetRandomPercent` (133); quest stage and global checks make up most of the rest.

With the destination's location as the current location, 237 of the 351 resolved screens pass
with no location, 254 for `WhiterunLocation` and `SolitudeLocation`, 238 for
`BleakFallsBarrowLocation`, and 247 for `WhiterunBanneredMareLocation`. Many screens have no
location condition, so a general tip can show anywhere.
