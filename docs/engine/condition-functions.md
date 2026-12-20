---
type: Subsystem
title: Condition functions
description: The condition functions OpenSky answers, their sources, and where OpenSky's
  answer differs from the documented one.
tags: [engine, conditions, runtime]
---

# Condition functions

These are the condition functions OpenSky can answer. How a list is evaluated is on
[condition evaluation](conditions.md). The `CTDA` layout is on
[conditions](../formats/conditions.md). The functions that read fights, equipment, motion,
crime, and locations are on [condition functions on world state](condition-functions-world.md).

"Stored" is the index in the plugin. The Creation Kit number is 4096 higher. Each function
reads one snapshot in the context. A function whose snapshot is missing fails with a reason;
it never guesses. Sources are the Creation Kit wiki function pages under
<https://ck.uesp.net/wiki/>, and xEdit's TES5 function table for parameter types.
`IsWeaponOut` and `GetCombatState` were read from the `creationkit.com` mirror through the
Wayback Machine (see `docs/tools/environment.md`).

## Registered functions

| stored | name | parameters | returns |
| --- | --- | --- | --- |
| 1 | `GetDistance` | reference | world units to the parameter |
| 14 | `GetActorValue` | actor-value index | current value |
| 18 | `GetCurrentTime` | none | game hour, 0 to 24; 4:30 am is 4.5 |
| 27 | `GetLineOfSight` | reference | 1 when the sight line is clear |
| 32 | `GetInSameCell` | reference | 1 when both stand in the same loaded cell |
| 35 | `GetDisabled` | none | 1 when the reference is disabled |
| 45 | `GetDetected` | actor | 1 when the run-on actor has detected the parameter |
| 46 | `GetDead` | none | 1 when the actor is dead |
| 47 | `GetItemCount` | item | how many the run-on holds |
| 48 | `GetGold` | none | how many `Gold001` the run-on holds |
| 56 | `GetQuestRunning` | `QUST` | 1 when the quest runs |
| 58 | `GetStage` | `QUST` | highest stage reached, 0 for none |
| 59 | `GetStageDone` | `QUST`, stage | 1 when that stage was visited |
| 60 | `GetFactionRankDifference` | `FACT`, actor | own rank minus the parameter actor's rank |
| 62 | `IsRaining` | none | 1 when the current weather is rainy |
| 65 | `GetLockLevel` | none | the reference's lock level ([locks](locks.md)) |
| 67 | `GetInCell` | `CELL` | 1 when the reference stands in that cell |
| 69 | `GetIsRace` | `RACE` | 1 when the actor's race matches |
| 70 | `GetIsSex` | 0 male, 1 female | 1 when the actor has that sex |
| 71 | `GetInFaction` | `FACT` | 1 when a member at rank 0 or above; rank -1 is a potential member |
| 72 | `GetIsID` | base object | 1 when the reference's base form matches |
| 73 | `GetFactionRank` | `FACT` | rank, -1 when not a member |
| 74 | `GetGlobalValue` | `GLOB` | the global's value |
| 75 | `IsSnowing` | none | 1 when the current weather is snowy |
| 77 | `GetRandomPercent` | none | integer 0 to 99 |
| 79 | `GetQuestVariable` | `QUST`, variable (`CIS2`) | the same read as `GetVMQuestVariable` |
| 80 | `GetLevel` | none | level; for the player, the character level |
| 91 | `GetIsAlerted` | none | 1 after a script called `SetAlert` |
| 102 | `IsTorchOut` | none | 1 when the actor holds a torch out |
| 103 | `IsShieldOut` | none | 1 when the actor holds a shield out |
| 130 | `GetPCIsRace` | `RACE` | 1 when the player's race matches |
| 131 | `GetPCIsSex` | 0 male, 1 female | 1 when the player has that sex |
| 136 | `GetIsReference` | reference | 1 when the run-on is that reference |
| 149 | `GetIsCurrentWeather` | `WTHR` | 1 when that weather is current or coming in |
| 159 | `GetSitting` | none | 0 not sitting, 2 getting ready to sit (also while the sit idle loads), 3 sitting, 4 getting ready to stand; never 1 |
| 162 | `IsCurrentFurnitureRef` | reference | 1 when the actor's recorded furniture is that reference, at any sit state |
| 163 | `IsCurrentFurnitureObj` | base form | 1 when the actor's recorded furniture has that base, or a base in that list |
| 170 | `GetDayOfWeek` | none | 0 Sundas to 6 Loredas |
| 182 | `GetEquipped` | item | 1 when the actor has it equipped |
| 185 | `IsSwimming` | none | 1 while the actor swims |
| 214 | `HasMagicEffect` | `MGEF` | 1 when a spell acting on the actor can apply that effect |
| 223 | `IsSpellTarget` | `SPEL`, `ALCH`, `INGR`, or `ENCH` | 1 when an effect from it acts on the actor |
| 237 | `GetIsGhost` | none | 1 after a script called `SetGhost` |
| 244 | `GetRestrained` | none | 1 after a script called `SetRestrained` |
| 248 | `IsScenePlaying` | `SCEN` | 1 while the scene plays |
| 249 | `IsInDialogueWithPlayer` | none | 1 when the player talks to this actor |
| 250 | `GetLocationCleared` | `LCTN` | 1 after a script called `SetCleared` |
| 263 | `IsWeaponOut` | none | 0 nothing drawn, 1 only fists, 2 weapon in a hand |
| 264 | `HasSpell` | `SPEL` | 1 when the actor knows the spell |
| 266 | `IsPleasant` | none | 1 when the current weather is pleasant |
| 277 | `GetBaseActorValue` | actor-value index | base value, without modifiers |
| 286 | `IsSneaking` | none | 1 while the actor sneaks |
| 289 | `IsInCombat` | none | 1 while fighting or searching |
| 300 | `IsInInterior` | none | 1 when the reference stands in an interior cell |
| 310 | `GetInWorldspace` | `WRLD` | 1 in an exterior cell of that worldspace |
| 313 | `GetPairedAnimation` | none | 1 while the actor plays either half of a paired animation |
| 323 | `GetCombatState` | none | 0 not in combat, 1 in combat, 2 searching |
| 332 | `IsInDangerousWater` | none | 1 while the actor's feet are under water whose `WATR` has flag 0x1 |
| 353 | `IsActor` | none | 1 when the run-on is an actor |
| 354 | `IsEssential` | none | 1 when the base record has the essential flag |
| 362 | `HasLinkedRef` | `KYWD` or null | 1 when an `XLKR` link has that keyword |
| 365 | `IsChild` | none | 1 when the actor's race has the child flag |
| 375 | `GetCrimeGoldViolent` | `FACT` or null | violent part of the bounty |
| 376 | `GetCrimeGoldNonviolent` | `FACT` or null | non-violent part of the bounty |
| 391 | `IsPC1stPerson` | none | 1 when the player uses the first-person camera; camera paths only |
| 402 | `IsBribedbyPlayer` | none | 1 after a script called `SetBribed` |
| 403 | `GetRelationshipRank` | reference | 4 Lover to -4 Archnemesis |
| 407 | `GetVATSValue` | member, value | member 4: units to the target; other members: 1 when equal to the value; camera paths only |
| 426 | `GetIsVoiceType` | `VTYP` or `FLST` | 1 when the actor's `VTCK` matches or is in the list |
| 430 | `GetHealthPercentage` | none | health over its maximum, 0 to 1 |
| 447 | `GetGraphVariableFloat` | variable name (`CIS1`) | the actor's float graph variable |
| 448 | `HasPerk` | `PERK` | 1 when the actor has the perk |
| 449 | `GetFactionRelation` | actor | 0 Neutral, 1 Enemy, 2 Ally, 3 Friend |
| 453 | `GetPlayerTeammate` | none | 1 after a script called `SetPlayerTeammate` |
| 459 | `GetCrimeGold` | `FACT` or null | bounty owed to the faction |
| 476 | `IsProtected` | none | 1 when the base record has the protected flag |
| 494 | `GetPermanentActorValue` | actor-value index | base plus permanent modifiers, without damage or temporary modifiers |
| 515 to 518 | `GetVATSRightAreaFree`, `GetVATSLeftAreaFree`, `GetVATSBackAreaFree`, `GetVATSFrontAreaFree` | none | units of free room on that side of the attacker; camera paths only |
| 522, 523 | `GetVATSRightTargetVisible`, `GetVATSLeftTargetVisible` | none | 1 when that side has room; camera paths only |
| 543 | `GetQuestCompleted` | `QUST` | 1 when the quest is completed |
| 550 | `IsSceneActionComplete` | `SCEN`, action | 1 when that action is done in this run |
| 555 | `HasLoaded3D` | none | 1 when the reference is in a loaded cell |
| 561 | `HasRefType` | `LCRT` | 1 when the reference has that location ref type |
| 566 | `GetIsAliasRef` | alias number | 1 when the reference fills that alias |
| 568 | `IsSprinting` | none | 1 while the actor sprints |
| 570 | `HasEquippedSpell` | casting source | 1 when that source holds a spell |
| 571 | `GetCurrentCastingType` | casting source | 0 constant, 1 fire and forget, 2 concentration |
| 572 | `GetCurrentDeliveryType` | casting source | 0 self, 1 contact, 2 aimed, 3 target actor, 4 target location |
| 576 | `GetEventData` | member, form or value | the story event's member ([story manager](story-manager.md)) |
| 580 | `IsBleedingOut` | none | 1 while the actor bleeds out; always 0 |
| 590 | `IsInScene` | none | 1 while a playing scene holds the actor |
| 594 | `GetIsFlying` | none | 1 while the actor flies ([dragon flight](dragon-flight.md)) |
| 606 | `GetKeywordDataForLocation` | `LCTN`, `KYWD` | the location's keyword data |
| 608 | `GetKeywordDataForAlias` | location alias, `KYWD` | the keyword data of the alias's location |
| 613 | `IsFurnitureAnimType` | animation type | 1 when the recorded furniture's `MNAM` type (sit 1, lie down 2, lean 4) is that type, at any sit state |
| 614 | `IsFurnitureEntryType` | entry | 1 when the recorded marker's entry points share a bit with it; needs the furniture's 3D |
| 629 | `GetVMQuestVariable` | `QUST`, variable (`CIS2`) | the quest script's variable |
| 630 | `GetVMScriptVariable` | reference, variable (`CIS2`) | the object script's variable |
| 631 | `IsEnteringInteractionQuick` | none | 1 during an instant entry: the quick flag is set and the sit state is 1 to 3 or 5 to 7 |
| 632 | `IsCasting` | none | 1 while a hand charges, is ready, or concentrates |
| 637 | `IsExitingInstant` | none | 1 while the instant-exit flag is set and the sit state is 0, 4, or 8; always 0 |
| 640 | `GetActorValuePercent` | actor-value index | current divided by maximum, 0 to 1 |
| 641 | `IsUnique` | none | 1 when the base record has the unique flag |
| 644 | `IsInFurnitureState` | animation type | 1 while seated (sit state 3, or in bed) on furniture of that `MNAM` type |
| 650 | `IsLinkedTo` | reference, `KYWD` or null | 1 when the run-on links to it |
| 651 | `GetKeywordDataForCurrentLocation` | `KYWD` | the keyword data of the run-on's location |
| 659 | `EPTemperingItemIsEnchanted` | none | 1 when the item a tempering recipe improves is enchanted |
| 675 | `GetGraphVariableInt` | variable name (`CIS1`) | the actor's graph variable |
| 681 | `EPMagic_IsAdvanceSkill` | actor-value index | 1 when the credited use trains that skill |
| 691 | `EPModSkillUsage_AdvanceObjectHasKeyword` | `KYWD` | 1 when the use's object has the keyword |
| 692 | `EPModSkillUsage_IsAdvanceAction` | action | 1 when the use's action matches (0 normal to 4 lockpick broken) |
| 698 | `IsAllowedToFly` | none | 1 after a script called `SetAllowFlying` |
| 699 | `HasMagicEffectKeyword` | `KYWD` | 1 when such an effect has that keyword |
| 700 | `IsCommandedActor` | none | 1 while a caster commands the actor; always 0 |
| 703 | `IsExitingInteractionQuick` | none | 1 while the quick flag is set and the sit state is 0, 4, or 8; always 0 |
| 719 | `IsHostileToActor` | actor | 1 when hostile to the parameter actor |

