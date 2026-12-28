---
type: Game Behaviour
title: Attack data
description: "How the game uses ATKD and ATKE attack data: which list an actor uses, the values, the hit cone, the AI pick, stamina, stagger, knockdown, bash, and the attack events."
tags: [engine, combat, melee, actors, gmst]
---

# Attack data

Each `ATKD` + `ATKE` pair on a `RACE` or an `NPC_` is one attack. `ATKE` is the animation event
that starts it, and `ATKD` holds 44 bytes of values. The event name is the key of the attack
list.

## Which list an actor uses

```mermaid
flowchart TD
    A["NPC_ record"] --> B{"Own ATKD or ATKR?"}
    B -- yes --> C["Own list, merged with the ATKR race's list"]
    B -- no --> D["No own list"]
    C --> E{"Template flag 0x800, Attack Data?"}
    D --> E
    E -- "yes, and the template's list is not just its race's" --> F["Template's list"]
    E -- otherwise --> G{"Has a list?"}
    F --> G
    G -- yes --> H["Use it"]
    G -- no --> I["Use the race's list"]
```

- The `ATKR` merge: an own attack whose event the attack race lacks is removed. When the two
  lists still differ in length, each attack-race entry the own list lacks is added. An added
  entry is shared with the attack race, not copied. When both have an event, the own entry wins.
  An NPC with only `ATKR` gets the whole attack-race list.
- The race fallback checks whether a list exists, not whether it is empty. An NPC whose own list
  is empty keeps the empty list.
- With the Traits template flag (0x1), the race comes from the template. An NPC that used its
  old race's list moves to the new race's list.
- A race change at run time moves a list that came from the old race to the new race's list. A
  new race with `DATA` flag 0x4000000 or 0x8000000 skips this step.
- At run time the game reads the list of the reference's base `NPC_`.

## Values

