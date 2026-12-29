---
type: Subsystem
title: Papyrus update timers
description: How OpenSky registers, counts, fires, and saves Papyrus update timers.
tags: [engine, papyrus, game-clock]
---

# Papyrus update timers

The game's rules are on [the Skyrim page](../../skyrim/scripting/papyrus-timers.md).

Six `Form` natives register and clear update timers:

```papyrus
Form.RegisterForUpdate(float afInterval) native
Form.RegisterForSingleUpdate(float afInterval) native
Form.RegisterForUpdateGameTime(float afInterval) native
Form.RegisterForSingleUpdateGameTime(float afInterval) native
Form.UnregisterForUpdate() native
Form.UnregisterForUpdateGameTime() native
```

`Alias` and `ActiveMagicEffect` extend no `Form`, so the Creation Kit declares the same six natives
on each of them. OpenSky registers all six under all three scripts.

The timer registry sits beside the [VM scheduler](papyrus-vm.md#scheduler), not inside it.
A timer has an interval and a slot, never a suspended call.

## Slots

The first pair counts real seconds and fires `OnUpdate`. The second pair counts game hours and fires
`OnUpdateGameTime`. The plain calls repeat, and the `Single` calls fire once.

Each object holds at most one real-time timer and one game-time timer. All scripts on the object
share them. The registry stores the timer under the script that registered first.

A second registration changes only the interval and the next time, counted from now. The timer keeps
its kind. Example: `RegisterForUpdate(5)` and then `RegisterForSingleUpdate(1)` gives a timer that
repeats every second.

`UnregisterForUpdate()` clears the real-time timer, repeating or single, whichever script of the
object registered it. `UnregisterForUpdateGameTime()` does the same for the game-time timer.

An opaque handle, such as an unscripted reference or the player, has no instance to deliver to, so
registering does nothing and still returns `None`.

A real-time interval is the seconds times 1,000, cut to whole milliseconds, from 33 ms to
86,400,000 ms (one day). An interval of 0 or less, or one that is not finite, becomes 33 ms. The
timer counts on the script clock that `Utility.Wait` uses: each frame adds the smoothed frame time,
cut to whole milliseconds, at most 166. So at 60 frames a second the clock runs about 4% slow, as
[the game's does](../../skyrim/ui/main-menu.md#title-timing). Slow Time and a kill camera do not
slow it. Nothing is added while scripts are frozen or a pausing menu is open.

Example: `RegisterForSingleUpdate(0.01)` fires after 33 ms of script time.

A game-time interval is at least 1/60 hour. It is then cut to whole steps of 0.024 hours, a
thousandth of a day. An interval below one step becomes 0, and the timer fires on the next step.

## Firing

A due slot queues its event through the [event queue](papyrus-world.md#event-queue) at
activation depth 0. Slots due on the same step queue in registration order.

A due slot queues the event on
the script that registered first, then on every other script of the same form that handles it, in
instance key order. Example: a quest's main script registers, and its fragment script hears the
update too. Alias and effect scripts are
objects of their own: their updates reach only themselves, and they do not hear another script's.

OpenSky keeps the no-events-in-menu-mode rule through the clock, not a branch. Both families move
only when the world runtime advances, and a paused frame has a delta of zero, so it makes no fixed
steps and both families wait.

Real-time slots use the scheduler's whole-tick count, so they do not drift. Game-time slots add
deltas from the game clock with the same policy the scheduler uses: a backward jump adds zero and
resets the baseline, and one step adds at most 24 game hours.

A due timer fires at most once per step, however many intervals passed. A repeating timer then
restarts from now instead of queueing one event per missed interval.

## Unload and save

An instance keeps its timers when its cell unloads, because the instance itself stays
([instances](papyrus-world.md)).

The timers of all instances are saved in the `PTMR` chunk, apart from `PSCR`, because a timer is
not a variable ([save chunks](../formats/save-script-chunks.md)). Each entry stores the time
left, not a deadline, and a restore starts it from the current tick and game hour. So time between
save and load never counts. A saved timer for an instance the session does not hold is counted as
`unknownSaveTimerTarget`, not a fault. Timers restore after instances, because each timer names its
instance.
