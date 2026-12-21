---
type: Subsystem
title: hkaSplineCompressedAnimation in OpenSky
description: How OpenSky reads Havok spline-compressed animation and samples a pose.
tags: [format, havok, hkx, animation, spline]
---

# hkaSplineCompressedAnimation in OpenSky

The object and block layouts are on [the Skyrim page](../../skyrim/formats/hka-animation.md).
No Havok SDK or Bethesda code was used. OpenSky rewrote the algorithm of the HavokLib track
masks, block layout, vector packing, and 40-bit quaternions in Swift. No code was copied.

`openskycli animation <hkx-key>` prints a clip (see [CLI](../tools/cli.md)).

OpenSky reads whether the `m_extractedMotion` pointer is set. A clip moves its actor only when
the file also holds an `hkaDefaultAnimatedReferenceFrame`
([behaviour runtime](behavior-runtime.md#output)).

OpenSky merges all annotation tracks and sorts by time. A bad entry is skipped, because a clip
with no annotations still animates.

OpenSky uses the track index directly when the track map is empty.

Ending the transform data too early or too late is an error. This check found layout mistakes
during development.

An unknown packing is an error. OpenSky does not guess.

OpenSky reads a NaN part of a translation track as its identity, and the rest of the clip plays.
[WARNING] This is OpenSky's choice; no source says what the game does with the value.

OpenSky normalizes every sampled quaternion, so rounding error cannot grow the rotation.

OpenSky reads transform tracks only. It skips the float tracks by their mask count and
`m_floatBlockOffsets`.
