---
type: Subsystem
title: Papyrus update timers
description: The Form update timer natives - four slots per instance, the two clocks, menu pause,
  catch-up and clock scrub rules, unload and save behavior, and the choices made where the wiki is
  silent.
tags: [engine, papyrus, game-clock]
---

# Papyrus update timers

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
on each of them. OpenSky registers all six under all three scripts, and each one arms the timer of
the calling script instance.

The timer registry sits beside the [VM scheduler](papyrus-vm.md#scheduler), not inside it.
A timer has an interval and a slot, never a suspended call.

## Slots

The first pair counts real seconds and fires `OnUpdate`. The second pair counts game hours and fires
`OnUpdateGameTime`. The plain calls repeat, and the `Single` calls fire once. So each instance has
four slots: real or game time, times repeating or single.

Registering into a slot replaces what it held. It never stacks and never touches the other three
slots. The [`RegisterForUpdate - Form`](https://ck.uesp.net/wiki/RegisterForUpdate_-_Form) page says
this for real time: "Subsequent calls to `RegisterForUpdate` will override previous ones ... It does
not interfere with updates registered via `RegisterForSingleUpdate`". OpenSky applies the same rule
to game time. The wiki does not describe that family separately.

`UnregisterForUpdate()` clears both real-time slots, and `UnregisterForUpdateGameTime()` clears both
game-time slots. The wiki does not say whether unregistering reaches the single slot, so OpenSky
clears the whole family, to match the register side.

A registration targets the exact instance behind the receiver. An opaque handle, such as an
unscripted reference or the player, has no instance to deliver to, so registering does nothing and
still returns `None`.

A real-time interval is the seconds times 1,000, cut to whole milliseconds, from 33 ms to
86,400,000 ms (one day). An interval of 0 or less, or one that is not finite, becomes 33 ms. The
timer counts on the script clock that `Utility.Wait` uses: each script update adds the real
milliseconds since the last one, at most 166. Nothing is added while scripts are frozen or a
pausing menu is open.

Example: `RegisterForSingleUpdate(0.01)` fires after 33 ms of script time.

## Firing

A due slot queues its event through the [event queue](papyrus-world.md#event-queue) at
activation depth 0. Slots due on the same step queue in registration order.

The game relays an event to every script on the object
([`OnUpdate - Form`](https://ck.uesp.net/wiki/OnUpdate_-_Form)). So a due slot queues the event on
the script that registered first, then on every other script of the same form that handles it, in
instance key order. Example: a quest's main script registers, and its fragment script hears the
update too. The timer still belongs to the script that registered. Alias and effect scripts are
objects of their own: their updates reach only themselves, and they do not hear another script's.

Both event pages say "This event will not be sent if the game is in menu mode"
([`OnUpdate - Form`](https://ck.uesp.net/wiki/OnUpdate_-_Form),
[`OnUpdateGameTime - Form`](https://ck.uesp.net/wiki/OnUpdateGameTime_-_Form)). OpenSky keeps that
rule through the clock, not a branch. Both families move only when the world runtime advances, and a
paused frame has a delta of zero, so it makes no fixed steps and both families wait.

Real-time slots use the scheduler's whole-tick count, so they do not drift. Game-time slots add
deltas from the game clock with the same policy the scheduler uses: a backward jump adds zero and
resets the baseline, and one step adds at most 24 game hours.

A due timer fires at most once per step, however many intervals passed. A repeating timer then
restarts from now instead of queueing one event per missed interval.

## Unload and save

When a cell unloads, its non-persistent instances lose their timers, the same rule trigger
containment follows. A script that leaves the world with its cell does not carry timers forward
unseen. Persistent instances keep theirs, because they are never retired.

Timers of persistent instances are saved in the `PTMR` chunk, apart from `PSCR`, because a timer is
not a variable ([save chunks](../formats/opensky-save-world-chunks.md)). Each entry stores the time
left, not a deadline, and a restore starts it from the current tick and game hour. So time between
save and load never counts. A saved timer for an instance the session does not hold is counted as
`unknownSaveTimerTarget`, not a fault. Timers restore after instances, because each timer names its
instance.
