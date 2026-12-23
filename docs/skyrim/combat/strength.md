---
type: Game Behaviour
title: Combat strength and combat music
description: How the game rates an actor's combat strength, keeps strength totals per combat group, works out each combatant's threat ratio, and decides when battle music starts and stops.
tags: [engine, combat, music, ai]
---

# Combat strength and combat music

The game gives every combatant a combat strength, one number for how dangerous it is. Each combat
group adds up the strength of its members and of its targets. These totals decide each actor's
threat ratio and whether battle music plays.

All values below are the ones that apply in play. Where `Skyrim.esm` overrides the program's
built-in default, the page gives the plugin value.

## One actor's strength

strength = offense / (1 − min(0.99, `DamageResist` × armour scaling / 100 + X)) × current `Health`

- Armour scaling is the game's armour scaling factor, 0.12.
- X is the number of armour pieces the actor wears × the game's armour base factor, 0.03. Only
  worn `ARMO` items count, an item of the clothing armour type does not, and each item counts
  once. This is the same per-piece bonus as in the player's damage reduction. NPCs and the player
  both get it. The program also has a general actor type for which X is 0, but no loaded actor of
  that type was found in play.
- The cap is 0.99, not the 80% maximum armour reduction of a hit.
- Level is not used.

Offense is the damage per second of the actor's attacks:

- The sum of a damage figure for each item in the actor's hands, for every actor, the player
  too:
  - a weapon: its full damage, with the game's weapon damage and skill scaling, × its speed × a
    speed multiplier: 1 for a melee weapon, 0.2 for a bow or a crossbow, which uses its
    equipped ammo;
  - a spell, scroll, or enchantment: the sum over its detrimental effects whose conditions
    pass for the caster. An effect on `Health` adds its full magnitude; an effect whose second
    actor value is `Health` adds magnitude × the second actor value weight. A Fire and Forget
    item divides the sum by (charge time + 1). The charge time is the spell's own, or for an
    auto-calculated spell the longest casting time of its effects;
  - a staff: its enchantment, counted the same way;
  - a shout: the spell of the word level the actor uses.
