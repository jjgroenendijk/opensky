---
type: Game Behaviour
title: Condition functions
description: The condition functions the game defines, their sources, and what each one answers.
tags: [engine, conditions, runtime]
---

# Condition functions

How a list is evaluated is on [condition evaluation](conditions.md). The `CTDA` layout is on
[conditions](../formats/conditions.md). The functions that read fights, equipment, motion, crime,
and locations are on [condition functions on world state](condition-functions-world.md). The
functions that follow a state of an actor, such as rest or a knockdown, are on [condition functions
on actor states](condition-functions-states.md).

"Stored" is the index in the plugin. The Creation Kit number is 4096 higher. Sources are the
Creation Kit wiki function pages under <https://ck.uesp.net/wiki/>, and xEdit's TES5 function
table for parameter types. `IsWeaponOut` and `GetCombatState` were read from the `creationkit.com`
mirror through the Wayback Machine.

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
| 62 | `IsRaining` | none | 1 when rain falls by the weather's flag and its fade values ([weather](#weather)) |
| 65 | `GetLockLevel` | none | the reference's lock level ([locks](../world/locks.md)) |
| 67 | `GetInCell` | `CELL` | 1 when the reference stands in that cell |
| 69 | `GetIsRace` | `RACE` | 1 when the actor's race matches |
| 70 | `GetIsSex` | 0 male, 1 female | 1 when the actor has that sex |
| 71 | `GetInFaction` | `FACT` | 1 when a member at rank 0 or above; rank -1 is a potential member |
| 72 | `GetIsID` | base object | 1 when the reference's base form matches |
| 73 | `GetFactionRank` | `FACT` | rank, -1 when not a member |
| 74 | `GetGlobalValue` | `GLOB` | the global's value |
| 75 | `IsSnowing` | none | 1 when snow falls by the same rule ([weather](#weather)) |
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
| 159 | `GetSitting` | none | 0 not sitting, 2 getting ready to sit (also while the sit idle loads), 3 sitting, 4 getting ready to stand; never 1 ([rest](condition-functions-states.md#rest-and-furniture)) |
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
| 266 | `IsPleasant` | none | the share of pleasant weather, 0 to 1 ([weather](#weather)) |
| 277 | `GetBaseActorValue` | actor-value index | base value, without modifiers |
| 286 | `IsSneaking` | none | 1 while the actor sneaks, and neither swims nor rides |
| 289 | `IsInCombat` | none | 1 while fighting or searching |
| 300 | `IsInInterior` | none | 1 when the reference stands in an interior cell |
| 310 | `GetInWorldspace` | `WRLD` | 1 in an exterior cell of that worldspace |
| 313 | `GetPairedAnimation` | none | 1 while the actor plays either half of a paired animation |
| 323 | `GetCombatState` | none | 0 not in combat, 1 in combat, 2 searching |
| 332 | `IsInDangerousWater` | none | 1 while at least 1 % of the actor's height is under water and the water type of its own cell has flag 0x1 ([water](condition-functions-states.md#sneaking-sprinting-and-water)) |
| 353 | `IsActor` | none | 1 when the run-on is an actor |
| 354 | `IsEssential` | none | 1 when the base record has the essential flag |
| 362 | `HasLinkedRef` | `KYWD` or null | 1 when an `XLKR` link has that keyword |
| 365 | `IsChild` | none | 1 when the actor's race has the child flag |
| 375 | `GetCrimeGoldViolent` | `FACT` or null | violent part of the bounty |
| 376 | `GetCrimeGoldNonviolent` | `FACT` or null | non-violent part of the bounty |
| 391 | `IsPC1stPerson` | none | 1 when the player uses the first-person view, on any run-on; 0 during a kill camera |
| 402 | `IsBribedbyPlayer` | none | 1 after a script called `SetBribed` |
| 403 | `GetRelationshipRank` | reference | 4 Lover to -4 Archnemesis |
| 407 | `GetVATSValue` | member, value | member 4: units to the target; other members: 1 when equal to the value. The condition is false with no kill camera running |
| 426 | `GetIsVoiceType` | `VTYP` or `FLST` | 1 when the actor's `VTCK` matches or is in the list |
| 430 | `GetHealthPercentage` | none | health over its maximum, 0 to 1 |
| 447 | `GetGraphVariableFloat` | variable name (`CIS1`) | the float variable of the run-on's graph ([graph variables](#graph-variables)) |
| 448 | `HasPerk` | `PERK` | 1 when the actor has the perk |
| 449 | `GetFactionRelation` | actor | 0 Neutral, 1 Enemy, 2 Ally, 3 Friend |
| 453 | `GetPlayerTeammate` | none | 1 after a script called `SetPlayerTeammate` |
| 459 | `GetCrimeGold` | `FACT` or null | bounty owed to the faction |
| 476 | `IsProtected` | none | 1 when the base record has the protected flag |
| 494 | `GetPermanentActorValue` | actor-value index | base plus permanent modifiers, without damage or temporary modifiers |
| 515 to 518 | `GetVATSRightAreaFree`, `GetVATSLeftAreaFree`, `GetVATSBackAreaFree`, `GetVATSFrontAreaFree` | none | units of free room on that side of the run-on actor ([free room](#free-room-and-kill-cameras)) |
| 522, 523 | `GetVATSRightTargetVisible`, `GetVATSLeftTargetVisible` | reference | a distance, 0 to 320 units ([free room](#free-room-and-kill-cameras)) |
| 543 | `GetQuestCompleted` | `QUST` | 1 when the quest is completed |
| 550 | `IsSceneActionComplete` | `SCEN`, action | 1 when that action is done in this run |
| 555 | `HasLoaded3D` | none | 1 when the reference is in a loaded cell |
| 561 | `HasRefType` | `LCRT` | 1 when the reference has that location ref type |
| 566 | `GetIsAliasRef` | alias number | 1 when the reference fills that alias |
| 568 | `IsSprinting` | none | 1 while the actor sprints |
| 570 | `HasEquippedSpell` | casting source | 1 when that source holds a chosen spell; the enchantment of a held item does not count |
| 571 | `GetCurrentCastingType` | casting source | 0 constant, 1 fire and forget, 2 concentration; an empty source makes the condition false |
| 572 | `GetCurrentDeliveryType` | casting source | 0 self, 1 contact, 2 aimed, 3 target actor, 4 target location; an empty source makes the condition false |
| 576 | `GetEventData` | member, form or value | the story event's member ([story manager](../quests/story-manager.md)) |
| 580 | `IsBleedingOut` | none | 1 while the actor bleeds out ([when](condition-functions-states.md#knock-state-recoil-stagger-and-bleedout)) |
| 590 | `IsInScene` | none | 1 while a playing scene holds the actor |
| 594 | `GetIsFlying` | none | 1 while the actor flies ([dragon flight](../world/dragon-flight.md)) |
| 606 | `GetKeywordDataForLocation` | `LCTN`, `KYWD` | the location's keyword data |
| 608 | `GetKeywordDataForAlias` | location alias, `KYWD` | the keyword data of the alias's location |
| 613 | `IsFurnitureAnimType` | animation type | 1 when the recorded marker's type (sit 1, lie down 2, lean 4) is that type, at any sit state |
| 614 | `IsFurnitureEntryType` | entry | 1 when the recorded marker's entry points share a bit with it; needs the furniture's 3D |
| 629 | `GetVMQuestVariable` | `QUST`, variable (`CIS2`) | the quest script's variable |
| 630 | `GetVMScriptVariable` | reference, variable (`CIS2`) | the object script's variable |
| 631 | `IsEnteringInteractionQuick` | none | 1 only while the game puts the actor straight onto furniture or a mount ([exits](condition-functions-states.md#quick-and-instant-exits)) |
| 632 | `IsCasting` | none | 1 while a hand charges, is ready, or concentrates |
| 637 | `IsExitingInstant` | none | 1 in the moment an instant exit from furniture is picked ([exits](condition-functions-states.md#quick-and-instant-exits)) |
| 640 | `GetActorValuePercent` | actor-value index | current divided by maximum, 0 to 1 |
| 641 | `IsUnique` | none | 1 when the base record has the unique flag |
| 644 | `IsInFurnitureState` | animation type | 1 while seated (sit state 3, or in bed) on a furniture marker of that type |
| 650 | `IsLinkedTo` | reference, `KYWD` or null | 1 when the run-on links to it |
| 651 | `GetKeywordDataForCurrentLocation` | `KYWD` | the keyword data of the run-on's location |
| 659 | `EPTemperingItemIsEnchanted` | none | 1 when the item a tempering recipe improves is enchanted |
| 675 | `GetGraphVariableInt` | variable name (`CIS1`) | the int variable of the run-on's graph ([graph variables](#graph-variables)) |
| 681 | `EPMagic_IsAdvanceSkill` | actor-value index | 1 when the credited use trains that skill |
| 691 | `EPModSkillUsage_AdvanceObjectHasKeyword` | `KYWD` | 1 when the use's object has the keyword |
| 692 | `EPModSkillUsage_IsAdvanceAction` | action | 1 when the use's action matches (0 normal to 4 lockpick broken) |
| 698 | `IsAllowedToFly` | none | 1 after a script called `SetAllowFlying` |
| 699 | `HasMagicEffectKeyword` | `KYWD` | 1 when such an effect has that keyword |
| 700 | `IsCommandedActor` | none | 1 while a caster commands the actor |
| 703 | `IsExitingInteractionQuick` | none | 1 in the moment a quick exit is picked ([exits](condition-functions-states.md#quick-and-instant-exits)) |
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
keywords of its race, which is where `ActorTypeNPC` sits for a human. Form lists expand nested
lists.

## Script variables

`GetVMQuestVariable`, `GetQuestVariable`, and `GetVMScriptVariable` read a Papyrus variable.
`GetQuestVariable` (79) is the older name; xEdit gives it the same parameters. The `CTDA` word
for parameter 2 is not a name. In `Skyrim.esm` every one of these conditions (4,584 and
91) carries a `CIS2` with the variable, for example `::MarkarthMarket_var`, the hidden
variable behind an auto property. The Creation Kit wiki says only `Int`, `Float`, and
`Bool` properties work. `GetVMScriptVariable` reads
the object parameter 1 names, not the run-on reference.

## Scenes

`IsSceneActionComplete` takes the action's `INAM` index, which the wiki calls the
"SceneActionID". A scene that does not play answers 0, because a new run starts with no
action done. The index is matched against each action's stored index, not its place in the
list, and the first match counts. An index no action has answers 0, and so does a missing scene.
`MQ101DragonAttackScene1` waits in one phase for action 48, which it does not have, so it rests
there until the next phase's stage condition is met.

`IsInScene` is true while a playing scene holds the actor, the same rule that keeps a held actor
out of a second scene ([dialogue](../dialogue/runtime.md)).

## Places

`GetInCell`, `GetInWorldspace`, and `GetInSameCell` read the loaded cell that holds the
reference. The wiki notes that
`GetInCell` needs an exact cell, not a name prefix as in older games. `GetInWorldspace` is 0
in an interior.

## Weather

- `GetIsCurrentWeather` (149) compares only the incoming, or settled, weather. The wiki says it
  "will return true as soon as the weather starts transitioning into the specified weather". A form
  list works too.
- `IsPleasant` (266) and `IsCloudy` (267) answer a share from 0 to 1. It is the transition share for
  the incoming weather, when that has the flag, plus 1 minus that share for the outgoing weather,
  when that has the flag. The flags are the `WTHR DATA` classification
  ([weather](../formats/weather.md)).
- `IsRaining` (62) and `IsSnowing` (75) answer 0 or 1. One of these must hold:
  - the incoming weather has the flag, and the share is above its "precipitation begin fade in"
    value;
  - the outgoing weather has the flag, and the share is still below its "precipitation end fade out"
    value.
- `GetCurrentWeatherPercent` (148) is the transition share, 0 to 1. It is 1 when nothing changes.
- `GetWindSpeed` (147) is the sky's current wind. The condition is false when there is no sky.

In a normal interior the game chooses no weather and does not move the transition. The functions
keep answering for the last outdoor weather, frozen. After the player goes out, the frozen values
still answer until the first sky update. In that update the share is cut to at most 1 ([after an
interior](../sky/weather.md#after-an-interior-with-no-sky)).

In an interior that shows the sky, weather runs, changes, and answers as outside, but the wind is
updated only when the interior uses the full sky. Before any weather is picked, the weather
functions answer 0.

## Inventory

`GetGold` counts `Gold001` (`Skyrim.esm` 0x0F).

## Time, quests, and enable state

`GetDayOfWeek` takes `GameDaysPassed`, cuts it to a whole number, and answers the rest after
dividing by 7. 0 is Sundas. The date is not used. How the count starts, also in a new game after a
loaded save, is on [the game clock](../world/game-clock.md#the-weekday).

`GetStage` is the highest stage reached. `GetStageDone` is "this stage was visited". The
Creation Kit wiki says `GetQuestCompleted` always returned 0 before patch 1.9.32.

## Actors

- `IsWeaponOut` documents 0, 1 (only fists out), and 2.
- `GetCombatState` reads the combat phase: 0 when the actor has not noticed the player or
  gave up searching, 1 when fighting, 2 when searching. A dead actor is never in combat.
- `IsInCombat` is 1 while fighting and while searching, the two non-zero `GetCombatState`
  values. The wiki only says "currently in combat".
- `IsEssential`, `IsProtected`, and `IsUnique` read the `ACBS` flags 0x02, 0x800, and 0x20 of
  the actor's own `NPC_` record (UESP "Skyrim Mod:Mod File Format/NPC_"), not a template's.
- `IsChild` reads the race's `DATA` flag 0x04 (xEdit `dev-4.1.6`, `wbRACE_DATAFlags01`).
- `GetDead` reads the death flag, not health. The Creation Kit says: "This is more accurate
  than checking the actor's health because there are circumstances when the actor can die
  without losing all of their health."
- Actor-value functions take an index, not a FormID (xEdit `ptActorValue`).
- `GetBaseActorValue` ignores modifiers, so a potion cannot meet a perk requirement. Perk
  requirements use it: `Armsman20` needs `GetBaseActorValue One-Handed >= 20`.

## Magic

- `HasMagicEffect` and `HasMagicEffectKeyword` return 1 "even if the spell-side conditions aren't
  met and the effect isn't actually active" (Creation Kit wiki).
- `HasEquippedSpell` takes only a casting source. The Creation Kit says "There is no
  selectable parameter for the Spell ID". In vanilla, 34 of its 52 conditions leave the word
  zero, which is the left hand.

### Casting sources

The numbers are 0 Left, 1 Right, 2 Voice, and 3 Instant, the names of xEdit. The player and NPCs
follow the same rules.

| Function | Reads | Empty source |
| --- | --- | --- |
| 570 `HasEquippedSpell` | the chosen spell; the enchantment of a held item does not count | 0 |
| 571 `GetCurrentCastingType` | the spell being cast now, else the chosen spell | condition false for every operator |
| 572 `GetCurrentDeliveryType` | the chosen spell only | condition false for every operator |
| 596 `SpellHasKeyword` | the chosen spell | 0 |
| 597 `GetEquippedItemType` | hands only; Voice and Instant answer 0 | 0 |

- **The chosen spell.** Equipping fills only the left and right hand. An equipped power or shout is
  stored in another place, not in the Voice source. So 570 and 596 answer 0 for Voice and Instant,
  and 572 fails. Only the console equip command can name another source.
- **During a shout,** 571 with Voice sees the spell of the word, because that spell is being cast.
  For Instant it most likely sees a spell while one is cast through that source.

The source that casts is another thing:

| Source | Used by |
| --- | --- |
| Hand | Spells, staffs (most likely), and scrolls held in the hand |
| Voice | Shouts, and powers used with the shout key |
| Instant | `Spell.Cast` and `Scroll.Cast` from an actor, potions and food, weapon poison and arrow effects, explosion effects, spells that perks add |
| None of the actor's | A trap, which most likely casts by itself |

## Furniture

- The `GetSitting` values come from the Creation Kit wiki page "GetSitting". The mount values 11
  to 14 are not always returned by the game, the wiki says.
- The parameter enums come from xEdit `wbDefinitionsTES5.pas`: animation type 1 Sit, 2 Lay,
  4 Lean; entry `0x10000` Front, `0x20000` Behind, `0x40000` Right, `0x80000` Left,
  `0x100000` Up. A NIF marker stores the same entry bits 16 places lower.
- The type comes from the marker in the furniture's mesh.
- The chopping block's idle tree runs `HasKeyword FurnitureExecutioner` on the Target, and only
  the block has that keyword.

## Factions and crime

- Four functions read marks between the player and the parameter faction. They need no run-on, no
  faction gives 0, and the player does not need to be a member:

  | Stored | Name | Asks | What sets it |
  | --- | --- | --- | --- |
  | 193 | `GetPCExpelled` | the player is expelled | the script `SetPlayerExpelled`, or a console command |
  | 195 | `GetPCFactionMurder` | the player murdered a member | only a console command was found |
  | 197 | `GetPCEnemyofFaction` | the player is an enemy | the engine, after crimes such as assault and murder; also scripts and the console |
  | 199 | `GetPCFactionAttack` | the player attacked a member | only a console command was found |

  So a real murder or attack does not raise 195 or 199, as far as was found. The enemy mark ends 24
  game hours after it was set: it is cleared when somebody asks after that time. Some factions have
  no time limit; which ones is not known. The other marks stay until they are cleared by the same
  means. A save keeps all four as faction changes. No function here asks about theft.
  `GetPCInFaction` (132) is the membership test.
- `GetFactionRelation` returns the Creation Kit order: 0 Neutral, 1 Enemy, 2 Ally, 3 Friend.
  The `XNAM` reaction word uses Ally 0, Friend 1, Neutral 2, Enemy 3.
- For a non-member, the console `GetFactionRank` returns -1. The Papyrus
  `Actor.GetFactionRank` returns -2 for an actor that was never a member. After a removal it returns
  -1 for an actor that is not Unique ([faction ranks](papyrus-faction-natives.md#faction-ranks)).
- `GetFactionRankDifference` counts a non-member as -1. The wiki gives neither this value
  nor the order; the order follows its sentence ("the current actor and target actor").
- Acquaintance (rank 0) is a real rank ([relationships](../formats/relationships.md)).
- `IsHostileToActor` has no Creation Kit page. xEdit gives the name and parameter.
  `Actor.pex` declares `bool IsHostileToActor(Actor akActor) native`.
- `GetCrimeGold` is always the player's bounty, whatever actor it runs on. A null faction asks about
  the run-on actor's crime faction. The Creation Kit wiki: "Returns the player's current crime gold.
  Uses the crime gold from the calling actor's crime faction unless the factionID is specified"
  (<https://ck.uesp.net/wiki/GetCrimeGold>). The violent and non-violent parts add up to it
  ([crime](../crime/bounty.md)).

`GetIsInFactionList` is not in xEdit's table, and the game has no function of that name.

## Linked references

`HasLinkedRef` (362), `IsLinkedTo` (650), and the linked-reference run-on read one list of links
that the game keeps per reference.

- There is one link per keyword. A new link with the same keyword replaces the old one, and setting
  nothing removes it. A null keyword means the link without a keyword.
- Scripts can only read links. The game has no `SetLinkedRef`, and no shipped script calls one.
- The game sets one kind of link while it runs: a quest alias that creates its object at or in
  another alias. The new object gets a link without a keyword to that alias. The quest removes this
  link at its end and sets it again after a load. A link also goes when its target is deleted. Links
  are most likely not saved by themselves.
- `IsLinkedTo` answers 1 when the run-on has no such link and the parameter reference is none. An
  empty alias counts as none ([the other reference](conditions.md#the-other-reference)).

## Graph variables

`GetGraphVariableFloat` (447) and `GetGraphVariableInt` (675) read the animation graph of the run-on
itself. Any reference with a graph works, not only actors.

- A dead actor gives its graph's last value while it is loaded.
- A rider gives the rider's graph, not the mount's.
- The player gives the graph of the view in use, first or third person.
- With no graph, an unknown name, or an actor that is not loaded, the answer is 0, with no error.

## Free room and kill cameras

The free-room functions (515 to 518) and the target-visible functions (522, 523) work at any time,
on any actor, not only for a kill camera.

- 515 to 518 cast a ray of 10,000 units from the actor, 48 units above its position
  (`fVATSSmartCameraCheckHeight`), to the right, left, back, or front. The answer is the distance to
  the first hit. With no hit it is a huge number, about 3.4 x 10^38.
- 522 and 523 look at a target reference. A null parameter means the
  [other reference](conditions.md#the-other-reference), as in the vanilla camera paths. The answer
  is 0 only when that is missing too, or when the run-on is no actor. The game steps
  sideways up to 5 times, 64 units each (`fVATSSmartCameraCheckStepDistance`), and looks at the
  target from each spot. It stops at the first blocked spot. The answer is the last clear distance:
  0, 64, 128, 192, 256, or 320. It is not 1. A thing that blocks only the last 15 % of the way does
  not count. An actor blocks only within 256 units.
- `GetVATSValue` (407) with no kill camera running makes the condition false, whatever the operator.
