---
type: Game Behaviour
title: Conversation scenes
description: The extra rules of the short scenes in which two townspeople meet and talk.
tags: [engine, dialogue, quests, runtime-state]
---

# Conversation scenes

This page adds to the [scene runtime](scenes.md).

A conversation scene is a scene whose quest starts from the actor dialogue event: the `QUST
ENAM` is `ADIA`. `Skyrim.esm` and the DLC have 900 such quests. They hold the short talks
between two townspeople. These scenes follow extra rules:

```mermaid
stateDiagram-v2
    [*] --> Waiting: scene starts
    Waiting --> Waiting: a partner is in a scene,\nor another conversation plays,\nor the gap has not passed
    Waiting --> [*]: the pair may no longer talk
    Waiting --> Meeting: the pair passes / draw the gap,\nask the walk
    Meeting --> Playing: the walker stands still\nwithin the talk distance
    Meeting --> [*]: a partner gets another package
    Playing --> Holding: last phase done
    Holding --> [*]: 2 seconds / gap = 0
```

- The partners are the first two actor aliases of the scene that hold an actor.
- One conversation scene plays at a time in the whole game.
- The scene counts as interruptible, with or without flag 0x10.
- After its last phase, a conversation scene waits `fAIWalkAwayTimerForConversation` (2 seconds)
  before it ends, and holds its actors for that time. There is no such pause before the first
  phase.

## The check before the start

While a conversation scene waits for its first phase, the game checks the pair on every update:

1. While the gap is above 0, nothing is checked.
2. A partner that is in a scene sets the gap to 1 second, so the check runs again a second
   later.
3. Else the pair must still be allowed to talk. The speaker has a loaded body, is not the
   player, is not in dialogue, and is within 3000 units of the player. Both packages allow
   conversation (flag 0x02). The partner is not in combat, and is not part way into or out of a
   seat or a bed. Only the speaker needs a loaded body. The partner needs AI process data,
   which an unloaded persistent actor also has.
4. When the check fails, the scene stops. A conversation scene stops its quest when it ends
   (`FNAM` flag 0x02), so the quest stops too, and the gap is set to 0.
5. When it passes, one partner starts the walk to the other: the speaker when its AI allows
   it, else the partner. In the same update the walk is asked, the gap is drawn, the scene's
   begin fragment is sent, phase 1 is chosen, and "a conversation plays" is set. The scene stays
   paused.

The scene goes on when both of these are true, with no time limit:

- the actor that walks stands still;
- it is within the talk distance of its partner. This is `iAISocialDistanceToTriggerEvent` (200
  units), or `iAIMaxSocialDistance` when the actor sees the partner or both sit. A sitting
  speaker adds 20 units.

The two do not have to face each other. A pair that is already together starts at the pair's first
AI update. The scene is stopped when one of them gets another current package while it waits.
[Walking together](random-conversations.md#walking-together) describes the walk.

A scene waits without end at step 2 only when a partner is held by a scene that cannot be
interrupted, and that partner's alias is not optional.

## The gap

The gap is a random time between `fRandomSceneAgainMinTime` and `fRandomSceneAgainMaxTime` (10 to
30 s in `Skyrim.esm`). It counts down only while no conversation plays, and only from the update of
a waiting conversation scene.

**When a conversation scene ends, in any way, the gap is set to 0.** So in effect there is no pause
after a conversation that ended, and the next waiting pair can start at once.

## A partner in an unloaded cell

- The walk is asked anyway, when the partner still has AI data.
- The scene ends when one of the two loses its AI data.
- Otherwise the scene waits, paused and with no time limit, until the distance rule above is met.
- Lines of an actor without a loaded body end at once.

## The quest

The quest starts when two actors fire the event
([random conversations](random-conversations.md)), and the
[story manager](../quests/story-manager.md) picks it. For the Riften market:

```mermaid
flowchart TD
    A[Two actors pass the social check] --> B[ADIA event]
    B --> C{"RiftHoldScenes:<br/>editor location RiftHoldLocation?"}
    C -- yes --> D{"RiftenCityScenes:<br/>in RiftenLocation?"}
    D -- yes --> E{"GrandPlazaConversations:<br/>RiftenWorld and not interior?"}
    E -- yes --> F[Pick one of 43 quests at random]
    F --> G{"GetIsID: both actors fit<br/>Actor1 and Actor2?"}
    G -- yes --> H[Quest starts, scene begins]
    H --> I[One line per phase<br/>next phase when the line ends]
    I --> J[Scene ends, quest stops]
    G -- no --> K[Try the next quest]
```

A quest such as `DialogueRiftenGrandPlazaScene11` (priority 30) fills Actor1 and Actor2 from
the event's two actors, each checked with `GetIsID` against its two named people, here Bolli
and Grelka. Its scene has `FNAM` 0x7: it begins when the quest starts, stops the quest when it
ends. Bit 0x04 does nothing. Each line sits in its own phase, and the next phase starts when the
line ends. A voiced line gets 0.25 s more. No limit on the number of scenes at once was found
beyond the one-at-a-time rule above.

For example, `RiftenGrandPlazaScene30` starts with its quest at the start of the game. From
Riverwood both speakers are unloaded, so it waits. When the player walks into the Riften
market and both speakers load, the scene begins, if no other conversation plays.
