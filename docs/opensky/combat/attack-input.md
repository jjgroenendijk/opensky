---
type: Subsystem
title: Attack input
description: "What OpenSky builds of the attack input rules."
tags: [engine, combat, input, magic]
---

# Attack input

The game's rules are on [the Skyrim page](../../skyrim/combat/attack-input.md).

## The left button

The left button attacks when the left hand holds a melee weapon ([melee
combat](../../skyrim/combat/melee.md#the-left-hand)). It punches when the left hand is empty and the
right hand holds no one-handed weapon. These are the conditions of the install's idle
`AttackLeftH2H`. Else the button blocks.

| Press | Event with an empty left hand |
| --- | --- |
| Left tap | `AttackStartH2HLeft` |
| Left hold | `attackPowerStartForwardH2HLeftHand`, in any move direction, but not while sneaking |
| Both tapped, both hands empty | None: the install has no idle for it |
| Both held, both hands empty | `attackPowerStartH2HCombo` |

A fist beside a weapon has no dual attack, so that dual press starts nothing.

## A long hold

One clock times the last press. The first power attack starts after the INI setting
`fInitialPowerAttackDelay`, 0.3 seconds without one, and the next ones 2 seconds apart. Each one
needs stamina to start and [pays](../../skyrim/combat/hit-frames.md#stamina) at its hit frames.
Without stamina, the first falls back to a plain attack, and a later one starts nothing. Putting the
weapon away ends the hold.

## A dual press

Two presses within 0.05 seconds make one dual press. While both hands hold a fist or a one-handed
melee weapon, a first press waits for that window: released sooner, it starts no attack. The debug
panel's Attack button has no hold time, so it always swings.

After a dual press, no new press counts until both buttons are up.
