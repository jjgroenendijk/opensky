---
type: Game Behaviour
title: Papyrus update timers
description: What the Creation Kit wiki says about registering update timers, which scripts hear
  OnUpdate, and menu mode.
tags: [engine, papyrus, game-clock]
---

# Papyrus update timers

## Registering

The [`RegisterForUpdate - Form`](https://ck.uesp.net/wiki/RegisterForUpdate_-_Form) page says this
for real time: "Subsequent calls to `RegisterForUpdate` will override previous ones ... It does not
interfere with updates registered via `RegisterForSingleUpdate`". The second sentence does not
hold in the game: both calls use one timer, and the first call decides its kind.

Each object has at most one real-time timer and one game-time timer. All scripts on the object
share them. A repeating timer and a single timer use the same place.

- `UnregisterForUpdate` removes the real-time timer, single or repeating.
- `UnregisterForUpdateGameTime` does the same for the game-time timer.
- The two families do not touch each other.

A second call changes only the interval and the next time, counted from now. It does not change
the kind.

| Running | New call | Result |
| --- | --- | --- |
| Repeating | `RegisterForSingleUpdate` | The timer keeps repeating, with the new interval |
| Single | `RegisterForUpdate` | The timer fires once, after the new interval, and is gone |
| One kind | The same kind | New interval, counted from now |
| None | Either | A new timer of that kind |

- To change the kind, a script must unregister first, or wait until the single timer fires.
- A single timer is removed before its event goes out. So `RegisterForSingleUpdate` inside
  `OnUpdate` makes a new single timer.
- The game-time family has the same rules.

## Limits

- Real time: at least 0.033 s and at most 86,400 s. An interval of 0 or less becomes 0.033 s.
- Game time: at least 1/60 hour. The interval is then cut down to steps of 0.024 hours, which is
  1.44 game minutes. An interval below one step becomes 0, and the timer is due at the next
  check. For example, 0.05 hours becomes 0.048 hours.
- A repeating timer counts its next interval from the moment it fires. It does not catch up
  missed times.
- Game-time events wait while the player still has hours left to sleep or wait. A due timer then
  fires once.

## Firing

The game relays an event to every script on the object ([`OnUpdate -
Form`](https://ck.uesp.net/wiki/OnUpdate_-_Form)).

Both event pages say "This event will not be sent if the game is in menu mode" ([`OnUpdate -
Form`](https://ck.uesp.net/wiki/OnUpdate_-_Form), [`OnUpdateGameTime -
Form`](https://ck.uesp.net/wiki/OnUpdateGameTime_-_Form)).

## End of a timer

A timer goes on while the cell of its reference is unloaded. The timer of a scripted item moves with
the item into and out of an inventory. It ends when the item is used up, when a magic effect ends,
and at the end of a [quest's stop](papyrus-quests.md#after-a-stop).
