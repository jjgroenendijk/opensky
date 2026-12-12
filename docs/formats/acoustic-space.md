---
type: File Format
title: Acoustic space (ASPC)
description: Skyrim SE ASPC record fields, how interiors get ambient sound, and the RDAT
  name clash with REGN.
tags: [format, plugin, audio, sound]
---

# Acoustic space (ASPC)

An `ASPC` record gives an interior cell its ambient sound. The cell points at an ASPC
through its `XCAS` field. The ASPC gives one ambient sound, and it can also borrow the sound
area of a region (`REGN`). See [world SFX and ambience](../engine/world-sfx.md) for how the
sound is played.

References: UESP [`ASPC`](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/ASPC), and
xEdit `dev-4.1.6`
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
lines 5401-5407.

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `OBND` | object bounds | Skipped |
| `SNAM` | FormID | Ambient sound, points at `SNDR` |
| `RDAT` | FormID | Region whose sound area is borrowed, points at `REGN` |
| `BNAM` | FormID | Reverb, points at `REVB`. Drives the room reverb ([reverb](sound-output-reverb.md)) |

`SNAM`, `RDAT`, and `BNAM` are read only when they are exactly 4 bytes. Other sizes are
ignored.

## RDAT means two things

`ASPC.RDAT` is a 4-byte FormID. `REGN.RDAT` has the same name but is an 8-byte area header
(see [weather records](weather.md)). The two decoders read them separately.

The Creation Kit calls the ASPC field "Use Sound from Region (Interiors Only)". Interior
cells have no regions of their own (`XCLR`). This field lets an interior use the sound area
(type 7) of a region anyway.

The full chain is `CELL.XCAS -> ASPC.SNAM` for the direct sound, and
`ASPC.RDAT -> REGN -> RDSA` for the borrowed sounds.

In an exterior, a placed acoustic space with `RDAT` replaces the list of regions for region
sounds while the player is inside it. The regions of the cell no longer play.

## Placed acoustic spaces

An ASPC can also be placed as a reference with a primitive volume (`XPRM`). The volume is always
a box, at scale 1 ([placed references](placed-references.md#xprm-primitive-volume)). The game
checks the player's body against these boxes:

- When the player enters a box, that space becomes the current space. Its `SNAM` ambience and
  its `BNAM` reverb fade in.
- While the player is inside a box, a placed space wins over the cell's `XCAS` space.
- The check runs on contact events of the box with the player's body. Entering a box makes it
  the current space, so when boxes overlap, the box entered last wins.
- Leaving a box acts only when that space is current. Its loop fades out over 8 s, the reverb
  goes to the Reverb Type default object (`DefaultReverb`, no reverb in effect) over 0.5 s, and
  no space is current. On the next audio update the cell's own `XCAS` space is entered again.
- A space's loop fades in over 3 s and out over 8 s; the reverb changes over 0.5 s. These are
  `[Audio]` INI settings.
