---
type: Subsystem
title: Game settings (GMST) in OpenSky
description: How OpenSky reads game settings, its movement fallbacks, and the list of unused settings.
tags: [format, plugin, esm, gmst, movement, load-order]
---

# Game settings (GMST) in OpenSky

The record layout and the game's rules are on [the Skyrim page](../../skyrim/formats/gmst.md).

OpenSky skips a bad `GMST` record. A bad record never removes a good value from an earlier
plugin.

## Movement settings

| Value | Editor ID | Fallback |
| --- | --- | --- |
| Walk speed | `fMoveCharWalkBase` | 100 |
| Run speed | `fMoveCharRunBase` | 370 |
| Step height | none found | 36 |

`Skyrim.esm` has no `fMoveCharRunBase`, so OpenSky uses the documented default. No source gives a
GMST for step height. So OpenSky uses 36 and labels it as its own fallback. It does not guess a
name.

In one physics step, the player moves `(running ? runSpeed : walkSpeed) * fixedTimeStep`.

`openskycli gmst movement` prints each value, its units, and which plugin set it.

## Reading a setting

A settings struct holds the vanilla values and lays each setting the load order defines over
one field. A missing setting, a wrongly typed one, or a float that is not finite keeps the
vanilla value. An integer setting may fill a float field. A float with no fraction may fill an
integer field.

A string setting holds a string-table ID in a localized plugin. It resolves through the string
table of the plugin that set it ([string tables](../core/strings.md)).

A feature that shows several string settings lists them as one enum, whose raw values are the
editor IDs, and reads them through `GameSettingTexts`. Each case carries OpenSky's own words
as a fallback, for a load order without the setting. Examples: `RestText` (`sNoSleep...`),
`ActivationText` (`sTake`, `sSteal`), `SaveNoticeText` (`sAutoSaving`), and `CastNoticeText`
(`sMagicCastInsufficientMagicka`).

## Settings the game never uses

`GameSettingsUnused` lists the unused settings with one reason each. OpenSky does not connect to
the Bethesda.net Creations manager.

A setting on this list counts as done in the [gap report](../tools/gaps.md). A setting the wiki
does not mark, and whose system Skyrim has, stays off the list even if OpenSky lacks the system.
