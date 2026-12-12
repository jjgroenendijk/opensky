---
type: Subsystem
title: Melee combat
description: Draw and sheath, attack and block, the hit volume, damage and the block formula,
  stagger, and impact sound, all driven by the behavior graph's own events.
tags: [engine, combat, melee, behavior-graph, weapons, damage, gmst]
---

# Melee combat

This page covers one swing, from the key press to the health that comes off. The graph is on the
[behavior runtime](behavior-runtime.md) page, and the names it uses on the
[combat graph names](combat-graph-names.md) page. The sweep comes from
[dynamic body contacts](dynamic-narrowphase.md). Health is on the
[actor values](actor-values.md) page.

## The graph decides

The engine raises `attackStart`, a power attack, or a bash event
([melee damage](melee-damage.md)). It does not decide that an attack began. The behavior graph
decides whether an attack state was entered, how long the windup lasts, and which frame connects.
It says so by firing events back. So every melee state is read from the graph, not timed beside
it.

The footstep sounds follow the same rule for the same reason. A phase from a separate clock drifts
away from the animation the player sees, and a hit on that clock lands when the swing is not
there. Also, there is no engine swing timer to cancel: a stagger that takes away the attack state
takes the phase with it.

One frame of melee, in order:

1. Input edges become raised events.
2. The fixed steps advance the graph.
3. The fired events move the melee state. On the contact frame, the sweep runs and damage applies.

## Graph events reach several listeners

The queue of fired graph events keeps one cursor per listener: footsteps and melee. Each listener
sees every name once, in order, however many frames apart it reads. A queue that is emptied by
reading cannot have two listeners: the first would take everything.

Cursors are positions in a sequence that only grows, not indexes into storage. So dropping old
names from the front cannot move anyone's place. A name is dropped once every listener has read
past it. The limit, 64, counts unread names, so a listener that stops reading loses only its own
tail. With no listener, names are dropped at once. So both cursors are created up front: a cursor
created on first read would find the queue already empty.

## Draw and sheath

| State | The weapon is on |
| --- | --- |
| Sheathed | The sheath node |
| Drawing | The sheath node |
| Drawn | The hand node (`Weapon`) |
| Sheathing | The hand node |

The weapon moves on the clip mark, not on the request. `weaponDraw` starts drawing, and the weapon
stays where it is. `BeginWeaponDraw` arrives when the hand reaches it, and that frame moves the
model. Sheathing is the mirror. The node names are on the
[actor resolution](actor-resolution.md) page.

Not every equip clip has that mark. `1HM_Equip.hkx`, `Bow_Equip.hkx`, and `CrossBow_Equip.hkx`
have it at time 0.0. `Dag_Equip.hkx`, `Axe_Equip.hkx`, `Mac_Equip.hkx`, `2HC_Equip.hkx`, and
`2HW_Equip.hkx` have none, and only mark `weaponDraw` in the middle of the clip, which is easy to
confuse with the engine's own `weaponDraw`. So the graph's `WeapEquip_Out`, the transition
`0_master.hkx` takes into `Weap_Readied_State`, is a second way in, and `Unequip_Out` its mirror.
A readied spell's clip ends on `Magic_Equip_Out` instead. Its sheathe ends on
`Magic_Unequip_Out`: `Unequip` takes the spell hand straight back to `MT_Behavior_State`, with no
`BeginWeaponSheathe` or `Unequip_Out`.
The clip mark is earlier and wins when a clip has it. The transition keeps a dagger from being
stuck mid-draw. Whichever comes first moves the weapon, once.

A mark at the clip's very first frame is why the first update of a clip checks a closed interval
([behavior runtime](behavior-runtime.md)). Under the half-open rule of later updates,
`BeginWeaponDraw` at 0.0 could never fire.

## Attack phase

```text
idle -> windup (attackStart) -> swinging (preHitFrame) -> contact (HitFrame)
     -> recovery -> idle (attackStop)
```

Only the contact phase can hit. `preHitFrame` says a hit is near, so a listener has a frame to
prepare. The sweep still runs on the contact frame. Recovery starts at the end of the frame, so a
swing that fires `HitFrame` and nothing else does not stay in the hit phase forever.

A sheath or a `staggerStart` drops the phase to idle. No swing starts with a sheathed weapon or
during a stagger.

## Combos

An attack clip marks a combo window with `AttackWinStart` and `AttackWinEnd`. A left-hand clip,
such as the left punch of the unarmed combo, uses `AttackWinStartLeft` and `AttackWinEndLeft`. In
`1hm_behavior.hkx`, an `attackStart` raised inside that window takes the transition into the next
swing of the combo. The graph owns the window and the next clip, so OpenSky adds no timer.

The engine follows the same two marks:

