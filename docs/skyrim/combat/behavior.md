---
type: Game Behaviour
title: Combat behavior
description: What the game's combat AI does that the records do not state - failed advances, the chain of swings, the combat settings on the install, flying races, confidence and assistance, hit reactions, and reaction clips.
tags: [engine, combat, combat-ai, npc, magic]
---

# Combat behavior

No record states an attack rhythm, a block chance, a flee threshold,
a search time, or how often a caster prefers a spell. Vanilla keeps these in the combat AI code.

## Phases

The game asks for a path to the target again every 0.25 s while the fighter stands on a triangle,
and fails the advance 1 s after it began.

In the game a failed advance also marks the target unreachable, which puts melee weapons out of
range and makes the fighter draw a ranged one, and a fighter in a cell with no navmesh data never
gets a combat path ([combat paths](../ai/navigation-off-mesh.md#combat-paths)).

## Combos

The game has no separate chain roll: its next swing comes from the same attack loop as any other,
once the attack state reaches the combo window ([attack
chances](../formats/combat-style.md#attack-and-bash-chances)). The combat style's Offensive Mult
does not change the chance.

## Game settings

These come from the install. The CK wiki "Category:Settings" table
(<https://ck.uesp.net/wiki/Category:Settings>) lists most of them, but says nothing about how the
game uses them.

| Setting | Install |
| --- | --- |
| `fConfidenceCautious` | 0.375 |
| `fConfidenceAverage` | 0.15 |
| `fConfidenceBrave` | 0.0375 |
| `fCombatConfidenceModifierMin`, `...Max` | -0.25, 1 |
| `fFleeDistanceInterior` | 3,000 |
| `fFleeDistanceExterior` | 5,000 |
| `fCombatDistance` | 141 |
| `fCombatFollowRadiusMult` | 3 |
| `fCombatTeammateFollowRadiusMult` | 3 |
| `fCombatAdvanceOuterRadius...` | 128, 256, 512 |
| `fCombatAdvanceInnerRadius...` | 0, 0, 256 |
| `fCombatCurrentWeaponAbsoluteMaxRangeMult` | 1.25 |
| `fCombatAbsoluteMaxRangeMult` | 4 |
| `fAIUseWeaponDistance` | 15,000 |
| `iAICombatRestoreHealthPercentage` | 60 |
| `fAIShoutMinAimSeconds` | 2 s |
| `fAIShoutToleranceDegrees` | 5 |
| `fCombatOrbitDistance` | 4,000 |
| `fCombatHoverTimeMin` | 5.5 s |
| `fCombatPerchAttackTimeMin` | 4 s |
| `fCombatGroundAttackTimeMin`, `...Max` | 8 s, 17 s |

The game never uses `fCombatCurrentWeaponAbsoluteMaxRangeMult`, `fCombatAbsoluteMaxRangeMult`, or
`fAIUseWeaponDistance`. `fAIShoutRetryDelaySeconds` is not in the install; its built-in value is
4 s. The [Shout package](../magic/shouts.md) reads the three shout settings.

Nothing reads `iAICombatRestoreHealthPercentage`. The [combat style](npc-potions.md#restoring) sets
when an NPC drinks a potion or heals with a spell.

`fFleeDistanceInterior` and `fFleeDistanceExterior` act only on a [flight outside a
fight](fleeing.md#outside-a-fight). There the actor prefers a load door, and the flight ends after
5 s of standing without a foe.

## Flying combat

A race flies when its `RACE` `DATA` flag 0x80 is set (UESP "Skyrim Mod:Mod File Format/RACE").

No step of a flying fight asks whether the target flies too. A dragon aims at the real position of
the target, height included, and its circle lies at least at the height of the centre. Where a
ground attack on a target in the air lands is [unknown].

## Confidence and Assistance

The AI Data tab gives each actor a Confidence and an Assistance
(<https://ck.uesp.net/wiki/AI_Data_Tab>).

Confidence decides when an actor breaks off. Cowardly "will always flee" and foolhardy "will
never flee". For the levels between, the wiki gives only words. The game compares a strength
ratio, the actor's own group against all targets on its
[list](loop.md#who-is-on-the-target-list), with a threshold. The actor flees when the ratio is below
the threshold. Members and targets that flee do not count, but the actor always counts itself. A
child flees at any ratio. An essential actor that is [down](../physics/ragdoll.md#bleedout) counts
as fleeing at any ratio too, but it lies still. The test does not name plain bleedout.

| Confidence | Threshold |
| --- | --- |
| Cowardly (0) | 1000, built into the program |
| Cautious (1) | `fConfidenceCautious`, 0.375 |
| Average (2) | `fConfidenceAverage`, 0.15 |
| Brave (3) | `fConfidenceBrave`, 0.0375 |
| Foolhardy (4) | 0 |

- The ratio starts at 100. So a Cowardly actor always flees, and a Foolhardy actor never does.
  This also means that Confidence 0 alone makes an actor flee in a normal fight.
- For levels 1 to 3, one random number between `fCombatConfidenceModifierMin` and
  `fCombatConfidenceModifierMax` is added to the level. It is rolled once per fight. The
  threshold is then read between the levels. For example, Average with a number of 0.5 reads a
  threshold between the Average and Brave values. Levels 0 and 4 get no random number.
- The Confidence is read once, at the actor's first combat update. A later change does nothing in
  that fight.
- The ratio is worked out at the first combat update, and then every 5 s
  (`fCombatThreatRatioUpdateTime`). A hit or a new target does not make it earlier. For a Frenzied
  actor, and 120 s after the last combat event, it is 100. Then everyone but a Cowardly actor stops
  fleeing.
- An actor that cannot flee raises its Confidence by one step, for the rest of that fight. It fights
  when the ratio is now enough. A Cowardly actor is never raised.
- An actor that flees does not attack. It may heal, raise a ward, turn invisible, and drink potions
  ([fleeing](fleeing.md#what-ends-it)).

Assistance decides who joins: "helps allies" for an ally reaction, "helps
friends and allies" for a friend too ([hostility](../ai/hostility.md)). The wiki names no radius.

Members of one faction are allies only when the faction lists itself as one
(<https://ck.uesp.net/wiki/Faction>). On the install, `BanditFaction` does, so bandits help each
other. `GuardFactionWhiterun` and `CrimeFactionWhiterun` do not, so Whiterun guards do not join
each other's fights through Assistance.

## Hit reactions

`recoilStart`, `recoilStop`, `recoilLargeStart`, `IsRecoiling`, and `recoilMagnitude` all come from
the behavior census of the install: the third-person `0_master.hkx` declares all five.
In the game, the large recoil comes from a bash that lands while the target draws or swings an
attack ([attack data](attack-data.md#stagger)). A melee weapon hit staggers an NPC only on
a 50 % roll. A blocked blow that is not a bash can make the attacker play the normal recoil.

## Reaction clips

Every path is a file the vanilla behavior graphs reference. Two things look odd and are not. The
idle clips are split by sex (`animations\male\mt_idle.hkx`) while the combat clips are not. And
there is no unarmed stagger clip: the census has `h2h_attackleft`, `h2h_attackright`,
`h2h_recoilleft`, `h2h_recoilright`, and `h2h_recoiltimed`, but every `staggerback` variant starts
with a weapon class.
