---
type: Subsystem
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
    Waiting --> [*]: a partner is dead,\nor the pair may no longer talk
    Waiting --> Meeting: both partners free
    Meeting --> Playing: the partners are near\nand face each other
    Playing --> [*]: scene ends, gap starts
```

- The partners are the first two actor aliases of the scene that hold an actor.
- One conversation scene plays at a time in the whole game. When one begins, the game draws a
  gap between `fRandomSceneAgainMinTime` and `fRandomSceneAgainMaxTime` (10 to 30 s in
  `Skyrim.esm`). The gap counts down only while no conversation scene plays, and the next one
  waits until it is over.
- One partner walks to the other before the first phase, and the scene stays paused until
  they are near and face each other
  ([walking together](random-conversations.md#walking-together)). The walk and the
  phases have no time limit.
- After its last phase, a conversation scene waits 2 seconds before it ends, and holds its
  actors for that time.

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
   it, else the partner. The walk is asked for whatever the partner's loaded state is. The
   scene then marks itself as meeting and pauses for `fAIWalkAwayTimerForConversation`,
   2 seconds.
6. The first phase starts only after the signal that the two have met. With a partner that has
   no loaded body the scene neither begins at once nor ends. Whether that walk can finish was
   not found.

So a scene whose speaker has no loaded body, or is too far from the player, ends at once. A
scene only waits without end when a partner is held by a scene that cannot be interrupted, and
that partner's alias is not optional.

- The scene counts as interruptible, with or without flag 0x10.

The quest starts when two actors fire the event
([random conversations](random-conversations.md)), and the
[story manager](story-manager.md) picks it. For the Riften market:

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

In OpenSky, a conversation scene whose partners are free, and whose speaker has a loaded body,
asks the [social pass](random-conversations.md#walking-together) to bring them together.
The first partner walks to the second, by the same distances as after an `ADIA` event. After it
asked for the walk, the scene pauses for 2 seconds, and it begins when the two stand together.
Before each line of any scene, the speaker turns to its listener: the action's look target, or
the other partner of a conversation scene. The line starts within 20 degrees, or 80 degrees
while the speaker walks. The trace of `openskycli game state scenes` shows "waiting for its
partners to meet" and "speaker turns to the listener".

A partner with no loaded body does not stop the walk. When a loaded cell holds the partner's
place, the speaker walks there once. The two never count as met, so the scene neither begins
nor ends, as in the game.

OpenSky differs in these points:

- It tests and turns the body, where the game tests the head.
- A pair that stands together when the scene asks begins at once, without the 2 second pause.
- A partner whose place no loaded cell holds gets no walk.
- One pair walks together at a time. A pair that has not met after 30 seconds gives its turn to
  another scene and tries again 60 seconds later. A line waits at most 3 seconds for its speaker
  to turn. These times are OpenSky's choices ([unverified values](unverified-values.md)).
- It starts the gap when the conversation ends.

For example, `RiftenGrandPlazaScene30` starts with its quest at the start of the game. From
Riverwood both speakers are unloaded, so it waits. When the player walks into the Riften
market and both speakers load, the scene begins, if no other conversation plays and the gap
after the last one is over.