| Value | Default | What it changes |
| --- | --- | --- |
| Damage multiplier | 1 | The weapon damage after the skill, the unarmed damage, or the bash damage ([melee damage](melee-damage.md#the-weapon-term)) |
| Attack chance | 1 | The attack's weight in the AI's random pick |
| Spell | none | Cast on the target with the hit |
| Flags | 0 | See below |
| Attack angle | 0 | Degrees added to the attacker's heading before the hit cone test |
| Strike angle | `fCombatHitConeAngle` (35) | Half-angle of the hit cone, in degrees |
| Stagger | 0 | A factor of the stagger the hit gives |
| Attack type | none | A keyword; `IsAttackType` is 1 when the subject, an actor, has a current attack whose type is that keyword, and 0 for any other subject, no attack, or another keyword. It checks only the current attack. It is the eighth field of `ATKD`, at byte 0x1C; the game reads no `ATKT` subrecord |
| Knockdown | 0 | Above 0, the hit pushes the target away with this force |
| Recovery time | 0 | Seconds before the AI picks this attack again |
| Stamina multiplier | 1 | The stamina cost of the attack |

The playable races agree on the damage multipliers of a one-handed sword:

| Event | Damage multiplier |
| --- | --- |
| `attackStart` | 1 |
| The five `attackPowerStart` directions | 2 |
| `attackPowerStartDualWield` | 1.5 |
| `bashStart` | 0.5 |
| `bashPowerStart` | 1.5 |

Flags:

| Bit | Effect |
| --- | --- |
| `0x1` | Ignore weapon. No reader is known |
| `0x2` | Bash: pays the bash stamina cost. The general attack pick leaves it out |
| `0x4` | Power attack: pays the power attack cost, marks the hit as a power attack, applies the power attack damage entry point, and is the only kind picked in power-only mode |
| `0x8` | Left hand: the general attack pick leaves it out. At the hit frame it picks the hitting hand when the hand the hit event names holds no weapon, and it sets the hand of the object cast |
| `0x10` | Rotating: the hit test does not add the attack angle |
| `0x80000000` | Override data. No reader is known |

## The hit cone

A target is inside an attack's cone when
`|heading + attackAngle - directionToTarget| <= strikeAngle * mult`, with the difference wrapped
to plus or minus 180 degrees.

| Use | `mult` |
| --- | --- |
| The hit test | 1 |
| The AI's attack pick | `fCombatAttackStrikeAngleMult` (0.67) |
| An attack while moving | `fCombatAttackMovingStrikeAngleMult` (1.5) |
| A defender deciding to block | `fCombatBlockAttackStrikeAngleMult` (1.25) |
| A dead target | The use's value times `fCombatDeadActorHitConeMult` (2) |

Example: a 35 degree strike angle hits a living target up to 35 degrees off the heading. The AI
starts that attack only within `35 * 0.67`, about 23 degrees.

The cone uses the heading only. It has no test for pitch or height. The target's size does not
widen the angle; it counts only in the reach.

At the hit frame the attack first pays its stamina, then finds what it hits:

- An NPC can hit only its current combat target. The target must be in the cone, with
  `mult` 1, and within reach. An attack without attack data uses a 35 degree strike angle.
- Reach is the weapon's reach times the actor's scale, or `fCombatBashReach` (141) during a bash.
  The distance runs from centre to centre, less both actors' radii. It is measured in 3D. It is
  measured flat only when the two overlap in height and one of these is true: both actors swim,
  or it is a fighter's test against its own combat target and their feet differ in height by 48
  units or more.
- With a melee weapon the reach is the weapon's reach times `fCombatDistance` times the scale.
  With no weapon it is the race's unarmed reach. A bow or staff uses 128, a value built into the
  program. For an attacker on a mount, the pick of a target uses a reach of 135 units, also
  built in.
- An attacker with no combat target, normally the player, hits the loaded actor in reach and
  cone with the smallest angle off its heading. Only the player can hit a dead actor this way.
  The player also needs a clear line to that actor. The player's own mount is left out.
- When nobody is found, a physics cast runs along the swing. An NPC can hit an actor this way
  only when that actor is its combat target.
- With `Set Sweep Attack` at any value but 0, the swing also hits every other loaded actor in
  reach and within twice the cone. A dead one gets twice that cone again. These are hit first, in
  the game's list order. The main target is hit last. An NPC in combat hurts only its
  [combat targets](melee.md#targets) this way.
- An ethereal target is never hit.
- When the attack finds no actor, a physics cast runs along the swing: 150 units for a
  one-handed weapon, 112 for a two-handed sword or axe, and 64 bare-handed. It can strike
  objects. An actor the cast finds counts for an NPC only when it is that NPC's combat target.
- An attack hits one actor. With the Set Sweep Attack perk entry point, it also hits every other
  loaded actor within reach and within twice the cone.

The hit frame also sets the time of the actor's last attack, which the
[attack chance](../formats/combat-style.md#attack-and-bash-chances) reads.

## The AI's pick

```mermaid
flowchart TD
    A["Attack step"] --> B{"Last attack ended under 1.5 s ago and still animating?"}
    B -- yes --> Z["No attack"]
    B -- no --> C{"Distance now below reach + travel + radii + 512?"}
    C -- no --> Z
    C -- yes --> D["Candidates with weights"]
    D --> E{"Any left?"}
    E -- no --> Z
    E -- yes --> F["Weighted random pick"]
    F --> G{"Second roll 0 to 1 at or below the weight?"}
    G -- no --> R["Remove it"]
    G -- yes --> H{"Target in the cone at strike angle * 0.67?"}
    H -- no --> R
    H -- yes --> S["Start it, note the time"]
    R --> E
```

The 512 units are `fCombatAttackCheckTargetRangeDistance`. The gate compares the distance
between the actors now, not a distance predicted ahead.

The 1.5 s is `fCombatAttackAnimationDrivenDelayTime`. The gate compares the squared distance with
(reach + travel + radii + 512) squared.

The time a previous attack ended is noted when its attack state went back to none or reached the
combo window.

The attack travel is how far the actor's attack clips carry it up to their hits:

1. Each race and sex has attack sets in `meshes\animationsetdatasinglefile.txt`, chosen by the
   animation types of the two hands (`iLeftHandType`, `iRightHandType`). Each attack entry there
   has an event name, a 0 or 1 flag, a clip count, and the clip names.
2. For each attack in the actor's attack data, the entry with the same event name gives its
   travel. Only the entry's first clip counts.
3. That travel is the straight 3D length (x, y, and z) of the clip's root offset at its
   `HitFrame` annotation, times the actor's scale. The offset comes from the project's root motion
   ([animation data](../formats/animation-data.md)), mixed linearly between keys. It is not the
   offset at the clip's end.
4. A nonzero flag sets that attack's travel to -1. In vanilla, 124 entries have the flag, mostly
   normal and sprint attacks, and 613 do not, many of them power attacks.
5. No matching entry, no clip, or no `HitFrame` gives that attack 0.
6. The actor's travel is the largest of its attacks' travels, starting from 0, so it is never
   below 0.

The game works the travel out again when the pair of hand animation types changes.

The radii are the attacker's radius plus the target's. An actor's radius is the forward (Y) half
size of its bounding box times its scale; a box with no size gives 16. Anything else uses its
bound times its scale. A typical human gives about 14, so the pair adds about 28. The sum is set at
each equipment choice, once at the start of a fight and then every second, and is 0 before the
first choice.

Example: a human with a reach of 141, a hit frame 40 units into its longest clip, and a human
target starts an attack from below 141 + 40 + 28 + 512 = 721 units.

The strike time of each attack is divided by the swinging hand's weapon speed. The reach check
uses it to predict where both actors stand at the strike. The bash pick uses `fCombatBashReach`
(141) as its reach. A started attack's event goes to the behaviour graph; when the graph refuses
it, the attack is removed and the pick draws again.

An attack is a candidate only when all of these hold:

- the actor's current behaviour graph has timing data for its `ATKE` event;
- its recovery time has passed since it last started;
- the attacker's Stamina is above 0, or the attack costs no stamina.

Its weight starts at the attack chance. Against a staggered target it is multiplied by the
attacker's [combat style](../formats/combat-style.md) `CSME` power attack staggered value for a
power attack, else by attack staggered. Otherwise, a power attack against a blocking target,
with the attacker inside the target's hit cone (`fCombatHitConeAngle`, 35 degrees), is multiplied
by power attack blocking. A weight of 0 or less drops out.

The second roll makes a weight below 1 a plain chance as well. Example: two attacks, weights 1
and 0.5. The second is drawn a third of the time, then passes its own roll half of those times.

The general attack pick leaves out bash (`0x2`) and left-hand (`0x8`) attacks, and can be held to
power attacks only. With no target, every weight there is 10. A weapon in the left hand runs its
own attack loop, whose pick takes only left-hand attacks that are not bashes. The bash pick takes
only bash attacks that are not left-hand ones
([combat blocking](blocking.md#bash)).

## Stamina

| Attack | Cost |
| --- | --- |
| Normal | 0 |
| Bash | `fStaminaBashBase` (35) times the stamina multiplier |
| Power bash | `fStaminaPowerBashBase` (55) times the stamina multiplier |
| Power attack | `(weight * fStaminaAttackWeaponMult + fStaminaAttackWeaponBase) * fPowerAttackStaminaPenalty`, then the power attack stamina entry point, then times the stamina multiplier |

`weight` is the weight of the right-hand weapon, also for a left-hand strike, or 1 with no weapon. The
entry point uses the right-hand weapon too. Every cost is paid at the hit frame, not when the swing
starts, whether the swing hits or misses. An attack with several hit frames pays at each one. It
starts only with Stamina above 0; its later frames have no such test.

Example: a power attack with a 10-weight sword costs `(10 * 1 + 20) * 2 = 60` before perks. A dual
power attack has a stamina multiplier of 0.5 and three hit frames, so it costs 30 at each and 90 in
all. A three-hit unarmed combo costs 42 at each and 126 in all.

Stamina stops at 0. The payment starts the usual [pause](../progression/actor-value-store.md#regeneration)
of `fDamagedStaminaRegenDelay`. When it leaves Stamina at 0, a second delay is worked out:

```text
delay = min((cost - Stamina before the payment) / Stamina regained per second, 5)
```

The longer of the two counts. When the cost is exactly the Stamina that was left, the delay is 0 and
the pause ends at once. The 5 seconds are a program default. The regained Stamina counts the
maximum, the rate, the rate multiplier, and the lower rate in combat. It is the same for the player
and an NPC.

Example: a maximum of 100 at 5 % a second in combat gives 1.75 a second. A cost of 60 with 55 left
waits `5 / 1.75 = 2.86` seconds. With 45 left it would be 8.57, so it waits 5.

## Stagger

This formula is for a bash. Other hits use the formula on
[hit reactions](hit-reactions.md#a-normal-hit).

```text
stagger = (attacker AV 9 * fStaggerAttackMult + fStaggerAttackBase)
          / (target Mass * fStaggerMassMult + fStaggerMassBase)
          * conditions * weapon * ATKD stagger
```

`fStaggerAttackMult` is 0.01, `fStaggerAttackBase` 0.5, `fStaggerMassMult` 1, and `fStaggerMassBase`
0. Mass is actor value 36. The conditions multiply when they hold: a recoiling target by
`fStaggerRecoilingMult` (1.5), a [running](hit-reactions.md#a-bash) target by `fStaggerRunningMult`
(1.5), and a blocking target by `fStaggerBlockingMult` (0 in `Skyrim.esm`). The weapon factor is
`fStaggerShieldMult` (1) with a shield, `fStagger2WeapMult` (0.5) for a two-handed weapon, bow, or
crossbow, `fStagger1WeapMult` (0.2) for a one-handed weapon, and 1 for bare hands. The result is at
least `fStaggerMin` (0).

A melee weapon or unarmed hit with a stagger above 0 staggers an NPC only on an
`iStaggerAttackChance` roll (50 %). A bash, a bow, crossbow, or staff hit always staggers, and so
does a hit on a target that blocks toward it. The player is always staggered. A bash that lands
while the target draws or swings an attack makes the target play its large recoil instead of a
stagger.

## Knockdown

A knockdown above 0 pushes the target away from the attacker with that force, the same push an
explosion's knockdown uses ([explosions](explosions.md)). The push comes from the
attacker's position, not from the impact point. It needs an attacking actor, and a killing blow
skips it. The player is pushed like any other target.

The push reaches only a target that:

- is not dying, dead, or knocked down already;
- has a race without the Immobile flag (`0x200`) and without No Knockdowns (`0x400000`);
- is not restrained.

A living target whose race has No Knockdowns is staggered instead. The stagger magnitude is the
force after the incoming stagger perk entries, at most 1. A target that can ragdoll falls down,
and its ragdoll takes an impulse equal to the force from the attacker's position. A target that
cannot ragdoll at that moment slides away along the ground instead, at `force / 100 * 600` units
a second for `force / 100 * 1.25` seconds.

Example: a knockdown of 40 on an actor that cannot ragdoll. It slides at 240 units a second for
0.5 seconds.

## Bash

The combat AI decides to bash in its block loop, from its combat style's bash chances
([combat style](../formats/combat-style.md#attack-and-bash-chances)). A bash starts only while the
actor's own attack state is none and its item can bash
([combat blocking](blocking.md#bash)). A bash runs the same weighted
pick as a swing, over the attacks with flag `0x2`, so the attack chances choose between a bash
and a power bash. Vanilla `NordRace` gives `bashStart` a chance of 0.5 and `bashPowerStart` 0.33.
The bash says the Bash combat topic and lasts until the attack state is back to none. While the
actor bashes, its melee reach is `fCombatBashReach`: 141 in `Skyrim.esm`, 128 as the
program's own default.

Every hit landed in the bash state is a bash, with the Block skill:

| Attacker | Damage before perks |
| --- | --- |
| With a shield | Shield armour rating times `lerp(Block / 100, fShieldBashMin 0.05, fShieldBashMax 0.25)` |
| Without a shield | Weapon base damage, 1 unarmed, times `lerp(Block / 100, 0.1, fWeaponBashMax 0.25)` |

The player uses 0.1 to 0.25 with a shield and 0.1 to 0.5 without one. The damage is then changed,
in order, by the Mod Bashing Damage entry point, the attack's damage multiplier (`bashStart` 0.5,
`bashPowerStart` 1.5), and the [order of every weapon hit](melee-damage.md#the-order-of-the-terms).
The Mod Power Attack Damage entry point counts only for a power bash. A bash has a knockdown of 0, so
it pushes nothing.

Example: an NPC with Block 50 bashes with a shield of armour rating 20. It deals
`20 * 0.15 * 0.5 = 1.5` before perks with `bashStart`, or 4.5 with `bashPowerStart`.

A power bash differs from a bash only by its attack data: the power flag, damage 1.5 instead of
0.5, stagger 1.5 instead of 0.5, and the power bash stamina cost. A power attack (`0x4`) speaks
the power attack combat topic instead of the attack topic.

## Attack events in the game

An NPC's melee attack sends the event of a race attack entry ([attack data](attack-data.md)). The
program picks the entry, copies its event text into the attack action, and sends that event to the
actor's graph as it is. Because the action already has an event, the idle tree is not searched;
the idle tree picks an event only for an action that has none.

Every race attack entry is a candidate when all of these hold:

- the project has clip data for the entry's event and the actor's current pair of hand
  equipment types, left and right;
- the entry's cooldown has run out;
- a power entry needs Stamina above 0;
- the target lies in the entry's angle window: the bearing to the target is within the entry's
  strike angle, times a factor, of the attacker's heading plus the entry's attack angle. A dead
  target gets a wider window;
- the overall reach test passes.

The weight is the entry's chance, times a combat style value: "attack staggered" against a
staggered target, or "power attack staggered" for a power entry; otherwise "power attack
blocking" for a power entry against a blocking target that faces the attacker. The pick is random
by weight. An entry that then fails a final check is removed, and the pick runs again.

So a directional power attack comes from each entry's attack angle compared with where the target
stands, not from the actor's movement. An unarmed actor's candidates are the entries with
unarmed clip data, such as `attackPowerStartForwardH2HRightHand`,
`attackPowerStartForwardH2HLeftHand`, and `attackPowerStartH2HCombo`.

The NordRace list also holds the sprint entries `attackStartSprint`, `attackStartSprintLeftHand`,
`attackPowerStart_Sprint`, `attackPowerStart_SprintLeftHand`, `attackPowerStart_2HWSprint`, and
`attackPowerStart_2HMSprint`. They are ordinary entries, and the pick has no sprint test. The data
keeps NPCs from picking them: in NordRace and ImperialRace, all six have an attack chance of 0.0,
so their weight is 0.

The idle tree turns an attack action without an event into a graph event. The idles of the normal
right-hand power attacks and their directions have the condition "is the player", so an NPC on foot
finds none of them. A hit whose event is not in the race's attack list has no attack record: it does
the weapon's normal damage times 1, with no power attack perks, no stagger, and no stamina cost.

The player's attacks go this way:

| Action | Idle | Event | Conditions |
| --- | --- | --- | --- |
| Right attack | `NormalAttack` | `attackStart` | Left hand not 7, with a `GetWantBlocking` check. A crossbow sorts earlier and never reaches it |
| Right attack, unarmed | `AttackRightH2H` | `AttackStartH2HRight` | |
| Right attack, sprinting | | `attackStartSprint` | |
| Left attack | `LeftHandAttack` | `attackStartLeftHand` | `IsWeaponMagicOut` = 1, left hand 1 to 4 |
| Left attack, unarmed | | `AttackStartH2HLeft` | |
| Dual attack | `DualWieldPowerAttack` | `attackStartDualWield` | Both hands 1 to 4 |
| Bash | | `bashStart`, `bashPowerStart` | A shield, or the guard up |

There, a right power attack picks its event by `GetMovementDirection`:

| Direction | 0 | 1 | 2 | 3 | 4 |
| --- | --- | --- | --- | --- | --- |
| Event | `attackPowerStartInPlace` | `attackPowerStartForward` | `attackPowerStartRight` | `attackPowerStartBackward` | `attackPowerStartLeft` |

The left-hand power attacks are `attackPowerStartInPlaceLeftHand`,
`attackPowerStartForwardLeftHand`, `attackPowerStartRightLeftHand`, `attackPowerStartBackLeftHand`,
and `attackPowerStartLeftLeftHand`. The others are `attackPowerStartDualWield`; unarmed
`attackPowerStartForwardH2HRightHand`, `attackPowerStartForwardH2HLeftHand`, and
`attackPowerStartH2HCombo`; and sprinting `attackPowerStart_Sprint` and
`attackPowerStart_SprintLeftHand`.

When an event reaches an actor, the game matches it against the actor's attack data. A match sets
`GetAttackState` to 1, to 6 for a bash entry, or to 8 for a bow or crossbow. `bowAttackStart` and
`crossbowAttackStart` set 8 directly. An event that leads to `blockStart` or `blockStop` sets or
clears the blocking flag. An archer's windup is timed by its graph
([archery](archery.md#how-the-game-plays-one-shot)), not by the windup setting above.
