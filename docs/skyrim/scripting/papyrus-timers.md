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
interfere with updates registered via `RegisterForSingleUpdate`". The wiki does not describe the
game-time family separately, and does not say whether unregistering reaches the single slot.

## Firing

The game relays an event to every script on the object ([`OnUpdate -
Form`](https://ck.uesp.net/wiki/OnUpdate_-_Form)).

Both event pages say "This event will not be sent if the game is in menu mode" ([`OnUpdate -
Form`](https://ck.uesp.net/wiki/OnUpdate_-_Form), [`OnUpdateGameTime -
Form`](https://ck.uesp.net/wiki/OnUpdateGameTime_-_Form)).
