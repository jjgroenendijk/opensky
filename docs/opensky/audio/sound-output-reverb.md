---
type: Subsystem
title: Sound output and reverb in OpenSky
description: How OpenSky plays an SOPM output model and maps a REVB record to Apple reverb presets.
tags: [format, plugin, audio]
---

# Sound output and reverb records

The `SOPM` and `REVB` layouts and the game's rules are on [the Skyrim page](../../skyrim/formats/sound-output-reverb.md).

## Output model mapping

| `SOPM` value | OpenSky playback |
| --- | --- |
| Type 0 (HRTF) | 3D source on the environment node |
| Type 1 (speaker output) | Flat source on the category submix, with the speaker matrix folded to two speakers |
| No model | Mono plays in 3D, wider files play flat |
| Flag 0x01 | The `ANAM` curve sets the gain: five points spread evenly from the minimum to the maximum distance, linear between them, full gain inside the minimum |
| Reverb send percent | The source's reverb blend, 0 to 1 |
| Flag 0x02 | The sound's rumble sends reach the controller |

OpenSky plays on two speakers. A mono file folds the mono row, and a stereo file the average
of the two stereo rows. A file of more than two channels, or a speaker output model with no
matrix, is silent, as in the game. In a row, the front left and right speakers count fully,
and the centre and the four surround speakers add at -3 dB (0.707) to their side;
the LFE is dropped. The louder ear sets the gain, and the difference sets the balance. So
`SOMUIDefault`, which sends mono only to the centre, plays at 0.707 in both ears, and
`SOMStereo` plays at full gain, centred.

A curve source in 3D is placed at the reference distance in its true direction, so
the node's own distance model adds nothing and the curve alone sets loudness.

## Reverb mapping

Apple's reverb unit has no decay or delay controls, so the decay time picks the nearest factory room:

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
no reverb.

Every change takes the game's 0.5 s ([acoustic spaces](../../skyrim/formats/acoustic-space.md)),
whatever the two levels are. The unit holds one preset at a time. So a change of room fades the old
room out in the first 0.25 s, switches the preset while it is silent, and fades the new room in
during the last 0.25 s.
