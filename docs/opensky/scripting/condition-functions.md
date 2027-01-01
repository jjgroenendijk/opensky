---
type: Subsystem
title: Condition functions
description: The condition functions OpenSky answers, and how it answers each one.
tags: [engine, conditions, runtime]
---

# Condition functions

What each function means is on [the Skyrim page](../../skyrim/scripting/condition-functions.md).
These are the condition functions OpenSky can answer. Each function
reads one snapshot in the context. A function whose snapshot is missing fails with a reason;
it never guesses.

## Registered functions

The keyword data
indexes the base types that carry `KWDA`: actors (`NPC_`, `RACE`), activators, furniture,
flora, and items. The Papyrus `Form.HasKeyword` reads the same data. Location checks walk the
parent chain and stop on a loop.

## Script variables

OpenSky answers `GetQuestVariable` with the same read as `GetVMQuestVariable`. It offers only `Int`,
`Float`, and `Bool`, with `Bool` as 0 or 1. A variable that no live script instance declares fails
as unavailable.

## Script state

`GetIsGhost`, `GetIsAlerted`, `GetRestrained`, `IsBribedbyPlayer`, `GetPlayerTeammate`,
`IsAllowedToFly`, `GetLocationCleared`, and the three keyword-data functions read what a
Papyrus native stored ([script state](papyrus-script-state.md)). They answer exactly what
the matching native reads back: an unset flag is 0, and unset keyword data is 0. So a flag the
record sets but no script set reads 0, as `IsGhost` does. Keyword data is per location and
keyword; a parent location's data is not inherited, because no source says it is. With no
script runtime wired, every one fails as unavailable.

## Scenes

`IsInScene` and `IsSceneActionComplete` follow the rules on the Skyrim page.

## Places

A reference outside the loaded cells fails as unavailable.

## References

- `GetIsReference` and `IsLinkedTo` accept a parameter that is not loaded: OpenSky resolves
  the FormID to its key, and `PlayerRef` means the player.
- `HasLinkedRef` and `IsLinkedTo` read the `XLKR` links of the placement. A null keyword asks for
  the untagged link. `QuestAliasResolution.createdLink` gives the link of an object that a quest
  alias created. It comes from the alias table, so it ends with the quest and a load brings it back.
  A link to a deleted reference does not count.
- `IsLinkedTo` has no wiki page. xEdit gives a reference and a keyword. OpenSky reads it as
  "the run-on links to the reference under the keyword". Vanilla uses it in quest alias
  conditions with an alias as the reference.
- `HasRefType` reads the reference's own `XLRT`, and every location that lists it under
  `LCSR` or `ACSR`, without the ones `RCSR` removes.

## Weather

