---
type: Game Behaviour
title: Combat graph names and hand types
description: The behavior graph events and variables melee and archery raise and read, and the iRightHandType and iLeftHandType encoding read from the vanilla graphs.
tags: [engine, combat, behavior-graph, hkx, weapons]
---

# Combat graph names and hand types

[Melee combat](melee.md) talks to the player's
[behavior graph](../animation/behavior-runtime.md) by name. `0_master.hkx`
declares 230 variables and 1,217 events, and a name that only sounds right resolves to nothing.
Each name is spelled exactly as the third-person
`meshes\actors\character\behaviors\0_master.hkx` spells it, including vanilla's mixed
capitalization: `attackStart` and `HitFrame` are in the same file.

## Events and variables

Havok events have no direction. The same name can be raised into a graph and fired back out. The
split below says which way the game uses each name. It is not a property of the data.

| Raised into the graph | Meaning |
| --- | --- |
| `weaponDraw`, `weaponSheathe` | Draw and sheath requests. In the game the graph fires `weaponDraw`, from the equip clip of a humanoid or from a [rule](../animation/actor-state-graph.md#how-icombatstance-is-encoded) of an animal; the request itself is an idle |
| `WeapEquip`, `Magic_Equip`, `Unequip` | The equip events the graph moves on |
| `attackStart`, `attackRelease`, `attackStop` | Swing start, release of a held power attack, swing end |
| `attackPowerStartInPlace` and the `Forward`, `Backward`, `Left`, `Right` variants | A power attack, by movement direction |
| `bashStart`, `bashPowerStart` | A bash and a power bash with the guard up |
| `blockStart`, `blockStop` | Guard up and down |
| `staggerStart`, `staggerStop` | The stagger a hit causes, on the target's graph. A graph with no active state that takes it refuses it, and the actor is then not marked as staggered ([hits on a flying dragon](../world/dragon-hits.md)) |

| Fired back by the graph | Meaning |
| --- | --- |
| `weaponDraw` | The draw is finished: the weapon goes to the hand |
| `BeginWeaponDraw`, `BeginWeaponSheathe` | Marks of some equip clips and of the sheathe clips |
| `WeapEquip_Out`, `Magic_Equip_Out`, `Unequip_Out`, `Magic_Unequip_Out` | The graph's own end-of-equip transitions |
| `weaponSwing` | The audible start of the swing, before contact |
| `preHitFrame` | The frame before contact |
| `HitFrame` | The contact frame, which runs the sweep |
| `AttackWinStart`, `AttackWinEnd`, and the `Left` pair | The combo window: an `attackStart` inside it chains the next swing |
| `bashStop` | A bash ended |
| `blockHitStart` | A block absorbed a hit |

Variables written: `IsAttacking`, `IsBlocking`, `IsStaggering`, `staggerMagnitude`,
`weaponSpeedMult`, `iRightHandType`, `iLeftHandType`, and on an NPC the drawn hands
([drawn hands](../animation/actor-state-graph.md#drawn-hands)).

`weaponDraw` is odd. The graph declares it, but no transition in any file under
`meshes\actors\character\behaviors\` names it. In the game the draw request plays the idle of the
Action Draw default object
([the draw idle](../animation/actor-state-graph.md#the-draw-idle)). The graph
fires `weaponDraw` back during the equip clip, and at the clip's attach moment the game moves the
weapon to the hand and writes the drawn hands. `Magic_Equip` replaces `WeapEquip` when the right
hand holds a readied spell or a staff. `Unequip` covers both on the way back.

`Magic_Behavior_State` has no transition on `WeapEquip`; only `Unequip` leaves it (read by raising
events on `0_master.hkx`). Every weapon, the bow included, readies inside
`1HM_Behavior` from `1hm_behavior.hkx`. Its readied machine picks the stance, such as
`Bow_Ready_State` or `1HM_H2H_Readied`, from `iLeftHandType` only as it enters.
"Ends" means `Unequip_Out` or `Magic_Unequip_Out`, not `BeginWeaponSheathe`: a
`WeapEquip` raised while the graph is still in `Weap_Unequip_State` cancels the sheathe and goes
straight back to `Weap_Readied_State`. In the game both type variables change at the equipment
change itself, and the drawn-hand variables are the ones that keep the old numbers
([drawn hands](../animation/actor-state-graph.md#drawn-hands)).
`Magic_Unequip_State`
picks its clip from them; with the new sword's number it never reaches `Magic_Unequip_Out`.

The graph picks the equip clip from
`iRightHandType` when it acts on `WeapEquip`.

## Hand types

`iRightHandType` and `iLeftHandType` are `int32` values that select the animation set. The equip
selectors in `weapequip.hkx` index their child list by them, and most combat transitions in
`1hm_behavior.hkx` test them. If they are not written, both hands read 0 (empty), and the graph
plays hand-to-hand for a drawn sword.

The census gave the names and type, but not the numbers. They were read from the install:

| Value | Holding | Read from |
| --- | --- | --- |
| 0 | Nothing (hand-to-hand) | `Weap_Equip_MSG` child 0, `MT_H2H_State` |
| 1 | One-handed sword | `1HM_Equip.hkx`, `MT_1HM_State` |
| 2 | Dagger | `Dag_Equip.hkx`, `MT_Dagger_State` |
| 3 | War axe | `Axe_Equip.hkx`, `MT_Axe_State` |
| 4 | Mace | `Mac_Equip.hkx`, `MT_Mace_State` |
| 5 | Greatsword | `2HC_Equip.hkx`, `MT_2HM_State` |
| 6 | Battleaxe or warhammer | `2HW_Equip.hkx`, `MT_2HW_State` |
| 7 | Bow | `Bow_Equip.hkx`, `MT_BowState` |
| 8 | Staff | `Stf_Equip.hkx`, `MT_Staff_State` |
| 9 | Readied spell | `MagicForceEquipBlend`, `MT_Magic_State` |
| 10 | Shield | `MRh_and_Shield_ForceEquipBlend`, `MT_Shield_State` |
| 11 | Torch | `MRh_Equip_TorchBlend`, `MT_Torch_State` |
| 12 | Crossbow | `DLC01\CrossBow_Equip.hkx`, `MT_CrossBowState` |

Three separate readings agree:

- `weapequip.hkx` binds `hkbManualSelectorGenerator::m_selectedGeneratorIndex` to the variable, so
  the selector's child list is the encoding, in order.
- `0_master.hkx` uses the same thirteen values as the state IDs of its `MT_LeftHandOverride`
  machine.
- The transition conditions agree where they overlap. `1hm_behavior.hkx` takes `bowAttackStart`
  only on `iRightHandType == 7`, bashes with a bow or crossbow on
  `(iRightHandType == 7) || (iRightHandType == 12)`, and dual-wields only when both hands are in
  `1...4`. `magicbehavior.hkx` shouts on `(iRightHandType == 8) || (iRightHandType == 9)`.

This is not the `WEAP` `DNAM` animation type, although it looks like it. The two agree from 0 to 8,
then differ: `DNAM` uses 9 for crossbow, while the graph uses 9 for a spell and 12 for a crossbow.
The graph also has three values (spell, shield, torch) that no `WEAP` record can hold.

## The left hand

The left hand comes from the equipped set:

- A two-handed weapon, a bow, or a crossbow fills both hands and reports its type on each: 5 or
  6, 7, or 12. The game puts the weapon in both hand slots. The idle `BowAttack` tests the left
  hand for 7, and `MT_LeftHandOverride` picks the bow or two-handed stance from the left value.
- A second equipped `WEAP` is the off-hand weapon.
- In the game any `ARMO` in the hand reads 10, any `LIGH` reads 11, and a spell or other magic
  item reads 9. A weapon in the hand wins over both.
