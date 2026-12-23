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
([region records](../formats/weather.md#regn)). The chance decides how the entry plays: with a chance
of 1 or more it is a loop that is kept playing, and below 1 it is a one-shot. The `LNAM` of the
sound's `SNDR` does not decide it.

The game checks the entries when more than 500 ms of real time has passed since the last check.
It goes through them in list order. A one-shot gets a random number from 0 to 1, and it starts
when the number is at most chance × 0.5. At most one new sound starts in a check, and loops count
too. The limit is an INI value, 1 by default.

An entry may play when the current weather is in its weather flags and its `SNDR` conditions
pass with the player as subject. No flags means all weather. Indoors there is no weather, so
every entry may play. A weather change starts or stops a loop at the next check. A loop fades in over
6 s. A loop that may no longer play fades out over 8 s, or over 300 ms when no sound may play any
more.

A one-shot is placed around the listener: x plus or minus a random 100 to 650 units, y plus or minus
exactly 100 units, and z plus 256 units.

Example: the Helgen road region has a wind loop and a gust with chance 0.07. The wind plays the
whole time. The gust starts in 3.5 % of the checks, about once in 14 s.

### Several regions

The game makes the list of entries only when the player enters a new cell. It takes the regions of
that cell's region list that hold the player's place at that moment and belong to the same
worldspace, in the order of the cell's list:

- Without an override flag, the entries of all these regions are added. A sound that two regions
  name is in the list twice and is rolled twice.
- The first region with the override flag replaces everything collected so far. After it, only an
  override region with a strictly higher priority replaces the list. An equal priority keeps the
  first, and a region without the flag adds nothing more.
- The region of an acoustic space replaces the whole list.

## Sound resolution

Door, activator, and container sound fields store a FormID without a fixed record type. The old
`SOUN` marker points to its `SNDR` (`SOUN` `SDSC`). Vanilla SSE has no `SOUN` markers on these
records: every one points at a `SNDR` directly. xEdit allows the step.

The resolved descriptor also gives the category. In Skyrim, the ambience categories are children
of `AudioCategorySFX`, so vanilla effects and ambience both use the Effects volume.

A descriptor with several `ANAM` tracks plays one of them, picked at random each time.
