---
type: Game Behaviour
title: Locks and lockpicking
description: How XLOC lock data gates the use key, how keys and Papyrus change a lock, how a leveled
  lock scales, the lockpicking model with its sources, and the lockpicking menu.
tags: [engine, interaction, inventory, progression]
---

# Locks and lockpicking

A door or container can carry `XLOC` lock data: a level, an optional `KEYM` key, and flags.

Sources: UESP "Skyrim:Lockpicking" for the formulas, UESP "Skyrim Mod:Mod File Format/REFR"
for `XLOC`, and the install's GMSTs for every number a setting names. The `XLOC` layout is on
[placed references](../formats/placed-references.md).

## Levels

| `XLOC` level | Band | GMST suffix | Name |
| --- | --- | --- | --- |
| 0 or 1 | Novice | `VeryEasy` | Novice |
| 25 | Apprentice | `Easy` | Apprentice |
| 50 | Adept | `Average` | Adept |
| 75 | Expert | `Hard` | Expert |
| 100 | Master | `VeryHard` | Master |
| 255 | Requires key | `Impossible` | Requires Key |

`iLockLevelMaxVeryEasy` (1) bounds Novice; a plugin that raises it widens Novice. A value
between two rows falls in the higher band, so Papyrus `SetLockLevel(30)` is Adept. The names
come from the `sLockLevelName*` string settings, and the prompt verb from `sUnlock`. The prompt shows
the name on [its third line](../ui/activate-prompt.md#the-third-line).

## Leveled locks

`XLOC` flag 0x04 marks a leveled lock. The game works out its level as:

level = authored level + L × truncate(`fLeveledLockMult`), at most 99.

- `fLeveledLockMult` is 1.5, which truncates to 1.
- L is the level of an encounter zone ([the zone and its level](#the-zone-and-its-level)). With no
  zone, or the default zone, L is the player's level.
- A level of 255 (requires key) does not scale.
- The bands then apply as in the table above.

Example: an authored level of 25 in a zone of level 30 gives 55, which is Expert. Viola
Giordano's front door in Windhelm is a leveled Adept lock (50). At player level 1 it is 51,
Expert, and from level 26 it is 76 or more, Master. UESP "Skyrim:That Was Always There" calls
it "a difficult leveled lock (Expert or Master level)".

The stored level stays the authored one, so a picked and relocked lock keeps scaling. A save
holds the authored level too: every leveled lock in 13 saves, at player levels 1 to 17, stored its
authored level. The vanilla masters hold 146 leveled locks: 142 in `Skyrim.esm` and 4 in
`Dragonborn.esm`. Most are Thieves Guild strongboxes (`TGRStrongbox`), jail evidence chests,
and city doors.

### The zone and its level

L comes from an encounter zone: the reference's own, else the cell's, else the worldspace's. A zone
remembers the level it got when the player entered it, and that level is L. With no remembered
level, the game works one out: in short, the player's level kept between the zone's minimum and
maximum. A maximum of 0 is no maximum. A zone with the "match PC below minimum" flag uses the
player's level when it is below the minimum. A result of 0 becomes 1.

Example: the player is level 4 and first meets a zone with minimum 10, maximum 20, and no remembered
level. L is 10. With the "match PC below minimum" flag, L is 4.

## Broken locks

Bytes 12 to 15 of `XLOC` are a broken-lock counter. Every reference with `XLOC` starts locked
(flag 0x01), whatever the file says. Unlocking clears flag 0x01 and sets the counter to 0.

- The lock is broken when the counter is at least 1, or at least 2 when the player's perk entry
  point 16, "Ignore Broken Lock", gives more than 0.0001.
- A broken lock makes `GetLocked` return 2 and `GetIsLockBroken` return 1, and lockpicking it is
  refused with `sImpossibleLock`.
- No code was found that raises the counter, so in the vanilla game no lock breaks.

## The use-key gate

A press of the use key goes through these checks. The lock belongs to the object's own use, so the
`OnActivate` event is sent before it ([interaction](interaction.md#refused-activations)):

1. A Filter Activation perk of the player passes on the target: the press is refused
   ([perk entry points](../progression/perk-entry-points.md)).
2. No lock, or unlocked: the press goes on.
3. Locked, and the player carries the key: the lock opens, it stays open, and the press goes on.
4. Locked otherwise: the press is refused, and the object's own use does not run.

A refused pickable lock opens the lockpicking menu when the player has at least one lockpick
(the `LKPK` default object). When the lock opens, the original press runs again, so the door
opens or the container menu appears. Otherwise the HUD shows a notice: `sImpossibleLock` for a
lock that needs a key, `sNoLockPickIfCrimeAlert` while guards chase the player, and
`sOutOfLockpicks` without lockpicks. `sOutOfLockpicks` also shows
when the last pick breaks in the menu.

A carried key that opens a lock shows a notice too: `sOpenWithKey`, "Unlocked with %s.", with the
key's name for a door, and `sOpenedContainer` for a container.

## Cell lock lists

An interior `CELL` can name a lock list in `XILL`: one `NPC_`, or a `FLST` of `NPC_`
([world records](../formats/world-records.md#cell-extras)). An actor matches when its base is
the `NPC_` or a direct member of the list. A list inside the list is not followed. An empty list
counts as no list. The player matches only when the player's base is listed. A listed actor
gets no way past a lock without a key.

```mermaid
stateDiagram-v2
  [*] --> Idle
  Idle --> Active: a listed actor gets a path that leaves the cell, and every other listed actor there has one too
  Active --> Idle: the last listed actor's parent cell changes away; doors it owns lock again
  Active --> Idle: an owner lock or unlock of a teleport door, in a cell with an owner
  Active --> Idle: the follow-out package step ends
```

A listed actor in the cell counts against the change even when it only stands there, and
probably when it is dead. So the list is active only for a short window: from the moment the
last listed actor sets off out of the cell until it leaves. It is not active while that actor is
away. The time of day and the door's lock state play no part. What an owner lock or unlock does is
below ([locking as the owner](#locking-as-the-owner)).

- When a reference with a lock loads in the cell, its lock is set to locked. The lock level
  does not change.
- When a listed actor leaves the cell and no other listed actor is still active there, the
  game locks every door of the cell that has a lock and that the actor owns again. The owner is
  the actor's base, or a faction in which the actor has the rank on the door itself. The actor
  first makes the [stranger scan](../crime/bounty.md#owners-lock-and-unlock): with a stranger
  there, the doors are unlocked instead, and the step repeats until the stranger is gone. Only
  enabled doors count. The level stays the
  same. The lock-list state of both cells is reset; a lock of the linked door on the far side is
  not confirmed.
- While the list is active, each listed actor is checked against every loaded actor near the
  player, and against the player, with no detection or line-of-sight test. On a match it gets a
  Pursue package with the target as its target and the target's cell as its location. The rule
  starts no combat, dialogue, alarm, or crime report; what follows comes from the package. All of
  these must hold: the actor is not in combat, has no target, and is in the interior whose list is
  active; the target is enabled, not dead, dying, unconscious, knocked down, or bleeding out, and
  is not the cell's owner; and the actor would attack the target with hostility forced on. So it
  spares an ally, a friend, or a follower by faction or relationship, unless the target is
  frenzied.
- When the path-out event fires while the player serves a jail sentence, the actor also scans what
  it has detected. It picks a valid target in the same cell that is not the owner and that it
  detects or saw recently. The jailed player always qualifies.

The cell's owner is its `XOWN` `NPC_`, or a faction with its rank. With no cell owner, the [owner of
the encounter zone](../crime/bounty.md#who-owns-a-cell) counts. A target matches when its base is
the owner `NPC_` or when it is in the faction at the needed rank. With no needed rank, or one of -1,
it is 0. Only the rank on the `NPC_` base counts. The player also matches when the
owner `NPC_`'s relationship rank with the player is 1 or more, or, for a faction owner, when the
player faction test gives 1 or more.

Example: a shopkeeper on the lock list walks out of the shop in the morning. The shop's front
door, which the shopkeeper owns, locks behind them. When the shop next loads, every locked
door and container in it is locked again. A thief who is in the shop at the moment the
shopkeeper sets off for the door gets a shopkeeper who pursues them; once the shopkeeper is out,
the list is no longer active and nobody is chased.

While the list is active in the player's cell, the player cannot wait (`sNoWaitWarnToLeave`) or
sleep (`sNoSleepWarnToLeave`). The list also ends when the package step that makes the actor follow
the player out comes to its end.

## Locking "as the owner"

The owner flag (`abAsOwner` in Papyrus) changes nothing for a chest, or for a door with no teleport
link. For a teleport door, the game looks at the cell of the door and the cell of the linked door.
In each cell that has an owner, the active lock list ends. An unlock also sets "opened by the
owner", and a lock clears it. A cell's owner here is its own owner, else its encounter zone's
owner. The flag does not change the lock level, and it reports no crime.

The same happens for the console lock and unlock commands with their owner number above 0, for the
lock and unlock package steps, and for the script call that unlocks owned doors in a cell.

Example: a script unlocks a shop's front door as the owner. The shop has an owner and the street
has none. So the shop's list ends and the shop is marked "opened by the owner", and nothing changes
for the street.

`Lock(true)` on a reference with no lock makes one. `Lock(false)` there does nothing. Locking an
open door closes it first.

## Papyrus

`ObjectReference` natives read and write the same state as the gate:

| Native | Effect |
| --- | --- |
| `Lock(abLock = true, abAsOwner = false)` | Locks or unlocks. `Lock(true)` on a reference with no `XLOC` gives level 1. `abAsOwner`: [as the owner](#locking-as-the-owner) |
| `SetLockLevel(aiLevel)` | Sets the level, clamped to 0 to 255. The locked flag stays |
| `IsLocked()` | False for a reference with no lock |
| `GetLockLevel()` | The scaled level of a leveled lock, not the written one. 0 for a reference with no lock |
| `GetKey()` | The key, when it is a resident reference; otherwise None |

## Lockpicking model

The pick moves along a 180 degree arc, 90 degrees either side of upright. A hidden sweet spot
sits somewhere on the arc. Turning the lock with the pick in the sweet spot opens it. In a
partial zone beside the sweet spot, the lock turns part of the way and then strains the pick.
Outside, the lock does not turn at all and the pick strains at once.

With `L` the Lockpicking skill, clamped to 0 to 100:

| Quantity | Formula | Source |
| --- | --- | --- |
| Sweet-spot width | `fSweetSpot<band> * (0.82 + fLockpickSkillSweetSpotMult * L) * perk` | UESP; 0.82 has no GMST |
| Partial-zone width | `fPartialPick<band> * (fLockpickSkillPartialPickBase + fLockpickSkillPartialPickMult * L)` | UESP and GMSTs |
| Pick life while straining | 2, 1, 0.75, 0.5, 0.25 seconds, times `1 + 0.5 * L / 100` | UESP; no GMST |

Install values: `fSweetSpot*` 30, 15, 7.5, 3.75, 1.875; `fPartialPick*` 22, 18, 14, 10, 6;
`fLockpickSkillSweetSpotMult` 0.006; `fLockpickSkillPartialPickBase` 0.775 and `...Mult`
0.015. A broken pick leaves the inventory, and pick health carries over between locks, as UESP
says.

## Perks

| Entry point | Index | Vanilla perk | Effect |
| --- | --- | --- | --- |
| Mod Lockpick Sweet Spot | 59 | `NoviceLocks00` to `MasterLocks100` | Multiplies the width, under `GetLockLevel` conditions |
| Set Lockpick Starting Arc | 63 | `Locksmith` (45) | A fresh pick starts within half of this many degrees of the sweet spot |
| Make Lockpicks Unbreakable | 65 | `Unbreakable` (1) | Picks never break |
| Mod Lockpicking Key Reward Chance | 90 | `WaxKey` (100) | Percent chance to receive the key on success |
| Mod Lockpicking Crime Chance | 86 | `QuickHands` (0) | Scales the chance that a seen pick of an owned lock is reported. 0 means never |

A seen success, or a seen broken pick, on a lock the player may not open is a
[crime](../crime/bounty.md). A reported broken pick closes the menu. A success counts "Locks
Picked".

## Skill use

An opened lock reports `fSkillUsageLockPick<band>` uses (2, 3, 5, 8, 13). A broken pick reports
`fSkillUsageLockPickBroken` (0.25). See [skill advancement](../progression/skill-advancement.md).

## The menu

The lockpicking menu draws a 3D lock over the paused world:

| Mesh | Holds | Sequences |
| --- | --- | --- |
| `meshes\interface\lockpicking\lockpickshiv01.nif` | The lock, its cylinder `LockPickLockTumble`, and the shiv | `Intro`, `Rotate` |
| `meshes\interface\lockpicking\lockpick01.nif` | The pick, node `LockPick01` | `Intro`, `PickDamage`, `PickBreak` |

- Both `Intro` sequences play when the menu opens. The pick's `Intro` plays again for each
  fresh pick.
- The lock turn holds `Rotate` at a time: 0 at rest, and the time of the cylinder's largest
  turn when open. That time is found by sampling `Rotate`.
- The game turns `LockPick01` by the pick angle, about the view axis through the node's
  own origin, which sits in the keyhole after `Intro`. `Rotate` turns the cylinder a quarter
  turn clockwise, and the pick turns with it, as it sits in the cylinder.
- `PickDamage` loops while the pick strains. `PickBreak` plays for 0.7 s after a pick
  breaks; that is where its flight ends.

The sounds are the install's `SNDR` records, found by editor ID: `UILockpickingEnter`,
`UILockpickingCylinderTurn`, `UILockpickingCylinderStop`, `UILockpickingPickBreak`, and
`UILockpickingUnlock`.

## Lockpicking menu

`Interface\lockpickingmenu.swf` draws the panel beside the lock: the skill meter, the lock
level, the picks left, and the button bar. The lock itself is the 3D lock above. The
game calls `InitExtensions` and `SetPlatform(0, false)` once, then:

| Call | Arguments |
| --- | --- |
| `SetLockInfo` | skill level, next level, progress 0 to 100, level name, picks left |
| `UpdatePickAngle` | the pick angle in degrees |
| `UpdateLockAngle` | the lock turn times 90 |
| `UpdatePickHealth` | the pick health times 100 |

The level name is the `sLockLevelName<suffix>` text of the load order, such as "Adept".
