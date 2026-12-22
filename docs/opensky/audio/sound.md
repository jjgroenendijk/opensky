---
type: Subsystem
title: Sound records in OpenSky
description: How OpenSky reads SNDR, SNCT, and SOUN records, picks a submix, reads the audio menu
  slots, and resolves sound file paths.
tags: [format, plugin, audio, sound]
---

# Sound records

The record layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/sound.md).

## SNDR

OpenSky keeps any other `LNAM` byte 1 value as unknown. It does not guess what it means.

OpenSky reads the looping from `FNAM` in the same way.

The `BNAM` priority picks the place of the file among the sound files that wait. File work
never runs on the main actor, so even a file that the game loads at once is read by the asset worker.

| Priority | Place among them | Kept for the next play |
| --- | --- | --- |
| 64 or less | First | Yes |
| 65 to 128 | After those | Yes |
| Above 128 | Last | No, unless a more important sound uses the same file |

## SNCT

OpenSky also plays each sound through one of four submixes. It picks the submix by walking up from
`SNDR GNAM` to the first of the four vanilla menu nodes, and uses Effects if it finds none. A
broken mod can make a loop, so both walks stop at a node they have seen.

| `SNCT` editor ID | OpenSky category |
| --- | --- |
| `AudioCategorySFX` | `effects` |
| `AudioCategoryVOCGeneral` | `voice` |
| `AudioCategoryMUS` | `music` |
| `AudioCategoryFST` | `footsteps` |

### Menu values and `[AudioMenu]`

OpenSky reads the slots the same way to find each category's starting value. Where it keeps a
changed value is on [settings](../core/settings.md).

## SOUN

OpenSky ignores the older `SOUN FNAM` and `SOUN SNDD` layouts.

## Sound file paths

OpenSky resolves an `ANAM` path in these steps:

1. Removes a leading separator and an outer `Data\`.
2. Adds `sound\` in front if it is missing.
3. Applies the [VFS path rules](../core/vfs.md): backslashes, lowercase, no unsafe parts.
4. Drops a path that still has a `:`, because that is a drive path.

A dropped path does not change the order of the others. OpenSky drops the two `C:` paths of
`Skyrim.esm`.

## Field sizes

`SNCT FNAM`, `PNAM`, `VNAM`, `UNAM`, `SNDR LNAM`, `BNAM`, and `SOUN SDSC` are read only at
their exact documented sizes. Other sizes are ignored. This keeps a broken field from
moving later reads.
