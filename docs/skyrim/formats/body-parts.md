---
type: File Format
title: Body part data
description: Skyrim SE BPTD body part data: hit, sever and explode parts of a skeleton.
tags: [format, plugin, actor]
---

# Body part data

`BPTD` names the parts of a creature that can be hit, cut off, or blown apart. A race links
it through `RACE GNAM`.

Source: xEdit `dev-4.1.6`, commit `9fb0168`,
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
and
[`wbDefinitionsCommon.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsCommon.pas).
All integers are little-endian. Field and size counts were checked on the five masters of the
install with a field census.

## Parts

After `EDID` and the model group, the record is a list of parts. A part starts at `BPTN`,
or at `BPNN` when the current part already has a node name. 49 records hold 111 parts on
the install.

| Field | Type | Meaning |
| --- | --- | --- |
| `BPTN` | lstring | Part name |
| `PNAM` | zstring | Pose-matching node |
| `BPNN` | zstring | Skeleton node the part sits on |
| `BPNT` | zstring | VATS target node |
| `BPNI` | zstring | IK start node |
| `BPND` | 84 bytes | Node data, below |
| `NAM1` | zstring | Limb-replacement model |
| `NAM4` | zstring | Gore target bone |
| `NAM5` | bytes | Texture hashes, kept raw |

The game keeps `BPTN` and `BPNT` with each part, and no reader of either was found. Skyrim has no
VATS.

## BPND

| Offset | Type | Meaning |
| --- | --- | --- |
| 0 | float | Damage multiplier |
| 4 | uint8 | Flags: 0x01 severable, 0x02 IK data, 0x04 IK biped data, 0x08 explodable, 0x10 IK is head, 0x20 IK head-tracking, 0x40 absolute to-hit chance |
| 5 | uint8 | Part type: 0 torso, 1 head, 2 eye, 3 look-at, 4 fly grab, 5 saddle |
| 6 | uint8 | Health percent |
| 7 | int8 | Actor value, -1 for none |
| 8 | uint8 | To-hit chance |
| 9 | uint8 | Explosion chance |
| 10 | uint16 | Explodable debris count |
| 12 | FormID | Explodable debris `DEBR` |
| 16 | FormID | Explodable explosion `EXPL` |
| 20 | float | Tracking max angle |
| 24 | float | Explodable debris scale |
| 28 | int32 | Severable debris count |
| 32 | FormID | Severable debris |
| 36 | FormID | Severable explosion |
| 40 | float | Severable debris scale |
| 44 | 3 floats | Gore offset |
| 56 | 3 floats | Gore rotation |
| 68 | FormID | Severable `IPDS` |
| 72 | FormID | Explodable `IPDS` |
| 76 | uint8 | Severable decal count |
| 77 | uint8 | Explodable decal count |
| 78 | 2 bytes | Not named by xEdit, kept |
| 80 | float | Limb-replacement scale |

Node names match a skeleton without regard to case.

The game reads only the low byte of each debris count, so both counts run from 0 to 255. A
limb-replacement scale, severable debris scale, or explodable debris scale of exactly 0 becomes
0.1 after loading. A record holds at most one part of each of the six types: the game looks a
part up by its type.

## Skeleton nodes

A `BPTD` part names a skeleton node in `BPNN`. The skeleton is the
male `ANAM` of a race whose `GNAM` names the `BPTD`.

On the five masters 44 of the 45 `BPTD` records belong to a race. One node name misses:
`DwarvenBallistaCenturionBodyPartData` names `NPC_mainbody_bone`, which its skeleton
does not hold. Parts can also be listed by the `BPND` part type byte.

## In the game

### Which part a hit strikes

A projectile hit, from an arrow or a spell, takes its part from the node of the actor the
projectile touched. The contact point is the hit point, and the flight direction is the hit
direction.

A melee hit, a bash, or any other hit without a projectile takes the target's hit body that is
**closest to the attacker's weapon**:

1. The start point is the world position of the attacker's weapon node: the right one, or the left
   one for a left-hand blow. It is the same for the player and an NPC.
2. The game measures the distance from that point to the shape of each hit body of the target on
   the collision layers for actor bodies. A body without a normal body part number is left out.
3. The body with the smallest distance wins. There is no useful limit. On a tie the first one in
   the model's tree wins.

The node gives a part type. When an actor's model is set up, each part's `BPNN` name is looked up
in its skeleton. The game walks up from the node of the chosen body through its parents. The first
node that is one of those part nodes gives the part type (`BPND` byte 5). When the walk reaches the
actor's root first, the hit has no part, not the torso: no damage multiplier, no limb damage, and
no roll below apply. The hit keeps only the type. A later step asks the actor's `BPTD` for its part
of that type. The part's to-hit chance is the weight of a roll with one candidate, so it only
matters at 0: then no part is noted. Flag `0x40` does not choose the part; it changes the explode
roll below.

Only the kill camera's attack system aims at one limb. The part is then the one whose actor value
is the planned one, and when no part matches, the hit is noted as a hit on the head. A normal blow,
arrow, spell, or script never aims at a limb.

### The hit point and direction

For a hit without a projectile, these serve blood and effects. They do not choose the part.

- From the player, a line of 512 units runs from the player's look position along the aim, and the
  game finds the target's hit body that the line meets first. A second ray, 256 units long, goes
  from the same start toward the middle of that body, against the drawn model. Its first hit is
  the hit point. When it misses, the hit point is on the aim line at the distance of the body.
- From an NPC, or from a player whose line meets no body, the hit point lies 32 units from the
  middle of the target's model, on the way to the middle of the attacker's model. The middle is
  that of the model's bounds.
- The direction is the way the weapon node moved since the swing's "pre-hit frame" event. When that
  is not known, it runs from the attacker's middle to the target's middle.

### Damage multiplier

The game notes the part's damage multiplier for a bow, a staff, or a crossbow, keeping the larger
of the value so far and the part's value. No step of the game reads the noted value, so the
multiplier changes no damage.

### Limb damage

```text
limb damage = damage / (target base Health * health percent / 100) * 100
```

The value is worked out for each hit, but a limb's actor value changes only for a hit by a
projectile. A melee hit changes no limb value. For each impact of the projectile on the target:

1. The damage goes to Health first. It is the final damage, after armour and block.
2. The part of the impact's node is looked up. A part with actor value -1 is skipped.
3. The formula gives the limb damage. A health percent of 0 gives none. A base Health of 0 or less
   gives the raw damage.
4. Perk entry point Adjust Limb Damage (4) changes it.
5. The part's actor value takes that much damage, as a damage change that a restore can undo.

`fCombatPlayerLimbDamageMult` (0.5 in `Skyrim.esm`) changes only the number kept with a hit on the
player, not the actor value.

A hit that takes the value from above 0 to 0 or less marks a crippled limb. The mark changes
nothing else: it is read only to choose a kill camera shot, and no step reads the limb condition
values. Every vanilla part has actor value -1, so no limb is ever hurt.

Example: base Health 200, health percent 5, damage 20 from an arrow. The limb takes
`20 / (200 * 0.05) * 100 = 200`.

### Dismember and explode

```mermaid
flowchart TD
    A["Hit on a part"] --> B{"Killing blow?"}
    B -- no --> Z["Nothing"]
    B -- yes --> C{"Part flag 0x08?"}
    C -- no --> Z
    C -- yes --> D["Roll R, 0 to 99"]
    D --> E{"Flag 0x40?"}
    E -- yes --> F{"Explosion chance 100 or more, or R below it?"}
    E -- no --> G{"R below iCombatExplodePartChance * chance / 100?"}
    F -- yes --> X["Explode"]
    G -- yes --> X
    F -- no --> H{"R below iCombatDismemberPartChance?"}
    G -- no --> H
    H -- yes --> S["Dismember"]
    H -- no --> Z
```

- A killing blow is a hit after which the target's Health minus the hit's damage is 0 or less.
- Both outcomes need the explodable flag `0x08` on the part. The severable flag `0x01` is not
  checked here.
- `iCombatExplodePartChance` is 75 and `iCombatDismemberPartChance` 50 in `Skyrim.esm`. Without
  flag `0x40` the explode test is against `int(75 * explosion chance * 0.01)`.
- Power attacks, kill moves, critical hits, and perks do not change the roll.
- The weapon's on-hit setting changes the result: 1 turns any success into a dismember, 2 into
  an explode, and 3 stops both. 0 keeps the roll.

Example: explosion chance 40, no flag `0x40`. The explode test is `R < 30`, so a roll of 12
explodes the part, 41 dismembers it, and 60 does nothing.

No step of the game acts on either result. The hit is marked to dismember or to explode, and
nothing spawns from the mark. The game holds a routine that would place the explodable explosion,
throw the explodable debris, and attach the limb-replacement model, but nothing runs it. So the
severable and explodable explosions, the debris counts and scales, the gore offset, the gore
rotation, the gore target bone (`NAM4`), the explodable impact data set, and both decal counts
change nothing in play.

The INI switch that disables all gore stops all of this, and also blood decals and hit splatter.
It also stops the cut, the throw, and the blood of a [decapitation](#decapitation).

### Blood around a hit

The severable impact data set works on every hit with blood. It sprays blood on the ground and
on walls near the struck actor.

1. The game skips the whole blood step, points 2 to 4 below, in each of these cases:
   - the gore switch is off;
   - the race has both the no blood spray (`0x2000`) and the no blood decal (`0x4000`) flag;
   - the race has the flying flag (`0x80`);
   - the `NPC_` has the "does not bleed" flag (`ACBS` `0x10000`);
   - the actor is a child;
   - the actor has a critical stage other than 0 (`SetCriticalStage`): goo or ash, started or ended;
   - a block took away any part of the damage. The target then plays its block reaction.
2. An impact plays on the body: its particle at the hit point, its decal on the body, and its
   sound. It comes from the impact data set of the weapon the attacker holds, or of the attacker's
   race when no weapon is held. It never comes from the projectile's own set. When that gives
   nothing, the default set `00000276` is asked. No plugin of the game has this set, so it shows
   nothing; only a mod can fill it.
3. If that impact has a decal or a particle, the struck part's severable impact data set gives a
   second impact for the same material.
   With chance 0.75, a ray leaves the hit point. Its direction is twice the hit direction plus a
   random offset from -0.3 to 0.3 on each axis, normalised, with its height part lowered by 0.5.
   The ray is 512 units long.
4. The first world surface the ray meets takes exactly one decal of that impact, with the
   impact's size and colour. The decal counts in `BPND` do not change how many.

A skipped blood step also leaves out the blood on the screen when the player is struck. The hit
keeps its sound, the impact effect that a projectile makes itself, and the blood of a
decapitation. A slow frame is the exception for the projectile
([below](#blood-on-a-slow-frame)). A hit inside a kill move follows the same rule. Blood on the
attacker's weapon is a separate step. The two race flags, the "does not bleed" flag, and the
critical stage do not change it. It needs all of these: no block and no bash, the gore switch on,
a struck race without the flag `0x2000000` (no weapon blood), more than 1 damage left, and a weapon
that is no bow, crossbow, or staff.

`SetCriticalStage` takes one of five stages. A dead actor without a stage bleeds as normal, and a
living actor loses its stage when a save is loaded.

| Value | Papyrus name | The body |
| --- | --- | --- |
| 0 | `CritStage_None` | Normal |
| 1 | `CritStage_GooStart` | Still shown |
| 2 | `CritStage_GooEnd` | Taken away |
| 3 | `CritStage_DisintegrateStart` | Still shown |
| 4 | `CritStage_DisintegrateEnd` | Taken away |

The blood of a hit has a distance limit only while the scene is complex. The game counts again in
each frame: it starts at 0 and adds 1 for each loaded reference of the default object "Complex
Scene Object" whose cell is attached. A console command changes the count of the present frame: 0
takes 1 away, and any other number adds 1. There is no lower limit. No script changes the count,
and a save does not keep it. The scene is complex while the count is not 0, so also at -1. Then:

- blood is skipped when the hit point is inside the camera's view volume and farther from the
  camera than `fGunParticleCameraDistance` (2048 in `Skyrim.esm`). Only the point is tested, with
  no radius and no check for walls. A far hit outside the view still bleeds;
- the limit is divided by 3 on frames of 0.043 seconds or longer;
- the test is not made for a known attacker when neither side is the player and more than 4
  actors fight.

A projectile without a spell, such as an arrow, never leaves its own decal or particle on an actor.
The blood of its hit comes from the steps above. A projectile with a spell can add its own impact.

The marks that a projectile leaves always use the distance. Past it the decal and the sound are left
out, and the particle stays. This limit has no view test. While the scene is complex, the decal and
the sound are left out at any distance. A slow frame divides this limit:

| Frame time | The player fired it | Another actor fired it |
| --- | --- | --- |
| Below 0.04 s | 2048 | 2048 |
| 0.04 s or longer | 1024 | 1024 |
| 0.043 s or longer | 1024 | 512 |

Example: a sword hits a bandit from the west. The spray points east, so the ray runs east and
down, and its decal lands on the floor or a wall east of the bandit.

### Blood on a slow frame

The game leaves out blood and some impact effects on a slow frame. The time it tests is the
[smoothed frame time](../ui/main-menu.md#the-frame-time) times the global time multiplier. So one
long frame rarely counts, and slow motion makes the value smaller. The limits, 0.043 s and 0.04 s,
are defaults of two INI settings that the game's own INI files do not change.

| Effect | Frame of 0.043 s or longer |
| --- | --- |
| Blood on the body, on the ground and walls, on the screen, and on the attacker's weapon | Left out, unless the player attacks |
| Sound of a hit on an actor | Kept |
| A projectile's own decal and particle, on an actor only with a spell | Left out, unless the player fired it |
| A projectile's own sound | Kept, within its distance limit |
| Particle and sound of a [melee weapon on a wall or an object](footstep.md#a-melee-weapon-on-a-wall-or-an-object) | Left out for everyone |
| Decal of a melee weapon on a wall or an object | Kept |

The exception is for the player as the attacker. A player struck by someone else gets no blood, also
not on the screen.

A struck actor is far when its bounds are more than about 1352 units from the camera. The player is
never far. A far actor has two more rules:

- on a frame of 0.043 s or longer its hit draws no blood, also when the player attacks;
- on a frame of 0.04 s or longer its hit draws no blood when it was already dead, whoever attacks.

These rules remove all blood of the hit: on the body, on the ground and walls, and on the attacker's
weapon.

The frame time removes blood only for a struck actor in the high process level, which means an actor
near the player.

Example: slow motion runs the world at 0.3 speed, and each frame takes 0.1 s. The tested time is
0.03 s, so blood stays.

### Parts the game reads elsewhere

The look-at part (type 3) gives the point other actors look at; without it the head (1) does.
The eye part (2) gives the eye angles against the head. The IK start node (`BPNI`), the tracking
max angle, and the IK flags 0x02, 0x04, 0x10, and 0x20 change nothing in play.

### Decapitation

A decapitation is not a dismember roll. The `Decapitate` animation event starts it, as kill moves
send. It needs a head that is still on and a race decapitation item for the actor's sex, with an
armature that fits the race and has a model for that sex
([idle runtime](../animation/idle-runtime.md#playback)). It does not read `BPTD`. The game equips
that item, marks the head as gone, and throws the head at 250 units a second. The throw direction,
the blood from the race's `NAM7` on the body, and the second cut on a model reload are on the
[decapitation](../physics/ragdoll.md#decapitation) page. With the gore switch off, the item is
still put on.

### Vanilla data

In `Skyrim.esm` every part has flags 0 except the draugr head (`0x32`) and the dragon head
(`0x16`). `Dawnguard.esm` adds one more `0x16` part and `Dragonborn.esm` two. Every part has damage
multiplier 1, actor value -1, health percent 5, and to-hit chance
100. No part in `Skyrim.esm`, `Dawnguard.esm`, or `Dragonborn.esm` is severable or
explodable, so vanilla actors never dismember or explode this way.
`DefaultBodyPartData` names `BloodSprayImpactSetRed` as the severable and explodable impact data
set of its head and torso parts, with decal counts of 4. So vanilla hits use the blood spray
above.
