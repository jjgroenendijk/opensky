---
type: Game Behaviour
title: Sleep and wait
description: The wait menu and the rest menu, when the game refuses them, and what passing time does.
tags: [engine, menu, time]
---

# Sleep and wait

The Wait key (T) opens the wait menu. Using a bed opens the same menu as the rest menu. The
player picks 1 to 24 hours, and the [game clock](game-clock.md) moves forward by that
much. An NPC's Sleep package lies down in a bed
([furniture](furniture.md)).

## Refusals

The menu does not open in some states. The HUD then shows the refusal text from a game
setting. The settings are listed on the Creation Kit wiki page "Category:Settings"
(<https://ck.uesp.net/wiki/Category:Settings>). The rest menu uses `sNoSleep...` and the wait
menu `sNoWait...`.

| Reason | Setting suffix |
| --- | --- |
| A script turned waiting off (`SetInChargen`) | `Default` |
| The cell or its worldspace has the Can't Wait flag | `InCell` |
| In combat, or a hostile actor nearby | `HostileActorsNear` |
| Guards are pursuing the player | `WhileAlarm` |
| A guard has told the trespassing player to leave | `WarnToLeave` |
| The player stands in a cell they may not enter | `Trespass` |
| Not on the ground | `InAir` |
| A harmful effect drains health each second | `TakingHealthDamage` |
| The bed has no free place (sleep only) | None: the text is `sObjectInUse` |
| The bed belongs to someone else (sleep only) | `InOwnedBed` |

## Passing time

One hour takes about 1 real second. When the player accepts, a counter of frame time starts at 0. At
1.0 s the game runs one step of time in that frame, and one more in each of the next 3 frames. The four
steps make one hour. Then the counter goes back to 0 for the next hour. So 8 hours take 8 s and 24
frames, about 8.4 s at 60 frames a second.

After each hour the game moves the slider down by 1 and writes the date line again. When no hours are
left, the menu closes; the slider never shows 0. The counter does not wait for the
[fade](../ui/fade-overlay.md) of a sleep: both start together.

| | Sleep | Wait |
| --- | --- | --- |
| Fade | Out when the player accepts, in when the menu closes | None |
| Save at the start | The Save on Rest option | The Save on Wait option |
| Script events | `OnSleepStart` with the start time and the wished end time in game days, and `OnSleepStop` with "interrupted" | None |
| At the end | The player's lost health comes back in full | Nothing more |

One step is 900 game seconds, 15 minutes. All of it happens in one frame, in this order:

1. The clock moves on by 15 minutes, and the day, month, and year with it.
2. The step in real seconds is 900 over the timescale: 45 s at timescale 20.
3. Combat groups and loaded actors get one AI update of 900 game seconds. Actors in the lowest process
   level get one for each full game hour.
4. The weather gets an update.
5. The player gets one update of 45 s: magic effects run down by 45 s, and health, magicka, and stamina
   regenerate for 45 s.
6. Projectiles, explosions, and similar things get one update of 45 s.

The menu pauses the game, so scripts get no real-time updates. Game-time updates wait until no hours
are left. Then a due one fires once, not once for each interval that passed.

When an enemy or a like event stops the sleep, or the menu closes early, the hours left become 0. The
steps that are done stay done. "Interrupted" is then true; it is false only when all hours passed.

UESP says "any advanced passage
of time (sleeping or waiting) will count against any timed magical effects"
([Time](https://en.uesp.net/wiki/Skyrim:Time)). Effect durations are real seconds, so a step of
game time counts as that time over the timescale: one hour at timescale 20 is 180 seconds. So a
60-second effect is gone after a one-hour wait.

A bed's owner comes from the same ownership rule as theft ([crime](../crime/bounty.md)). A bed
the player owns, or that the player's faction owns at a rank they hold, is allowed.

The Can't Wait flag is record-header flag `0x80000` on CELL and on WRLD (UESP "Skyrim Mod:Mod File
Format/CELL" and ".../WRLD"). Sleeping sends the Papyrus sleep events
([registrations](../scripting/papyrus-registrations.md#sleep)).

The rest bonuses come from the vanilla `PlayerSleepQuestScript`, which
listens for `OnSleepStop`. Read from its compiled `OnSleepStop`: the marriage quest and a spouse
in the same location give `MarriageRested` (Lover's Comfort). Otherwise a location with the
`LocTypeInn` or `LocTypePlayerHouse` keyword gives `WellRested`, and any other bed gives `Rested`.
Beast blood gives none. The bonus values are in
[skill advancement](../progression/skill-advancement.md#experience-multipliers).

## The movie

`Interface\sleepwaitmenu.swf` owns the hours slider and its keys. The game calls the
root `InitExtensions` and `SetPlatform`, then two functions on `/SleepWaitMenu_mc`:

| Call | Arguments |
| --- | --- |
| `SetSleeping` | true for "Rest how long?", false for "Wait how long?" |
| `SetCurrentTime` | the date line, such as "Sundas, 1:00 PM, 17th of Last Seed, 4E 201" |

The movie calls `OK(hours)` or `Cancel`. The date line uses the weekday and month names
from UESP "Lore:Calendar" (<https://en.uesp.net/wiki/Lore:Calendar>).
