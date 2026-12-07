---
type: File Format
title: Sound records
description: Skyrim SE SNDR, SNCT, and SOUN fields, the category tree, and sound file paths.
tags: [format, plugin, audio, sound]
---

# Sound records

Three records describe sounds:

- `SNDR`, a sound descriptor: the sound files and how to play them.
- `SNCT`, a sound category: a node in the volume mixer tree, for example "Footsteps".
- `SOUN`, a sound marker: a placed object that names one `SNDR`.

Sources: UESP [`SNDR`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/SNDR),
[`SNCT`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/SNCT), and
[`SOUN`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/SOUN). Field sizes and signs
checked against xEdit `dev-4.1.6`
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas).
The Creation Kit page [Sound Descriptor](https://ck.uesp.net/wiki/Sound_Descriptor) explains
what the settings do.

## SNDR

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `CNAM` | uint32 | Descriptor type, below |
| `GNAM` | FormID | Sound category (`SNCT`) |
| `SNAM` | uint32 | Kept as a raw number; nothing reads it while the game runs |
| `ANAM` | zstring | One sound file path. Repeats, in order |
| `ONAM` | FormID | Output model |
| `FNAM` | uint32 | Older flags, below |
| `LNAM` | 4 bytes | Looping in byte 1, rumble send in byte 3 |
| `BNAM` | 6 bytes | Below |

`CNAM` picks the kind of descriptor the game builds, from a table of known kinds. The game knows
only one, the standard descriptor, `0x1EEF540A`. All 3,150 vanilla `SNDR` records use it. Any
other value, or no `CNAM`, builds no descriptor. The record still exists under its FormID, but
empty:

- The descriptor reads only the fields that come after `CNAM`. A field before it, other than
  `EDID` and `OBND`, is ignored. Without `CNAM`, every field is ignored.
- When the game sets up its forms after loading, an empty descriptor that is not deleted
  (record flag `0x20`) crashes the game.
- A deleted one survives. A lookup of its FormID, and a `SOUN` whose `SDSC` names it, find it,
  but every request to play it plays nothing and shows no error.

OpenSky does not crash. It keeps no descriptor for such a record and reports it as skipped, so
playing it plays nothing, as for a deleted record in the game.

When a descriptor with several `ANAM` files plays, the game picks one at random. If the pick is the
file this descriptor played last, it takes the next one in the list instead, wrapping round to the
first. The last file played is kept on the descriptor, so every actor that uses it shares it. For
example, a footstep descriptor with 4 files that last played file 2 and rolls 2 plays file 3, so
no two steps in a row use the same file. The same rule holds for footsteps, swings, and every
other descriptor.

`LNAM` byte 1: `0` no loop, `8` loop, `16` fast envelope, `32` slow envelope. OpenSky keeps
any other value as unknown. It does not guess what it means.

`FNAM` is the older flags word, and shares its value with `LNAM`: the later field wins. Three
bits move to their `LNAM` place: `0x10` is loop, `0x02000000` fast envelope, and `0x04000000`
slow envelope. 63 `Skyrim.esm` descriptors use `FNAM`, with values 0, 1, 2, and `0x11` (a loop).
None has both fields. OpenSky reads the looping from `FNAM` in the same way. Every other bit of
the word, from either field, goes into the flags of each play unchanged. So the low bits
`0x1`, `0x2`, and `0x4` join the output routing bits below.

How the game uses the other fields when the descriptor plays:

- `CTDA` conditions run with the player as subject and target. When they fail, the sound does
  not play.
- `ONAM`, the output model: with its flag bit 0 set, a listener beyond the model's maximum
  attenuation distance, or a model with no attenuation curve, means the sound does not play.
  The model also picks the routing: flag bit 0 with a non-zero second value routes through
  bit 4, flag bit 0 alone through bit 1, and no flag or no model through bit 2. The model's
  attenuation data goes to the player of the sound
  ([output models](sound-output-reverb.md)).

`LNAM` byte 3 is the rumble send: the low four bits drive one motor and the high four bits the
other, each at the four-bit value times 1 percent of full strength
([SNDR](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/SNDR) gives times 7). The Creation
Kit calls it
how much of the sound's level drives each motor
([Sound Descriptor](https://ck.uesp.net/wiki/Sound_Descriptor)). It applies only when the
output model sets Allows Rumble ([output models](sound-output-reverb.md)).

`BNAM`:

| Offset | Type | Meaning |
| --- | --- | --- |
| 0 | int8 | Frequency shift, percent |
| 1 | int8 | Frequency variance, percent |
| 2 | uint8 | Priority |
| 3 | uint8 | Decibel variance |
| 4 | uint16 | Static attenuation, in 1/100 dB |

## SNCT

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `FULL` | lstring | Name |
| `FNAM` | uint32 | Flags: bit 0 mute under water, bit 1 show in menu |
| `PNAM` | FormID | Parent `SNCT` |
| `VNAM` | uint16 / 65535 | Static volume multiplier |
| `UNAM` | uint16 / 65535 | Default menu value |

The `PNAM` links form a tree. A sound's level multiplies the static volume and the menu value
of each category from `SNDR GNAM` up to the root ([sound mix](../engine/sound-mix.md)). OpenSky
also plays each sound through one of four submixes. It picks the submix by walking up from
`SNDR GNAM` to the first of the four vanilla menu nodes, and uses Effects if it finds none. A
broken mod can make a loop, so both walks stop at a node they have seen.

`Skyrim.esm` has 18 `SNCT` records. Four are shown in the menu:

| `SNCT` editor ID | English label | OpenSky category |
| --- | --- | --- |
| `AudioCategorySFX` | Effects | `effects` |
| `AudioCategoryVOCGeneral` | Voice | `voice` |
| `AudioCategoryMUS` | Music | `music` |
| `AudioCategoryFST` | Footsteps | `footsteps` |

The menu has one row per category with `FNAM` bit 1, after the master row. The rows come in
load order, and in record order inside each plugin. An override does not move a row. There is
no cap on the number of rows. Each row gets:

- the label: the category's `FULL` text, passed to the menu as it is. A text that starts with
  `<ID=` loses its first 13 characters. No `FULL` gives an empty label;
- the value: the category's menu value, below;
- the default: `UNAM` / 65535.

On the four vanilla menu categories the label is an interface token: `$Effects`, `$Footsteps`,
`$Voice`, and `$Music`. The interface translation file turns each token into the words on
screen. The other 13 categories have plain names, such as "Magic" and "NPC Footsteps", that are
never shown.

The master row does not come from a category. The interface movie gives its label, and its value
is the audio engine's master volume, with default 1.0. `_AudioCategoryMaster` has `FNAM` 0, so it
gets no row. As the root of the tree, its `VNAM` 0.9 still lowers every sound
([sound mix](../engine/sound-mix.md)).

A missing `VNAM` or `UNAM` means 1.0. An older `SNAM`, a float, sets the static volume to its
value.

### Menu values and `[AudioMenu]`

`SkyrimPrefs.ini` `[AudioMenu]` has 8 fixed slots, numbered 0 to 7. Slot `n` is `uID<n>`, a
category FormID in decimal with its load-order index (0 for a free slot), and `fVal<n>`, its
menu value (1.0 when free). `fAudioMasterVolume` is the master volume.

1. When the first category is set up, every slot whose `uID` is not a loaded menu category is
   cleared to 0 and 1.0.
2. Each menu category then looks for the slot with its FormID. If there is one, its menu value is
   that slot's `fVal`, so a saved value wins over `UNAM`.
3. If there is none, it takes the first free slot, and its menu value becomes `UNAM` / 65535,
   which is written into the slot.
4. A ninth menu category finds no free slot. It starts at `UNAM` / 65535, and its value is never
   saved.

Moving a slider sets the category's menu value and writes it into the `fVal` of its slot. The
menu's Default action sets each category to `UNAM` / 65535 and master to 1.0.

For example, the install's file names `AudioCategorySFX` (`0x172A1`, decimal 94881) in slot 0,
`AudioCategoryFST` in slot 1, `AudioCategoryVOCGeneral` in slot 2, and `AudioCategoryMUS` in
slot 3. Their values 1.0, 0.8, 0.8, and 0.5 are the `UNAM` defaults.

OpenSky reads the slots the same way to find each category's starting value. It never writes the
INI file, because the install is read-only, so it keeps a changed value in its own settings file
([settings](../engine/settings.md)).

## SOUN

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `SDSC` | FormID | The `SNDR` to play |

Skyrim SE uses `SDSC`. OpenSky ignores the older `SOUN FNAM` and `SOUN SNDD` layouts.

The editor IDs of `SOUN` and `SNDR` records go into a sound-name table after load. The game plays
sounds by name through it: interface sounds such as `UIMenuOK` and `ITMNotePageTurn`, the
`Sound:` entries of animation data, and the player's drowning sound `NPCHumanDrowning`, which is
an `SNDR`. A name that finds a `SOUN` plays its `SDSC`; a name that finds an `SNDR` plays it. The
match ignores case. The editor IDs of `SNCT`, `SOPM`, and `REVB` are read and dropped.

An interface sound plays in 2D, with no place. Interface sounds are the one-argument `PlaySound`
calls of the menu movies and the engine's own menu and HUD sounds, such as lockpicking, smithing,
and the sleep and wait slider. When an interface sound name is not in the table, the game looks
the name up among all editor IDs. A `MUSC` music type of that name is added to the music stack,
as Papyrus `MusicType.Add` does, so its priority and ducking apply. Unlike `Add`, it is not put
in the script music list, so loading a save does not remove it; it ends when a script removes it
or the music ends. A name that finds neither does nothing. Scripts and animation data do not use
this fallback.

## Sound file paths

The Creation Kit writes `ANAM` paths in several forms. A path may be relative to
`Data\Sound`, may start with `Sound`, or may start with a separator before either. The
leading separator means "from the root" on Windows. It is not a drive. So OpenSky:

1. Removes a leading separator and an outer `Data\`.
2. Adds `sound\` in front if it is missing.
3. Applies the [VFS path rules](vfs.md): backslashes, lowercase, no unsafe parts.
4. Drops a path that still has a `:`, because that is a drive path.

A dropped path does not change the order of the others.

In `Skyrim.esm`, about 300 `ANAM` paths start with a separator. Two are real `C:` paths from
an author's machine, and OpenSky drops them. Almost all other paths resolve through the VFS.
About 20 name development files that the game does not ship.

## Field sizes

`SNCT FNAM`, `PNAM`, `VNAM`, `UNAM`, `SNDR LNAM`, `BNAM`, and `SOUN SDSC` are read only at
their exact documented sizes. Other sizes are ignored. This keeps a broken field from
moving later reads.