Keyword, form-list, and location functions, with their use count in the active load order:

| stored | name | uses | stored | name | uses |
| --- | --- | --- | --- | --- | --- |
| 560 | `HasKeyword` | 3,501 | 610 | `LocAliasHasKeyword` | 41 |
| 359 | `GetInCurrentLoc` | 1,590 | 372 | `IsInList` | 39 |
| 562 | `LocationHasKeyword` | 755 | 444 | `GetInCurrentLocFormList` | 17 |
| 567 | `GetIsEditorLocAlias` | 445 | 604 | `IsInSameCurrentLocAsRefAlias` | 7 |
| 360 | `GetInCurrentLocAlias` | 411 | 180 | `HasSameEditorLocAsRef` | 1 |
| 605 | `LocAliasIsLocation` | 232 | 603 | `IsInSameCurrentLocAsRef` | 0 |
| 565 | `GetIsEditorLocation` | 165 | 181 | `HasSameEditorLocAsRefAlias` | 150 |

`HasKeyword` and `IsInList` test the base object. On an actor, `HasKeyword` also tests the
keywords of its race, which is where `ActorTypeNPC` sits for a human. The keyword data
indexes the base types that carry `KWDA`: actors (`NPC_`, `RACE`), activators, furniture,
flora, and items. The Papyrus `Form.HasKeyword` reads the same data. Form lists expand nested
lists. Location checks walk the parent chain and stop on a loop.

