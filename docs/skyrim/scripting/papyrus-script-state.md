---
type: Game Behaviour
title: Papyrus script state
description: What DisablePlayerControls and EnablePlayerControls lock in the game, and when a locked
  Activate shows its message.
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
has every group locked (see [Player death](../physics/ragdoll.md#player-death)).

A locked group drops its input before anything handles it, with no message. Activate is the one
exception. When a script locked activate and also set the third argument of `Game.SetInChargen`
(show the controls message), each Activate input shows the game setting
`sCharGenControlsDisabled`, "Your hands are bound.", and the activation does not happen. Without
that argument a locked Activate does nothing and shows nothing. A locked move, attack, sneak,
menu, look, or camera input never shows the message. The locked state is saved, and a new game
clears it.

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
`Revert` removes every added form. `LeveledItem`, `LeveledActor`, and `LeveledSpell` keep `AddForm`
and `Revert` the same way, and each added entry keeps its level and, for `LeveledItem`, its count.
The leveled roll reads the added entries ([leveled
lists](../items/leveled-lists.md#script-changes)).
