---
type: File Format
title: Animation data text files
description: The two meshes\animationdata text files per behavior project - the clip list
  with speed, crop, and triggers, and the root motion table - and how they were read.
tags: [format, animation, behavior]
---

# Animation data text files

Havok clips in Skyrim carry no root motion of their own: the root bone stays at the clip
origin. The motion that moves an actor, such as a chair exit stepping it aside, lives in two
plain text files per behavior project, under `meshes\animationdata\` in
`Skyrim - Animations.bsa`. They move an actor into and out of furniture
([furniture](../world/furniture.md)).

No spec page covers these files: the UESP and Creation Kit mirrors have none. The layout
below was read from the install's own files. Lines end in `\r\n`. Numbers are decimal text.

## Project names

A project is named after the project file in the actor's folder, without `.hkx`:
`meshes\actors\character\defaultmale.hkx` gives `defaultmale`, and
`meshes\actors\bear\bearproject.hkx` gives `bearproject`. One folder can hold two projects
(`canine` has `dogproject` and `wolfproject`), so a clip name can belong to either
project of the folder.

## Clip list: `<project>.txt`

| Lines | Meaning |
| --- | --- |
| 1 | A number, always `1` in the vanilla files |
| 1 | `n`, the count of behavior files |
| `n` | The project's behavior and character files, such as `Behaviors\0_Master.hkx` |
| 1 | `1` when clip blocks follow, `0` when the project has none |
| rest | Clip blocks, each followed by a blank line |

A clip block:

| Line | Meaning | `Chair_LeftExit` |
| --- | --- | --- |
| 1 | The clip generator's name, as `hkbClipGenerator` `m_name` spells it | `Chair_LeftExit` |
| 2 | The motion index into the motion table | `479` |
| 3 | Playback speed | `1` |
| 4 | Crop start | `0` |
| 5 | Crop end | `0` |
| 6 | `t`, the trigger count | `2` |
| `t` | One trigger per line, `name:seconds` | `SoundPlay:0.0333333`, `IdleFurnitureExit:1.3` |

## Motion table: `boundanims\anims_<project>.txt`

Blocks, each followed by a blank line:

| Lines | Meaning |
| --- | --- |
| 1 | The motion index |
| 1 | The clip duration in seconds |
| 1 | `a`, the translation key count |
| `a` | `time x y z`: the root's offset at `time`, in the frame the clip starts in |
| 1 | `b`, the rotation key count |
| `b` | `time x y z w`: the root's turn at `time`, a quaternion |

Before the first key the actor has not moved. In the
start frame `+y` is forward and `+x` is right, and a positive z quaternion turns left.
One index can appear in more than one block.

## Animation set data

`meshes\animationsetdatasinglefile.txt` holds the clip sets of each project. A set names the files
that load before an actor needs them ([clip sets](../animation/clip-loading.md#clip-sets)), and
which clips an attack event plays for its hand types. The combat AI reads the second part for the
attack travel ([attack data](../combat/attack-data.md)). The file holds a count of projects, then
one project file per line, such as `DefaultMaleData\DefaultMale.txt` for `defaultmale`. Then, per
project:

| Lines | Meaning |
| --- | --- |
| 1 | `n`, the set count |
| `n` | One set file name per line, such as `1HMShield.txt` |
| `n` blocks | One block per set, in the same order |

Each set block:

| Lines | Meaning |
| --- | --- |
| 1 | `V3` |
| 1 + `t` | `t`, then one trigger event per line |
| 1 + 3 `c` | `c`, then per condition: a variable name, a lowest and a highest value |
| 1 + ... | `a`, then per attack: the event, a 0 or 1 flag, a clip count, and the clip names |
| 1 + 3 `f` | `f`, then per animation file: a folder CRC, a file CRC, and an extension code |

The trigger events select a set, and a set without any is the base set of its project. A set applies
when each of its variables is inside its range. The first set in file order wins. For example, the
`defaultmale` set for a one-handed weapon with a shield needs `iLeftHandType` 10 to 10 and
`iRightHandType` 1 to 4. The clip names are clip generator names of the project's clip list above.

The animation files are the files to load. Each CRC is a CRC-32 with a start value of 0 and no final
inversion, over lower-case text: the folder without its last backslash, such as
`meshes\actors\character\animations`, and the file name without its extension. The game always loads
an `.hkx` file. The extension code of every vanilla line is 7891816, which spells `hkx`.

The whole vanilla file, 74,543 lines over 49 projects, parses to its end: 124 attack entries set the
flag and 613 do not.

## Confirmed on the install

- The set data holds 20,807 animation file lines. With the CRC rule above, 20,780 name a file in the
  archives and 27 name none. Every project has a base set, and 40 of the 49 have only that set.

- `defaultmale.txt` holds 2,135 clip blocks and every one parses.
  `anims_defaultmale.txt` holds 1,279 distinct indices, with at most 28 translation keys and
  38 rotation keys in a block.
- `Chair_LeftEnter` (index 478): 1.77 s, ends at `(0, 52.088, 0)` turned 90 degrees left.
  An actor that starts 52 units left of the seat facing it walks forward and turns onto it.
- `Chair_LeftExit` (479) ends at `(-52.088, 0, 0)` turned 90 degrees left;
  `Chair_RightExit` (481) at `(52.088, 0, 0)` turned 90 degrees right. The two mirror each
  other, which fits left being `-x`.
- `Chair_FrontExit` (470) ends at `(-1.07, 47.65, 0)`: forward, out of the chair.