## Script variables

`GetVMQuestVariable`, `GetQuestVariable`, and `GetVMScriptVariable` read a Papyrus variable.
`GetQuestVariable` (79) is the older name; xEdit gives it the same parameters, so OpenSky
answers it with the same read. The `CTDA` word
for parameter 2 is not a name. In `Skyrim.esm` every one of these conditions (4,584 and
91) carries a `CIS2` with the variable, for example `::MarkarthMarket_var`, the hidden
variable behind an auto property. The Creation Kit wiki says only `Int`, `Float`, and
`Bool` properties work, so OpenSky offers only those, with `Bool` as 0 or 1. A variable
that no live script instance declares fails as unavailable. `GetVMScriptVariable` reads
the object parameter 1 names, not the run-on reference.

## Script state

`GetIsGhost`, `GetIsAlerted`, `GetRestrained`, `IsBribedbyPlayer`, `GetPlayerTeammate`,
`IsAllowedToFly`, `GetLocationCleared`, and the three keyword-data functions read what a
Papyrus native stored ([script state](papyrus-script-state.md)). They answer exactly what
the matching native reads back: an unset flag is 0, and unset keyword data is 0. So a flag the
record sets but no script set reads 0, as `IsGhost` does. Keyword data is per location and
keyword; a parent location's data is not inherited, because no source says it is. With no
script runtime wired, every one fails as unavailable.

