---
type: Game Behaviour
title: Attack input
description: "How the game turns the two attack buttons into left, right, and dual attacks, power attacks, casts, and bashes, and when it merges the buttons into one dual press."
tags: [engine, combat, input, magic]
---

# Attack input

The player has one attack button per hand. The game sends an action to the player's behaviour
graph for each press, hold, and release. Pressing both buttons at almost the same time makes one
dual press.

## The actions

| Action | `DOBJ` code |
| --- | --- |
| Left Attack | `AALA` |
| Left Release | `AALR` |
| Right Attack | `AARA` |
| Right Release | `AARR` |
| Dual Attack | `AADA` |
| Dual Release | `AADL` |
| Left Power Attack | `ALPA` |
| Right Power Attack | `AAPA` |
| Dual Power Attack | `ADPA` |

The Ready and Interrupt actions are not sent by the buttons.

## Merging two presses

The first press waits, to merge with the other button, only in these cases:

- a dual press is already active;
- both hands hold nothing, fists, or melee weapons;
- both hands hold the same spell and it can be dual cast
  ([dual casting](../magic/spellcasting.md#dual-casting)).

The wait is 0.05 seconds. If the other button comes within it, both become one dual press, and its
hold time counts from the first press. After 0.05 seconds with only one button down, the single
press goes on. A release before that drops the press and sends only the release. So a melee tap
sends only the Release action, and a spell tap casts nothing.

## Each button

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Draw: press, weapon sheathed
    Draw --> Idle
    Idle --> Magic: press, that hand holds a spell, not blocking
    Magic --> Idle: release / cast ends
    Idle --> Armed: press / send Attack, arm the power timer
    Armed --> Armed: hold passes the next power time / send Power Attack
    Armed --> Idle: release / send Release, reset the timer
```

In this list, a hand with a spell is a hand with a spell, a scroll, or an enchanted staff.

- Right button: with a spell in the right hand and no block, it casts, charges while held, and
  releases. Else it sends Right Attack. While blocking, the same press is a bash, and a held bash
  is a power bash.
- Left button: the same, with Left Attack. While blocking, it arms no power timer. A shield, a torch,
  or an empty left hand takes the same path. The action data and the idle tree then decide whether
  Left Attack is a swing, a punch, or nothing.
- Dual press: with spells in both hands, it starts a dual cast, or draws first. Else it sends Dual
  Attack and arms the power timer. The melee dual press does not check for a sheathed weapon.

With the weapon sheathed, a press of either button only draws, as Ready Weapon does: the same draw,
with the same clip and sounds. It sends no attack and arms no power timer. A press while the draw
runs is dropped too. For a melee weapon or a bow, the player presses again once the weapon is out.
For a hand with a spell, a scroll, or an enchanted staff, keeping the button down is enough: when it
has been down for 1.5 seconds and no cast has begun for that press, the cast starts by itself. The
time counts from the press, not from the end of the draw. The 1.5 is built into the game. A press
with a free hand tries the cast at once. That uses up the press, also when the try is refused: the
button must be released first. A press while the hand still runs an earlier cast may start nothing.
If the button is still down when the hand is free and 1.5 seconds have passed, the cast starts. Ready
Weapon toggles between drawn and sheathed, but an attack button only ever draws. A draw that does
not finish within 3 seconds is given up. A dead, dying, or bleeding-out player, a menu that pauses
the game, and a script lock on the player's controls all stop the press before this check.

The rule holds for a bow and a crossbow too: the first press draws the weapon, and the next press
draws the string. With a bow or crossbow out, the attack button belongs to archery alone. It starts
no melee swing and no power attack.

Hand items, as `GetEquippedItemType` numbers them: −1 nothing, 0 fists, 1 to 6 melee weapons, 7
bow, 8 staff, 9 spell, 10 shield, 11 torch, 12 crossbow.

## Power attacks

The first power attack fires when the hold passes 0.3 seconds. Each next one fires 2 seconds after
the one before. So a held button sends power attacks at about 0.3, 2.3, and 4.3 seconds. The timer
sends the Left, Right, or Dual Power Attack for the hand it was armed for. Release resets it.

A power timer counts from the real press, not from the end of the 0.05 s wait. A right press while
blocking is a bash. It has its own pair of delays, also 0.3 and 2 seconds. The dual press uses this
second pair too.

## The left hand punch

The left button sends Left Attack, and the idle tree decides what it does.

| Hands | Press | Event | Idle |
| --- | --- | --- | --- |
| Left empty, no one-handed melee weapon on the right | Left | `AttackStartH2HLeft` | `AttackLeftH2H` |
| Left empty, one-handed weapon on the right | Left | `blockStart` | |
| As the first row, not sneaking | Left power | `attackPowerStartForwardH2HLeftHand` | `H2HLeftHandPowerAttack` |
| Two fists | Dual power | `attackPowerStartH2HCombo` | |

Example: with two empty hands, a short left press punches with the left fist, and a held one does
the left power punch.

## After a dual press

The first release of either button sends Dual Release. Then all attack input is ignored until the
other button is released too. There is no time limit.

## Kill moves

No kill move rule depends on the hand. Each hand's attack runs the idle tree under its own
action: `ActionLeftAttack`, `ActionLeftPowerAttack`, `ActionDualAttack`, and
`ActionDualPowerAttack` beside the two right-hand ones. The kill moves for each hand are idle data in
`Skyrim.esm`, such as the `KillMoveDualWieldA` idle ([paired animations](../animation/paired-animations.md#kill-moves)).
