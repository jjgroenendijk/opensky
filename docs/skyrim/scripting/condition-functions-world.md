---
type: Game Behaviour
title: Condition functions on world state
description: The condition functions that read fights, references, packages, crime, relationships, equipment, motion, spells, and locations, and what each one answers.
tags: [engine, conditions, runtime]
---

# Condition functions on world state

This page continues [condition functions](condition-functions.md). The same rules
hold: "stored" is the index in the plugin, and the Creation Kit number is 4096 higher. Indices and
parameter types come from xEdit `wbDefinitionsTES5.pas`. The meaning of each function comes
from its Creation Kit wiki page under <https://ck.uesp.net/wiki/>.

Rest, the current procedure, knock states, sneaking, bumps, feeding, and shouts are on [condition
functions on actor states](condition-functions-states.md).

## Combat actions

`GetWantBlocking` (0), `IsWeaponMagicOut` (101), `IsFleeing` (329), `IsBlocking` (569),
`GetAttackState` (574), `IsAttacking` (672), `IsPowerAttacking` (673), `IsStaggered` (701),
`IsRecoiling` (702), and `GetKnockedStateEnum` (725) read what the actor's body does in a
fight.

- `GetAttackState` codes follow the
  [Creation Kit wiki](https://ck.uesp.net/wiki/GetAttackState). The player's bow shot gives
  9 while nocking and drawing, 10 at full draw, and 12 on the release frame. This mapping is
  not yet confirmed in the game. A shield or weapon bash gives 6 for its whole length. After
  the contact frame, the swing's combo window gives 4 (next attack)
  ([melee combat](../combat/melee.md#combos)).
- `IsPowerAttacking` is 1 during a power attack. The values of `GetKnockedStateEnum`, `IsRecoiling`,
  and `IsStaggered` are on [actor
  states](condition-functions-states.md#knock-state-recoil-stagger-and-bleedout).
- `IsWeaponMagicOut` is 1 when a weapon or a spell is drawn. It and `GetAttackState` are 0 once the
  actor's 3D is gone. `IsFleeing` also works for an actor that is [not
  loaded](condition-functions-unloaded.md).
- `IsCombatTarget` (513) is 1 when the run-on fights the parameter actor.
  `GetCombatTargetHasKeyword` (707) is 1 when any target of the run-on's combat group has the
  keyword, tested as `HasKeyword` does on an actor. With no target it is 0.

## Reference state

`GetLocked` (5), `GetOpenState` (157), `GetInContainer` (624), `IsUnlockedDoor` (718), and
`DoesNotExist` (726) read the plugin placement plus runtime changes.

- `GetOpenState` answers 1 open, 2 opening while the "Open" animation plays, 3 closed, and 4 closing
  while the "Close" animation plays. Only activators, containers, and doors answer, load doors
  included. Everything else answers 0. 2 and 4 need loaded 3D with both an "Open" and a "Close"
  sequence. Without them, or without 3D, the answer is 1 or 3 only.
- `GetLocked` on a load door without a lock of its own reads the lock of the door on the other side.
- `GetInContainer` is 1 when the game still keeps the reference and its item now lies in exactly the
  container or actor of the parameter. Kept means that it is persistent, held by an alias, or used
  by a script. Otherwise it is 0.
- `GetIsObjectType` (432) takes xEdit's `wbFormTypeEnum` (0 `ACTI`, 3 `CONT`, 4 `DOOR`,
  13 `NPC_`, 22 `FURN`, and more) and tests the record type of the base form.
- `IsCarryable` (487) is 1 when the base is an item record: `WEAP`, `ARMO`, `BOOK`, `INGR`,
  `MISC`, `ALCH`, `KEYM`, `AMMO`, `SLGM`, `SCRL`, or `APPA`. A light can be carried only when
  its `DATA` flag says so.

## Packages

`GetIsCurrentPackage` (161), `GetWithinPackageLocation` (325), `IsNullPackageData` (611), and
`GetNumericPackageData` (612) read the package the actor runs now. Package data is indexed by
its `UNAM` index. An actor that runs no package has no data, so each data function reads 0.

- `GetWithinPackageLocation` has a place test of its own. The distance is flat, from the actor's own
  position. Near a reference the radius is at least 100 for an actor, whatever the reference is.
  Near the package start or the editor location it is the radius of the input, with no minimum. The
  height limit is the larger of 100 and the radius. Example: 70 units from an X marker with radius
  50 counts as within.
- `GetCurrentAIPackage` (110) is the number of an old package type, or 0 with no package. It is -1 for
  a normal package of a plugin.
- `GetSleeping` (49) follows the [phases of a
  rest](condition-functions-states.md#rest-and-furniture), not the procedure.
- `GetOffersServicesNow` (255) does not read the package. It is 1 while the actor has a vendor
  faction with a buy and sell list ([offers services](../items/vendor-factions.md#offers-services)).
- `GetAllowWorldInteractions` (503) reads the `PKDT` interrupt flag bit 9, "World
  Interactions" (xEdit `wbPKDTInterruptFlags`).
- `GetCurrentAIProcedure` (143) answers -1 while a package from a plugin runs and 17 when it is
  done. The other numbers come from packages that the game makes itself ([the current
  procedure](condition-functions-states.md#the-current-procedure)).

## Script-set actor state

These read what a native or the dialogue stored on the actor:

- `GetEquippedShout` (579) compares the shout `EquipShout` stored.
- `IsInFavorState` (635) reads `SetDoingFavor`.
- `GetTalkedToPC` (50) is set when the actor says any line to the player, a greeting
  included.
- `HasBeenEaten` (127) is set on the corpse by the feeding natives.
- `GetNoBleedoutRecovery` (694) reads `SetNoBleedoutRecovery`.
- `GetVampireFeed` (226) and `GetCannibal` (227) are for the player only
  ([feeding](condition-functions-states.md#feeding)). `GetCurrentShoutVariation` (676) answers -1,
  0, 1, or 2 ([shouts](condition-functions-states.md#shouts-and-hand-items)).
- `IsUndead` (715) is 1 when the actor has the keyword `ActorTypeUndead`, tested as `HasKeyword`
  does, or while a spell reanimates it, whatever its race.

## Mounts and flight

- `IsRidingMount` (327) is 1 for a rider on a saddle bone. A passenger on a cart rides no
  mount. `IsBeingRidden` (714) is 1 for the mount under such a rider.
- `IsPlayersLastRiddenMount` (339) is the horse the player sat on last, kept after they get
  off.
- `IsOnFlyingMount` (730) is 1 while the actor rides a mount whose race can fly, on the ground too
  ([riding](../world/riding.md)).
- `IsHorseStolen` (282) is always 0. The Creation Kit wiki says the function does nothing
  (<https://ck.uesp.net/wiki/IsHorseStolen>).
- `GetFlyingState` (633) is the flight phase, 0 to 5 ([dragon flight](../world/dragon-flight.md)).
  `CanFlyHere` (731) is 1 in an exterior. `GetIsCrashLandRequest` (646) and
  `GetIsHastyLandRequest` (647) are 1 while that dragon comes down with a crash or hasty landing
  ([landings](../world/dragon-flight.md#landings)).
- The flying patrol (732) and flying fast travel (733) functions are about the player's ridden
  dragon, whatever the run-on is. 732 is 1 while an order waits: a landing, a flight, or the return
  to the travel point. It ends when the player is less than 700 units (flat) from the travel point,
  which itself moves toward the player. 733 is 1 during a flight, also one without a map order. A
  new land order does not end it
  ([waiting orders](../world/dragon-riding.md#waiting-orders-and-the-travel-point)).

## Crime

- `GetAlarmed` (61), `IsTrespassing` (145), `IsActorAVictim` (314), and `GetArrestingActor`
  (657) read the crime state of the current frame.
- `GetArrestedState` (656) is 1 for the player while a guard confronts them.
- `GetTrespassWarningLevel` (144) counts the warnings an actor gave under its Guard package
  ([package schedules](../ai/package-schedules.md#guard)) or by its [aggro
  radius](../ai/aggro-radius.md). For a home owner it counts the spoken lines of the owner's
  trespass package. For anything else it is -1.
- `IsGuard` (125) and `CanPayCrimeGold` (497) use the same guard faction rule as the arrest
  dialogue ([crime](../crime/bounty.md)).
- `GetDaysInJail` (499) is the length of the last sentence served.
- `IsOwner` (278) compares the run-on with the owner of the parameter reference.

## Relationships

- `GetShouldAttack` (66) answers 100 or 0. It is 100 when the run-on is hostile to the parameter
  actor ([hostility](../ai/hostility.md)). It is 0 for the same actor twice. It is also 0 when the
  parameter actor fights and the run-on would join one of its foes: the run-on helps that foe, helps
  nobody that the foe fights, and attacks nobody in the foe's group.
- `ShouldAttackKill` (678) is 1 when the attack now starting would kill its target.
- `IsInFriendStateWithPlayer` (638) is 1 while the actor holds the [bribed or intimidated
  mark](../dialogue/speech-checks.md#the-mark), and for an actor with a Unique base whose
  relationship rank toward the player is at least 1 (Friend).
- `HasAssociationType` (258) takes an `ASTP` in parameter 2 and needs exactly that one. The order of
  the two actors does not matter. `HasFamilyRelationship` (259) reads the family flag of the `ASTP`.
- `HasParentRelationship` (261) is 1 when a `RELA` record has the run-on as its parent side and the
  parameter actor as its child side. It does not read the association type. Example: a boss is the
  "parent" of an employee. The script function of the same name does the same.
- `GetLowestRelationshipRank` (616) is the lowest rank in the `RELA` records that name the actor's
  base, and 0 with none. A rank from a script replaces that of the record. A pair that has only a
  rank from a script does not count.
- `GetInSharedCrimeFaction` (652) is 1 when both actors have the same crime faction, or when the
  parameter actor's one is in the shared crime list (`CRGR`) of the run-on's one. It is 0 when either
  is commanded or has no crime faction.

## Equipment

- `GetEquippedItemType` (597) uses the casting-source codes of the Creation Kit page: 0
  nothing, 1 to 8 the weapon types, 9 spell, 10 shield, 11 torch, 12 crossbow.
- `GetReplacedItemType` (664) answers the type a hand held before a change ([hand
  items](condition-functions-states.md#shouts-and-hand-items)).
- `HasBoundWeaponEquipped` (706) is 1 when the hand named by parameter 1, 0 left or 1 right,
  holds a weapon with the `WEAP` flags-2 bound weapon bit `0x2000`.
- `GetWeaponAnimType` (108) and `IsWeaponSkillType` (109) read the right-hand weapon's
  `DNAM`.
- `GetClothingValue` (41) adds the value of every worn apparel item.
- `WornHasKeyword` (682) and `WornApparelHasKeywordCount` (722) test worn items only.
- `GetKeywordItemCount` (465) counts every held item with the keyword.
- `IsWeaponInList` (398) is 1 when the right-hand weapon is in the `FLST`.

## Motion

`GetPos` (6), `GetVelocity` (446), and the path functions take an axis. `ptAxis` stores the
letter: 88 X, 89 Y, 90 Z.

- Angles are degrees in -180 to 180, rounded to a thousandth, except for the pathing-target
  functions below. A heading of 0 faces north (+Y) and grows clockwise, as a placement's Z
  rotation does.
- `GetMovementDirection` (589) answers 0 standing, 1 forward, 2 right, 3 back, 4 left. A
  body slower than 5 units per second stands. Otherwise `a` is the move's angle from the facing,
  0 straight ahead and growing clockwise, and the answer is `floor((a / 90 + 0.5) mod 4) + 1`:
  -45 to 45 degrees is 1, 45 to 135 is 2, 135 to 225 is 3, and 225 to 315 is 4. An exact 45
  degree boundary goes clockwise. Example: a strafe
  60 degrees right of the facing at 200 units per second answers 2.
- The pathing-target functions answer real values only while the game checks a list of
  movement idles, such as Path Start. At any other time they answer 0, even while the actor
  walks. They are `GetPathingTargetAngleOffset` (620), `GetPathingTargetSpeed` (621),
  `GetPathingTargetSpeedAngle` (622), `GetPathingCurrentSpeed` (683), and
  `GetPathingCurrentSpeedAngle` (684). An actor that is not in high process gives no value.
- Their angles are degrees from 0 to 360, growing clockwise; 360 itself can occur.
  - 620 about Z is, for Path Start, the path's direction where the actor stands minus its heading.
    Example: facing north with the path going west gives 270, and going east gives 90. For [Path
    End](../ai/path-animations.md#animation-at-the-end-of-a-path) it is the goal facing minus
    the direction of the path at its end, or minus the heading at the goal. About X it is 0;
    about Y it is minus the actor's roll.
  - 622 about Z is 0, because the target velocity points straight ahead.
  - 684 about Z is the direction of the actor's velocity measured from its own facing: 0 forward,
    90 right, 180 back, 270 left. A horse that walks straight ahead to the east gives 0.
  - A zero velocity points to 270, so a standing actor gives 270 for 684, and a target speed
    of 0 gives 270 for 622.
- `IsMoving` (25) is 1 when `GetMovementDirection` is not 0.
- `GetMovementSpeed` (623) answers the body's speed in units per second. During an idle check,
  `GetPathingCurrentSpeed` (683) answers the same, except for a Path End check on the way to the
  goal: there it is the walk or run speed the path asks for.
- `IsPathing` (704) is 1 while the actor walks to a waypoint. During an idle check,
  `GetPathingTargetSpeed` (621) is the walk or run speed of the actor's movement type for Path
  Start, and 0 for Path End.
- `GetHeadingAngle` (99) is the angle from the run-on's heading to the direction of the
  parameter reference, from −180 to 180.
- `GetWithinDistance` (639) takes the distance as a float in parameter 2. It is 1 when the
  distance is below it.
- `GetRelativeAngle` (584) is the run-on's rotation about the given axis minus the reference's
  rotation about it, wrapped into 0 to 360. It compares where the two face, not where they
  stand. Example: about Z, a victim that faces its attacker gives about 180, and one that shows
  its back gives about 0.
- `GetTargetHeight` (720) is the reference's height minus the run-on's, and 0 with no
  reference. `GetActivatorHeight` (680) is how far the other reference stands above the run-on.
- A null reference parameter of these functions means
  [the other reference](conditions.md#the-other-reference).

## Spells

- `SpellHasKeyword` (596) reads the chosen spell of a [casting
  source](condition-functions.md#casting-sources), so it finds one only for the two hands. A spell
  has a keyword when any of its effects has it.
- `EPMagic_SpellHasKeyword` (693), `EPMagic_SpellHasSkill` (696), and `SpellHasCastingPerk`
  (713) read the spell a perk entry point is evaluated for, such as `Mod Spell Cost`. The
  spell's school is the magic skill of its costliest effect.
- `GetDisease` (39) is 1 when the actor knows a spell of type disease.
- `IsDualCasting` (627) is 1 while the actor runs a dual cast. The Creation Kit page adds that
  damage taken mid-cast makes it 0 until the next dual cast.
- `EffectWasDualCast` (724) is 1 for an effect a dual cast applied.
- `IsWardState` (602) compares its parameter with the actor's ward state: 0 none, 1 absorbing,
  2 broken ([spell delivery](../magic/spell-delivery.md#defences) says where the values come from).
- `EPAlchemyGetMakingPoison` (500), `IsPoison` (721), and `EPAlchemyEffectHasKeyword` (501)
  read the brew in progress while Mod Alchemy Effectiveness runs ([alchemy](../items/alchemy.md)).

## Locations

- `GetDeadCount` (84) counts the deaths of one base form, the one the actors were [placed
  with](../items/leveled-lists.md#script-changes). A Papyrus `Reset` lowers the count of a
  Unique base only ([cell reset](../world/cell-reset.md#a-script-reset-of-one-actor)).
- `IsPlayerInRegion` (117) reads the regions of the cell the player stands in.
- `GetMapMarkerVisible` (491) is 1 when the marker reference is visible on the map.
- `IsLocationLoaded` (625) does not ask where the player stands. Each location counts its cells that
  are in memory:
  - A cell that is loaded adds 1 to its location and to every parent. When the cell is thrown out of
    memory, 1 is taken away. The answer is 1 while the count is above 0. So a parent is loaded when
    a child's cell is loaded, but a child is not loaded by its parent.
  - Interiors count too, and so does an attached area far from the player. A cell that the game only
    keeps in memory after the player left counts until it is thrown out.
  - A cell's location is that of its encounter zone, when the zone has one. Else it is the cell's
    own, else the worldspace's.
- `LocationHasRefType` (563), `GetRefTypeAliveCount` (592), and
  `GetLocAliasRefTypeAliveCount` (601) read the location's `LCSR` references of a type.
  A reference counts as alive until its actor dies.

## Recorded events

Some functions ask about something that happened earlier.

- `IsKiller` (408) is 1 when the run-on killed the parameter actor.
- `GetFriendHit` (288) counts the player's recent [friendly hits](#friendly-hits) on the run-on.
- `IsLastHostileActor` (674) is 1 when the run-on is the last actor that hit the player.
- `GetDestroyed` (203) and `GetDestructionStage` (470) read the state the destruction
  natives keep ([Papyrus destruction](papyrus-destruction.md)). An object no script
  damaged reads 0.

### Friendly hits

`GetFriendHit` answers the number of recent hits by the player on the run-on actor. There is no
parameter in use. A non-actor answers 0.

- A hit counts on an actor that is a friend or ally of the player, or commanded by the player, and
  is not already fighting the player. It is skipped when the held weapon has the "Non-hostile" flag.
  The amount of damage plays no part.
- Each counted hit lasts 10 real seconds. A hit less than 0.5 seconds after the last one is not
  added.
- The number of forgiven hits depends on the actor:

  | Actor | Not in combat | Fighting somebody else |
  | --- | --- | --- |
  | Friend | 0 | 4 (`iFriendHitCombatAllowed`) |
  | Ally, or commanded by the player | 3 | 1,000 |

- With 0 forgiven, the hit is not counted at all, and the actor reacts at once.
- With 1,000 forgiven, the old hits are wiped first, so the answer is 1. The same goes for an actor
  with "ignore friendly hits".
- A hit above the limit is counted too. After it comes the assault.
- The end of combat and a load do not clear the list. A save keeps it, without the entries older
  than 10 seconds. Each time is stored relative to the moment of the save, and a load sets it again
  from the new clock.

## Actor situation

- `IsOverEncumbered` (734) uses the fast-travel weight rule for the player, and is always 0 for an
  NPC ([weight](condition-functions-states.md#weight-player-actions-and-bumps)).
- `GetGroupMemberCount` (415) counts the actors in the run-on's fight.
- `GetIsInjured` (645) is 1 when health is below the race's injured health share
  (<https://ck.uesp.net/wiki/GetIsInjured>).
- `GetIsUsedItemType` (247) is 1 when the kind of the used object has the number of the parameter.
  The numbers are not the record type numbers: 0 activator, 1 armour, 2 book, 3 container, 4 door,
  5 ingredient, 6 light, 7 miscellaneous item, 8 static, 10 tree, 12 weapon, 13 NPC, 17 potion or
  food, 19 key, 20 ammunition, 21 flora, 22 furniture, and 97 soul gem. The vanilla idles use 17
  (`EatingRoot`, `DrinkingRoot`), 5 (`TableBarDrinkingRoot`), and 4 (`activateDoor`).
- `IsAttackType` (697) reads attack types. `GetPlayerAction` (305), `IsSmallBump` (274), and
  `GetLastBumpDirection` (642) are on [player actions and
  bumps](condition-functions-states.md#weight-player-actions-and-bumps).
- `GetBribeSuccess` (654) and `GetIntimidateSuccess` (655) follow the
  [speech checks](../dialogue/speech-checks.md).

## Dialogue lines

These functions work for every actor that speaks, not only for the speaker of the menu.

- `IsTalking` (141) is 1 while the actor speaks any line, also while its sound file loads. Talk
  between NPCs, scene lines, combat barks, idle chatter, and a script's `Say` all count. In the
  pause between two responses it is 0. A far actor answers the same way from its stored state.
- `IsGreetingPlayer` (123) is 1 while the actor speaks a line outside the conversation menu and its
  dialogue target is the player. A bark or idle line aimed at the player counts. A line to an NPC
  answers 0. It needs the High level.
- `GetDialogueEmotion` (434) is the emotion number of the last response, the `TRDT` emotion type (0
  Neutral to 7 Puzzled, xEdit `wbEmotionTypeEnum`). It is -1 when that response does not have the
  "use emotion animation" flag, and 0 for an actor that has not spoken. Most likely it is not
  cleared when a line ends. The end of a conversation sets the emotion and its value to 0.
- `GetDialogueEmotionValue` (435) is the value 0 to 100 of the same response. It has no -1 case.
- `IsInDialogueWithPlayer` (249) is 1 while the actor is the player's conversation partner, also in
  the pauses. Talk between NPCs, scenes, and barks answer 0. It is also 1 for a moment while the
  game tests which greeting the actor may say, so the conditions of a greeting see 1. A talking
  activator answers 1 while it is the speaker in the menu.

## Interface and player

- `MenuMode` (36) with parameter 0 is 1 while any menu is open.
- `IsPlayerMovingIntoNewSpace` (358) is 1 only while a loading screen shows, as the Creation
  Kit wiki page says.