## Scenes

`IsSceneActionComplete` takes the action's `INAM` index, which the wiki calls the
"SceneActionID". A scene that does not play answers 0, because a new run starts with no
action done. The index is matched against each action's stored index, not its place in the
list, and the first match counts. An index no action has answers 0, and so does a missing scene.
`MQ101DragonAttackScene1` waits in one phase for action 48, which it does not have, so it rests
there until the next phase's stage condition is met.

`IsInScene` is true while a playing scene holds the actor, the same rule that keeps a held actor
out of a second scene ([dialogue](dialogue.md)).

## Places

`GetInCell`, `GetInWorldspace`, and `GetInSameCell` read the loaded cell that holds the
reference. A reference outside the loaded cells fails as unavailable. The wiki notes that
`GetInCell` needs an exact cell, not a name prefix as in older games. `GetInWorldspace` is 0
in an interior.

## References

- `GetIsReference` and `IsLinkedTo` accept a parameter that is not loaded: OpenSky resolves
  the FormID to its key, and `PlayerRef` means the player.
- `HasLinkedRef` and `IsLinkedTo` read `XLKR` as the plugin wrote it. A link a script sets at
  run time is not seen yet. A null keyword asks for the untagged link.
- `IsLinkedTo` has no wiki page. xEdit gives a reference and a keyword. OpenSky reads it as
  "the run-on links to the reference under the keyword". Vanilla uses it in quest alias
  conditions with an alias as the reference.
- `HasRefType` reads the reference's own `XLRT`, and every location that lists it under
  `LCSR` or `ACSR`, without the ones `RCSR` removes.

## Weather

The weather functions read the weather the sky is moving toward. The wiki says
`GetIsCurrentWeather` "will return true as soon as the weather starts transitioning into the
specified weather". `IsPleasant`, `IsRaining`, and `IsSnowing` read the `WTHR DATA`
classification ([weather](../formats/weather.md)). Indoors no weather runs, so they fail as
unavailable; the game keeps the outside weather.

## Inventory

`GetGold` counts `Gold001` (`Skyrim.esm` 0x0F). `GetItemCount`, `GetGold`, and `GetEquipped`
answer for any actor or container. The context copies in the player's items, and reads every
other holder from the inventory runtime when a condition asks, so a merchant's gold and a crate's
count are right without building a table for every holder each frame.

## Time, quests, and enable state

`GetDisabled` reads the runtime enable state first. Without one, it reads the
"initially disabled" flag in the REFR or ACHR header. A missing placement fails.

