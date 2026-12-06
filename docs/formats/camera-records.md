---
type: File Format
title: Camera records
description: Skyrim SE CAMS camera shots and CPTH camera paths.
tags: [format, plugin, camera]
---

# Camera records

Kill moves and VATS use scripted cameras. `CAMS` is one shot. `CPTH` is a path: a node in a
tree that holds shots and conditions.

Source: xEdit `dev-4.1.6`, commit `9fb0168`,
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas)
and
[`wbDefinitionsCommon.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsCommon.pas).
All integers are little-endian. Field and size counts were checked on the five masters of the
install with a field census.

## CAMS

| Field | Type | Meaning |
| --- | --- | --- |
| `MODL` | model group | Camera mesh |
| `DATA` | 40 or 44 bytes | See below |
| `MNAM` | FormID | `IMAD` |

| Offset | Type | Meaning |
| --- | --- | --- |
| 0 | uint32 | Action: 0 shoot, 1 fly, 2 hit, 3 zoom |
| 4 | uint32 | Location: 0 attacker, 1 projectile, 2 target, 3 lead actor |
| 8 | uint32 | Target, same values |
| 12 | uint32 | Flags: 0x01 position follows location, 0x02 rotation follows target, 0x04 do not follow bone, 0x08 first person, 0x10 no tracer, 0x20 start at time zero |
| 16 | 3 floats | Time multipliers: player, target, global |
| 28 | float | Max time |
| 32 | float | Min time |
| 36 | float | Target percent between actors; see below |
| 40 | float | Near target distance (44 bytes only); see below |

After load, the game sets a global time multiplier below 0.0001 to 0.1.

Target percent between actors moves the point the camera aims at:

- Above 0, the aim point is attacker point + (target point - attacker point) × percent × 0.01.
  Each actor's point is its position raised by half its height. So 50 aims at the midpoint.
- At 0 or less, the camera aims at the shot's target (offset 8).
- The same point ends the shot early when the camera comes within 25 units of it.
- On the masters, 181 records have 0. The others have 1, 2, 10, 40, or 50.

Near target distance ends a shot early. While the kill camera runs, from the second frame of flight,
each frame tests the arrow or missile spell the camera follows: once its 3D distance to the
target's aim point is below the value, the projectile is marked for good. The aim point is the
chosen body part of the target, else its model root, else its position. On the next camera
update, a shot with a value above 0 and a marked projectile ends. A shot still ends when its time
runs out. On the masters, 90 of the 108 44-byte records have 0, and the rest have 100 to 1200.

xEdit marks the members from offset 8 on as optional. The install has 86 records of 40
bytes and 108 of 44.

## CPTH

| Field | Type | Meaning |
| --- | --- | --- |
| `CTDA` | conditions | When the path may run |
| `ANAM` | 2 FormIDs | Parent path and previous sibling |
| `DATA` | uint8 | How the camera moves between shots, and whether shots are optional; see [the zoom byte](#the-zoom-byte) |
| `SNAM` | FormID | `CAMS`, repeated |

Like the idle tree, the parent links can form a cycle in modded data.

## The tree

OpenSky rebuilds the tree once, when the store is built:

1. Each node goes under its parent. A node whose parent is null, or names a record that is
   not in the store, is a root. The second kind is also counted as an orphan.
2. Siblings are ordered by following the previous-sibling links from the sibling whose
   link is null. A group with more than one such start, or with a loop, is counted as a
   broken chain and keeps file order for the nodes the chain does not reach.
3. A node that no root reaches sits on or below a parent cycle. It is counted as
   unreachable. No walk follows a link twice, so a cycle never hangs.

A `CPTH` `SNAM` shot that resolves to no `CAMS` is counted as dangling.

On the five masters 193 `CPTH` paths form 8 trees, at most 8 levels deep. Every
parent resolves, no chain is split, and every `SNAM` shot resolves to one of the 192
`CAMS` records.

## Shot selection

For one attacker and one target:

1. A path's conditions run on the attacker, with the target as the Target run-on. A path that
   is deleted or whose conditions fail is skipped with everything below it.
2. Children are tried before their parent. A path is a candidate when it has shots or has
   `DATA` bit `0x80`. The first candidate found wins.
3. A chosen path with bit `0x80` and shots is rejected, and no camera plays. A chosen path with
   bit `0x80` and no shots is selected with nothing to play, so the kill camera ends.
4. A chosen path with any shot whose max time and min time are both 0 is rejected.
5. The chosen path's shots are grouped by `CAMS` action: shoot, then fly, then hit, then
   zoom. One shot is picked at random from each group, and the picks play in that order. A
   shot without `DATA` plays in the first group.
6. The camera runs for the sum of the shots' max times. When that sum is about 0, it runs for
   20 s.

The tree shows why the groups are stages. A bow path such as
`PlayerActionShot01RBasic02COPY0000` holds a shoot shot and a fly shot side by side, plus
slower variants of each (`FC03aPlayerActionCam01R`, `FC03aSPlayerActionCam01R`). A random pick
from the flat list would fly before the arrow left the bow.

### The zoom byte

Only the chosen path's own `DATA` counts; a child does not inherit its parent's byte. The low two
bits pick how the camera moves from one shot to the next:

| Value | Shot change |
| --- | --- |
| 0 | Glide: when the new camera position is more than `fVATSCameraDollyMin` units from the old one, the camera moves there over `fVATSCameraDollyTime` seconds. A shoot shot does not glide |
| bit `0x01` | Hard cut at every shot change |
| bit `0x02`, without `0x01` | A zoom shot glides over its own min time, or `fVATSCameraDollyTime` when that is 0 or less, still only past the distance test. Any other shot keeps the previous glide state |
| bit `0x80` | The path may be chosen with no shots ([shot selection](#shot-selection)) |

The settings are built in at 256 units and 1.0 s, but `Skyrim.esm` sets `fVATSCameraDollyMin` to
500000 and `fVATSCameraDollyTime` to 0.38 s, so in the vanilla game a glide almost never happens.

A glide blends the position in a straight line, with no easing: t = time since the glide began ÷
glide time, and position = start + t × (shot position - start). The start is the camera position
on the new shot's first frame. The shot position is worked out again each frame, so a moving
target is followed. The glide stops when t reaches 1, or on any frame when the distance from the
start to the shot position is not above the threshold. The rotation is not blended: the new
shot's rotation applies from its first frame. While a glide runs, world time runs at 0.0001.

The glide draws no blur, though the game sets one up. When kill-cam playback starts, the game
makes a radial blur of its own that lasts until playback ends. It is centred on the screen, its
start is `fVATSCamTransRBStart` (0.5 in `Skyrim.esm`), and its ramp up, ramp down, and down start
are 0. On every frame of a shot the game works out a value, `fVATSCamTransRBStrengthCap` (0.5) ×
t for t up to 0.5, then × (1 - t). Here t is the glide progress: it goes back to 0 at each shot
change and keeps its last value after a glide ends. That value only decides whether the blur
takes part in the frame's [radial blur contest](../rendering/image-space.md#blur-effects). The
strength the blur enters with stays 0, so it never wins and nothing is drawn. A modifier's own
radial blur during a kill cam shows as usual.

"Keeps the previous glide state" means: every shot change resets the start position and time,
but a non-zoom shot under `0x02` keeps the glide switch and the glide time. If a glide was still
running at the change, the new shot glides again from the current position over the whole earlier
glide time; if the earlier glide had ended, the new shot cuts.

xEdit names value 1 "disable", but the path still runs; only the glide is off. On the masters
129 paths have 0 and 64 have 1. The value-1 paths are the roots `PlayerDeath`, `DoVatsAtAll`,
`MeleeCams`, and `ShowAttacker`, and the player action bow and melee branches, such as
`PlayerActionShot01RBasic02` and `BasicCams`. So those cut between shots, while the bullet-time
and over-the-shoulder paths glide. No path has 2 or `0x80`.

### Condition functions

Most path conditions use VATS functions. xEdit names them in its condition function table
(`wbDefinitionsTES5.pas`, `dev-4.1.6`). No source documents what they return, so OpenSky
reads it from the comparisons the vanilla paths make:

| Index | Creation Kit number | Function | Vanilla use | OpenSky returns |
| --- | --- | --- | --- | --- |
| 407 | 4503 | `GetVATSValue` member 4 | `>= 768`, `>= 256` | Units from attacker to target |
| 407 | 4503 | `GetVATSValue` other members | `== 1` or `== 0` | 1 when the member equals parameter 2 |
| 515 to 518 | 4611 to 4614 | `GetVATSRightAreaFree`, `Left`, `Back`, `Front` | `>= 150`, `>= 256`, `>= 64` | Units of free room on that side |
| 522, 523 | 4618, 4619 | `GetVATSRightTargetVisible`, `Left` | `== 1` | 1 when that side has 150 units of room |

`GetVATSValue` members 0 weapon, 2 target base, 6 action, 15 weapon type, 18 projectile type,
19 delivery, and 20 casting type are equality tests. For example, `MagicOrBowCams` asks for
action 3 or action 4, and `RangedKills` asks that the projectile type is not 2 (beam) and the
casting type is not 2 (concentration). Member 4 is compared with distances, so it is a
distance.

The magic branch reads the spell. Under `MagicOrBowCams`, `IsMagicCastForBadnessTesting` asks
for action 3, so every spell kill enters it first. Its child `SelfCastTest` asks for delivery 0
(self). Its last child, `ExitInvalidProjectileOrCastingType02`, is an `Exit` path that asks for a
delivery other than 2 (aimed), or projectile type 4 (cone). An aimed missile spell, such as
Firebolt, passes neither. The branch yields no shots, and the walk goes on to `RangedKills`,
which needs 768 units, then to `IsUsingBowOrMagicCloseCheck`, which has no conditions. Paths
such as `F12BulletTimeRight01NearMagic` then pick the magic variant of a shot with action 3.
The member values match the `MGEF` delivery and casting type numbers, and the projectile type
is the bit number of the `PROJ` type: 0 missile, 2 beam, 4 cone, 6 arrow.

For a kill, the coordinator fills these facts:

- Action: 4 (ranged) with a bow or crossbow, else 1 (one-hand melee). Projectile type 6
  (arrow) with a bow or crossbow.
- For a spell kill cam that follows a cast projectile: action 3, the spell's delivery and
  casting type, and the projectile type of its `PROJ`.
- Weapon and weapon type: the first weapon the player has equipped.
- The room on a side is how far the camera collision probe moves from the attacker's chest
  in that direction, up to 512 units.
- A few conditions run on the target, such as the left-side room of `F12BulletTime03Near`.
  OpenSky measures room around the attacker only.

With these facts, a bow kill on the real install picks `PlayerActionShot01RBasic02` and plays its
shoot, fly, and hit stages.
An aimed missile spell kill at 130 or 900 units picks a path with shots, not an `Exit` path.

The other functions the vanilla paths use, named by the same xEdit table. The Creation Kit
number is the index plus 4096:

| Index | Creation Kit number | Function | Vanilla use | OpenSky |
| --- | --- | --- | --- | --- |
| 36 | 4132 | `MenuMode` | `ShowAttacker`, `== 1` | Not supported. The condition context holds no menu state. `ShowAttacker` also needs `GetRandomPercent < 0`, which is never true |
| 69 | 4165 | `GetIsRace` | Run on the target, `!= 1` for each large race | Evaluated from the target's race |
| 313 | 4409 | `GetPairedAnimation` | `PairedKillTest`, `== 1` | Evaluated: 1 while the actor plays a paired animation |
| 391 | 4487 | `IsPC1stPerson` | `1stPRandom`, `1stPFailsafeCam`, `== 1` | Evaluated from the player's camera mode |
| 594 | 4690 | `GetIsFlying` | `ExitDontShootFlyingDragons`, `== 1` | Evaluated, always 0: no actor flies yet |
| 675 | 4771 | `GetGraphVariableInt` | `bShortKillMove`, `Is3rdPKillOnly` on the attacker | Not supported. The condition context does not read behavior graph variables. Every use sits under `PairedKillTest` |

So a melee kill still ends at `ExitWeRanOutOfCams`. The melee paths sit under
`PairedKillTest`, and its `GetPairedAnimation` is 1 only during a paired kill move
([paired animations](../engine/paired-animations.md)). Combat starts no kill move yet, and
`GetGraphVariableInt` does not read the kill-move variables.