`WeatherConditionResolution` holds the weather that comes, the one that leaves, and the share between
them. The weather runtime keeps them in an interior too, so the functions answer there
([weather](../sky/weather.md#an-interior-with-no-sky)). Before the first weather each function
answers 0.

## Factions

`GetPCExpelled`, `GetPCFactionMurder`, `GetPCEnemyofFaction`, and `GetPCFactionAttack` read marks in
the script state of the faction, so a save keeps them. The enemy mark also holds the game day it was
set, and counts for 24 game hours. The crime rules and `Faction.SetPlayerEnemy` set it.

## Inventory

`GetItemCount`, `GetGold`, and `GetEquipped`
answer for any actor or container. The context copies in the player's items, and reads every
other holder from the inventory runtime when a condition asks, so a merchant's gold and a crate's
count are right without building a table for every holder each frame.

## Time, quests, and enable state

`GetDisabled` reads the runtime enable state first. Without one, it reads the
"initially disabled" flag in the REFR or ACHR header. A missing placement fails.

`GetCurrentTime` reads the game clock. With a clock, the clock wins ([game
clock](../world/game-clock.md)).

A stage index above the uint16 range answers 0,
because no such stage can exist. `GetQuestCompleted` follows the fixed behavior.

## Actors

- A drawn actor with no weapon equipped in either hand reads 1 for `IsWeaponOut`, so an unarmed
  brawler is not armed. When nothing reads the actor's equipment, a draw reads 2.
- The player has no combat machine: it
  fights while any actor fights it, and searches while the actors that engage it only search
  ([combat](../combat/loop.md)).
- `IsTorchOut` and `IsShieldOut` read what the left hand holds out. A shield comes out only with a
  drawn weapon. So an actor whose weapon is sheathed, or an NPC that is not fighting, holds nothing
  out and both return 0. Vanilla idle markers test these two, for example the sweeping and
  warm-hands idles.
- `GetIsSex` reads the `ACBS` female flag after template inheritance through "use traits".
  For the player, it and `GetPCIsSex` read the race menu choice. `GetPCIsRace` ignores the
  run-on.
- `IsBleedingOut` reads the actor's bleedout state
  ([bleedout](../../skyrim/physics/ragdoll.md#bleedout)). The kneeling player sets the same state.
  The kill clears it.
- `IsSneaking` and `IsSprinting` of an NPC read the motion its graph shows. `IsInDangerousWater`
  samples the water at the feet when a condition asks, and takes the danger from the water type of
  the cell the actor stands in
  ([rules](../../skyrim/scripting/condition-functions-states.md#sneaking-sprinting-and-water)).
- `GetIsRace` compares the race the actor's values were derived from. An actor whose race
  is not known fails as unavailable.
- An actor outside the loaded cells is looked up when a condition asks for it. Its answer comes from
  its records, its stored changes, and the fixed values of [an actor that is not
  loaded](../../skyrim/scripting/condition-functions-unloaded.md).
- `GetPairedAnimation` is 1 for both actors of a paired animation until it ends
  ([paired animations](../animation/paired-animations.md#ending-a-pair)).
- An actor-value index that
  OpenSky does not store fails as `unresolvedParameter`.

## Magic

- `HasMagicEffect` and `HasMagicEffectKeyword` read the actor's list of active effects and test no
  state, as the script natives do
  ([the shared test](../../skyrim/scripting/papyrus-spell-natives.md#hasmagiceffect-and-the-dispel-natives)).
- Sources 2 and 3 hold no chosen spell, because a character readies spells in two hands. While a
  shout is voiced, `GetCurrentCastingType` with source 2 reads the spell of its word
  ([casting sources](../../skyrim/scripting/condition-functions.md#casting-sources)).
- A source with no spell has no casting type or delivery, so those functions fail.
- `GetCurrentAIProcedure` reads the packages the game makes itself from the state that stands for
  them: the stand after a talk or for a comment (11), a coward's flight (16), a watched fight (9), a
  found body (0 and 6), a pursuing guard (15), and the player's own feed (29 and 50).
  `GetVampireFeed` and `GetCannibal` read the same feed.

## Graph variables

A graph that stops while its actor stays loaded leaves its last variables behind, so a corpse and a
rider still answer. The player answers from the graph of the view in use. An animated object, such
as a door, answers from its own graph. Without a graph the answer is 0
([graph variables](../../skyrim/scripting/condition-functions.md#graph-variables)).

## Furniture

The furniture functions read how the actor uses a furniture marker. Only the idle runtime fills
this data, when a package seats an actor ([Idle runtime](../animation/idle-runtime.md#furniture)).
Every live context carries it, so a quest, a topic, and `Actor.GetSitState` read the same seat. A
context with no idle runtime fails with the furniture reason.

- OpenSky answers `GetSitting` 0, 2, 3, and 4: 2 while the entry idle is picked or an NPC's sit idle
  still loads, 3 once it plays, and 4 for one second after the actor gets up. `IsRidingMount`
  answers the question the mount values 11 to 14 would.
- An NPC that unloads, is disabled, falls, dies, or is moved away gives up its furniture at once by
  the instant exit, also while it still gets up. It then reads 0
  ([exits](../../skyrim/scripting/condition-functions-states.md#quick-and-instant-exits)).
- `IsEnteringInteractionQuick` is 1 only during a dragon's instant entry onto its perch.
- `IsFurnitureAnimType`, `IsFurnitureEntryType`, `IsCurrentFurnitureRef`, and
  `IsCurrentFurnitureObj` read the seat, or else a recorded furniture. OpenSky records one only
  for a dragon whose Sit package heads for a perch; an NPC that walks to a chair has no record
  until it starts to sit.
- `IsCurrentFurnitureObj` compares the base of the furniture reference, resolved in its
  plugin's space, with the parameter.
- `GetGraphVariableInt` names its variable in `CIS1`. `GetGraphVariableFloat`
  works the same way over float variables.
- While an actor sits, the furniture reference is the condition Target (run-on 1).

## Factions and crime

- OpenSky maps each `GetFactionRelation` case between the two orders.
- OpenSky answers both `GetFactionRank` forms.
- A pair with no `RELA` record and no script rank has no answer, so OpenSky does not assume
  Acquaintance.
- OpenSky answers `IsHostileToActor` with
  the same hostility rules the combat loop uses.
- A guard's arrest line runs `GetCrimeGold` on the guard. A null faction asks about the hold where
  the actor stands when the actor has none. No crime data, an unknown faction, or no faction at all
  fails.
