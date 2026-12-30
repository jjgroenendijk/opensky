---
type: Game Behaviour
title: Papyrus world reads
description: The natives that read where things are, what a base record holds, and who an actor talks to, with the data each one reads.
tags: [engine, papyrus]
---

# Papyrus world reads

These natives read state the game already keeps. A few that change the world are here too, such as
the fog and shake natives. Each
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

`Spell.Preload`, `Spell.Unload`, and `Game.PrecacheCharGen` load art early
([preload](papyrus-spell-natives.md#preload)).

## Actors

- `Actor.GetDialogueTarget` returns the actor that this actor last addressed
  ([the dialogue target](#the-dialogue-target)).

- `Actor.GetBribeAmount` returns the price that `GetBribeSuccess` tests, with the player's
  "Mod Bribe Amount" perk factor. [Speech checks](../dialogue/speech-checks.md) gives the
  formula.

- `Faction.SetReaction` writes a number that hostility never reads. The Creation Kit wiki says that
  it can make friends, and the running game has not confirmed either ([faction
  reactions](papyrus-faction-natives.md#faction-reactions)).

- `Game.GetPlayersLastRiddenHorse` returns the horse the player last rode, the same horse the
  `IsPlayersLastRiddenMount` condition reads. None before the first ride.

## The dialogue target

The target is not only the player. It is set when:

- the actor starts a line in a scene, also a conversation scene: the action's target, when that is
  an actor, or the player when the action has the "look at the player" flag. With no target, or a
  target that is not an actor, the old value stays;
- a random conversation between two NPCs starts: the first speaker gets its partner;
- the actor greets the player or talks with the player: the player;
- the actor says a reaction line about somebody, such as a crime line: that somebody.

It becomes None when the actor has no further line in its conversation, when the conversation is
ended, and when the actor is reset. So a script can still read the partner between two lines.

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

## Interior fog

`Cell.SetFogColor(aiNearRed, aiNearGreen, aiNearBlue, aiFarRed, aiFarGreen, aiFarBlue)`,
`SetFogPlanes(afNear, afFar)`, and `SetFogPower(afPower)` change the fog of the loaded
interior. The argument names come from the install's `Cell.pex`. Colour channels are 0 to
255. A near plane past the far one swaps the two, as the wiki page for `SetFogPlanes` says.

## Logs and the HUD toggle

`Debug.TraceStack` and the user logs are on [the script log](papyrus-log.md).

`Debug.ToggleMenus()` shows or hides the HUD layer, as the `tm` console command does.

## Say

`ObjectReference.Say(akTopicToSay, akActorToSpeakAs, abSpeakInPlayersHead)` returns nothing.

- A None topic writes "cannot speak a None topic info" to the script log and does nothing.
- An actor picks the line for itself, and `akActorToSpeakAs` is ignored. An actor with no AI
  processing says nothing.
- A dead or dying actor says nothing, loaded or not, also with `abSpeakInPlayersHead`. This test
  comes first, so no fragment runs either.
- A reference that is not an actor picks the line for `akActorToSpeakAs` when it is given,
  else for itself, and the reference speaks it. Its line lasts the audio plus the padding, and
  2 seconds when that gives 0 or less.

`Say` first marks the actor's running voice line as finished, so nothing waits for it. What the
flag `abSpeakInPlayersHead` does depends on the actor's
[AI process level](../ai/ai-process-levels.md):

| Speaker | Flag off | Flag on |
| --- | --- | --- |
| An actor near the player, at the High level | The line starts through the normal speech path, from the actor's mouth | The same. The flag is not read |
| An actor at a lower level | No sound. Only the fragments of the line's record run | The line plays at once, without a place. An old line of the actor plays on, so the two overlap |
| Not an actor | The reference speaks it, from its place | The reference speaks it, without a place |

- The game has no Papyrus function `SayTo`.
- In a line with several parts the begin fragment runs at [each
  part](../dialogue/response-scripts.md#outside-the-menu).
- `Say` cuts no speech. When a new line overlaps an old one, the end fragment of the old line does
  not run. When something else cuts a line, its end fragment does run.
  The new line is the actor's current topic, and the speech timer follows it.
- "Without a place" means the 2D dialogue output of the game's default objects. There is no
  fall-off by distance and no direction. The volume is the full volume of the voice category,
  times the player's voice slider.
- A line of an actor at a lower level can have a subtitle, by the usual rules: the actor's stored
  position is within 1,250 units of the player, or the `INFO` forces the subtitle. The subtitle goes
  when the speech ends.
- On the normal path a line is dropped while the actor still talks, and while a voice file of the
  actor loads. The old line is not cut, and nothing waits in a queue. The actor is free again at its
  first update after the old sound ends.
- When an actor says a line while the player sleeps, waits, or travels, no sound plays. Only the
  fragments run.

## Casters, causes, controllers, and Gamebryo sequences

### InterruptCast

`ObjectReference.InterruptCast()` on an actor interrupts all four of its casters: left hand, right
hand, voice, and the one for items and powers. On any other reference it does the same to the
reference's own caster, if it has one. A caster with no current spell is left alone. Otherwise its
charge, ready, and cast sounds stop, it is marked interrupted, and its spell is cleared. A
concentration spell that already fires ends this way too, and the actor plays its "interrupt"
action.

- Nothing is refunded. Magicka is taken while a spell charges, and the part already taken is lost.
- Voice: a shout that is still in its words is lost. The interrupt does not start the recovery time
  and does not shorten one that runs. The shout steps go on by themselves and end when they find no
  voice spell, at the latest after 8 seconds.
- Powers: the spell of the power caster is cleared. A daily power that was already used stays used.
- An effect that already landed on a target stays.

### SetActorCause

`ObjectReference.SetActorCause(akActor)` stores a cause on the reference: the actor, the actor's
position at that moment, and a running number. None clears it. The game has no `GetActorCause`.
The running number lets references that shared a cause share it again after a load; a save keeps
the position too. A cause does not run out with time or distance. It only stops counting when its
actor no longer exists.

The explosion of a trap's projectile copies the cause that the trap has at that moment. The arrow or
dart itself carries none ([the cause of a trap](../physics/traps.md#the-cause-of-a-trap)).

The cause counts only when a hit has no attacker of its own, such as a trap or hazard hit. The game
reads it near the end of the hit, after the damage, the stagger, the block, and the pain steps. So
the damage, perks, and skills of the cause play no part, and the damage has no attacker: an NPC
does not become the killer through this step. After that, the cause is the attacker for the
victim's reaction, the same as for a normal blow by that actor. Detection events get the cause's
actor too.

With an NPC as the cause:

1. Nothing happens when the victim is dead, is a ghost, or has no AI, or when the cause is the
   victim itself or an actor without AI data. A cause that holds a weapon with the "Non-hostile"
   flag in its right hand gets no reaction either. The flag is read from what it holds now.
2. The [friendly hit counts](../ai/hostility.md#friendly-fire) are not used. They exist only for
   hits by the player, so the first hit counts.
3. When the victim is not in combat with that NPC, an assault crime is made, with the NPC as the
   criminal. Witnesses are looked for, and the alarm goes out. Combat against the NPC follows from
   the alarm, by the normal rules.
4. There is no gold. A bounty exists only when the criminal is the player.
5. There is no crime when the victim is already hostile to that NPC, when the NPC is a guard, when
   the victim is in a kill move, or when a crime faction rule ignores assaults on this victim.

With the player as the cause, the friendly hit counts apply, and the assault gives a bounty. An
actor with the "ignore friendly hits" flag then allows 1,000 hits.

Example: the player pulls a lever whose script calls `SetActorCause(Game.GetPlayer())` on a swinging
mace. The mace hits a guard, and the guard treats the player as the attacker. From a dart trap with
the same script, the dart hits the guard and nobody is blamed.

### PlayGamebryoAnimation

`ObjectReference.PlayGamebryoAnimation(asAnimation, abStartOver, afEaseInTime)` plays a named
sequence of the reference's own model, not a behaviour graph:

1. It stops every sequence whose name is not "Idle", the asked one too if it already plays.
2. It starts the asked sequence with weight 1. With `abStartOver` true it starts from its first
   frame; with false it is where it would be if it had never stopped.
3. An ease-in above 0 blends the sequence in over that time; 0 or less makes it fully active at
   once.
4. The reference counts as changed, so the save keeps the sequence.

Example with a 10-second loop: it starts at 100 s, and another sequence stops it at 104 s. Asked
again at 107 s with `abStartOver` false, it stands at 7 seconds, not 4. A sequence that does not
loop and whose length has passed shows its last frame. One that never ran on this copy of the model
starts at 0, and one that already plays does not jump.

It returns false and writes one [error about the object](papyrus-log.md#errors):

- "has no 3d and cannot have an animation played on it";
- "has no animation controller manager and cannot have an animation played on it";
- `does not have an animation named "X"`.

**What a save keeps.** The state is written when a sequence other than "Idle" or "SpecialIdle" is
active on the loaded model, or when the state was stored at a cell unload. A sequence that has
reached its last frame still counts as active until something stops it. For each active sequence the
save holds its name, its own time, its state (playing, blending in, or blending out), and the time
since its start. This time grows past the length of the sequence: a 10-second loop saved after 34
seconds holds 34, and goes on at 4 after the load. The length and start of the ease-in are not kept.
A stopped sequence is not kept either, so on a new copy of the model it starts at 0.

**After a load.** All running sequences stop. Each saved one starts again from its saved position,
not from the first frame. An ease-in that still ran counts as finished, so the sequence is fully
active. A sequence that was blending out stops at once. A saved name that the model does not have is
skipped.

**After the cell unloads and loads again.** The state is stored when the model goes away and put
back when the model returns, with the same rules. No time passes for it while the cell is unloaded.
A save made in between keeps the stored state. Example: a 10-second sequence that the player leaves
after 4 seconds goes on at 4 seconds when the player returns an hour later.

A reference with a behaviour graph saves the state of that graph instead.

### UsingGamepad and ShakeController

`Game.UsingGamepad()` is true on a Steam Deck. Otherwise it is true when a gamepad is set up:
`bGamepadEnable` (default 1) is on and a pad was found. The device last used plays no part.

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