`GetCurrentTime` reads the game clock. With a clock, the clock wins ([game
clock](game-clock.md)).

`GetDayOfWeek` counts from the start date of a new game. UESP `Skyrim:Calendar`
(<https://en.uesp.net/wiki/Skyrim:Calendar>) says a new game starts on the 17th of Last Seed,
a Sundas. The Creation Kit page maps 0 to Sundas. A year has 365 days and no leap day. UESP
notes one case OpenSky does not copy: loading a save before a new game keeps that save's
weekday.

`GetStage` is the highest stage reached. `GetStageDone` is "this stage was visited"
([runtime state](runtime-state.md)). A stage index above the uint16 range answers 0,
because no such stage can exist. `GetQuestCompleted` follows the fixed behavior. The
Creation Kit wiki says it always returned 0 before patch 1.9.32.

## Actors

- `IsWeaponOut` documents 0, 1 (only fists out), and 2. A drawn actor with no weapon equipped
  in either hand reads 1, so an unarmed brawler is not armed. When nothing reads the actor's
  equipment, a draw reads 2.
- `GetCombatState` reads the combat phase: 0 when the actor has not noticed the player or
  gave up searching, 1 when fighting, 2 when searching. The player has no combat machine: it
  fights while any actor fights it, and searches while the actors that engage it only search.
  A dead actor is never in combat ([combat](combat.md)).
- `IsTorchOut` and `IsShieldOut` read what the left hand holds out. OpenSky draws no
  torch, and a shield comes out only with a drawn weapon. So an actor whose weapon is
  sheathed, or an NPC that is not fighting, holds nothing out and both return 0. An NPC
  in a fight has no tracked draw state, so both fail as unavailable. Vanilla idle markers
  test these two, for example the sweeping and warm-hands idles.
- `GetIsSex` reads the `ACBS` female flag after template inheritance through "use traits".
  For the player, it and `GetPCIsSex` read the race menu choice. `GetPCIsRace` ignores the
  run-on.
- `IsInCombat` is 1 while fighting and while searching, the two non-zero `GetCombatState`
  values. The wiki only says "currently in combat".
- `IsSneaking` reads the player's gait. No NPC gait is tracked, so an NPC fails as
  unavailable.
- `IsSprinting` and `IsSwimming` read the player's gait, like `IsSneaking`. An NPC fails as
  unavailable.
- `IsInDangerousWater` reads the water the player's last step found
  ([water physics](water-physics.md#dangerous-water)). An NPC fails as unavailable.
- `IsEssential`, `IsProtected`, and `IsUnique` read the `ACBS` flags 0x02, 0x800, and 0x20 of
  the actor's own `NPC_` record (UESP "Skyrim Mod:Mod File Format/NPC_"), not a template's.
  A script's `SetEssential` is not read here yet. The player fails as unavailable.
- `IsBleedingOut` reads the actor's bleedout state ([bleedout](ragdoll.md#bleedout)).
- `IsCommandedActor` returns 0. OpenSky has no commanded actors yet, and the `Actor` native of
  the same name answers the same.
- `IsChild` reads the race's `DATA` flag 0x04 (xEdit `dev-4.1.6`, `wbRACE_DATAFlags01`).
- `GetIsRace` compares the race the actor's values were derived from. An actor whose race
  is not known fails as unavailable.
- `GetPairedAnimation` is 1 for both actors of a paired animation until it ends
  ([paired animations](paired-animations.md#ending-a-pair)).
- `GetDead` reads the death flag, not health. The Creation Kit says: "This is more accurate
  than checking the actor's health because there are circumstances when the actor can die
  without losing all of their health."
- Actor-value functions take an index, not a FormID (xEdit `ptActorValue`). An index that
  OpenSky does not store fails as `unresolvedParameter`.
- `GetBaseActorValue` ignores modifiers, so a potion cannot meet a perk requirement. Perk
  requirements use it: `Armsman20` needs `GetBaseActorValue One-Handed >= 20`.

## Magic

- `HasMagicEffect` and `HasMagicEffectKeyword` return 1 "even if the spell-side conditions aren't
  met and the effect isn't actually active" (Creation Kit wiki). OpenSky counts the effects of
  every spell acting on the actor: the sources of its active effects, and the abilities, diseases
  and addictions it carries. A carried disease answers 1 while its effect is off.
- xEdit's casting sources are `Left`, `Right`, `Voice`, and `Instant`. OpenSky has two hands
  and no voice slot, so sources 2 and 3 fail as unavailable.
- A hand with no spell has no casting type or delivery, so those functions fail.
- `HasEquippedSpell` takes only a casting source. The Creation Kit says "There is no
  selectable parameter for the Spell ID". In vanilla, 34 of its 52 conditions leave the word
  zero, which is the left hand.

## Furniture

The furniture functions read how the actor uses a furniture marker. Only the idle runtime fills
this data, when a package seats an actor ([Idle runtime](idle-runtime.md#furniture)).
Every live context carries it, so a quest, a topic, and `Actor.GetSitState` read the same seat. A
context with no idle runtime fails with the furniture reason.

- The `GetSitting` values come from the Creation Kit wiki page "GetSitting". OpenSky uses 0 to 4:
  2 while the entry idle is picked, 1 while an NPC's sit idle still loads, 3 once it plays, and 4
  for one second after the actor gets up. The player and a bed or lean never read 1, as the wiki
  says. OpenSky plays no exit idle, so the second stands in for one. The mount values 11 to 14 are
  not used: the wiki says the game does not always return them, and `IsRidingMount` answers the
  same question.
- The parameter enums come from xEdit `wbDefinitionsTES5.pas`: animation type 1 Sit, 2 Lay,
  4 Lean; entry `0x10000` Front, `0x20000` Behind, `0x40000` Right, `0x80000` Left,
  `0x100000` Up. A NIF marker stores the same entry bits 16 places lower.
- `IsEnteringInteractionQuick` is 1 only during a dragon's instant entry onto its perch.
  `IsExitingInstant` and `IsExitingInteractionQuick` are always 0, because OpenSky has no quick
  or instant exit.
- `IsFurnitureAnimType`, `IsFurnitureEntryType`, `IsCurrentFurnitureRef`, and
  `IsCurrentFurnitureObj` read the seat, or else a recorded furniture. OpenSky records one only
  for a dragon whose Sit package heads for a perch; an NPC that walks to a chair has no record
  until it starts to sit. The type comes from the marker, which matches the `MNAM` type on the
  meshes checked.
- `IsCurrentFurnitureObj` compares the base of the furniture reference, resolved in its
  plugin's space, with the parameter.
- `GetGraphVariableInt` names its variable in `CIS1`. An NPC runs no live graph in OpenSky, so
  each of its variables reads 0; the furniture tree tests `bInJumpState` == 0 this way. The
  player's graph is not read yet, so the function fails for the player. `GetGraphVariableFloat`
  works the same way over float variables.
- While an actor sits, the furniture reference is the condition Target (run-on 1). The
  chopping block's idle tree runs `HasKeyword FurnitureExecutioner` on the Target, and only
  the block has that keyword.

## Factions and crime

- `GetFactionRelation` returns the Creation Kit order: 0 Neutral, 1 Enemy, 2 Ally, 3 Friend.
  The `XNAM` reaction word uses Ally 0, Friend 1, Neutral 2, Enemy 3. OpenSky maps each case.
- For a non-member, the console `GetFactionRank` returns -1. The Papyrus
  `Actor.GetFactionRank` returns -2, because -1 is a real rank. OpenSky does both.
- `GetFactionRankDifference` counts a non-member as -1. The wiki gives neither this value
  nor the order; the order follows its sentence ("the current actor and target actor").
- A pair with no `RELA` record and no script rank has no answer. Acquaintance (rank 0) is a
  real rank, so OpenSky does not assume it ([relationships](../formats/relationships.md)).
- `IsHostileToActor` has no Creation Kit page. xEdit gives the name and parameter.
  `Actor.pex` declares `bool IsHostileToActor(Actor akActor) native`. OpenSky answers with
  the same hostility rules the combat loop uses.
- `GetCrimeGold` is always the player's bounty, whatever actor it runs on. A null faction asks
  about the run-on actor's crime faction, and about the hold where the actor stands when it has
  none. The Creation Kit wiki: "Returns the player's current crime gold. Uses the crime gold from
  the calling actor's crime faction unless the factionID is specified"
  (<https://ck.uesp.net/wiki/GetCrimeGold>). A guard's arrest line runs it on the guard. No crime
  data, an unknown faction, or no faction at all fails. The violent and non-violent parts add up
  to it ([crime](crime.md)).

Not registered on purpose: `GetIsInFactionList` is not in xEdit's table. Four `GetPC*`
faction functions (193, 195, 197, 199) need records of expulsion and faction crimes that
OpenSky does not keep.
