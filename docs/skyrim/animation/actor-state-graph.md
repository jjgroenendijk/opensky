---
type: Game Behaviour
title: Actor state graph variables
description: "The variables the game writes into an actor behaviour graph, what the graph reports back, and how iState, hand types, attack timing, perk states, and drunk actors are encoded."
tags: [engine, animation, behavior, player]
---

# Actor state graph variables

The behavior graphs share more than movement with the game. The game tells them what the actor does:
an attack, a guard, a cast, where the camera looks. The graphs report back what the animation
allows: whether the actor may turn, equip, or is in a recoil. The movement variables are on the
[locomotion graph](locomotion-graph.md) page. Every name and direction comes from the install's
character graphs, read with the census of [HKX behavior graph objects](../formats/hkx-behavior.md).
The Creation Kit list of animation variables
(<https://ck.uesp.net/wiki/List_of_Animation_Variables>) names many of them but gives no types.

## Hand selectors and the get-up type

The hand selectors list their children in the `iRightHandType` order: 0 unarmed, 1 to 4 one-handed,
5 two-handed sword, 6 two-handed axe, 7 bow, 8 staff, 12 crossbow. A sheathed weapon picks the
unarmed child. The `IsBeastRace` keyword is the default object `KWBR`
(<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/DOBJ>). The pose matcher under
`iGetUpType` has three children: 0 reanimate, 1 get up, 2 swimming.

In the reference game, a living bandit reads `iGetUpType` 0 until something knocks it down. It reads
1 from the frame `pushactoraway` starts the ragdoll (observed 2026-11-04). So 0 is the graph's start
value, and the game writes the value when a get-up starts. The game writes 2 when its body is deep
in water, else 1:

1. If at least 0.875 of the actor's height is under water at its body root, it is 2.
2. Else the game looks for ground below the root, at most half the actor's height down. With no
   ground there, it is 2.
3. With ground, it is 2 when at least 0.875 of the height is under water at that ground, else 1.

Example: a 128-unit actor lying on a lake bed 112 units under the surface gets up swimming.

[WARNING] A reanimated corpse was not observed: a reanimate spell cast from the console did not
raise the corpse.

## Drawn hands

The game turns what a hand holds into one number, and all four hand variables use it:

| The hand holds | Number |
| --- | --- |
| Nothing | 0 |
| A weapon with `DNAM` animation type 0 to 8 | That type: 1 sword, 2 dagger, 3 war axe, 4 mace, 5 greatsword, 6 battleaxe or warhammer, 7 bow, 8 staff |
| A crossbow (animation type 9) | 12 |
| A spell or another magic item | 9 |
| Any `ARMO`, such as a shield | 10 |
| Any `LIGH`, such as a torch | 11 |

A bow, a crossbow, or a two-handed weapon fills both hands, so both hands report its number. The
data depends on this. The idle `BowAttack` needs `GetEquippedItemType` of the left hand to be 7.
The `MT_LeftHandOverride` machine picks `MT_BowState` on a left value of 7,
`MT_2HM_State` on 5, `MT_2HW_State` on 6, and `MT_H2H_State` on 0.

The game writes these variables at fixed moments, the same way for the player and for an NPC.
Nothing writes them each frame.

| Variables | Written when | Value |
| --- | --- | --- |
| `iRightHandType`, `iLeftHandType` | The graph is created, the actor's 3D finishes loading, and at every equipment change, before an equip clip is chosen | The hand's number, sheathed or drawn. A sheathed NPC with a bow reads 7 and 7 |
| `iRightHandEquipped`, `iLeftHandEquipped` | A draw completes: the graph reports the moment the weapon reaches the hand | Each hand's own number |
| The same two | A sheathe completes, an instant forced sheathe, and when the actor is disabled or killed | 0 |
| `iMagicEquipped` | With the two above | 1 when a draw completes and either hand holds magic, else 0 |

The draw request itself writes no variable. It plays the idle of the Action Draw default object.
In the vanilla data that is `DefaultDrawWeapon`, which sends `WeapEquip`.

An equipment change while the weapon is out rewrites both type variables at once. The two
`Equipped` variables keep their old values until the next completed draw or sheathe. There is one
exception. When the right hand held a physical weapon (1 to 7, 10, or 12) and now reads 0, 8, 9,
or 11, the game sheathes at once: it plays the Action Sheath idle, puts the weapons away, and
writes 0 to both `Equipped` variables and to `iMagicEquipped`. A left hand that changes to or from
10 or 11 plays an equip idle.

## Attack timing

The game gives the player's graphs three fixed values. They do not change with the attack or
with how long the attack key is held. Read from the reference game through the bridge
(reference game), observed 2026-11-04:

| Variable | The player | A bandit NPC |
| --- | --- | --- |
| `attackPowerStartTime` | 0.366667 | 0 |
| `attackIntroLength` | 0 | 0 |
| `attackComboStartFraction` | 0.5 | 0 |

The NPC values stay 0 through its normal attacks, power attacks, and weapon draws.

Both actors use the same graph files, so the player's values come from the game, not from the graph.
In `0_master.hkx` the clip `DW1HM1HM_PowerAttackStab` takes `attackPowerStartTime` as its
`startTime`, so the player's dual-wield power stab starts 0.37 seconds into the clip. [WARNING] The
player was read only at rest. Keys sent to the game under Wine do not reach the player, so no player
attack was recorded.

## How `iState` is encoded

`0_master.hkx` declares one int32 variable per actor state, such as `iState_NPC1HM` and
`iState_NPCSprinting`. Each holds the number that `iState` takes for that state.

## Perk states

Two states are reached only inside the graph, from a perk's graph flag. The perk entry point Set
Boolean Graph Variable sets the flag. The names mislead: neither flag comes from the perk it is
named after.

| Flag | Set by the perk | Graph state | Tag |
| --- | --- | --- | --- |
| `bPerkQuickShot` | Ranger (`058F63`) | `BowAttackPerkQuickShot` | `iState_NPCBowDrawnQuickShot` |
| `bPerkShieldCharge` | Block Runner (`106253`) | `BlockShieldChargeState` | `iState_NPCBlockingShieldCharge` |

The Quick Shot perk (`105F19`) sets `bPerkQuickdraw`, which no graph of the install declares. Its
faster draw comes from its ability `PerkAbQuickShot`. `1hm_behavior.hkx` picks the start state of
`Bow_AttackRootBehavior` and `BlockBehavior` by the flag, so `bowAttackStart` or `blockStart` enters
the perk state directly. A sprint does not change the guard state. Each perk state runs a
`BSiStateTaggingGenerator` that tags its constant (16 and 17 in `0_master.hkx`).

The Shield Charge perk (`058F6A`) itself is no graph state. It gives the ability
`shieldChargeSpell`: a cloak of 6 feet and a 10 point Damage Stamina, both only while the player
sprints, blocks, and does not ride (`IsSprinting`, `IsBlocking`, `IsRidingMount`). See [magic
archetypes](../magic/archetypes.md#cloak-knock) for the knock it gives.

## Drunk actors

An actor is drunk while its graph is in the `MT_Drunk` state of `mt_behavior.hkx`. Two idle
records in `Skyrim.esm` move it there and back. Both name `Actors\Character\Behaviors\0_Master.hkx`,
with no conditions and no parent:

| Idle | Form ID | Event |
| --- | --- | --- |
| `IdleDrunkStart` | `0CEFD0` | `DrunkStart` |
| `IdleDrunkStop` | `0CEFD1` | `DrunkStop` |

`0_master.hkx` passes the event to `mt_behavior.hkx`. There the state machine
`DefaultOrDrunkBehavior` goes from `NonDrunkState` to `MT_Drunk` on `DrunkStart`, and back on
`DrunkStop`. Inside `MT_Drunk`, `DrunkStanding` plays `IdleDrunk.hkx` and its two turn clips, and
`moveStart` leads to `DrunkLocomotion`, which plays `IdleDrunk_Walk.hkx`. The machine's sync
variable is `iDrunkVariable`.

`MT_Drunk` runs the `BSiStateTaggingGenerator` `MT_Drunk_iStateGen`. While it runs, the graph
tags the value 15, which is the value of `iState_NPCDrunk` in `0_master.hkx`. The graph files
hold many such generators, for example `Sprint_iStateGen` and `BleedOut_iStateGen`.

## How the game picks `iState`

A clean-room read of `SkyrimSE.exe`, 2026-11-07, found the rule for every actor, the player
included: each running tagging generator pushes its value with its priority, and the highest
priority wins. With no tag, `iState` keeps the graph's starting value. The game never writes
`iState` itself, not during a shot either. The graph's speed sampler reads `iState` as its table
([speed data](../formats/speed-data.md)), and the movement type whose name matches the `iState_*`
constant sets the actor's speeds. The tags, read from the install's behaviour files:

| Tag | Value | Priority |
| --- | --- | --- |
| `MT_Drunk_iStateGen` | 15 (`NPCDrunk`) | 1 |
| `1HM_iStateGen` | 6 (`NPC1HM`) | 2 |
| `2HM_iStateGen`, `2HW_iStateGen` | 7 (`NPC2HM`) | 3 |
| `Bow_iStateGen`, `CrossBow_iStateGen` | 8 (`NPCBow`) | 4 |
| `Magic_iStateGen`, `MagicReady_iStateGen` | 9 (`NPCMagic`) | 5 |
| `Sprint_iStateGen` | 1 (`NPCSprinting`) | 7 |
| A normal attack | 12 (`NPCAttacking`) | 8 |
| A two-handed attack | 13 (`NPCAttacking2H`) | 9 |
| An NPC power attack | 14 (`NPCPowerAttacking`) | 10 |
| `MagicCasting_iStateGen` | 10 (`NPCMagicCasting`) | 11 |
| `Sneak_iStateGen`, `MT_Sneak_iStateGen` | 2 (`NPCSneaking`) | 12 |
| A bow or crossbow attack or reload | 3 (`NPCBowDrawn`) | 13 |
| A quick shot | 16 (`NPCBowDrawnQuickShot`) | 14 |
| `BlockDefault_iStateGen`, `MagicBlock_iStateGen` | 4 (`NPCBlocking`) | 15 |
| A shield charge | 17 (`NPCBlockingShieldCharge`) | 16 |
| `BleedOut_iStateGen` | 5 (`NPCBleedout`) | 17 |
| `sneakBowQuickShot_iStateGen` | 2 (`NPCSneaking`) | 22 |

The player's power attacks tag 12, not 14. The horse graph starts at 60 and tags 61 (`HorseSprint`),
62 (`HorseFall`), and 63 (`HorseSwim`). No tag sets 11 (`NPCHorse`); what sets it is not known.
After `DrunkStop` the actor stays drunk until the blend out of `MT_Drunk` ends, because the tagging
generator runs as long as the old state is blended in. In the vanilla data nothing plays the two
idles. No `PACK`, `SCEN`, `QUST`, or `NPC_` record names them, and no script in `Skyrim - Misc.bsa`
sends `DrunkStart`. Tavern drunks such as the ones of `FavorJobsDrunksFaction` walk normally in the
game as well. A mod reaches the state with `PlayIdle(IdleDrunkStart)`
(<https://ck.uesp.net/wiki/PlayIdle_-_Actor>) or `Debug.SendAnimationEvent(akActor, "DrunkStart")`
(<https://ck.uesp.net/wiki/SendAnimationEvent_-_Debug>). The animation variable list names
`iState_NPCDrunk` "Sets actor in a drunk state"
(<https://ck.uesp.net/wiki/List_of_Animation_Variables>).

Whether the game keeps the drunk state in a save, or after the actor's graph reloads, is not known.

## How `iCombatStance` is encoded

Only the horse graphs read `iCombatStance`. It picks the start state of `StandingIdleBehavior`:
0 starts `NonCombat`, 1 starts `Combat`. The transitions between them fire on `combatStanceStart`
and `combatStanceStop`.

## Outputs the graph publishes

The graph writes these through `BSIsActiveModifier`, a state machine's `isActive` or
`currentStateId`, a sync variable ([behavior state machines](behavior-state-machines.md)),
or an expression assignment. Examples: `bAnimationDriven`, `bAllowRotation`, `bEquipOK`,
`IsRecoiling`, `bIsSynced`, `iSyncIdleLocomotion`.

## Variables left unwritten

Many names on the Creation Kit list are tuning values. The graph file gives them a non-zero
start value, such as `fMinSpeed`, `TurnMin`, `RotMax`, `SpeedAcc`, `PitchAcc`, `PitchThresh`,
`iCharacterSelector`, and `iSyncTurnDirection`. No script reads them.

The game leaves two names from the list at the graph's value. Observed 2026-11-04:

- `weapChangeStartFraction` reads 0 on the player at rest, and stays 0 on a bandit while it
  draws its weapon.
- `IsInCastStateDamped` stays 0 on a mage bandit through a whole cast, while `IsCastingLeft`
  is 1 and `iState` is `iState_NPCMagicCasting`. `IsInCastState` stays 0 too.

Perk flags such as `bPerkQuickShot` come from the perk entry point Set Boolean Graph Variable
([perk states](#perk-states)).
