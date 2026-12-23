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
    Meeting --> Playing: the pair has met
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

While a conversation scene waits for its first phase, two steps run at every update, also while the
gap is above 0:

- The scene tests its actors for death. An actor with the "end on death" flag
  ([behaviour flags](scenes.md#actor-behaviour-flags)) stops the scene in that update, unless it has
  the "pause on death" flag too. That flag alone does nothing before the start.
- The scene frees each of its actors that another playing scene holds, when that scene is
  interruptible, and tells that scene to stop. A scene that is not interruptible goes on, and the
  wait has no end.

The game checks the pair only while the gap is 0. In an update this comes before the freeing step:

1. The pair is the first two filled actors. An optional alias counts too.
2. A partner that is in a scene sets the gap to 1 second, so the check runs again a second
   later. The same update then stops that other scene, if it is interruptible. When the other scene
   was a conversation, its end sets the gap to 0, so the check runs again at once.
3. Else the pair must still be allowed to talk:
   - The first actor is at the High level with a loaded body, is not the player, and is within 3000
     units of the player. It stands or sits, and is not part way into or out of a seat. It says no
     greeting. Indoors its height differs by less than 90 units from its partner's.
   - The second actor is not in combat and not asleep. It needs no loaded body, only AI process
     data, which an unloaded persistent actor also has.
   - The first actor's [countdown](mode.md#the-countdown) with the player is at 0 or below. The
     countdown of the second actor is not tested. So a scene can start while its second actor stands
     after a conversation with the player, and it ends that stand.
   - Neither is dead, paralysed, knocked down, or unconscious. Neither talks with the player. Both
     packages allow conversation (flag 0x02).
4. When the check fails, the scene stops. A conversation scene stops its quest when it ends
   (`FNAM` flag 0x02), so the quest stops too, and the gap is set to 0.
5. When it passes, [one of the pair starts the walk](#who-walks). In the same update the walk is
   asked, the gap is drawn, the scene's begin fragment is sent, phase 1 is chosen, and "a
   conversation plays" is set. The scene stays paused.

The scene goes on when the pair has met, with no time limit. The talk distance is
`iAISocialDistanceToTriggerEvent` (200 units), or `iAIMaxSocialDistance` when the actor sees the
partner or both sit. When the heights of the two differ by more than 20 units, 20 units are added.

| The [AI process level](../ai/ai-process-levels.md) of the walker | The pair has met when |
| --- | --- |
| High | The end of its path is within 100 units of the partner, and it is nearer than the talk distance. It may still walk |
| Lower | It is at the place and stands still |

When a High walker meets its partner, the two turn to each other if they stand. The scene goes on
from that moment, so the two do not have to face each other yet. The conversation package runs on
through the scene; only its walk step ends. A line starts at once, and its speaker turns while it
plays ([facing the listener](scenes.md#facing-the-listener)). A pair that is already together starts
at the pair's first AI update. The scene is stopped when one of them gets another current package
while it waits.
[Walking together](random-conversations.md#walking-together) describes the walk.

## Who walks

The first actor walks when it asked for the conversation, which means that it sent the `ADIA` event
itself. In every other case the second actor walks to the first. Examples are a quest that starts in
another way, and an `ADIA` that `DialogueActivate` sent.

- The mark "asked for it" is used once. The start of the walk clears it, and an actor that leaves
  the High level loses it.
- The choice does not look at AI that is off, seats, restraints, or a post to guard. Nothing
  chooses another walker later. An actor whose AI is off cannot ask, so its partner walks to it.
- A seated walker stands up only when it is farther away than the talk distance. The one it walks
  to stays in its seat.

A walker that cannot move has no fallback and no time limit. The scene stays paused, and no other
conversation scene can start, because this one counts as playing. The wait ends in two ways:

- One of the pair gets another package, loses its AI data, or meets an end condition such as death
  or combat. The scene then ends.
- The partner comes within the talk distance, while the AI of the walker runs. The scene goes on.

### A refused walk

The walk is refused when:

- the partner is part way into or out of a seat. This can happen only when the first actor walks. In
  the other case the check before the start already refuses the pair;
- the walker or the partner is already in a scene;
- the partner is missing, or has no AI data;
- the walker is dead.

The scene ignores the refusal. It is already paused, its gap is drawn, and it counts as playing.
Nobody asks for the walk again, and the pair go on with their normal packages. So the scene stays
paused with no time limit, and it blocks all other conversation scenes. The two ends above do not
work here, because only the conversation package runs those tests, and nobody has that package.

These things end such a scene:

- Another waiting scene that needs one of the actors, also another conversation scene. A
  conversation scene can always be interrupted.
- A script that force-starts another scene with one of the actors.
- One of the actors is sent after a crime or a trespasser.
- An "end" flag for death, combat, dialogue, or watching a fight ([behaviour
  flags](scenes.md#actor-behaviour-flags)).
- A script or a console command that stops the scene or its quest.

A `DialogueActivate` package that runs its own approach does not end the scene, but lifts its pause.

No story event stops the quest. Of the 900 `ADIA` quests, 820 have no script. The other 80 use 17
scripts, and only the one of the Dragon Bridge conversation stops its own quest, in a stage
fragment. No script of another quest points to one of the 900.

## The gap

The gap is a random time between `fRandomSceneAgainMinTime` and `fRandomSceneAgainMaxTime` (10 to
30 s in `Skyrim.esm`). It counts down only while no conversation plays, and only from the update of
a waiting conversation scene.

**When a conversation scene ends, in any way, the gap is set to 0.** So in effect there is no pause
after a conversation that ended, and the next waiting pair can start at once.

## A partner in an unloaded cell

- The walk is asked anyway, when the partner still has AI data.
- The scene ends when one of the two loses its AI data. This test belongs to the walk. So after a
  [refused walk](#a-refused-walk) no rule ends the scene, also when both actors unload.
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
