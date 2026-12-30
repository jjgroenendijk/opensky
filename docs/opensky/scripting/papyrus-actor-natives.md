---
type: Subsystem
title: Papyrus actor and faction natives
description: The Actor natives over actor values, death, combat, and draw state, the OnHit, OnDying,
  and OnDeath events, and the faction and relationship natives, with their citations and the
  signature check against the install.
tags: [engine, papyrus, actors, combat, factions]
---

# Papyrus actor and faction natives

These natives reach the world through [the world bridge](papyrus-activation.md#the-world-bridge).
Each goes through the subsystem that owns the state, so a script's change reaches the journal, the
dirty counts, and the save by the same path as any other change.

## Actor natives

| Native | What it does | Source |
| --- | --- | --- |
| `float GetActorValue(string)` | The current value | [GetActorValue - Actor](https://www.creationkit.com/index.php?title=GetActorValue_-_Actor) |
| `float GetBaseActorValue(string)` | The derived maximum | [GetBaseActorValue - Actor](https://www.creationkit.com/index.php?title=GetBaseActorValue_-_Actor) |
| `float GetActorValuePercentage(string)` | Current over the buffed maximum (base plus permanent and temporary modifiers), 0 to 1 | [GetActorValuePercentage - Actor](https://www.creationkit.com/index.php?title=GetActorValuePercentage_-_Actor) |
| `DamageActorValue(string, float)` | Takes the magnitude off, down to 0 | [DamageActorValue - Actor](https://www.creationkit.com/index.php?title=DamageActorValue_-_Actor) |
| `RestoreActorValue(string, float)` | Adds the magnitude, up to the maximum | [RestoreActorValue - Actor](https://www.creationkit.com/index.php?title=RestoreActorValue_-_Actor) |
| `bool IsDead()` | The death latch, not health | [IsDead - Actor](https://www.creationkit.com/index.php?title=IsDead_-_Actor) |
| `bool IsInCombat()` | The combat behavior phase, searching included | [IsInCombat - Actor](https://www.creationkit.com/index.php?title=IsInCombat_-_Actor) |
| `StartCombat(Actor akTarget)` | Engages the actor against the player at once | [StartCombat - Actor](https://www.creationkit.com/index.php?title=StartCombat_-_Actor) |
| `StopCombat()` | Ends the fight and leaves hostility alone | [StopCombat - Actor](https://www.creationkit.com/index.php?title=StopCombat_-_Actor) |
| `bool IsWeaponDrawn()` | The melee draw state | [IsWeaponDrawn - Actor](https://www.creationkit.com/index.php?title=IsWeaponDrawn_-_Actor) |
| `Kill(Actor akKiller = None)` | Empties health, then kills | [Kill - Actor](https://www.creationkit.com/index.php?title=Kill_-_Actor) |
| `KillSilent(Actor akKiller = None)` | The same death, but the story manager gets no `KILL` event. `OnDying` and `OnDeath` still fire, because the wiki names only the kill event | [KillSilent - Actor](https://ck.uesp.net/wiki/KillSilent_-_Actor) |
| `Reset(ObjectReference akTarget = None)` | Gives the actor its first state and place back, see [Reset](#reset) | [Reset - ObjectReference](https://ck.uesp.net/wiki/Reset_-_ObjectReference) |
| `Resurrect()` | Clears the death latch and refills every actor value. A ragdoll keeps its pose until the cell reloads | [Resurrect - Actor](https://ck.uesp.net/wiki/Resurrect_-_Actor) |
| `int GetCombatState()` | 0 not fighting, 1 fighting, 2 searching; a dead actor is 0 | [GetCombatState - Actor](https://ck.uesp.net/wiki/GetCombatState_-_Actor) |
| `Actor GetCombatTarget()` | The player while the actor fights, because the combat loop fights the player alone. For the player, the actor the loop targets | [GetCombatTarget - Actor](https://ck.uesp.net/wiki/GetCombatTarget_-_Actor) |
| `StopCombatAlarm()` | Ends the fight, as `StopCombat` does; OpenSky keeps no separate alarm | [StopCombatAlarm - Actor](https://ck.uesp.net/wiki/StopCombatAlarm_-_Actor) |
| `float GetActorValueMax(string)` | The value with every modifier and no damage | [Actor Script](https://ck.uesp.net/wiki/Actor_Script) |
| `bool IsEssential()` | A script's `SetEssential` on the base, else the `ACBS` essential flag; false for the player | [Actor Script](https://ck.uesp.net/wiki/Actor_Script) |
| `Race ActorBase.GetRace()`, `bool ActorBase.IsUnique()` | The race after "use traits" inheritance; the base record's own `ACBS` unique flag | [ActorBase Script](https://ck.uesp.net/wiki/ActorBase_Script) |
| `bool IsBleedingOut()` | Whether the actor kneels in [bleedout](../../skyrim/physics/ragdoll.md#bleedout) | [Actor Script](https://ck.uesp.net/wiki/Actor_Script) |
| `bool IsCommandedActor()` | True for a summon or a raised corpse while its effect runs | [Actor Script](https://ck.uesp.net/wiki/Actor_Script) |
| `bool HasLOS(ObjectReference)` | The check of a [line of sight registration](papyrus-registrations.md#line-of-sight) | [Line of sight](../../skyrim/scripting/papyrus-registrations.md#line-of-sight) |
| `bool IsDetectedBy(Actor)` | Whether the other actor's pair with this one is detected | [IsDetectedBy - Actor](https://ck.uesp.net/wiki/IsDetectedBy_-_Actor) |
| `Package GetCurrentPackage()` | The package the AI runs now, or `None` | [GetCurrentPackage - Actor](https://ck.uesp.net/wiki/GetCurrentPackage_-_Actor) |
| `float GetLightLevel()` | The light level detection reads on the actor, times 100 | [GetLightLevel - Actor](https://ck.uesp.net/wiki/GetLightLevel_-_Actor) |
| `Package Package.GetTemplate()` | The package's `PKCU` template, or `None` for a package built without one | [GetTemplate - Package](https://ck.uesp.net/wiki/GetTemplate_-_Package) |
| `StartSneaking()` | Toggles the sneak of the player. An NPC changes its stance for one step of its graph, and the next step gives it the stance of its drive and its package again | [StartSneaking - Actor](https://ck.uesp.net/wiki/StartSneaking_-_Actor) |
| `ResetHealthAndLimbs()` | Health back to its maximum; OpenSky has no limb damage | [ResetHealthAndLimbs - Actor](https://ck.uesp.net/wiki/ResetHealthAndLimbs_-_Actor) |

`SetActorValue`, `ModActorValue`, `ForceActorValue`, and `GetLevel` are registered too. Their rules
are on [actor values](../progression/actor-values.md) and [character
leveling](../progression/character-leveling.md).

Both damage and restore use the magnitude of their argument. Both wiki pages say "Negative numbers
will be converted to positive so -100 and 100 will have the same effect".

`GetAV`, `GetBaseAV`, `GetAVPercentage`, `DamageAV`, and `RestoreAV` need no registration. The wiki
gives each as a Papyrus wrapper that calls the native, so compiled scripts reach the native
themselves.

An actor's values and its dead flag belong to the actor, wherever the player is. An actor in a
cell that is not loaded is found through its plugin placement, so a quest script can damage an
alias in a hold the player has left and read the result back. A death there sets the dead flag
and sends `OnDying` and `OnDeath`, but no body falls until the cell loads.

Actor values are named by the vanilla table ([actor value
names](../progression/actor-value-names.md)). A name outside it is a tallied failure that names the
value, never a zero.

## Reset

`Reset` on an actor does its work inside the call, except for a loaded dead body with a target. It
does not read the respawn flags, the encounter zone, or quest items, so it is separate from the
[cell reset](../world/cell-reset.md). The rules are on
[the Skyrim page](../../skyrim/world/cell-reset.md#a-script-reset-of-one-actor).

- Dropping the stored inventory, death, and hostility gives the actor its first state: the next read
  builds the inventory and the outfit from the record. The stored level roll is dropped too, but not
  when a dead actor goes to a target.
- `CrimeCoordinator.forgetCrimes` drops the crimes against the actor. `heldCrimes` tells whether a
  faction still holds another crime of the player. If not, the player is no longer its enemy.
- `GetDeadCount` counts the actors that are dead now. `deadCountChange` in the actor's script state
  holds the difference that a `Reset` makes. Example: a bandit dies and is reset. Its base is not
  Unique, so the change is +1 and the count stays 1.
- `BodyFades` runs the fade of a loaded body. It moves the body in the update after the one that hid
  it, and then fades the new body in once it is loaded.
- A save during the fade out writes how far the fade is, in the actor's script state. After the load
  the fade goes on from there, and the actor lives again where its body lies. A body whose cell is
  not loaded then gets its reset at once.
- An ash pile keeps its link to the actor. A write of the actor's enable state also goes to the
  pile. A [cell reset](../world/cell-reset.md) of the actor disables and deletes the pile.

On another object, `Reset` drops its moves, or takes the target's position and keeps its rotation.

## OnHit

A hit queues `OnHit(akAggressor, akSource, akProjectile, abPowerAttack, abSneakAttack, abBashAttack,
abHitBlocked)` on every script on the target, in instance key order, at activation depth 0. A hit is
not an activation chain.

The player's melee swing, an arrow, and an NPC's blow report hits. Each reports after the damage is
applied, so a handler that reads the target's health sees the blow.

`akAggressor` is an ordinary handle, or None for a shot of an object with no actor behind it.
`akSource` and `akProjectile` name base records, not placed references. Their handles name the
record and resolve to no instance, so a handler can compare and log them but cannot call a method
on them. `abPowerAttack`, `abSneakAttack`, and `abBashAttack` are set by the player's power attacks,
sneak attacks, and bashes; an NPC's plain swing sets none ([combat](../combat/loop.md#script-events)).

## OnDying and OnDeath

A death queues both, in that order, on every script on the actor. The Creation Kit tells them apart
by time: "when the actor begins dying" and "when the actor finishes dying".

The latch gives exactly once. It records a death only for an actor not already dead, and raises the
pair inside that check. `Kill` empties health first and then takes the same path, so
`GetActorValue("Health")` and `IsDead()` never disagree. `akKiller` is `None` for a death nothing
caused, which is the wiki's default.

## Faction and relationship natives

These sit on the faction model behind [hostility](../ai/hostility.md).

| Native | What it does | Source |
| --- | --- | --- |
| `AddToFaction(Faction)` | Joins at rank 0. Nothing if already a member at rank 0 or above; a rank -1 listing rises to 0 | [AddToFaction - Actor](https://ck.uesp.net/wiki/AddToFaction_-_Actor) |
| `RemoveFromFaction(Faction)` | Ends the membership, and clears [the crime faction](../../skyrim/scripting/papyrus-faction-natives.md#faction-ranks) when it is this one | [RemoveFromFaction - Actor](https://ck.uesp.net/wiki/RemoveFromFaction_-_Actor) |
| `bool IsInFaction(Faction)` | Membership at rank 0 or above | [IsInFaction - Actor](https://ck.uesp.net/wiki/IsInFaction_-_Actor) |
| `int GetFactionRank(Faction)` | The rank, -2 without a listing, and -2 for a player that the faction expelled | [GetFactionRank - Actor](https://ck.uesp.net/wiki/GetFactionRank_-_Actor) |
| `SetFactionRank(Faction, int)` | Sets the rank, joining if needed. -1 ends a membership | [SetFactionRank - Actor](https://ck.uesp.net/wiki/SetFactionRank_-_Actor) |
| `ModFactionRank(Faction, int)` | Adds the change to a rank of 0 or more, with 0 as the lowest result | [ModFactionRank - Actor](https://ck.uesp.net/wiki/ModFactionRank_-_Actor) |
| `RemoveFromAllFactions()` | Ends every membership, the authored ones included | [RemoveFromAllFactions - Actor](https://ck.uesp.net/wiki/RemoveFromAllFactions_-_Actor) |
| `int GetRelationshipRank(Actor)` | The signed rank, scripted over authored, and 0 without one | [GetRelationshipRank - Actor](https://ck.uesp.net/wiki/GetRelationshipRank_-_Actor) |
| `SetRelationshipRank(Actor, int)` | Writes the rank to both actors. A value outside -4 to 4 becomes 0 | [SetRelationshipRank - Actor](https://ck.uesp.net/wiki/SetRelationshipRank_-_Actor) |
| `int GetFactionReaction(Actor)` | 0 Neutral, 1 Enemy, 2 Ally, 3 Friend | [GetFactionReaction - Actor](https://ck.uesp.net/wiki/GetFactionReaction_-_Actor) |
| `bool IsHostileToActor(Actor)` | The whole hostility order, for the pair | The install's own `Actor.pex`. No wiki page exists |
| `int Faction.GetReaction(Faction)` | The same numbers, between two factions | [Faction Script](https://ck.uesp.net/wiki/Faction_Script) |

The rules are on [the Skyrim page](../../skyrim/scripting/papyrus-faction-natives.md#faction-ranks).
A membership that ends stays in the actor's faction state as a listing at rank -1. An actor with a
Unique base, the player included, loses the listing. `ActorFactionState.isMember` is false at -1,
so crime, hostility, and door owners do not count the listing.

Reading a membership first seeds the actor's authored `SNAM` list. A `Faction` script's `self` is a
form, not a placed reference, but factions are keyed by `ReferenceKey` too, so it resolves the same
way an `Actor` receiver does.

## Signatures checked against the install

A Papyrus signature is an interface that compiled mods already agree with: a wrong argument count
is a script that stops working. The wiki has been partly unreachable
([environment](../tools/environment.md)), and the shipped script cannot differ from the game. So a
real-data check loads the install's own `Actor.pex` and `Faction.pex` and compares, for each
registered function, the name, the `native` flag, and the parameter count. It also confirms the
functions left out on purpose are really absent, and prints their declared signatures.

The check changed two decisions the first time it ran:

- `Actor.IsHostileToActor` exists. No wiki page for it survives on any reachable mirror, and its
  condition function twin at xEdit index 719 has none either. The install declares
  `bool IsHostileToActor(Actor akActor) native`.
- `Actor.AddToFaction` is not native. Its whole body in the install is
  `if !IsInFaction(akFaction); SetFactionRank(akFaction, 0); endIf`. OpenSky's version follows that
  body, and registers it so it works even when the game's script is not loaded.
