---
type: Subsystem
title: Condition functions on world state
description: The condition functions that read fights, references, packages, crime,
  relationships, equipment, motion, spells, and locations, and where OpenSky's answer
  differs from the game.
tags: [engine, conditions, runtime]
---

# Condition functions on world state

This page continues [condition functions](condition-functions.md). The same rules
hold: "stored" is the index in the plugin, and the Creation Kit number is 4096 higher. A
function whose snapshot is missing fails with a reason; it never guesses. Indices and
parameter types come from xEdit `wbDefinitionsTES5.pas`. The meaning of each function comes
from its Creation Kit wiki page under <https://ck.uesp.net/wiki/>.

Where OpenSky lacks the system a function asks about, the function answers what the engine
does model. Each such answer is listed below.

## Combat actions

`GetWantBlocking` (0), `IsWeaponMagicOut` (101), `IsFleeing` (329), `IsBlocking` (569),
`GetAttackState` (574), `IsAttacking` (672), `IsPowerAttacking` (673), `IsStaggered` (701),
`IsRecoiling` (702), and `GetKnockedStateEnum` (725) read what the actor's body does in a
fight. The combat loop fills this for NPCs, and the melee state for the player.

- `GetAttackState` codes follow the
  [Creation Kit wiki](https://ck.uesp.net/wiki/GetAttackState). The player's bow shot gives
  9 while nocking and drawing, 10 at full draw, and 12 on the release frame. This mapping is
  not yet confirmed in the game. A shield or weapon bash gives 6 for its whole length. After
  the contact frame, the swing's combo window gives 4 (next attack)
  ([melee combat](melee-combat.md#combos)).
- `IsPowerAttacking` is 1 during the player's power attack. OpenSky has no knock-down while
  alive, and `IsRecoiling` is 0. `GetKnockedStateEnum` is 0, the standing state.
- `IsWeaponMagicOut` is 1 when a weapon or a spell is drawn. The player's draw follows its
  own clips. An NPC draws when it starts to fight or search, and sheathes when that ends. Each
  takes 0.5 seconds, in which the NPC is drawing or sheathing
  ([unverified values](unverified-values.md)). A draw also waits while the NPC's graph
  reports `IsEquipping`, its own output while the equip clip plays, for at most 2 more seconds.
  The NPC starts no attack or cast before the draw ends, nor while its graph reports
  `IsAttackReady` false ([when an attack may start](actor-graphs.md#when-an-attack-may-start)).
  The game does not read `IsEquipping` for this; OpenSky holds the draw on it because the node
  that writes `IsAttackReady` does not run during the draw. The weapon counts as out while drawn
  or sheathing, as for the player. The script read `IsWeaponDrawn` gives the same answer, and
  `openskycli game state actors` shows the state as `weapon`.
- `IsCombatTarget` (513) is 1 when the run-on fights the parameter actor.
  `GetCombatTargetHasKeyword` (707) tests the keywords of the actor the run-on fights: its base
  record's and its race's, as `HasKeyword` does on an actor. With no target it is 0.

## Reference state

`GetLocked` (5), `GetOpenState` (157), `GetInContainer` (624), `IsUnlockedDoor` (718), and
`DoesNotExist` (726) read the plugin placement plus runtime changes.

- `GetOpenState` answers 1 open or 3 closed. OpenSky has no opening or closing phase, so 2
  and 4 never occur. The `GetOpenState` native answers the same.
- `GetInContainer` is always 0. An item inside a container is a count, not a placed
  reference.
- `GetIsObjectType` (432) takes xEdit's `wbFormTypeEnum` (0 `ACTI`, 3 `CONT`, 4 `DOOR`,
  13 `NPC_`, 22 `FURN`, and more) and tests the record type of the base form. A base type
  that the record index does not hold, such as `STAT`, fails as unavailable.
- `IsCarryable` (487) is 1 when the base is an item record: `WEAP`, `ARMO`, `BOOK`, `INGR`,
  `MISC`, `ALCH`, `KEYM`, `AMMO`, `SLGM`, `SCRL`, or `APPA`. A light can be carried only when
  its `DATA` flag says so. The record index does not hold that flag, so a `LIGH` base fails
  as unavailable.

## Packages

`GetIsCurrentPackage` (161), `GetWithinPackageLocation` (325), `IsNullPackageData` (611), and
`GetNumericPackageData` (612) read the package the actor runs now. Package data is indexed by
its `UNAM` index. An actor that runs no package has no data, so each data function reads 0.

- `GetSleeping` (49) is 3, "is sleeping", while the sleep procedure runs, and 0 otherwise.
  OpenSky has no lie-down or wake-up phase, so 1, 2, and 4 never occur.
- `GetOffersServicesNow` (255) does not read the package. It is 1 while the actor has a vendor
  faction with a buy and sell list ([offers services](vendor-factions.md#offers-services)).
- `GetAllowWorldInteractions` (503) reads the `PKDT` interrupt flag bit 9, "World
  Interactions" (xEdit `wbPKDTInterruptFlags`).
- `GetCurrentAIProcedure` (143) answers a number for the procedure the actor runs. The CK
  wiki says the numbers are not known (<https://ck.uesp.net/wiki/GetCurrentAIProcedure>), so
  they were read in the [reference game](../tools/reference-game.md) (1.7.104), through the
  bridge's `condition` line on actors in Whiterun:

  | Procedure | Answer |
  | --- | --- |
  | Travel, and Sit (also while seated) | 17 |
  | Sandbox, Sleep, Patrol | -1 |
  | No package: the player, an actor in combat | 0 |

  Every other procedure answers -1, OpenSky's choice. The one vanilla use, the idle
  `CheckCorpse`, asks for 6, which no measured procedure answered.

## Script-set actor state

These read what a native or the dialogue stored in the actor's
[script state](papyrus-script-state.md):

- `GetEquippedShout` (579) compares the shout `EquipShout` stored.
- `IsInFavorState` (635) reads `SetDoingFavor`.
- `GetTalkedToPC` (50) is set when the actor says any line to the player, a greeting
  included.
- `HasBeenEaten` (127) is set on the corpse by the feeding natives.
- `GetNoBleedoutRecovery` (694) reads `SetNoBleedoutRecovery`.
- `GetVampireFeed` (226), `GetCannibal` (227), and `GetCurrentShoutVariation` (676) are 0.
  Feeding plays no animation, so no actor is in the middle of it, and OpenSky shouts no
  variations.
- `IsUndead` (715) is 1 when the actor's race carries the keyword `ActorTypeUndead`.

## Mounts and flight

- `IsRidingMount` (327) is 1 for a rider on a saddle bone. A passenger on a cart rides no
  mount. `IsBeingRidden` (714) is 1 for the mount under such a rider.
- `IsPlayersLastRiddenMount` (339) is the horse the player sat on last, kept after they get
  off.
- `IsOnFlyingMount` (730) is 1 while the player sits on a dragon in the air
  ([riding](riding.md)).
- `IsHorseStolen` (282) is always 0. The Creation Kit wiki says the function does nothing
  (<https://ck.uesp.net/wiki/IsHorseStolen>).
- `GetFlyingState` (633) is the flight phase, 0 to 5 ([dragon flight](dragon-flight.md)).
  `CanFlyHere` (731) is 1 in an exterior. `GetIsCrashLandRequest` (646) and
  `GetIsHastyLandRequest` (647) are 1 while that dragon comes down with a crash or hasty landing
  ([landings](dragon-flight.md#landings)). The flying patrol and fast travel (732, 733)
  are 0: OpenSky has neither.

## Crime

- `GetAlarmed` (61), `IsTrespassing` (145), `IsActorAVictim` (314), and `GetArrestingActor`
  (657) read the crime state of the current frame.
- `GetArrestedState` (656) is 1 for the player while a guard confronts them.
- `GetTrespassWarningLevel` (144) counts the warnings the guard gave under its Guard
  package ([package schedules](package-schedules.md#guard)).
- `IsGuard` (125) and `CanPayCrimeGold` (497) use the same guard faction rule as the arrest
  dialogue ([crime](crime.md)).
- `GetDaysInJail` (499) is the length of the last sentence served.
- `IsOwner` (278) compares the run-on with the owner of the parameter reference.

## Relationships

- `GetShouldAttack` (66) uses the hostility rule of the combat loop.
- `ShouldAttackKill` (678) is 1 when the attack now starting would kill its target
  (<https://ck.uesp.net/wiki/ShouldAttackKill>). Combat answers it only while it weighs a kill
  move ([paired animations](paired-animations.md#kill-moves)); anywhere else it fails as
  unavailable.
- `IsInFriendStateWithPlayer` (638) is 1 when the relationship rank toward the player is
  at least 1 (Friend).
- `HasAssociationType` (258) takes an `ASTP` in parameter 2. `HasFamilyRelationship` (259)
  is true for any family association. `HasParentRelationship` (261) needs the association
  with the editor ID `ParentChild`, with the parameter as the parent.
- `GetLowestRelationshipRank` (616) is the lowest rank in any `RELA` that names the actor,
  and 0 with none.
- `GetPCInFaction` (132) and `GetInSharedCrimeFaction` (652) read faction membership.

## Equipment

- `GetEquippedItemType` (597) uses the casting-source codes of the Creation Kit page: 0
  nothing, 1 to 8 the weapon types, 9 spell, 10 shield, 11 torch, 12 crossbow.
- `GetReplacedItemType` (664) is 0. OpenSky keeps no replaced item.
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

- Angles are degrees in -180 to 180, rounded to a thousandth. A heading of 0 faces north
  (+Y) and grows clockwise, as a placement's Z rotation does.
- `GetMovementDirection` (589) answers 0 standing, 1 forward, 2 right, 3 back, 4 left. A
  body slower than 5 units per second stands. Otherwise `a` is the move's angle from the facing,
  0 straight ahead and growing clockwise, and the answer is `floor((a / 90 + 0.5) mod 4) + 1`:
  -45 to 45 degrees is 1, 45 to 135 is 2, 135 to 225 is 3, and 225 to 315 is 4. An exact 45
  degree boundary goes clockwise. For an AI actor the move is the direction its movement asks
  for, or else its root motion; for the player it is the stick or key input. Example: a strafe
  60 degrees right of the facing at 200 units per second answers 2.
- `GetPathingTargetAngleOffset` (620) and the current-speed angle read the next waypoint.
  The turn speed about Z is 0 once the actor faces its waypoint. X and Y are always 0.
- `IsMoving` (25) is 1 when `GetMovementDirection` is not 0.
- `GetMovementSpeed` (623) and `GetPathingCurrentSpeed` (683) both answer the body's speed in
  units per second.
- `IsPathing` (704) is 1 while the actor walks to a waypoint. `GetPathingTargetSpeed` (621) is
  the speed it walks there at, and 0 with no waypoint.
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

- `SpellHasKeyword` (596) reads the spell in a casting source. A spell has a keyword when
  any of its effects has it.
- `EPMagic_SpellHasKeyword` (693), `EPMagic_SpellHasSkill` (696), and `SpellHasCastingPerk`
  (713) read the spell a perk entry point is evaluated for, such as `Mod Spell Cost`. The
  spell's school is the magic skill of its costliest effect.
- `GetDisease` (39) is 1 when the actor knows a spell of type disease.
- `IsDualCasting` (627) is 1 while the actor runs a dual cast. The Creation Kit page adds that
  damage taken mid-cast makes it 0 until the next dual cast. OpenSky checks the caster's health
  each frame of a dual cast: any drop sets the cast's answer to 0, and the cast itself goes on.
- `EffectWasDualCast` (724) is 1 for an effect a dual cast applied. It is answered at apply time
  and in the per-second check of the effect's entry conditions.
- `IsWardState` (602) compares its parameter with the actor's ward state: 0 none, 1 absorbing,
  2 broken ([spell delivery](spell-delivery.md#defences) says where the values come from).
- `EPAlchemyGetMakingPoison` (500), `IsPoison` (721), and `EPAlchemyEffectHasKeyword` (501)
  read the brew in progress while Mod Alchemy Effectiveness runs ([alchemy](alchemy.md)).
  Outside a brew they fail as unavailable.

## Locations

- `GetDeadCount` (84) counts the dead references of one base form.
- `IsPlayerInRegion` (117) reads the regions of the cell the player stands in.
- `GetMapMarkerVisible` (491) is 1 when the marker reference is visible on the map.
- `IsLocationLoaded` (625) is 1 when the player stands inside the location or one of its
  children. Only the player's area is loaded in OpenSky.
- `LocationHasRefType` (563), `GetRefTypeAliveCount` (592), and
  `GetLocAliasRefTypeAliveCount` (601) read the location's `LCSR` references of a type.
  A reference counts as alive until its actor dies.

## Recorded events

Some functions ask about something that happened earlier. The engine records it on the form
when it happens, in the [script state](papyrus-script-state.md), and the function
reads it back.

- `IsKiller` (408) is 1 when the run-on killed the parameter actor. The ragdoll step records
  the killer when an actor dies.
- `GetFriendHit` (288) counts the player's blows on the run-on while it was not hostile.
  OpenSky never resets the count; the game's reset rule is not documented.
- `IsLastHostileActor` (674) is 1 when the run-on is the last actor that hit the player.
- `GetDestroyed` (203) and `GetDestructionStage` (470) read the state the destruction
  natives keep ([Papyrus destruction](papyrus-destruction.md)). An object no script
  damaged reads 0.

## Actor situation

- `IsOverEncumbered` (734) uses the fast-travel weight rule for the player. NPCs carry no
  weight limit in OpenSky, so they read 0.
- `GetGroupMemberCount` (415) counts the actors in the run-on's fight. OpenSky has no combat
  groups, so every NPC in combat counts as one group: the count of NPCs that fight now. The
  player counts as a group of 1, and an actor out of combat reads 0.
- `GetIsInjured` (645) is 1 when health is below the race's injured health share
  (<https://ck.uesp.net/wiki/GetIsInjured>).
- OpenSky models no attack types, item-use reactions, player actions, or bump reactions. So
  `IsAttackType` (697), `GetIsUsedItemType` (247),
  `GetPlayerAction` (305), `IsSmallBump` (274), and `GetLastBumpDirection` (642) read 0.
- `GetBribeSuccess` (654) and `GetIntimidateSuccess` (655) follow the
  [speech checks](speech-checks.md).

## Dialogue lines

`IsTalking` (141), `IsGreetingPlayer` (123), `GetDialogueEmotion` (434), and
`GetDialogueEmotionValue` (435) read the line the dialogue speaker says now. The coordinator
sets the line when the speaker greets the player or answers a topic, and clears it when the
response ends. An actor that is not the speaker reads 0. The emotion codes are the `TRDT`
emotion type (0 Neutral to 7 Puzzled, xEdit `wbEmotionTypeEnum`) and the emotion value.
OpenSky has no NPC-to-NPC talk, so only the player's partner can talk.

## Interface and player

- `MenuMode` (36) with parameter 0 is 1 while any menu is open. xEdit does not list the
  codes for single menu types, so any other parameter fails as unresolved.
- `IsPlayerMovingIntoNewSpace` (358) is 1 only while a loading screen shows, as the Creation
  Kit wiki page says.
