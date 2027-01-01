---
type: File Format
title: AI packages (PACK, PKID)
description: Skyrim SE PACK sections, schedules, package data, template links, and procedures.
tags: [format, plugin, ai, package, schedule, pack, pkid]
---

# AI packages (PACK, PKID)

A `PACK` record describes something an actor does at a scheduled time, for example "sleep
in bed from 22:00 to 6:00". An NPC lists its packages in order in repeated `NPC_ PKID`
fields. The first package whose schedule and conditions are true wins. A template package
gives the procedure. The package that uses the template gives the schedule, the conditions,
and the data. A package of kind 18 or 19 that uses a template must also pass the template's own
conditions; the two kinds behave the same here.

See [package schedules](../ai/package-schedules.md) for the runtime and
[conditions](conditions.md) for the `CTDA` layout.

References: UESP [PACK](https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/PACK) and xEdit
dev-4.1.6
[`wbDefinitionsTES5.pas`](https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbDefinitionsTES5.pas).

## Sections

The same field name means different things in different parts of a `PACK`. So a reader
goes in order, section by section:

1. Header: `EDID`, `PKDT`, `PSDT`, `VMAD`, and the package's conditions.
2. `PKCU` starts the public data.
3. `XNAM` starts the procedure tree.
4. `POBA`, `POEA`, or `POCA` starts the action fragments.

