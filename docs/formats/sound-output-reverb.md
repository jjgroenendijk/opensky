---
type: File Format
title: Sound output and reverb records
description: Skyrim SE SOPM sound output models and REVB reverb parameters.
tags: [format, plugin, audio]
---

# Sound output and reverb records

`SOPM` says how a sound reaches the speakers. `REVB` says how a room colors it. See
[sound](sound.md) for the descriptors that use them.

Source: xEdit `dev-4.1.6`, commit `9fb0168`,
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
and
[`wbDefinitionsCommon.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsCommon.pas).
All integers are little-endian. Field and size counts were checked on the five masters of the
install with a field census.

## SOPM

| Field | Type | Meaning |
| --- | --- | --- |
| `NAM1` | 4 bytes | Byte 0 flags (0x01 attenuates with distance, 0x02 allows rumble), byte 3 reverb send percent. Bytes 1 and 2 have no reader |
| `MNAM` | uint32 | Type: 0 uses HRTF, 1 defined speaker output. Missing means 0 |
| `ONAM` | 24 bytes | Speaker levels: 3 input channels (mono, stereo left, stereo right) by 8 speakers (L, R, C, LFE, RL, RR, BL, BR) |
| `ANAM` | 20 bytes | Attenuation: 4 unused bytes, min and max distance (floats), 5 curve points (0 to 100), 3 skipped bytes |
| `FNAM` | 4 bytes | Old flags. Read into the same word as `NAM1`, then byte 3, the reverb send, is set to 50 |
| `SNAM` | 8 bytes per input channel | Old speaker levels, below |
| `CNAM` | bytes | The game skips it at load |

The 4 vanilla records with the old fields, such as `SOMStereoRad05000Linear`, have `MNAM` 1,
`FNAM` 1 (attenuates), and a 16-byte `SNAM` (stereo left and right rows), with no `NAM1` or
`ONAM`. Their left row sends 100 to L, RL, and BL, and their right row 100 to R, RR, and BR.

The old and new fields write the same values, so the later field in the record wins. An `FNAM`
after `NAM1` replaces the flags word and sets the reverb send to 50. An `SNAM` after `ONAM`
replaces the whole speaker matrix.

### Speaker levels

Each level is a percent byte. Both `ONAM` and `SNAM` start from a default matrix:

| Row | Default levels (all other speakers 0) |
| --- | --- |
| Mono | L 100, R 100, RL 50, RR 50, BL 50, BR 50 |
| Stereo left | L 100, RL 50, BL 50 |
| Stereo right | R 100, RR 50, BR 50 |

`ONAM` writes all three rows. `SNAM` has `size / 8` rows, rounded down:

| `SNAM` rows | What it fills |
| --- | --- |
| 1 (8 bytes) | The mono row. The stereo rows keep their defaults |
| 2 (16 bytes) | Stereo left, then stereo right. The mono row keeps its default |
| 3 or more | Nothing: all three rows keep their defaults |
| 0 (under 8 bytes) | No matrix |

A mono file plays the mono row, and a stereo file the two stereo rows. A file with more than two
channels, or a model with no matrix, sends nothing to the speakers.

### Attenuation

With no `ANAM`, the model has no attenuation. A short `ANAM` keeps the defaults for the parts
it does not hold: minimum distance 70, maximum 4000, and the curve 100, 50, 20, 5, 0.

A voice line uses the `INFO`'s own model when it has one, else a default object: an NPC uses
"Dialogue Output Model (3D)", `SOMDialogue3DDefault` (minimum 70, maximum 3000), and the player
uses "Dialogue Output Model (2D)", `SOMDialogue2D`, which has no `ANAM`.

## REVB

`DATA` is 14 bytes in all 11 records.

| Offset | Type | Meaning |
| --- | --- | --- |
| 0 | uint16 | Decay time, ms |
| 2 | uint16 | HF reference, Hz |
| 4 | int8 | Room filter |
| 5 | int8 | Room HF filter |
| 6 | int8 | Reflections |
| 7 | int8 | Reverb amplitude |
| 8 | uint8 | Decay HF ratio, in hundredths |
| 9 | uint8 | Reflect delay, scaled |
| 10 | uint8 | Reverb delay, ms |
| 11 | uint8 | Diffusion, percent |
| 12 | uint8 | Density, percent |
| 13 | uint8 | Not named |

## Output model mapping

| `SOPM` value | OpenSky playback |
| --- | --- |
| Type 0 (HRTF) | 3D source on the environment node |
| Type 1 (speaker output) | Flat source on the category submix, with the speaker matrix folded to two speakers |
| No model | Mono plays in 3D, wider files play flat |
| Flag 0x01 | The `ANAM` curve sets the gain: five points spread evenly from the minimum to the maximum distance, linear between them, full gain inside the minimum |
| Reverb send percent | The source's reverb blend, 0 to 1 |
| Flag 0x02 | The sound's rumble sends reach the controller |

The game has two rumble outputs: one for the small (high-frequency) motor and one for the big
(low-frequency) motor. Each only measures loudness, and that loudness drives its motor. A
sound's send to each comes from its descriptor, `SNDR` `LNAM` byte 3: the low 4 bits give the
small-motor percent and the high 4 bits the big-motor percent, so 0 to 15 % each. A send is
added only when its 4 bits are not zero. Without `NAM1` flag 0x02, both sends get level 0 and the
sound makes no vibration; all other output is the same. Only `SOMMono01400Player3rd` (flags 3)
and `SOMMono01400Player1st` (flags 2) set it.

The motor speed is the measured level raised to a power, then mapped between a minimum and a
maximum. The defaults are power 0.4 for the small motor and 0.5 for the big one, minimum 0,
maximum 1, and dead zones 0. During a player power attack both powers drop by 0.15, to no less
than 0.01. Each of these is an INI audio setting.

OpenSky plays on two speakers. A mono file folds the mono row, and a stereo file the average
of the two stereo rows. A file of more than two channels, or a speaker output model with no
matrix, is silent, as in the game. In a row, the front left and right speakers count fully,
and the centre and the four surround speakers add at -3 dB (0.707) to their side;
the LFE is dropped. The louder ear sets the gain, and the difference sets the balance. So
`SOMUIDefault`, which sends mono only to the centre, plays at 0.707 in both ears, and
`SOMStereo` plays at full gain, centred.

Type 1 sounds on the install still set flag 0x01, so a flat sound can still fade with
distance. A curve source in 3D is placed at the reference distance in its true direction, so
the node's own distance model adds nothing and the curve alone sets loudness.

## Reverb mapping

An interior's acoustic space (`ASPC BNAM`) names a `REVB`. Apple's reverb unit has no decay
or delay controls, so the decay time picks the nearest factory room:

| Decay time | Room |
| --- | --- |
| Under 400 ms | Small room |
| 400 to 999 ms | Medium room |
| 1000 to 1999 ms | Large room |
| 2000 to 2999 ms | Medium hall |
| 3000 to 3499 ms | Large hall |
| 3500 ms and up | Cathedral |

The wet level is the room filter plus the reverb amplitude, in dB, clamped to -40 to 40. A
zero decay, or a room or reverb gain at -60 dB or lower, switches reverb off. Outdoors there is
no reverb. On the install, interior records span room filters -1 to -13 dB, reverb
amplitudes 0 to 17 dB, and decays 193 to 3987 ms; `DefaultReverb` (-100 dB, 0 ms) means off.

A change fades the wet level at 80 dB/s, so silent to 0 dB takes the game's 0.5 s. A change of
room first fades out, then switches the preset, then fades in, so the preset never jumps under a
loud tail. The game changes the reverb in one 0.5 s step; OpenSky's fade out and in can take
twice that.

In the game, leaving a placed acoustic space or a cell with no acoustic space fades back to the
default reverb over the transition time, not to silence at once
([placed acoustic spaces](acoustic-space.md#placed-acoustic-spaces)).
