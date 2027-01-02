---
type: Game Behaviour
title: Papyrus script state
description: What DisablePlayerControls and EnablePlayerControls lock in the game, when a locked
  Activate shows its message, the order of added forms, crime factions, and the stealth meter flag.
tags: [engine, papyrus, save]
---

# Papyrus script state

## Player controls

`DisablePlayerControls` and `EnablePlayerControls` take eight Bool arguments, one per control
group: movement, fighting, camera switch, looking, sneaking, menu, activate, and journal. For
`DisablePlayerControls` the defaults are true for movement, fighting, menu, and activate, and false
for the rest. For `EnablePlayerControls` every default is true. Only an argument that is true
changes its group. `IsMovementControlsEnabled` and the seven other reads answer the stored state.

While the player bleeds out, movement, fighting, sneaking, and activate are locked. A dead player
has every group locked (see [Player death](../physics/bleedout.md#player-death)).

A locked group drops its input before anything handles it, with no message. Activate is the one
exception. When a script locked activate and also set the third argument of `Game.SetInChargen`
(show the controls message), each Activate input shows the game setting
`sCharGenControlsDisabled`, "Your hands are bound.", and the activation does not happen. Without
that argument a locked Activate does nothing and shows nothing. A locked move, attack, sneak,
menu, look, or camera input never shows the message. The locked state is saved, and a new game
clears it.

The three arguments of `Game.SetInChargen` are three separate flags. All three are off in a new
game, and a save keeps them.

- The first turns off saving, and the second turns off waiting.
- The third does three things. A locked Activate shows the message above. Actors in a scene stay on
  their script look target, with no look away after 3 seconds. The "item added" messages that
  scripts cause for the player are hidden.
- All 33 vanilla calls pass three values. The third is true in the ride-in of the carriage script,
  in `MQ101`, and in one scene of `MGRAppBrelyna01`.

The Activate lock stops the player's use key before the game looks for a target, for every kind of
object: doors, load doors, actors, furniture, containers, and items, and the hold that grabs an
object. No object type, door type, or flag is exempt. While Activate is locked, the crosshair finds
no target, so no name, verb, or button shows. These do not read the lock and still work: a script's
`Activate` call, an NPC using a door, `MoveTo`, and an automatic door while the fighting group is
locked too ([automatic doors](../world/doors.md#automatic-doors)). Becoming a vampire lord locks
Activate, and leaving that form unlocks it; the werewolf form uses the same switch.

The movement lock does not block the use key or any activation. With only movement locked, the
player still opens doors, uses load doors, talks, sits, loots, and picks up items. The Creation Kit
wiki page "DisablePlayerControls" says otherwise.

The press, a held repeat, and the release of Activate each try to show the message. A duplicate
check drops copies: it remembers the last 8 notices it showed, each with its text and the time it
showed. A notice whose text showed less than 5 s ago is dropped, with no text and no sound. The
5 s count from when the text last showed, not from the last try. When all 8 remembered notices are
newer than 5 s and carry other texts, the new notice still shows but is not remembered. So holding
Activate shows the message once every 5 s.

## Added forms

`FormList.AddForm` appends a form once. `RemoveAddedForm` removes a form a script added, and
`Revert` removes every added form. `RemoveAddedForm(None)` does nothing. The entry of a reference
that was erased stays, `GetAt` gives None for it, and only `Revert` removes it. `LeveledItem`,
`LeveledActor`, and `LeveledSpell` keep `AddForm` and `Revert` the same way, and each added entry
keeps its level and, for `LeveledItem`, its count. The leveled roll reads the added entries
([leveled lists](../items/leveled-lists.md#script-changes)).

`FormList.GetAt(index)` counts from 0 through three groups, in this order:

1. the references and the forms made in play that a script added, in the order they were added;
2. the forms of the record, in record order;
3. the ordinary plugin forms that a script added, in the order they were added.

Example: a list's record holds an iron sword and a steel sword. A script adds a gold ring, then a
placed chest, then a silver ring. Index 0 is the chest, 1 the iron sword, 2 the steel sword, 3 the
gold ring, and 4 the silver ring.

## Crime faction

`Actor.SetCrimeFaction(akFaction)` replaces the crime faction of the actor's record.

- `None` leaves the actor without a crime faction. The record's `CRIF` does not answer again, also
  not after a later `SetCrimeFaction` with a faction and a `RemoveFromFaction` of it.
- A faction that does not track crime is ignored, and nothing changes.
- A faction that tracks crime becomes the crime faction. An actor that is not a member joins it at
  rank 1, and a member keeps its rank.
- The actor stays in every faction it was in, also after `None`.
- `RemoveFromFaction` clears a crime faction that a script set, but not on a Unique actor.
  `RemoveFromAllFactions` never does ([faction ranks](papyrus-faction-natives.md#faction-ranks)).

Example: a Whiterun guard gets `SetCrimeFaction(None)`. `GetCrimeFaction` then returns `None`.

## Stealth meter flag

`Actor.SetNotShowOnStealthMeter(true)` leaves the actor out of the test for the highest detection of
the player. The player's teammates and the actors the player commands are left out by the same test.
These read it:

- the [sneak eye](../ui/hud.md#the-sneak-eye) out of combat, and the Sneak skill gained there. The
  skill needs [more than this test](../ai/detection.md#sneak-training);
- the theft test when the player picks up an item or harvests a plant;
- the crime of picking a lock;
- the witness test when the player changes into a beast form.

The actor's own detection, combat, and the sneak eye during combat do not read it.

The test only answers "does anybody notice the player?". When the answer is yes, the game picks a
victim and asks each nearby actor for its own detection. So a flagged actor is a witness when
somebody else notices the player too, and it can be the victim. When the thing has one owner, a
unique person, the game asks that person directly, flag or not.

Example: the only person in a shop has the flag, and a faction owns the shop. The sneak eye stays
closed and a stolen plate has no witness, but the person still sees the player and can still attack.
When that person alone owns the plate and is unique, the person is a witness.
