---
type: Game Behaviour
title: Dialogue mode
description: What an NPC does when a conversation with the player ends, how long its dialogue countdown runs, what the countdown decides, and which states refuse a conversation.
tags: [game, dialogue, ai, packages]
---

# Dialogue mode

Each actor has a dialogue countdown in seconds. It says how long the actor counts as in conversation
with the player. It does not hold the NPC in place after a conversation: after a goodbye the NPC
goes back to its package at once, and after any other close it stands for at most 5 seconds.

## The countdown

- Starting dialogue with the player adds the game's dialogue mode time (60 seconds) to the actor's
  countdown.
- Each time an actor starts to say a response line to the player, its [dialogue
  target](../scripting/papyrus-world-reads.md#the-dialogue-target) becomes the player, and its
  countdown is written: above 1 second it gets the full time again, and at 1 second or below the
  time is added. This covers hellos, greetings, and every line inside a conversation with the
  player. It is skipped while the actor's package controls its speech, which is most likely scene
  and script speech. So a scene line most likely leaves the countdown alone.
- Starting dialogue with the player always adds the full time, with no 1 second check, and sets the
  actor's countdown to 0 when the start fails. It has two forms:
  - The player activates the NPC. The start is refused in [some
    states](#who-cannot-start-a-conversation). On success the player is marked as in dialogue too.
  - The NPC starts it, most likely from a force-greet package or a greeting. The NPC picks its own
    greeting topic. When none fits, it sets its greeting timers to `fAIExclusiveGreetingTimer` (2.5
    seconds) and `fAIGreetingTimer`.
- The player's own countdown is written only when the speaker is not an actor, such as a talking
  object. It gets the full time at the start and 0 at the stop.
- No close of the menu sets the speaker's countdown to 0. A new package made by the game does, when
  it arrives while the countdown is above 0.
- The dialogue mode time is `fAIInDialogueModewithPlayerTimer`: 30 in the program and 60 in
  `Skyrim.esm`. `fAIInDialogueModeWithPlayerDistance` (500) is never read.
- No way for a script to start dialogue mode was found.
- Each update the countdown drops by the frame time. "In conversation with the player" is true while
  it is above 0. The In Game Dialogue package type reads it.
- While the menu is open and the speaker is silent, the countdown runs too. It starts at 60 seconds
  with each line. When it falls below 0, the menu closes. So the player sees the menu close after
  about a minute without a choice. It does not close while an [end
  script](response-scripts.md#the-next-topics-wait-for-the-end-script) still runs. The countdown
  pauses while the emotion value of the face is exactly 50.

## When the menu closes

Every close of the dialogue menu, by a goodbye line, the back key, or the game, runs these steps in
this order:

1. The speaker's mark "talking with the player" clears.
2. The forced look at the player ends. The player becomes the speaker's default look target for 5
   seconds ([the look](#the-look-after-a-conversation)).
3. The dialogue emotion on the speaker's face clears.
4. The speaker evaluates its packages at once.
5. The speaker's scene, if it has one, is told that the dialogue is over.
6. When the response was not finished and its line still plays, the speaker stays the last speaker,
   and the response's end script waits until that line ends or is cut. Otherwise the end script runs
   now. After a skip on the last part it has run already, and there is no last speaker. After a
   goodbye heard to its end the menu closes only once the end script [has
   finished](response-scripts.md#a-close-of-the-menu).
7. The last words, by the way it closed:
   - The response has a walk-away topic and is not a goodbye: the voice is cut, and the walk-away
     line plays.
   - Any other close that is not a goodbye: the speaker says a `GBYE` line when one passes its
     conditions. It waits for the running line.
   - A goodbye, or a walk-away line: the speaker's greeting timer is set to `fAIGreetingTimer`.
8. A speaker that is not in combat evaluates its packages again.
9. Only when the close was not a goodbye: the speaker gets a short package made by the game, and its
   countdown is set to 5 seconds. The package follows the player only when the player is farther
   than 3000 units, so in practice the speaker stands still. It ends as described in [the
   stand](#the-stand-after-a-close).
10. The menu hides.

| Case | Countdown | The speaker's own packages | Mark "talking with the player" |
| --- | --- | --- | --- |
| Goodbye line | Kept, up to 60 seconds. 5 seconds from the moment a voice with a waiting end script ends | At once | Clears |
| Back key | Set to 5 seconds | After the 5 second package | Clears |
| The player walks away | No change: the menu stays open | No change | No change |
| The player is moved (a door, `MoveTo`, jail) | 5 seconds, as with the back key | After the 5 second package | Clears |
| The speaker dies, unloads, or leaves the High level | Kept | Its game-made package is removed too, so it does not stand for 5 seconds | Clears |

What the player sees:

- **After a goodbye**, the NPC goes back to its package at once. It does not wait for its countdown.
- **After the back key**, the NPC finishes its line and perhaps says a parting line. It stands for at
  most 5 seconds, and then goes on.

The countdown that is left after a goodbye still has two effects. The NPC cannot join a random
conversation until it is 0. Tests for "in conversation with the player" stay true.

A menu close does not clear the dialogue target that scripts read. It clears when a line said
outside the menu ends and nothing follows it.

```mermaid
stateDiagram-v2
    [*] --> OwnPackage
    OwnPackage --> Talking: the menu opens / countdown + 60 s
    Talking --> OwnPackage: goodbye / countdown kept
    Talking --> Standing: any other close / countdown = 5 s
    Standing --> OwnPackage: the 5 s package ends
    Talking --> Talking: a line starts / countdown = 60 s
    Talking --> Standing: silent until the countdown is below 0
```

### The stand after a close

The stand and the countdown are one timer. The stand ends when the countdown falls below 0. It does
not wait for a line, so an NPC with a longer line goes back to its package while it still talks.
These events end the stand earlier:

- The speaker ends a line outside the menu and nothing follows it. This holds for the last response,
  the walk-away line, and the `GBYE` line. A line that is cut does not end the stand.
- A bump, combat, or a scene's package action.
- A fight to watch, or a body that the NPC finds.
- A script's `EvaluatePackage`.
- The NPC leaves the High level.

When a response's end script still waited, the end of its voice also sets the countdown to 5 seconds
again. The stand is not renewed.

A player who activates the standing NPC again adds 60 seconds to the countdown. The next close then
removes the stand, or starts a new one after the back key.

### The voice after a close

The close itself cuts no voice. Only a walk-away line does.

| Close | The line that plays | The `GBYE` line |
| --- | --- | --- |
| A goodbye heard to its end | None is left | None |
| A goodbye, skipped on its last part | Goes on to its end | None |
| The back key, without a walk-away topic | The current part goes on to its end | Said after that part |
| The back key, with a walk-away topic | Cut. The walk-away line plays | None |
| The player is moved, or another NPC takes over | As with the back key | As with the back key |
| The speaker dies, unloads, or leaves the High level | Cut by that event | Waiting lines are dropped |

Parts of the response that were not started are not said. The end script still runs when the current
part ends or is cut. It is lost only when the close comes between two parts, or after the speaker's
death or unload, and more than one part was left.

### Another menu over the conversation

The barter, gift, container, follower item, training, and journal menus do not close the
conversation. They pause the game, and the dialogue menu is hidden until no pausing menu is left. No
step of the list above runs, and the countdown stands still.

When a barter, gift, or container menu closes, the speaker's line is cut and the conversation goes on
with the next part. Opening the journal does the same. Closing the training menu does not. A goodbye
response closes the dialogue menu later in the normal way. The training menu closes together with the
dialogue menu.

### The last speaker

The speaker stays the conversation's last speaker only while its last line is still being said. The
mark clears when the line ends or is cut. A new conversation replaces it at once, and the old
response's end script then runs at once. When the player activates the NPC during that last line,
the menu opens again on the running line.

### The look after a conversation

After a goodbye, the player moves from the conversation's look slot to the default slot, with a hold
time of 5 seconds. So the NPC goes back to its package but keeps its head on the player.

- A higher look slot wins at once, for example the target of an Activate step or a leader the NPC
  follows.
- After the 5 seconds a normal pick may run at the next check, 1 to 1.5 seconds apart. The player is
  tested first, so a valid player is picked again. When nothing valid is found, the old target
  stays.
- Without a line of sight the player is dropped at once, also during the 5 seconds.
- Some events remove the dialogue package in a separate step: the start of combat, a warning, an
  alarm, death, or a scene. When the conversation's slot is already empty then, that step empties
  the default slot too. Only then does the head go to the front.

After the back key the same step puts the player into the default slot for 5 seconds, and the 5
second package also puts the player into slot 1. During the package a standing NPC also turns its
body to the player while it detects the player. When the package ends, slot 1 is emptied and the
player goes into the default slot again, but the hold time does not start again. So the NPC still
looks at the player. That ends with another valid target, a lost line of sight, or a target from its
next package. The slots are on the [head
tracking](../animation/head-tracking.md#what-an-actor-looks-at) page.

## A waiting request to talk

An NPC can wait to open a conversation, for example one in a seat that it must leave before it
talks. At each AI update such an NPC does one of three things:

- **It is not the last speaker.** It tries to open the conversation when a conversation is already
  open, or when the player is within `fAIActivateReach` (300 units). Farther away, the request is
  dropped.
- **It is the last speaker and is silent.** Its countdown runs and the rest of its AI is skipped, so
  it stands where it is. Below 0 it tries to open the conversation.
- **It is speaking while a conversation is open.** It stops moving, and the rest of its AI is
  skipped.

## Who cannot start a conversation

These states of the player change or refuse an activation:

- The activate control is locked, for example with bound hands.
- The player is going through a door or into a new space.
- The player sneaks: the activation becomes pickpocketing. This does not apply to teammates, to
  children, or to races that cannot be pickpocketed.
- The player is giving a follower a command: the activation becomes the command.

These states of the NPC or of the dialogue system refuse it:

- the NPC is in a scene that cannot be interrupted; a message shows;
- it is in combat, fleeing, in bleedout, paralysed, knocked down, or restrained;
- it is part way into or out of a seat;
- it may not talk to the player;
- 0.875 or more of its height is under water;
- it is dead; the activation then loots it;
- the dialogue system is in the middle of a script step.

Combat of the player is not tested, and no test for riding was found. A flying mount, a crafting
bench, and feeding hold back only the conversations that an NPC starts.

Which line opens the conversation follows the rules for [talking again](runtime.md#talking-again).
The countdown does not choose between a greeting and going on. It decides one thing: only at 0 or
below does a greeting with the goodbye flag play as a line without a menu.
