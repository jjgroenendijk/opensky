---
type: Game Behaviour
title: Condition functions on an actor that is not loaded
description: What the condition functions answer for a persistent actor whose cell is not loaded, and for a run-on with no object.
tags: [engine, conditions, runtime, actor, streaming]
---

# Condition functions on an actor that is not loaded

A condition can run on a fixed reference or on a quest alias, and that actor can be far from the
player. This page continues [condition functions](condition-functions.md). It is about a persistent
actor: one that stays in memory while its cell is not loaded
([actors outside the loaded area](../actors/unloaded-actors.md)).

No function here tests whether the actor is loaded. Each one reads its own piece of data, so the
answer depends on what stays after the unload. [What an unload
takes](../actors/unloaded-actors.md#what-an-unload-takes) lists the parts that go. A function that
needs such a part gives 0.

Example: "`GetDead` equals 0" on an innkeeper in another town is true while the innkeeper lives.

## What the actor is

| Function | Answer |
| --- | --- |
| `GetDead` | As usual: 1 for dead, dying, and waiting for a respawn |
| `GetIsSex`, `GetIsRace`, `IsChild`, `GetLevel` | As usual |
| `GetBaseActorValue`, `GetPermanentActorValue` | As usual |
| `GetActorValue`, `GetActorValuePercent`, `GetHealthPercentage` | As usual, from the actor's own values. The effects ended, so a bonus from a spell or an ability is missing `[likely]` |
| `GetIsInjured` | 0. It reads a variable of the animation graph, and there is no graph |
| `IsUndead`, `IsCommandedActor` | As usual. When the effect behind a command ended at the unload, the command ended too `[likely]` |
| `HasSpell` | As usual. The spell list stays |
| `HasMagicEffect`, `HasMagicEffectKeyword`, `IsSpellTarget` | 0, also for the actor's own abilities. They start again when the 3D loads |
| `HasEquippedSpell` | 0. The chosen spells were cleared |
| `GetIntimidateSuccess`, `GetBribeSuccess` | As usual |
| `GetIsVoiceType`, `GetIsClass`, `GetIsID`, `IsUnique`, `HasKeyword` | As usual |
| `HasPerk` | 0 for every NPC, also when its record lists the perk |
| `GetIsGhost` | The "Is Ghost" flag of the base record. When a script ever set the ghost state of the actor, on or off, it is 0 until the actor is loaded |
| `IsEssential`, `IsProtected` | The [marks](condition-functions.md#actors) from its last time at the High level. A save keeps them. An actor that was never High has none, so 0 |

## Factions and hostility

`GetInFaction`, `GetFactionRank`, `GetRelationshipRank`, `GetFactionRelation`, `GetShouldAttack`, and
`IsHostileToActor` answer as usual. Ranks that a script gave are kept.

## Where the actor is

Every function here uses the place where the actor is now, not where it was placed. An actor in an
interior keeps its cell. An actor outdoors has no cell: the game keeps only its worldspace and its
position. The rules also hold for other persistent objects, such as doors and markers.

| Function | In an interior | Outdoors |
| --- | --- | --- |
| `GetDisabled` | As usual | As usual |
| `GetPos` | The stored position | The stored position, which moves as its package moves it |
| `IsInInterior` | 1 | 0 |
| `HasLoaded3D` | 0 | 0 |
| `GetInCell` | 1 for its cell | 0 for every cell |
| `GetInSameCell` | 1 when both are in that cell | 0 |
| `GetInWorldspace` | 0 | As usual |
| `GetInCurrentLoc` | The location of its cell | The location at its position |

- Outdoors, `GetInCurrentLoc` looks up the grid square in the location table of the worldspace. A
  square without an entry takes the location of the worldspace's encounter zone, else the worldspace's
  own. A location that only the cell record names may be missed `[likely]`. With no worldspace, it is
  the location stored with the placed reference.
- `GetDistance` is the straight line between the two stored positions, at any distance, inside one
  interior or one worldspace. Two worldspaces that share land through a parent count as one, such as
  a walled city and Tamriel. For any other pair of places it is the largest 32-bit float, about
  $`3.4 \cdot 10^{38}`$. So "more than 5000" is true for an actor in another world. A deleted target
  gives the same number, a disabled one the real distance, and no target 0.
- `GetOpenState` is 1 or 3, and `GetLocked` is as usual.

## Items

- `GetItemCount` needs no 3D. Plain items of the base record count from the start. When the record
  holds a leveled list, its lists are rolled and its outfits are added before the cell loads. Without
  a leveled list the outfit comes only when the 3D is first built, so its pieces count 0 until then.
- `GetEquipped` is 0 before the first load, because nothing is worn yet. After an unload the worn
  marks stay, so it is 1 for a worn piece. A save keeps the marks too. Only a bound weapon goes at the
  unload `[likely]`.

An actor placed with the "starts dead" flag is dead from the start. `GetDead` is 1 before its cell
has ever loaded, and `Resurrect` refuses it with a log line.

## What the actor does

| Function | Answer |
| --- | --- |
| `GetAttackState`, `IsAttackType`, `GetPairedAnimation`, `IsCasting` | 0 |
| `IsWeaponOut`, `IsWeaponMagicOut`, `IsShieldOut`, `IsTorchOut` | 0 |
| `GetCurrentCastingType`, `GetCurrentDeliveryType` | No value, so the condition is false for every operator |
| `GetReplacedItemType` | -1 |
| `IsOverEncumbered` | 0. It works only for the player |
| `IsInCombat`, `GetCombatState` | The fight. An unload alone does not end it |
| `IsCombatTarget`, `GetCombatTargetHasKeyword`, `GetGroupMemberCount` | The combat group while the fight goes on, else 0 |
| `GetKnockedState`, `GetKnockedStateEnum` | The [stored state](condition-functions-states.md#knock-state-recoil-stagger-and-bleedout) |
| `GetIsFlying` | The stored flight phase. It is cleared when the actor becomes High again |
| `IsInDangerousWater` | The last "in water" mark, with the water type of the cell the actor is in now |
| `GetFriendHit` | The stored hits, with their normal time limit |
| `IsSneaking` | 0 at the Low level. At Middle-low the last value stays |
| `IsSprinting`, `IsSwimming` | The last value `[likely]` |
| `IsBleedingOut` | 0 for an essential actor that was down, because it stands up |
| `IsFleeing` | 1 when the fight is in flight, or when the current package is a flee package |
| `GetLineOfSight`, `GetDetected` | 0 when the unloaded actor is the one that looks. For an unloaded target, see [below](#detecting-an-unloaded-actor) |
| `GetSitting`, `GetSleeping` | The stored rest state. The level drop clears it, so mostly 0. An actor that is put on a seat or a bed without 3D has 3 at once |
| `GetIsCurrentPackage` | As usual. Packages run at every level |

## Detecting an unloaded actor

`GetDetected` can also run on a loaded actor and ask about an unloaded one. It is 0 in nearly all
cases. It is always 0 when one of these holds:

- The actor that looks is not at the High level.
- The two are in different places.
- They are more than 8192 units apart, or the actor that looks is more than 8192 units from the
  player.
- The target is beyond the detection range: `fSneakMaxDistance` (2500), times
  `fSneakExteriorDistanceMult` (2.1) outdoors, so 5250. To the side and behind it is shorter.

Two cases can give 1:

- The last result is kept for up to 3 seconds after the unload.
- Near the border of the loaded area outdoors, the normal formula runs without sight and without
  light. With the range $`r`$, the distance $`d`$, and the Sneak skill $`s`$ of the actor that looks,
  the result must be above 0:

```math
-15 + 0.5 \cdot s \cdot \left(\frac{r - d}{r}\right)^2
```

The two numbers are `fSneakBaseValue` and `fSneakSkillMult`. Skill 50 reaches about 1180 units and
skill 100 about 2370. Skill 30 or less never reaches. Whether an unloaded actor that walks makes a
sound is `[unknown]`.

## No object at all

- When an alias is empty, or a reference is not in memory, there is no object. The condition is then
  false, whatever its operator. So "`GetDead` equals 0" on an empty alias is false.
- `IsAttackType` and `HasLoaded3D` need no object. They give 0, and the 0 is compared. So
  "`HasLoaded3D` equals 0" is true on an empty alias. `IsInInterior` needs one.
- An alias is looked up at each test. An actor in an alias stays in memory.
- A fixed reference is looked up once, when the game data loads `[likely]`. So it works only with a
  persistent actor. A reference that was deleted later gives no object.
