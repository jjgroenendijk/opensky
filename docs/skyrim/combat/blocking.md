---
type: Game Behaviour
title: Combat blocking and bashing
description: How an NPC's combat AI raises its guard, holds and drops a block, and bashes, and how each hand runs its own attack loop.
tags: [engine, combat, melee, ai]
---

# Combat blocking and bashing

An NPC's combat AI runs several loops at the same time. Blocking and bashing are one of them.

## Loops that run together

The AI runs these at the same time, every frame:

- the movement loop ([close-range movement](../formats/combat-style.md#close-range-movement) and
  [the other movement branches](movement.md));
- one action loop for each equipment slot.

What the actor holds picks the loops:

| Item | Loop | Block | Bash | Slot of the block loop |
| --- | --- | --- | --- | --- |
| One-handed weapon, empty left hand | Attack, plus a block loop | Yes, chance × 0.25 | Yes | Left hand |
| Weapon and shield | Attack, plus a block loop | Yes | Yes | Left hand |
| Two weapons | One attack loop for each hand | No | No | |
| Two-handed weapon | Attack | No | No | |
| Bow, crossbow | [Ranged shot](archery.md#npc-archers) | No | No | |
| Staff, spell, scroll | [Magic](npc-casting.md) | No | No | |
| Shout | [Shout](npc-shouts.md) | No | No | |
| Potion | [Use a potion](npc-potions.md) | No | No | |
| Torch | None | No | No | |
| Bare hands | Attack | No | No | |

So an NPC with a sword and a shield attacks with its right hand and blocks with its left hand at the
same time, while it moves. A shout runs beside swings and blocks, but it never starts while a hand
casts. All these loops also run while the fighter flies.

The block with an empty left hand is the [left-hand block entry](equipment.md#which-items-it-lists).
It needs a melee weapon in the right hand. Bare hands and a dagger do not count. A spell or a staff
in the left hand leaves no such entry. A bash exists only inside the block loop, because the normal
attack loop leaves bashes out. So an NPC never blocks or bashes with a greatsword, a battleaxe, a
warhammer, or a bow. Every two-handed weapon in the masters has the `BothHands` slot, which fills
the left hand. The block idles for two-handed weapons serve the player. Three vanilla one-handed
swords have `BothHands` too, and with those an NPC does not block either. A mod that gives a
two-handed weapon the `RightHand` slot would let the NPC block with it.

A race that allows no melee weapon type gets no block entry. When a race has the entry but its graph
has no block, the action is still sent, and nothing reads the answer. Most likely nothing is seen
then, while the loop counts the NPC as blocking.

Each hand has its own attack loop. A weapon in the left hand picks only attacks with the left-hand
flag `0x8` ([attack data](attack-data.md#the-ais-pick)). A weapon in any other slot picks
attacks with neither the bash nor the left-hand flag. So the AI does not alternate hands or roll
for a hand: each hand rolls its own attack chance about four times a second.

| Value | Kept for |
| --- | --- |
| Time of the last attack, for the bonus of the attack chance | The actor, one time only |
| Recovery, and the time an attack was last started | Each attack, in each hand's own list |
| Roll of the attack chance, and the weapon speed | Each hand |

The recovery is the field of the attack record in the race. In vanilla `NordRace` it is 0
everywhere, so there is no wait.

- A hand's weapon speed divides the strike time of each of its attacks. That time only predicts
  where both actors stand at the strike, for the reach check. It does not change how often the
  loop rolls.
- There is no lock between the hands. Both loops may try to start an attack in the same step. The
  loops run in the order of the race's `QNAM` slot list. When both hands pass their roll in one
  frame, the attack of the first hand is sent first, and the graph may refuse the second.
- The right hand is first for 47 races, such as Nord, Imperial, Redguard, Dark Elf, Wood Elf,
  Khajiit, falmer, and dragon priest. The left hand is first for 72, such as Breton, High Elf, Orc,
  Argonian, draugr, dremora, and skeleton. Vampire versions follow their base race. Child races
  follow their own list: the Imperial child has the left hand first.
- A started attack holds its loop until the actor's attack state is back to none or reaches the
  combo window. The actor has one attack state, so an attack in one hand also holds the other
  hand's loop while that loop waits on its own attack.
- A dual-wield attack has neither flag, so it is in the right hand's pool. The pick sends the
  attack's event to the behaviour graph. A graph that refuses it drops that attack, and the pick
  draws again. Both hands must hold a one-handed weapon: a sword, a dagger, an axe, or a mace. The
  graph must most likely also be in its ready state.
- A swing can run while the other hand casts, and raising the guard breaks off a cast
  ([two hands](npc-casting.md#two-hands)).

An item in the left hand scores 0.01 less in the AI's equipment choice, so a one-handed weapon
goes to the right hand first. A melee weapon that only fits the right hand counts as fitting
either hand when the actor's race has `DATA` flag 0x40000000 and its combat style has `DATA` flag
0x04. Both flags are needed for a melee weapon. A staff, and a weapon picked for its enchantment
or spell, need only the race flag. The style flag changes only where a weapon can go, not which
attack is picked.

The attack loop [rolls its chance](attack-reach.md#the-loop-around-it) before any distance test, and
waits 0.25 s after a pass that starts nothing.

## The block loop

```mermaid
flowchart TD
    A["Block loop pass"] --> B{"Roll the block attack chance"}
    B -- "passes and starts" --> C["Block attack: hold 1 to 2 s, roll the bash chance every 0.25 s"]
    B -- no --> D{"Roll the offensive bash chance"}
    D -- "passes and starts" --> E["Bash"]
    D -- no --> F{"Roll the block chance"}
    F -- "passes and starts" --> G["Block: hold for the block time, roll the bash chance every 0.25 s"]
    F -- no --> H["Wait 0.25 s"]
    C --> A
    E --> A
    G --> A
    H --> A
```

Each pass rolls every chance again, so a waiting NPC rolls about four times a second. The chances
are on the [combat style](../formats/combat-style.md#attack-and-bash-chances) page: the block chance
and the block attack chance are `lerp(defensive, 0, 1)`, and the block chance is multiplied by
`fCombatBlockChanceWeaponMult` (0.25) without a shield.

A block starts only when all of these hold:

- the NPC sees the target: it is in the view cone with a clear line;
- the target is not blocking;
- the target fights in melee: it holds a melee weapon, or nothing (a bow does not count);
- the NPC stands inside the target's hit cone, at a multiplier of 1;
- the target does not move away from the NPC faster than 128 units a second, measured along the line
  between them;
- the distance predicted 0.5 s ahead is at most the block start distance.

The target does not need to be attacking.

| Distance | Value |
| --- | --- |
| Block start | `lerp(Df, 32, 192)` plus both actors' radii plus the target's weapon reach |
| Block stop | `lerp(Df, 128, 384)` plus both actors' radii plus the target's weapon reach |

`Df` is the style's defensive value. It counts as 0 here when the target has a hostile spell,
scroll, staff, or shout equipped. This changes only these two distances, not the chance or the time.
The radii are the [sum used by the movement](movement.md#distances).

A block lasts the block time: a three-point lerp of 4, 8, and 10,000 s at `x = 2 * Df - 1`
([three-point lerp](../formats/combat-style.md#the-general-block)). The block also wants to stop
when the distance is above the block stop distance, which is checked at most once a second. The
NPC lowers its guard only when both hold:

- it is not in the middle of a bash;
- the target is not attacking with the NPC inside 1.25 times the strike angle of the target's
  attack.

So a block never drops during a swing at the blocker. No stamina rule and no "was hit" rule ends
a block.

The left attack action raises the guard, and the left release action lowers it. The AI gives a
blocking NPC no speed and no facing of its own. It keeps circling, backing off, and advancing as its
movement loop decides, at the speeds of the [block movement
type](movement.md#moving-while-something-else-runs).

Example: `Df` 0.24 gives `x = -0.52` and a block time of `4 + (8 - 4) * 0.48 = 5.92` s. `Df` 0.75
gives about 5,004 s, so the block lasts until the distance rule ends it.

### Block attack

The block attack is a block raised against a swing that is winding up. It starts only when all of
these hold:

- the target's attack state is 1, the draw;
- the NPC's group detects the target;
- the NPC stands inside 1.25 times the strike angle of the target's attack;
- the distance now, or predicted 0.5 s ahead, is below both actors' radii plus 1.5 times the
  target's weapon reach.

It holds the block for a random 1 to 2 s, and wants to stop when that time is over or the target is
staggered. The same rule as above lets it stop.

### Bashing from a block

While a block or a block attack holds, the NPC rolls the bash chance every 0.25 s. A bash that
starts runs to its end, and then the block goes on. So several bashes can come from one block. The
offensive bash starts a bash without a block, at most one for each pass of the loop.

## Bash

A bash starts only when all of these hold:

- the NPC's own attack state is none, and the NPC is able to bash;
- the NPC's group detects the target;
- the bash pick finds an attack.

The bash pick is the [attack pick](attack-data.md#the-ais-pick) over the attacks with the
bash flag `0x2` and without the left-hand flag `0x8`. It uses the bash reach `fCombatBashReach`
(141) and the same weights and multipliers as a swing. So the choice between `bashStart` and
`bashPowerStart` is only this weighted roll. After the pick the target must be inside the attack's
strike angle times 0.67, it must pass the [reach check](attack-reach.md) with the bash reach, and the
behaviour graph must take the event. On a start the
NPC says the Bash combat topic. The bash lasts until the attack state is back to none.

Example: vanilla `NordRace` gives `bashStart` a chance of 0.5 and `bashPowerStart` 0.33. A bash
draws `bashStart` `0.5 / 0.83`, about 60 % of the time, before each attack's own roll.