A package of kind 9, an [ambush](../ai/detection.md#ambush-packages), can also have a second
location `PLD2` in its header, with the kinds and the 12 bytes of a `PLDT`. No file of the game has
one.

Only the `CTDA` conditions before `PKCU` decide whether the package runs. Conditions inside
the procedure tree belong to one branch.

## PKDT: general data, 12 bytes

| Offset | Type | Meaning |
| --- | --- | --- |
| 0 | uint32 | Flags |
| 4 | uint8 | Kind: 18 package, 19 template |
| 5 | uint8 | Interrupt override |
| 6 | uint8 | Preferred speed |
| 7 | uint8 | Skipped |
| 8 | uint16 | Interrupt flags |
| 10 | uint16 | Skipped |

The file holds only kind 18 and 19. The game uses more kind numbers for the packages it makes
itself, such as an alarm, a flee, or a dialogue package.

When a package starts to run, the game copies its flags, interrupt flags, and speed to the
actor. An override on a procedure branch (`PFO2`) changes the copy, not the record.

### Flags

| Bit | Name | What the game does |
| --- | --- | --- |
| `0x4` | Must complete | The package stays until its procedure is done, or its duration ends |
| `0x8` | Maintain speed at goal | No reader is known |
| `0x40` | Unlock doors at start | Unlocks the actor's doors ([trespass](../crime/bounty.md#opened-by-the-owner)) |
| `0x80` | Unlock doors on change | The same doors, when the package changes or is picked again |
| `0x200` | Continue if the player is near | Acts only together with `0x1`; see below |
| `0x400` | Once per day | Not picked again on the game day it ran |
| `0x2000` | Use preferred speed | The speed byte applies |
| `0x20000` | Always sneak | The actor sneaks while it is not in combat, and stands up when the package ends. A script's [`StartSneaking`](../scripting/papyrus-actor-natives.md#startsneaking) is undone at the next update |
| `0x40000` | Allow swimming | Out of combat, an actor that can walk and swim enters water only with it ([navigation](../ai/navigation.md#search)) |
| `0x100000` | Ignore combat | A combat package does not replace this one |
| `0x200000` | Weapons unequipped | The actor puts its weapon away |
| `0x800000` | Weapon drawn | The actor holds its weapon drawn |
| `0x8000000` | No combat alert | No reader is known |

- **Door flags.** The game looks at the doors within 5,000 units in the loaded cells. It unlocks a
  door that the actor owns, or whose owner faction has the actor at the needed rank. The actor
  must be a member at rank 0 or more, also when the door asks for no rank. A door has
  only its own owner, or on a load door the linked door's; a door with no owner stays locked. The
  door on the other side of a load door is unlocked too. A dead actor unlocks nothing.
- **Offers services and continue if the player is near (`0x1` and `0x200`).** The game reads
  these two bits only together, on the running copy, and acts only when both are set:
  - They work on a package that runs in a cell the actor owns. The cell's owner is then the
    actor's own `NPC_` base, or a faction in which the actor has the needed rank. A cell without its
    own owner takes that of its encounter zone.
  - While the actor stays at the High [AI process level](../ai/ai-process-levels.md), so near the
    player, the flag ends nothing and the package goes on. When the actor goes to the Middle High
    level, the package ends once and the actor picks again. That happens when the player goes
    away, and also when the actor comes up from a lower level. The pick is an ordinary one, so
    the same package can win and start again from its beginning. A package of the game's own kind
    21 is not ended this way.
  - The game has a package of its own making that stays with the player and looks at them. It is
    given after a greeting, during a talk, and for a follower's order. Its radius is 200 for the
    order and 3,000 otherwise, and it copies the weapon drawn bit of the package it covers. Most
    actors take it only at certain steps. The two bits remove that limit.
  - While that package runs over one with both bits, in a cell the actor owns and with a clear line
    of sight to its target, its follow step gets no path. So a shopkeeper stays at the counter and
    turns the head to the player.
- **Always sneak.** Each update of an actor that is not the player sets whether it sneaks, and
  changes its stance at once when that differs. Out of combat it sneaks when a script forces it,
  when its running package has the flag, or when it is the player's teammate (a follower) and the
  player sneaks. In combat the combat state alone decides. So the actor stands up on the first
  update under a package without the flag.
- **Ignore combat.** The actor stays in combat, but its combat behaviour waits while the
  package runs. It goes on under a package without the flag.

#### Weapon flags

The flags are always those of the package that runs now, with the changes of the present branch.

**Weapon drawn.** At each update of an actor at the High
[AI process level](../ai/ai-process-levels.md), the game looks for a reason to hold the weapon:

- the actor is in combat, whatever the flags say;
- its package has the flag;
- it is a follower within `fAIDistanceTeammateDrawWeapon` (2,000) of a player with a drawn weapon,
  and has no other special duty;
- the game itself asks for it, such as during a warning after a crime.

With a reason, the actor draws, but only while its sit state is 0 and no other special action runs.
Before that it equips its best weapon, but only when the right hand is empty. With no reason, it
puts a drawn weapon away in the same update. So the first High update under a package without the
flag sheathes. An actor with furniture recorded neither draws nor sheathes, and a dead one does
nothing.

At the Middle-low and Low levels there is no weapon work at each update, and none was found at
Middle-high. An actor that becomes High under a package with the flag draws.

**Weapons unequipped** acts at these moments:

- **A step of the tree starts.** The game makes the running flags again: the package's flags with
  the changes of that branch. With the flag, an actor that is not in combat and whose weapon is
  fully drawn sheathes it.
- **A Travel step ends at High.** The actor takes the items out of both hands, once for each Travel
  step, and most likely its ammunition too.
- **The game dresses the actor again**, also when its 3D is built. It leaves weapons out. Without the
  flag, every living NPC equips the weapon it picks and shows it sheathed, in combat or not.
- **A package without the flag replaces it.** The actor equips its best weapon at once, in the
  update of the pick, also at Middle-high. A package that a scene gives most likely does not do
  this. For example, the first prisoner at the Helgen block carries a battleaxe. His packages have
  the flag, the scene that walks him to the block gives one without it, and he shows no axe.
- **Combat starts** without the ignore combat flag. The actor equips its best weapon.

Example: a guard's patrol has weapon drawn, and his next package is a sandbox without it. He
sheathes at his first update in the sandbox. When he already sits then, he keeps the weapon as it
is.

### Flags the game sets or ignores

The game sets `0x2`, `0x800`, `0x8000`, and `0x10000` itself while a package runs. Nothing reads
`0x10`, `0x20`, `0x100`, `0x1000`, or the wear sleep outfit flag `0x20000000`, so a package puts no
outfit on. No reader is known for `0x8` and `0x8000000`. The use of `0x4000`, `0x80000`,
`0x400000`, `0x1000000`, `0x2000000`, `0x4000000`, and `0x10000000` is not known.

### Preferred speed

The byte applies only with flag `0x2000`: 1 is jog, 2 is run, 3 is fast walk, and every other
value walks. One vanilla record holds 255, and its flag is clear. Without the flag the actor
walks; a dialogue package runs. A record with a form version below 21 always runs.

### Interrupt override and interrupt flags

The override byte is 0 in most records and 4 in combat packages. A procedure runs during
combat only when the byte is 4; any other package waits. The game uses 1 for a spectator, 2 for
observing a dead body, and 3 for a guard warning in the packages it makes itself.

Each interrupt flag allows one behaviour. The behaviour is blocked while the bit is clear.

| Bit | Behaviour |
| --- | --- |
| `0x1` | Hellos to the player |
| `0x2` | Random conversations |
| `0x4` | Observe combat |
| `0x8` | Greet a corpse |
| `0x10` | Reactions to the player's actions |
| `0x20` | Friendly fire comments |
| `0x40` | Aggro radius: a clear bit makes the actor ignore the warn and attack radius |
| `0x80` | Idle chatter |
| `0x200` | World interactions |

No use of `0x100` is known.

An actor without a package has its [aggro radius](../ai/aggro-radius.md) on. A package that the game
makes itself starts with every interrupt flag set. Most of them, such as follow, talk, and the
aggro radius warning, then take the flags of the actor's own package. Pursue, wait, and the dragon
landing keep every flag [likely].

## PSDT: schedule, 12 bytes

| Offset | Type | Meaning |
| --- | --- | --- |
| 0 | int8 | Month. -1 is any; otherwise starts at 1 |
| 1 | int8 | Weekday. -1 is any; 0 Sundas to 6 Loredas; 7 to 10 are groups |
| 2 | int8 | Day of the month. 0 is any; otherwise starts at 1 |
| 3 | int8 | Start hour. -1 is any |
| 4 | int8 | Start minute. -1 is the start of the hour |
| 5 | 3 bytes | Skipped |
| 8 | uint32 | Duration in game minutes |

The weekday groups are: weekdays (1 to 5), weekends (0 and 6), Morndas/Middas/Fredas, and
Tirdas/Turdas.

A window includes its start and excludes its end. A window that crosses midnight matches on
both sides of midnight. Day 0 of the game clock is a Sundas, as in vanilla.

## PKCU and public data

`PKCU` is 12 bytes: input count, template `PACK` FormID, and version.

Public data is a list. Each entry is an `ANAM` type name (zstring) followed by a value
field. After the values, repeated `UNAM` bytes give each value its index.

| Type name | Value field | Value |
| --- | --- | --- |
| Bool | `CNAM` uint8 | Boolean |
| Int | `CNAM` int32 | Integer |
| Float, ObjectList | `CNAM` float32 | Float |
| Location | `PLDT`, 12 bytes | Kind, value, radius |
| SingleRef, TargetSelector | `PTDA`, 12 bytes | Kind, value, count or distance |
| Topic | `TPIC` FormID or a `PDTO` pair | Topic FormID |

Location kinds (`PLDT`):

| Kind | Place | Value |
| --- | --- | --- |
| 0 | Near a reference | The reference |
| 1 | In a cell | The cell |
| 2 | Near the place where the package started | |
| 3 | Near the actor's editor location | |
| 4 | An object | The base object. The search is near the actor |
| 5 | An object type | The type number, as in the target list below |
| 6 | Near a linked reference | The keyword of the link |
| 7 | At the package location | |
| 8 | A reference alias | The alias ID in the package's owner quest |
| 9 | A location alias | The alias ID |
| 10 | A reference of the interrupt | 0 threat, 1 dead actor, 2 guarded place, 3 trespasser |
| 11 | A data input of the template | The input's index |
| 12 | Near the actor itself | |

The game turns kinds 0, 1, 2, 3, 6, 8, 9, 11, and 12 into a place. Kinds 4, 5, 7, and 10 give
no place, and the test whether a reference is in the package's location is false for them. A
procedure may still read kind 4 or 5 itself: kind 4 then searches within the package's radius,
or within `fAIAcquireObjectDistance` (4,000) without one. xEdit names kinds 10 and 11
"Unknown". Vanilla uses kinds 0, 1, 2, 3, 6, 8, 9, 11, and 12.

- Kind 1 ignores the radius.
- Kinds 2 and 3 use a radius of at least `fAIDistanceRadiusMinLocation` (100).
- Kind 6 reads the links (`XLKR`) of the actor that runs the package, also one that a script set. It
  takes the first link with exactly the keyword of the `PLDT`, or the link without a keyword when the
  `PLDT` names none. It follows one link only, and never falls back to another link. Without a link
  there is no place, and a procedure that needs one fails at that step.
- A procedure looks up a kind 6 reference when it starts and then keeps it, so the place follows the
  reference. A link changed by a script counts at the next start, or when the old reference is gone.
  The test whether the actor is in the package's location reads the link each time.
- Kind 9 is near the world location marker of the location in the alias, the `LCTN` field `MNAM`. It
  is not "anywhere in the location": the place is the marker's interior cell, or its worldspace, and
  the radius counts from the marker, flat. The height limit is the larger of 100 and the radius. The
  location need not be loaded. A Travel to it ends near the marker.
- Kinds 8 and 9 fall back to the actor itself, with the `PLDT` radius, when the package has no
  owner quest or the alias is missing or empty. Kind 9 also does so when the location has no marker,
  or its marker is not in memory. The step does not fail. In the install 419 of 766 locations have a
  marker, so this is common. Only `CR01BeastPackage` (radius 500) and `BYOHAdoption_FamilyPetGoHome`
  (radius 2,048) use kind 9, and both are sandboxes.
- Kind 11 asks the data input with that index for a reference, with the actor, the package, and
  the owner quest. The place is near that reference, with the `PLDT` radius. An input with no
  reference gives no place.

Target kinds (`PTDA`):

| Kind | Target | Value |
| --- | --- | --- |
| 0 | A reference | The reference |
| 1 | An object | The base object, with a count |
| 2 | An object type | The type number |
| 3 | A linked reference | The keyword of the link |
| 4 | A reference alias | The alias ID, in the package's quest |
| 5 | A reference of the interrupt | As location kind 10, and 4 is the combat target |
| 6 | The actor itself | |

A procedure input that names one reference resolves every kind the same way:

- Kind 0 gives the stored reference, 3 the linked reference with the keyword, and 4 the alias.
- Kinds 5 and 6 give the actor that runs the package.
- Kinds 1 and 2 give nothing. An input never searches for an object.

A target selector input reads its kind per procedure:

- For the shout of a Shout procedure, kinds 1 and 0 name the form, and kinds 5 and 6 name nothing
  ([Shouts](../magic/shouts.md#an-npc-shout)).
- For [UseWeapon](../ai/use-weapon-procedure.md) and Eat, kind 6 means the item in the actor's hand.
- For [Guard](../ai/guard-procedure.md#who-is-an-intruder), a selector without a value means any
  actor.

Only the package's own target searches for kind 1. A package's own target lies outside its data
inputs, and no `PACK` field holds one. Of the 7,633 `PACK` records in `Skyrim.esm`, `Update.esm`,
`Dawnguard.esm`, `HearthFires.esm`, `Dragonborn.esm`, `ccBGSSSE001-Fish.esm`, and
`ccBGSSSE025-AdvDSGS.esm`, none has a single-reference input of kind 1 either. The packages that the
game makes itself have an own target. It is a reference or an object type, with one exception: a
command that orders an actor to use a named weapon gives kind 1, with the weapon as the object. A
saved package of that sort keeps its kind. So with the vanilla data this search most likely never
runs. The search:

- covers a radius of 5,000 units, a value of the game program, not of `Skyrim.esm`;
- in an interior looks at every reference of the actor's cell;
- in an exterior starts at the actor's grid cell and goes out ring by ring through the loaded
  cells, skipping cells too far away;
- takes the first reference in that order whose base, or the base it was levelled from, is the
  object, at a straight distance under 5,000. It is not the nearest one;
- skips deleted references, but not disabled ones, and skips the actor itself and dead actors;
- gives the player when the object is the player's base.

"Is this reference the target?" tests: kind 6 matches only the actor that runs the package,
kind 2 matches every reference, and kinds 5 and 7 match none.

Kind 7 has no handler in the game. In a [Find](../ai/find-procedure.md) the object types match:

| Number | What matches |
| --- | --- |
| 0 | Everything |
| 1, 2, 3, 4, 5 | Activator, armour, book, container, door |
| 6, 7, 8 | Ingredient, light, miscellaneous item |
| 9 | Flora, and a tree with an ingredient |
| 10 | Furniture |
| 11, 12, 13 | Any weapon, ammunition, key |
| 14 | Any potion, poison, or food |
| 15 | Food: a potion or ingredient record that is food |
| 16, 17 | Both the same: any weapon, armour, or ammunition. The editor calls them "all combat wearable" and "all wearable" |
| 18 | Nothing. The editor calls it "no weapon" |
| 19 | Melee weapon, also fists |
| 20 | Bow, crossbow, or staff |
| 21 | Any spell |
| 22, 23, 24 | Spell that is aimed, touch, or on oneself |
| 25 | An actor |
| 26, 27 | Furniture that is a bed, or a chair |
| 28 | Shout |

## Procedure tree

After `XNAM`, a template lists its branches. Each branch starts with an `ANAM` branch
type. Its conditions, `PRCB` root data (branch count and flags), `PNAM` procedure type,
`FNAM` success flag, `PKC2` data input indexes, `PFO2` flag overrides, and `PFOR` follow.
`PFOR` has no explained layout. The game runs this tree
([package schedules](../ai/package-steps.md#procedure-tree)).

After the branches come the template's own data inputs. Each one is a `UNAM` index, a `BNAM` name,
and a 4-byte `PNAM` public flag. The game uses neither the name nor the flag while it runs; they
serve the editor. A short procedure name such as `Sit` is also 4 bytes.

No procedure needs to read an input. Several inputs of the vanilla templates work only through the
conditions of a branch, such as "Player must be detected?" of a
[force greet](../ai/force-greet-procedure.md#the-template). So the inputs of the procedures alone do
not show all that a package does.

## Events

`POBA`, `POEA`, and `POCA` open the begin, end, and change events. Each has an `INAM`
idle and a `PDTO` topic. `SCHR`, `SCDA`, `SCTX`, `QNAM`, and `TNAM` there are left over
from older Creation Kit versions. xEdit marks them unused, and the game does not use them.

`PDTO` is 8 bytes: a uint32 type and a value. Type 0 holds a `DIAL` FormID. Type 1 holds a
four-character dialogue subtype code. 32 vanilla force-greet packages use `HELO`, which means the
actor's normal greeting ([force greet](../ai/force-greet-procedure.md#the-line)).
[Package events](../ai/package-events.md) says when each event runs and what it does.

## Skipped fields

The header also holds the idle animations (`IDLF`, `IDLC`, `IDLT`, `IDLA`), the combat
style (`CNAM`), and the owner quest (`QNAM`).

An actor's combat style comes from the first of these that has one: a combat style set on the
reference itself, the `CNAM` of the package it runs now, then the `NPC_` `ZNAM` through its
template. So a package's style counts only while that package is current; nothing stores it
on the actor. Some packages the game builds from another package copy its combat style. An actor
with none of the three gets `DefaultCombatstyle`
([combat style records](combat-style.md#actors)).

## Whiterun example

The packages of Ysolda, Belethor, Hulda, and Heimskr, with every template they reach, are 21
`PACK` records. Together they use these fields:
`ANAM BNAM CIS2 CITC CNAM CTDA EDID FNAM INAM PDTO PKC2 PKCU PKDT PLDT PNAM POBA POCA POEA
PRCB PSDT PTDA SCHR UNAM VMAD XNAM`.

Their header conditions use `GetDisabled` (function 35) three times, `GetKeywordDataForLocation`
(606) once, and `GetVMQuestVariable` (629) once. The last two belong to the siege of Whiterun.
Function 629 reads a `Conditional` variable of the quest's script, and 606 reads
the keyword data a script stored with `SetKeywordData`, 0 until one does. So the siege scripts
decide when the jail package can be picked. `GetDisabled` decides whether Heimskr uses the home
package or the camp package.
