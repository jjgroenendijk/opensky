---
type: File Format
title: Head parts and colors
description: Skyrim SE HDPT head parts, CLFM colors and EYES records.
tags: [format, plugin, actor]
---

# Head parts and colors

`HDPT` is one piece of a face: the head mesh, hair, eyes, brows, or a scar. `CLFM` is a
named color used by hair and tints. `EYES` is the older eye record.

Source: xEdit `dev-4.1.6`, commit `9fb0168`,
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
and
[`wbDefinitionsCommon.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsCommon.pas).
All integers are little-endian. Field and size counts were checked on the five masters of the
install with a field census.

## HDPT

| Field | Type | Meaning |
| --- | --- | --- |
| `EDID` | zstring | Editor ID |
| `FULL` | lstring | Name |
| `MODL`, `MODT`, `MODS` | model group | The mesh |
| `DATA` | uint8 | Flags: 0x01 playable, 0x02 male, 0x04 female, 0x08 is extra part, 0x10 uses solid tint |
| `PNAM` | uint32 | Part type: 0 misc, 1 face, 2 eyes, 3 hair, 4 facial hair, 5 scar, 6 eyebrows |
| `HNAM` | FormID | Extra `HDPT` that comes with this one, repeated |
| `NAM0` | uint32 | Kind of the next `NAM1`: 0 race morph, 1 expression, 2 chargen morph |
| `NAM1` | zstring | A `.tri` morph file |
| `TNAM` | FormID | `TXST` texture set |
| `CNAM` | FormID | `CLFM` color |
| `RNAM` | FormID | `FLST` of races that may use the part |

An unknown `PNAM` value keeps its number. The game stores each `NAM1` in one of three slots,
picked by the `NAM0` before it, and does not check the number: a value above 2 writes past the
slots. OpenSky tallies a `NAM0` outside 0 to 2 and drops its `NAM1`. On the masters 161 parts
have a race morph, 657 an expression morph, and 412 a chargen morph. The race-morph files are
shared "Races" files, such as `MaleHeadBrowsRaces.tri` on brows, eyes, hair, and heads.

The morphs are used only when the head is built at run time, which needs the race's FaceGen head
flag (`0x2`): for the player, who has no pre-built face file, or an NPC whose face file fails to
load or that is on a list of run-time faces, or for every NPC when the "use pre-built FaceGen heads"
INI switch is off (it is on by default). They apply to every head built at run time, not only the
player's. With the INI switch for race morphs on (the default), a part with a race-morph file is
morphed first, before anything else. It takes the target named after the actor's race editor ID, or
after the race's morph race when it names one, at weight 1.0; with no such target the plain mesh
stays. The chargen morph is a later step under a second INI switch, on by default, after the parts
are built, with the NPC's own face values. The expression file goes with the mesh when the part
loads. Extra parts can link back to each other, so a walk over `HNAM` must stop at a part it has
already seen.

How the game reads `DATA` and `FULL`:

- A male actor cannot use a part with `0x04`; a female actor cannot use one with `0x02`. A
  part with neither fits both, and one with both fits neither (no vanilla part has both).
- At load, an `HNAM` entry stays only when it names an `HDPT` with `0x08` that fits the
  parent's sex flags. An entry that names nothing is dropped.
- At race load, each sex's default head parts keep only the first part of types 1, 2, 3, 4,
  and 6, and lose any part with `0x08` or with the other sex's flag.
- `0x01` (playable) is read only by the race menu, which also needs the race in `RNAM`, the
  right sex, and no `0x08`. The race menu never lists an `0x08` part on its own.
- The shader type of each shape (nif.xml `BSLightingShaderType`) decides its tint. A FaceGen
  (type 4) shape on a part that is not a face (1) keeps its FaceGen material, unless the
  part has `0x10` (solid tint). Then the material becomes a skin tint material: shader flag
  index 10 (`Facegen_Detail_Map`) and 18 (`Hair_Soft_Lighting`) cleared, 21
  (`FaceGen_RGB_Tint`) set, and the colour is the skin tone. 68 vanilla parts set `0x10`:
  33 scars, 24 hair, 6 eyebrows, and 5 misc, such as Argonian hair and brows.
- A skin tint (type 5) shape takes the skin tone.
- A hair tint (type 6) shape takes the part's `CNAM` colour, else the NPC's `HCLF`, else the
  race's `HCLF` for the sex, else colour 0, black. The race menu's hair colour slider starts at
  the race's `HCLF` in its `AHCM` or `AHCF` list. The tint is 2 × (R, G, B) / 255, so `CLFM`
  (128, 64, 32) gives (1.004, 0.502, 0.251).
- The skin tone is `NPC_` `QNAM`, each float × 255 truncated to a byte, read as byte / 255.
  When tints are recomputed, for the player or in the race menu, `QNAM` comes from the tint
  layer whose `TINP` mask is 6: each channel is clamp(255 × (c / 255 × a + (1 − max(a, 0)) ×
  0.5), 0, 255), with colour c and amount a. Without such a layer it is (128, 128, 128).
  Example: c = (200, 150, 120) and a = 0.6 give (171, 141, 123).
- A FaceGen face (1) uses the NPC's `FTST`, else the race's face texture for the sex, else the
  part's `TNAM`, with the baked `facetint` texture as its tint.
- `FULL` is never shown. 738 of 812 vanilla `HDPT` records have one.

## CLFM

| Field | Type | Meaning |
| --- | --- | --- |
| `FULL` | lstring | Name |
| `CNAM` | 4 bytes | RGBA color |
| `FNAM` | uint32 | Nonzero: playable (xEdit). The game keeps it and never reads it |

Header flag 0x04 marks a non-playable color; no vanilla record sets it. 174 vanilla records have
`FNAM` 1, and these five have 0:

| Plugin | Editor ID | Colour (RGB) |
| --- | --- | --- |
| `Skyrim.esm` | `WoodElfSkinFemale01` | 9A 9B 97 |
| `Skyrim.esm` | `HumanFemaleSkinWhite08` | 82 6A 62 |
| `Skyrim.esm` | `SkinVampireArgonian01` | FF D5 D5 |
| `Skyrim.esm` | `LowerSocketRed01` | 7B F4 FB |
| `Dawnguard.esm` | `HairColor16AlbinoWhite` | 82 82 82 |

## EYES

| Field | Type | Meaning |
| --- | --- | --- |
| `FULL` | lstring | Name |
| `ICON` | zstring | Texture, relative to `Data/textures` |
| `DATA` | uint8 | Flags: 0x01 playable, 0x02 not male, 0x04 not female |

## Lookup

Head parts are indexed by `PNAM` part type. Expanding a part walks its `HNAM` extra parts
depth first. A part already seen is counted as a cycle and not visited again. An extra
part that names no `HDPT` is counted as dangling. Which colour a part takes is in the
`HDPT` section above.

On the five masters the 805 winning `HDPT` records expand without a cycle or a
dangling extra part. The widest expansion holds 3 parts.