1. A press during a swing resolves as usual: a tap, or a hold into a power attack.
2. The resolved strike waits until the window opens, then its start event is raised. A press
   inside the window raises at once.
3. The graph fires the start event back. That begins a new swing, with a new swing number, so
   the next swing can hit the same target again.
4. A swing that ends before its window opens drops the waiting strike. The player returns to
   idle.

After the contact frame, an open window reads as `GetAttackState` 4 (next attack). Before
contact, the swing's own phase wins, so a window that opens early cannot hide the hit. `state
player` shows `melee`: the `attackPhase`, the `attackState` code, and `chainWindowOpen`.

## Reach and the hit volume

Reach is the documented combat distance formula:

```text
reach = fCombatDistance * actorScale * WEAP.reach
```

UESP "Skyrim Mod:Mod File Format/WEAP" states it for `DNAM` offset `0x08`: "For melee weapons,
this is a multiplier used in the reach formula: `fCombatDistance * NPCScale * WeaponReach`".
xEdit names the same `DNAM` member at the same offset. `fCombatDistance` is 141.000 on the local
install.

That formula covers a melee weapon. The other cases, each times the actor's scale:

| Case | Reach |
| --- | --- |
| No weapon, or the built-in fists | The race's unarmed reach, without `fCombatDistance` |
| A shield bash | `fCombatBashReach` (141 in `Skyrim.esm`) |
| A bow, staff, or crossbow | 128 |

For the player in a kill camera, the reach is also multiplied by `fVATSMeleeReachMult`. For
example, `NordRace` at scale 1 reaches 96 units unarmed, and a sword with reach 1 reaches 141.

The swing volume is a swept capsule. A swing is a blade segment moving along an arc, and a swept
capsule is a safe outer shape for it. The arc is not rebuilt from the animation pose. A hit from
one sampled frame of a 30 Hz clip lands wherever that frame was, and the contact frame is one mark,
not a window. The volume uses the attacker's facing at the contact frame, which is where the
player aimed.

The game tests each attack against a cone from its [attack data](attack-data.md#the-hit-cone):
a half-angle of the `ATKD` strike angle (default 35 degrees), turned by the attack angle. OpenSky
sweeps a capsule instead. Two of its numbers are OpenSky's choices:

- Half height: 0.25 x capsule height, centered on the chest. It reaches a target on the same
  floor, but not one standing on a table.
- Radius: 0.75 x capsule radius. It stands in for the width of the arc, not for the blade.

The test against a target is capsule against capsule: the shortest distance between two segments
against the sum of the radii, which is exact. The sweep is sampled at 24 steps with no bisection. A
tunneling guard needs the exact moment of contact, but a swing only needs whether it hit and
roughly where.

## Targets

1. Only actors. The caller gives the target list, so a barrel is never in it.
2. Never the attacker. Matched by `ReferenceKey`, not distance. The swing starts inside the
   attacker's own capsule, so otherwise it would always be the nearest.
3. At most one hit per swing per target. This is held by swing number, not time. A graph can fire
   two contact marks in one attack (the census shows `2_HitFrame` beside `HitFrame`), and it still
   lands once. The next swing can hit the same target again.

A swing hits the nearest target only. The CK wiki "Perk Entry Point" page says the game's default
swing is "akin to firing a single invisible bullet". The `Set Sweep Attack` perk entry point (the
Sweep perk) makes a swing hit every target it reaches, nearest first, then the lower reference.

## Damage

Unblocked damage starts from the `WEAP` `DATA` base damage, scaled by skill and by the attack's
`ATKD` damage multiplier. The whole formula, with blocking and the bonus terms, is on the
[melee damage](melee-damage.md) page.

## Stagger

A hit that staggers writes `staggerMagnitude` on the target's graph, then raises `staggerStart`.
Writing first means the stagger reads this hit's magnitude, not the last one's.

Which hit staggers, with what magnitude and direction, follows the game's rule in
[hit reactions](hit-reactions.md). A bash gives its target a large recoil
(`recoilLargeStart`) and never staggers. A blocked hit raises `blockHitStart` on the target and
`recoilStart` on the attacker. `staggerDirection` is written with the magnitude.

The Disarm perk spells only fire on a second roll: `iPerkAttackDisarmChance` (50) for an attack,
`iPerkBlockDisarmChance` (50) for a bash. UESP "Skyrim:Block" gives the 50% chance for Disarming
Bash (<https://en.uesp.net/wiki/Skyrim:Block>). A disarmed player sees `sPlayerDisarmedMessage`.

A stagger on an NPC writes `staggerMagnitude` and raises `staggerStart` on that NPC's behaviour
graph ([actor graphs](actor-graphs.md)). An NPC that runs no graph, or whose graph lacks the
event, answers false, and the trace records the hit as not staggered.

## Impact sound

This is the footstep chain with one link changed:

```text
footstep: graph event -> FSTP tag  -> IPDS -> IPCT for the material -> SNDR
melee:    HitFrame    -> WEAP INAM -> IPDS -> IPCT for the material -> SNDR
```

From `IPDS` on, the two are the same code ([footstep](../formats/footstep.md)). `WEAP` `INAM` is
"Normal weapon swing impact set. Points to a IPDS" (UESP). `BIDS` is the block and bash set, read
only by a bash ([item records](../formats/item-records.md)).

In the game the impact is a pair of an impact set and a material:

| Hit | Impact set | Material |
| --- | --- | --- |
| Normal | The weapon's `INAM`; with no weapon or the default unarmed weapon `0x1F4`, the attacker's race `NAM5` | The struck actor's race `NAM4` |
| Blocked by a shield | The weapon's `INAM`, even the unarmed one; with no weapon, the attacker's `NAM5` | The shield's `ARMO` `BAMT`, else `NAM4` |
| Blocked by a weapon | As above | The blocking weapon's `WEAP` `BAMT` |
| Bash | The attacker's shield `ARMO` `BIDS`, else its weapon `WEAP` `BIDS` | `NAM4`, or the target weapon's `BAMT` for a bash on a held weapon |

Worn armour, body part data, and ragdoll materials play no part. With no entry for the material
in the set, the hit has no impact. When the player is the attacker of a normal hit, an impact with
a second sound (`NAM1`) plays that one in place of its main sound. A bash falls back from the
shield's `BIDS` to the weapon's `BIDS`, then to the equipped weapon's. A hit blocked by a weapon
with no `BAMT` has no impact.
The blood spray is the impact's model and the blood decal its texture set; race flag `0x2000`
drops the spray and `0x4000` the decal ([race data](../formats/race-data.md)).
OpenSky follows the normal and blocked rows, with the struck race's `NAM4` as the material for
both: it reads no `BAMT`, and a bash uses its own set. With no material, the hit uses the `IPDS`
default entry, the most frequent `IPCT` in the table. Every link is optional. A missing
link ends the chain with a silent hit, not an error. The `IPCT` also shows its impact model
and leaves its decal ([impacts and decals](../rendering/decals.md)).

## Input

| Key | Action | Kind |
| --- | --- | --- |
| `R` | Draw or sheath | One press, one binding for both |
| Left mouse | Attack | One press (the first click still captures the cursor) |
| Right mouse | Block, or the left attack with a weapon in the left hand | Held, raised on press and release |

These take the same input path as sneak, sprint, and jump. The fixed movement step never reads
them: attacking does not move the capsule. The graph does that, if its attack clips carry movement.

The game's two-button rules, with left, dual, and power attacks, are in
[attack input](attack-input.md).

Losing cursor capture drops the guard, because a block held through a lost mouse-up would stay up
forever. The drawn state stays, like sneak, because the player set it on purpose.

## The left hand

A one-handed weapon equipped into the left hand ([inventory state](inventory-state.md#the-left-hand))
takes the block button. The player cannot block then; UESP
([Block](https://en.uesp.net/wiki/Skyrim:Block)) says the same. The left button follows the
[attack input](attack-input.md) rules:

- A tap raises `attackStartLeftHand`. A hold past 0.3 seconds raises the left power attack for the
  move direction: `attackPowerStartInPlaceLeftHand`, `attackPowerStartForwardLeftHand`,
  `attackPowerStartBackLeftHand`, `attackPowerStartLeftLeftHand`, or
  `attackPowerStartRightLeftHand`. These are the `animationEvent` of the install's left-hand
  attack idles.
- When both hands hold a sword, dagger, war axe, or mace, a press of the other button within 0.05
  seconds of the first makes one dual press. A tap raises `attackStartDualWield`. A hold of both
  buttons raises `attackPowerStartDualWield`.
- A left strike uses the left weapon's damage, reach, weight, and enchantment. A dual strike lands
  both weapons on its contact frame, one blow each, right first.
- A left power attack pays the left weapon's stamina. A dual power attack pays both weapons'. The
  game applies the power attack stamina entry point with the right-hand weapon
  ([attack data](attack-data.md#stamina)).

An NPC with a sword, dagger, war axe, or mace in each hand and a combat style rolls its attack
chance for each hand ([combat blocking](combat-blocking.md#loops-that-run-together)). The
right hand rolls first, then the left, and the first to pass attacks. A right-hand pick of a
dual-wield attack swings both weapons. Such an NPC without a combat style swings right, then left,
then with both, in turn. Its hands follow the same left-hand rule as the player's. A left swing
plays the left punch clip, `h2h_attackleft.hkx`, the way a right swing plays the right punch clip.
Each swing's kill move uses the action for its hand.
