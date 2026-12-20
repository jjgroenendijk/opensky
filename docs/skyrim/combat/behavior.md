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
| `fAIShoutRetryDelaySeconds` | 4 s |
| `fCombatOrbitDistance` | 4,000 |
| `fCombatHoverTimeMin` | 5.5 s |
| `fCombatPerchAttackTimeMin` | 4 s |
| `fCombatGroundAttackTimeMin`, `...Max` | 8 s, 17 s |

The game also lets NPCs drink potions below the same health threshold as it heals with spells.

## Flying combat

A race flies when its `RACE` `DATA` flag 0x80 is set (UESP "Skyrim Mod:Mod File Format/RACE").

## Confidence and Assistance

The AI Data tab gives each actor a Confidence and an Assistance
(<https://ck.uesp.net/wiki/AI_Data_Tab>).

Confidence decides when an actor breaks off. Cowardly "will always flee" and foolhardy "will
never flee". For the levels between, the wiki gives only words.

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
