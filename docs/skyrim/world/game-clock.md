---
type: Game Behaviour
title: Game clock and calendar
description: The Tamriel calendar, the time globals, and the timescale, with the sources for each.
tags: [engine, world, time, calendar, save-state]
---

# Game clock and calendar

Game time counts game seconds. Each frame it moves by the real frame time times the
timescale. Hour, day, month, and year all come from that one number, through the Tamriel
calendar. The clock drives the time of day, the weather, and AI schedules.

## Sources

From UESP:

- [Lore:Calendar](https://en.uesp.net/wiki/Lore:Calendar): the months, their lengths, and
  24-hour days.
- [Skyrim:Time](https://en.uesp.net/wiki/Skyrim:Time): "The game begins on the 17th of Last Seed
  in the year 4E 201". Game time runs 20 times faster than real time.
- [Skyrim:Console](https://en.uesp.net/wiki/Skyrim:Console): the time globals.
  `set gamehour to` takes a 24-hour float, `gameday` a day of the month from 1, `gamemonth` 1 to
  12 (10 is Frostfall), `gameyear` the year of the 4th era, `gamedayspassed` the running day
  count, and `timescale` defaults to 20 and accepts 0.

The vanilla default of the `GameHour` global is not documented there.

## Calendar

Months start at 1, as in the Skyrim console. There are no leap years. So a year is exactly 365 days.

| Month | Name | Days |
| --- | --- | --- |
| 1 | Morning Star | 31 |
| 2 | Sun's Dawn | 28 |
| 3 | First Seed | 31 |
| 4 | Rain's Hand | 30 |
| 5 | Second Seed | 31 |
| 6 | Midyear | 30 |
| 7 | Sun's Height | 31 |
| 8 | Last Seed | 31 |
| 9 | Hearthfire | 30 |
| 10 | Frostfall | 31 |
| 11 | Sun's Dusk | 30 |
| 12 | Evening Star | 31 |

Days passed counts from 00:00 on the 17th of Last Seed, 4E 201. UESP says only "days passed since
starting the game".

The weekday counts from the start date, which UESP "Skyrim:Calendar" gives as a Sundas. 0 is
Sundas and 6 is Loredas, as `GetDayOfWeek` returns them.

### The date line

`Sundas, 8:00 AM, 17th of Last Seed, 4E 201`. Every word comes from a string setting:

| Part | Settings |
| --- | --- |
| Weekday | `sDaySunday` to `sDaySaturday` |
| Month | `sMonthJanuary` to `sMonthDecember`; the game keeps the Tamriel names there |
| Time | `sTimeAM`, `sTimePM`, on a 12-hour clock |
| Day | `sFirstOrdSuffix`, `sSecondOrdSuffix`, `sThirdOrdSuffix`, `sDefaultOrdSuffix` |
| Joiner | `sOf`, which holds its own spaces |

The game keeps the Tamriel names in the month settings. The era, `4E`, is not a setting.

## Timescale

`TimeScale` is a normal global. It defaults to 20. 0 stops time, and time never runs backwards.

## The clock owns time

Vanilla keeps time in global variables, and conditions and scripts read them. The five time globals
are `GameHour`, `GameDaysPassed`, `GameDay`, `GameMonth`, and `GameYear`.
