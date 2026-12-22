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

## What stops it early

Only these are known to stop a sleep or a wait:

1. A script's `StartCombat` by an actor against the player, or the console command that does the same.
2. An NPC whose package step has the player as its target, such as a step that uses, activates, takes
   from, follows, or talks to its target, once the NPC is close enough. Some of these steps use 128
   units.
3. A guard on an arrest or alarm package within 500 units, when the player has a bounty with the
   guard's crime faction.
4. The menu closes: Cancel, or anything that hides it.
5. A script or a console command that sets the hours left to 0 or wakes the player.

A hit, damage, or an AI that starts a fight by itself does not stop it.

The steps that are done stay done. "Interrupted" is true after a stop, and false when all hours passed.
After a stop inside a step the end step runs twice, so `OnSleepStop` comes with true and then again
with false. A wait that stops this way also sends an `OnSleepStop` with false and restores health.

Stops 1, 2, 3, and 5 set the hours left to 0. The menu sees that at its next check and closes itself.
A stop between two steps can let one more 15-minute step run, up to 1 s later.

"Hours Slept" and "Hours Waiting" rise by 1 each time the slider goes down by an hour, and by 1 when
the menu closes itself after the last hour. So 8 full hours count 8. After stops 1, 2, 3, and 5 the
menu also closes itself, so the hour that only partly passed counts as a full one: a stop during the
third hour gives 3. After stop 4 the hour that had started does not count. Jail and fast travel
count nothing.

With a level-up pending, the level-up menu opens first. The end step, with its events and health, comes
when that menu closes.

## Effects, beds, and bonuses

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
