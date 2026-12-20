---
type: Game Behaviour
title: World sound effects and ambience
description: How the game chooses the sounds of doors and activators, and how regions or acoustic spaces choose a looping ambience bed that is not tied to a position.
tags: [engine, audio, sfx, ambience]
---

# World sound effects and ambience

## Activation sounds

The activation sound follows `SNDR` `GNAM` to `SNCT` `PNAM` to find the vanilla menu category.

## Door sounds

Door sounds come from `DOOR` `BNAM` and `ANAM`, and container sounds from `CONT` `QNAM`.

## Choosing the ambience bed

- exterior: the `RDSA` entries of each region's sound area (`RDAT` type 7). When a sound area
  has the override flag (`RDAT` flags bit 0), only the overriding region with the highest
  `RDAT` priority is used;
- interior: the acoustic space's `SNAM`, plus the sound area of the region it borrows through
  its own `RDAT` ([acoustic space](../formats/acoustic-space.md)).

A placed acoustic space box that holds the player wins over both. Its `SNAM` is the bed, and in
an exterior its `RDAT` region replaces the cell's regions
([placed acoustic spaces](../formats/acoustic-space.md#placed-acoustic-spaces)).

The region sounds are checked at most every 500 ms. When the list of allowed
sounds becomes empty, the playing loops fade out over 300 ms. A single loop whose conditions stop
holding fades out over 8 s, and a region loop fades in over 6 s; both are `[Audio]` INI settings.

## Region sounds

Each `RDSA` entry holds a sound, a set of weather flags, and a chance
([region records](../formats/weather.md#regn)). The sound's `SNDR` decides how the entry plays:

- `LNAM` asks for a loop or an envelope: the entry is a loop. It plays without a break while it
  may play. The stream rewinds at the end of the file instead of finishing.
- Any other `LNAM`, or none: the entry is a one-shot. Every 1 to 5 seconds the game rolls.
  It checks the one-shots in record order, and the first whose chance hits plays once.

An entry may play when the current weather is in its weather flags and its `SNDR` conditions
pass with the player as subject. No flags means all weather. Indoors there is no weather, so
every entry may play. The loops are checked every 500 ms, so a weather change starts or stops
a loop within half a second. A loop that may no longer play fades out over 8 s, or over 300 ms
when no sound may play any more. A region loop fades in over 6 s. A loop of an old bed stops at
once.

Example: the Helgen road region has a wind loop and a gust with chance 0.07. The wind plays the
whole time. The gust plays about once a minute, not as a second loop.

## Sound resolution

Door, activator, and container sound fields store a FormID without a fixed record type. The old
`SOUN` marker points to its `SNDR` (`SOUN` `SDSC`). Vanilla SSE has no `SOUN` markers on these
records: every one points at a `SNDR` directly. xEdit allows the step.

The resolved descriptor also gives the category. In Skyrim, the ambience categories are children
of `AudioCategorySFX`, so vanilla effects and ambience both use the Effects volume.

A descriptor with several `ANAM` tracks plays one of them, picked at random each time.
