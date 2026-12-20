---
type: Game Behaviour
title: Papyrus world reads
description: The natives that read where things are, what a base record holds, and who an actor talks to, with the data each one reads.
tags: [engine, papyrus]
---

# Papyrus world reads

These natives read state the game already keeps. None of them changes the world. Each
signature comes from the Creation Kit wiki page named for the function, for example
"GetEditorLocation - ObjectReference".

## Places

| Native | Reads |
| --- | --- |
| `ObjectReference.GetEditorLocation` | The location of the cell the reference was placed in, from the place snapshot that conditions read. None when that cell has no location |
| `Location.HasCommonParent(akOther, akFilter)` | True when the two `PNAM` parent chains share a location above both. With a filter keyword, the shared parent, or one of its own parents, must carry it |
| `Cell.IsAttached` | True while a loaded reference sits in the cell, so for the cells the game has in memory |
| `ObjectReference.CalculateEncounterLevel(aiDifficulty)` | The level a leveled actor at the reference would roll at ([leveled lists](../items/leveled-lists.md#encounter-level-for-scripts)) |
| `Cell.IsInterior` | True when the cell has no worldspace. It fails when no loaded reference sits in the cell |

`HasCommonParent` does not count a location as its own parent. A town and its hold share no
parent; two towns in one hold do.

## Base records

| Native | Reads |
| --- | --- |
| `ObjectReference.GetWidth`, `GetLength`, `GetHeight` | The base record's `OBND` box along X, Y, and Z, times the reference's scale |
| `ObjectReference.GetMass` | The Havok mass in kilograms of a loose dynamic body, or the sum of a ragdoll's bone bodies. 0 when Havok does not move the reference, as the wiki states ([GetMass - ObjectReference](https://ck.uesp.net/wiki/GetMass_-_ObjectReference)) |
| `ObjectReference.GetVoiceType` | The actor base's `VTCK` after template inheritance |
| `ActorBase.GetGiftFilter` | The actor base's own `GNAM` form list |

The wiki says `GetLength` is "the distance between the bounding box min and max y values".

It does not say whether the scale applies.

## Spells

`Spell.IsHostile` is true when any effect of the spell carries the `MGEF` hostile flag. A cast
uses the same rule to decide whether it is an attack.

`Spell.Preload`, `Spell.Unload`, and `Game.PrecacheCharGen` ask the game to load art early, so
a later cast or the race menu does not stall.

## Actors

- `Actor.GetDialogueTarget` returns the player for the actor the player talks to, and None
  otherwise. On the player the game returns None.

- `Actor.GetBribeAmount` returns the price that `GetBribeSuccess` tests, with the player's
  "Mod Bribe Amount" perk factor. [Speech checks](../dialogue/speech-checks.md) gives the
  formula.

- `Faction.SetReaction(akOther, aiNewValue)` sets how this faction reacts to the other one,
  and only in that direction. The wiki notes that 3 makes friends, so the value is read as an
  `XNAM` combat reaction: 0 neutral, 1 enemy, 2 ally, 3 friend. Any other value fails.

- `Game.GetPlayersLastRiddenHorse` returns the horse the player last rode, the same horse the
  `IsPlayersLastRiddenMount` condition reads. None before the first ride.

## Radius searches

`Game.FindClosestActor`, `FindRandomActor`, `FindClosestReferenceOfType`,
`FindRandomReferenceOfType`, `FindClosestReferenceOfAnyTypeInList`, and
`FindRandomReferenceOfAnyTypeInList` look at the resident references within the radius of
the point. A disabled or deleted reference does not count. The player counts as an actor, as
the wiki notes for `FindClosestActor`.

## Weather blend

`Weather.GetOutgoingWeather` returns the weather a blend moves away from, and
`GetCurrentWeatherTransition` how far the blend has come, from 0 to 1. With no blend
running, they return None and 1, as the wiki describes. [Weather](../sky/weather.md)
describes the blend.

## Stack traces

`Debug.TraceStack(asTextToPrint, aiSeverity)` writes the text and the call stack to the
log. Severity 1 logs a warning and 2 an
error.

## Interior fog

`Cell.SetFogColor(aiNearRed, aiNearGreen, aiNearBlue, aiFarRed, aiFarGreen, aiFarBlue)`,
`SetFogPlanes(afNear, afFar)`, and `SetFogPower(afPower)` change the fog of the loaded
interior. The argument names come from the install's `Cell.pex`. Colour channels are 0 to
255. A near plane past the far one swaps the two, as the wiki page for `SetFogPlanes` says.

## User logs and the HUD toggle

`Debug.OpenUserLog(asLogName)` opens a named user log and answers false when it is already
open. `TraceUser(asLogName, asText)` writes the text to that log and answers
false when that log is not open. `CloseUserLog` closes it. The game writes each user log
to its own file under `Logs/Script/User/`
([OpenUserLog - Debug](https://ck.uesp.net/wiki/OpenUserLog_-_Debug)).

`Debug.ToggleMenus()` shows or hides the HUD layer, as the `tm` console command does.

## Say

`ObjectReference.Say(akTopicToSay, akActorToSpeakAs, abSpeakInPlayersHead)` returns nothing.

- A None topic writes "cannot speak a None topic info" to the script log and does nothing.
- An actor picks the line for itself, and `akActorToSpeakAs` is ignored. A dead actor, or one
  with no AI processing, says nothing.
- A reference that is not an actor picks the line for `akActorToSpeakAs` when it is given,
  else for itself, and the reference speaks it. Its line lasts the audio plus the padding, and
  2 seconds when that gives 0 or less.
- With `abSpeakInPlayersHead`, the actor's current speech stops and the line plays at once,
  without a place in the world.

## Casters, causes, controllers, and Gamebryo sequences

### InterruptCast

`ObjectReference.InterruptCast()` on an actor interrupts all four of its casters: left hand, right
hand, voice, and the one for items and powers. On any other reference it does the same to the
reference's own caster, if it has one. A caster with no current spell is left alone. Otherwise its
charge, ready, and cast sounds stop, it is marked interrupted, and its spell is cleared. A
concentration spell that already fires ends this way too. Nothing is refunded.

### SetActorCause

`ObjectReference.SetActorCause(akActor)` stores a cause on the reference: the actor, the actor's
position at that moment, and a running number. None clears it. The game has no `GetActorCause`.
The running number lets references that shared a cause share it again after a load; a save keeps
the position too. A cause does not run out with time or distance. It only stops counting when its
actor no longer exists.

Projectiles and explosions copy the cause of the reference that made them, and make one when it has
none, so a trap's arrows and blasts carry it too. When a hit has no attacker of its own, such as a
trap or hazard hit, the game reads the cause of the hit's source. If the cause is set, its actor
counts as the attacker for the rest of the hit:

- The victim reacts to an attack by that actor. The friendly-hit allowances apply:
  `iFriendHitNonCombatAllowed` (0), `iFriendHitCombatAllowed` (3),
  `iAllyHitNonCombatAllowed` (3), and `iAllyHitCombatAllowed` (1,000).
- Detection events and other uses of the hit's actor get the cause's actor too. Whether crime
  counts the hit as an assault by that actor is not confirmed.
- Aggression and the combat that follows go against that actor.

Example: the player pulls a lever whose script calls `SetActorCause(Game.GetPlayer())` on a dart
trap. A dart hits a guard, and the guard treats the player as the attacker.

### PlayGamebryoAnimation

`ObjectReference.PlayGamebryoAnimation(asAnimation, abStartOver, afEaseInTime)` plays a named
sequence of the reference's own model, not a behaviour graph:

1. It stops every sequence whose name is not "Idle", the asked one too if it already plays.
2. It starts the asked sequence with weight 1. With `abStartOver` true it starts from its first
   frame; with false it goes on from where it last stopped.
3. An ease-in above 0 blends the sequence in over that time; 0 or less makes it fully active at
   once.
4. The reference counts as changed, so the save keeps it.

It returns false, and writes an error to the script log, when the reference has no 3D, no
animation controller, or no sequence of that name.

### UsingGamepad and ShakeController

`Game.UsingGamepad()` is true on a Steam Deck. Otherwise it is true when a gamepad is set up:
`bGamepadEnable` (default 1) is on and a pad was found. The device last used plays no part.

The device last used plays no part.

`Game.ShakeController(afSmallMotorStrength, afBigMotorStreangth, afDuration)` keeps each strength
from 0 to 1. The small strength drives the high-frequency motor, and the big one the
low-frequency motor. Each call adds one timed entry per motor; a second call does not replace the
first. Each update:

- A motor runs at the largest strength of its live entries, times 65,535, on the first pad.
- Each entry's time drops by the frame time. An entry with no more time than one frame counts for
  this update and is then removed. So a duration of 0 or less shakes for one update.
- Nothing is sent while the rumble option (`bGamePadRumble:Controls`) is off, the strength is 0
  while the game is paused, and a frame with no frame time does nothing.

Without a pad the entries still run out, and nothing shakes.

### AddAchievement

`Game.AddAchievement(aiAchievementID)` writes a line to the script log and gives the achievement on
the platform.

## Camera shake from a script

`Game.ShakeCamera(akSource, afStrength, afDuration)` keeps the strength from 0 to 1; 0 does
nothing. A None source is the player. With d the distance from the camera to the source:

- near = max(`fCameraShakeDistFadeStart` (2,000) x strength, `fCameraShakeDistMin` (300)).
- Inside near, the shake has the full strength.
- From near to near + `fCameraShakeDistFadeDelta` (2,500) x strength, it falls in a line to 0:
  strength x (1 - (d - near) / (2,500 x strength)), kept from `fCameraShakeMultMin` (0) to 1.
- Farther away there is no shake.

The duration is the given value, or `fCameraShakeTime` (1.25 s) when it is 0 or less. The
game has one shake: a new call replaces the old one.

Example: strength 0.5 gives near = 1,000 and a fade over 1,250 more units. At 1,625 units the
shake is 0.5 x (1 - 625 / 1,250) = 0.25.
