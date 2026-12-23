---
type: Game Behaviour
title: ForceGreet procedure
description: "How an actor walks up to the player and opens a conversation: the vanilla template's branches, what the step waits for, which line it says, and when it ends."
tags: [engine, ai, packages, dialogue]
---

# ForceGreet procedure

A force greet makes an actor open a conversation with the player. The procedure itself reads only
three inputs: the topic, the NPC wait location, and the trigger location
(<https://ck.uesp.net/wiki/ForceGreet_(Procedure)>). The other inputs of the vanilla `ForceGreet`
template work in its [procedure tree](package-schedules.md#procedure-tree): the forcegreet distance,
"Player must be detected?", and "Forcegreet if player on horseback?" are conditions, and "Greet
Using Preferred Path?" goes to the Travel steps.

## The template

The template tries four branches in this order:

1. With "Player must be detected?" true: the actor detects the player, the player is in the trigger
   location and is not moving into a new space, the player does not have the keyword for riding in a
   carriage, and the player is not riding or the horseback input is true. The actor travels while it
   is outside the forcegreet distance, and then does the ForceGreet step.
2. With "Player must be detected?" false: the same, without the detection.
3. A sandbox at the wait location, when "Sandbox While Waiting?" is true.
4. A Travel to the wait location, and a wait there.

| Input | Default in the template |
| --- | --- |
| Topic | The subtype `HELO` |
| Wait location | Where the package started, radius 150 |
| Trigger location | Where the package started, radius 500 |
| Forcegreet distance | Radius 300 around the player |
| Player must be detected? | False |
| Greet Using Preferred Path? | True |
| Forcegreet if player on horseback? | True |
| Sandbox While Waiting? | False |

So the actor speaks from inside the forcegreet distance, normally 300 units.

## The step

```mermaid
flowchart TD
    A[ForceGreet step] --> B{Player dead or gone?}
    B -- yes --> F[Failure]
    B -- no --> C{Actor inside its own location input?}
    C -- no --> W[Walk there] --> A
    C -- yes --> D{Player in the trigger location?}
    D -- no --> A
    D -- yes --> E[Both turn to face each other]
    E --> L[Pick the line; the actor stops]
    L --> S{Its present line ended, player can be greeted,<br/>actor loaded and visible?}
    S -- no --> S
    S -- yes --> O[The conversation opens: success]
```

- The target is always the player.
- The actor's own location input is a radius of 5,000 around the player in the template.
- Someone who sits does not turn.
- A place that cannot be found also fails the step. Nothing else does.
- The step succeeds when it asks for the conversation to open, not when the conversation ends. It
  succeeds also when the opening is then refused, for any reason.
- The [`DialogueActivate`](../dialogue/random-conversations.md#the-dialogueactivate-procedure)
  procedure uses this same step when its target is the player.
- At the Middle-low and Low [process levels](ai-process-levels.md) it always succeeds in its
  first update ([below](#far-from-the-player)). At Middle-high it runs in full, as at High.

| The player | What the actor does |
| --- | --- |
| Walks away before the two turn to each other | Keeps waiting |
| Is already in a conversation | Waits |
| Rides a flying mount | Waits |
| Uses a crafting bench | Waits |
| Feeds, most likely as a vampire or a cannibal | Waits |
| Is in combat, or in another menu | The step has no test for it |
| Sneaks | No test of its own; it counts only through "Player must be detected?" |

## Far from the player

At Middle-low and Low the step does one of these things and succeeds in the same update:

- Away from the target, with no path running, the actor starts one walk to it. The step does not wait
  for the walk, so the next step or package can most likely replace it at once.
- Near a target that is not the player, it sends the dialogue event between the two actors.
- Near the player, it does nothing more. No line is spoken.
- With a target that is missing, deleted, or disabled, it does nothing.

There is one exception. When the step cannot find its target as it starts, it does nothing and tries
again on the next update.

## The line

- A `DIAL` topic gives its first response whose conditions pass, by the normal
  [response rules](../dialogue/runtime.md). The Random flag gives a random one.
- The subtype `HELO` picks no line here. The actor says its normal greeting, as when the player
  talks to it.
- Another subtype gives a response of that subtype whose conditions pass.
- When no response passes, the actor says its normal greeting. The step does not fail.

The dialogue menu opens with that line as the greeting. Then, most likely, the normal rules follow:
the linked choices when the response has links, else the topic list. Opening the conversation sets
the two [greeting timers](../dialogue/runtime.md#talking-again). `fAIForceGreetingTimer` plays no
part ([speech timers](../dialogue/speech-timers.md)).

## From a seat

`ForceGreetFromSitting` has no Travel step. The actor sits in its chair input until the greeting,
and greets from the seat without getting up. "Player must be detected?" is true by default there. An
actor gets up first only when it must walk.

Furniture with the flag Must Exit To Talk ([furniture](../world/furniture.md#record-flags)) is
different:

1. The first try to open the conversation is refused, and the actor gets up. The step has already
   ended with success and does not try again.
2. The game keeps the request with its topic, and tries it again on each High update until it works.
3. When the player is more than 300 units away at such a try, the request is dropped.

The game keeps a conversation that the player starts with such an actor in the same way.