- If the sum is 0 or less, the actor's unarmed damage is used. The result is cached.
- An actor in combat raises its offense to the figure of the first entry of its attack list, when
  that is higher. A ranged entry uses its ammo. The attack list holds melee weapons, a bow or
  crossbow with one entry for each kind of ammunition that fits, attack spells, staffs, scrolls, and
  shouts, and unarmed, which is added whenever the race has an unarmed slot.
  - The highest [combat score](equipment.md#scores) comes first. All items are scored again every
    1 s, and also when the list is rebuilt. So the entry is the best one by score, not the one with
    the highest damage. The strength then uses that entry's plain damage per second.
  - With an empty list there is no such figure, and the items in the hands decide alone.

Example: offense 20, `DamageResist` 100, and 5 armour pieces give 1 − min(0.99, 0.12 + 0.15) =
0.73. With 200 `Health`, strength = 20 / 0.73 × 200 ≈ 5479.

## Refresh intervals

| What | Interval |
| --- | --- |
| Each combatant's cached offense and strength | 1 second |
| Each combatant's threat ratio | 5 seconds |
| Each group's totals | 2 seconds, and at the moment the group's music state is decided |

## Group totals

Members:

- The player is computed live. Other members use their cached value.
- A member that flees is skipped.
- A member is added only when its strength and its offense are 0 or more.
- The group keeps the sum of its members' strength and the average of their offense.

Targets:

- Dead targets are skipped, and so are those that flee: one that flees in combat, or one outside
  combat that runs a flee package.
- A target in combat uses its cached strength. Any other, the player too, is
  computed live.
- Strengths of 0 or more are added. The group keeps the sum and the average.

## Threat ratio

Each combatant's threat ratio = its group's member strength / its group's target strength. It is
measured again every 5 seconds. It is set to 100 first, and computed only when the actor had a
[combat event](#combat-events) in the last 120 seconds and its `Aggression` is not 3 (frenzied). The
member sum takes the actor's own fresh strength and the cached strength of the others. A combatant
that flees keeps its old ratio and is left out of the sums. The condition function `GetThreatRatio`
does not read the ratio: it returns 1 when the subject is Protected, else 0. No other reader was
found.

### Combat events

| Happening | A combat event |
| --- | --- |
| A hit by a weapon, a projectile, a bash, or an explosion of another actor | Yes |
| The same hit, blocked or with 0 damage | Yes |
| A hit by a hostile spell | Yes |
| Being thrown or grabbed by telekinesis | Yes |
| A fall, poison, drowning, or damage over time | Yes, when it takes more than 0 `Health` after the difficulty multiplier |
| Damage from its own side | Yes, there is no side test |
| A swing that misses the actor | No |
| The actor's own attack | No |
| A hit from itself or from no actor | Only by the `Health` lost |
| A hit on a dead or invulnerable actor | No |

A friendly blow of the player that is [still allowed](../ai/hostility.md#friendly-fire) does not
count as a hit, but the `Health` it takes is still an event. The time starts as "never". So until
the first event the ratio is 100, and the 120 seconds are not counted from the start of the fight.

## Music state of a group

Each group decides once whether it is a fair fight. The state starts undecided when the group is
made. In a [merge](groups.md#joining-and-merging), a decided state of the incoming group replaces
the state of the group that receives it.

```mermaid
stateDiagram-v2
    [*] --> Undecided
    Undecided --> Waiting: group is not searching / start a 1 s timer
    Waiting --> Yes: timer done, refresh totals, target strength > 0 and 0.5 < member / target < 2
    Waiting --> No: timer done, refresh totals, any other case
```

After that moment the state never changes.

## When battle music plays

Every second, unless music decisions are suspended, the game works out whether battle music is
wanted. It first computes the player's strength P, then looks at the combat groups in turn and
stops at the first one that wants music.

A group is skipped when it is searching, has no targets, or flees: it has fled from at least one
target and has no other target left.

A group that targets the player:

- It is skipped when its record of the player says unseen or lost (below).
- If music already plays, music is wanted.
- Otherwise S = the sum of the cached strength of the members that the player detects and that
  are in combat. Music is wanted when S > 0 and P / S < 1. So music starts once the
  enemies the player sees are stronger than the player.

A group that does not target the player, the near-combat check:

- Its music state must be Yes.
- A member with [Ignore Combat](groups.md#ignore-combat), or one that still holds back because of a
  No Combat Alert package, does not count as a live member below. Its strength counts in the sum.
- If music already plays, music is wanted while a live member other than the player is within
  3500 units of the player.
- If music does not play, the group needs a live member within 2500 units. For the first such
  group, the game checks whether the player detects any member, and that answer holds for the
  later groups of the same pass. The member strengths of every such group add to a sum N. Music
  is wanted once the player detects a member and N > factor × P. The factor is a game setting
  that defaults to 1 and is not in `Skyrim.esm`.

```mermaid
flowchart TD
    S[Every second] --> P[Compute the player's strength P]
    P --> G{Next combat group?}
    G -- none left --> W0[Music not wanted]
    G -- yes --> K{Searching, no targets,<br/>or fleeing?}
    K -- yes --> G
    K -- no --> T{Targets the player?}
    T -- yes --> L{Player unseen or lost?}
    L -- yes --> G
    L -- no --> M{Music on?}
    M -- yes --> W1[Music wanted]
    M -- no --> R{S > 0 and P / S < 1?}
    R -- yes --> W1
    R -- no --> G
    T -- no --> Y{Group music state Yes?}
    Y -- no --> G
    Y -- yes --> N{Near-combat distance<br/>and strength checks pass?}
    N -- yes --> W1
    N -- no --> G
```

## Detection for music

The player detects an NPC when the player's detection level of that NPC is above 0; with no
detection data the level is -1000. A result under 1.5 s old is used. From 1.5 to 3 s it is used
and a refresh is queued; older, it counts as not detected and a refresh is queued.

A group's record of the player:

- Unseen: the group has no record of the player.
- Noticed: the level is above 0 and the stealth points are 0 or less, or the level beats a
  threshold: 25 (`Skyrim.esm`), or 70 for a sneaking target (program default). The visible bit
  clears after 10 s, or when the player moves 768 units from where it was noticed.
- Lost is set when the level drops from above 0 to 0 or less; when the player is not visible
  and 10 s passed since the last update; or when the level is below 0, the player is not
  visible, and a member within 256 units of the last known spot can see that spot. It clears
  when the player is visible again.

## Start and stop

The battle music is the `DOBJ` `BTMS` music type. The game adds it to the shared priority list
of [music types](../audio/music.md#combat-music), by the same path as scripts. On top, it ducks the
playing track by 100 dB over 1 s and starts at once. Its stop uses cue points and finales. A full
combat reset removes it.

```mermaid
stateDiagram-v2
    [*] --> Off
    Off --> On: wanted / clear the stop timer, start BTMS
    On --> Stopping: not wanted / start a 5 s stop timer
    Stopping --> Stopping: wanted again / timer keeps running
    Stopping --> Off: not wanted and 5 s passed / stop BTMS
```

The stop timer is cleared only on a start. So when music is wanted again while it still plays, the
old timer keeps running, and a later loss can stop the music almost at once.

The game also has a cap on the player's combat strength, 35000 by default. No rule was found that
reads it.

## Values

Of the settings on this page, only two come from `Skyrim.esm`:

- the music ratio, 1: music when P / S is below it (`fCombatMusicPlayerTargetedThreatRatio`);
- the threat ratio interval, 5 seconds (`fCombatThreatRatioUpdateTime`).

The others are program defaults. Each is a game setting a plugin could set, but no master does:
the 1 s decision interval, the 5 s stop timer, the 2500 and 3500 near-combat distances, the
fair-fight range 0.5 to 2 and its 1 s timer, the near-combat factor, and the player strength
cap.
