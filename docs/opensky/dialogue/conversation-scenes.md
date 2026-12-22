---
type: Subsystem
title: Conversation scenes
description: How OpenSky starts conversation scenes, brings the partners together, and turns the speaker.
tags: [engine, dialogue, quests, runtime-state]
---

# Conversation scenes

The game's rules are on [the Skyrim page](../../skyrim/dialogue/conversation-scenes.md).

A conversation scene waits its turn. While it waits, it needs two partners, no other playing
conversation scene, and a gap that is over. The gap counts down once a frame, and only from the
update of a waiting conversation scene. A partner that another scene holds makes the gap 1 second.
In the same frame, and in every frame of the wait, the scene stops each interruptible scene that
holds one of its actors. A pair that may not talk ends the scene, and a dead partner is such a pair.
An actor with the "end on death" flag ends the scene also while the gap runs.

When its turn comes, four things happen in one frame. The scene draws the next gap from 10 to 30
seconds. It holds its actors, sends its begin fragment, and asks the
[social pass](../../skyrim/dialogue/random-conversations.md#walking-together) to bring the pair
together. The first partner walks to the second. When a script turned the first one's AI off, the
second walks instead. The scene is then in the stage `held`, with no
time limit. It goes on when the walker is nearer than the talk distance and its path ends within 100
units of the partner. The walker then takes its last steps while the scene plays, and turns its body
to the partner where it stops. It ends when a partner dies or gets another current package.

The gap is 0 again when the scene ends, so the next waiting pair can start at once. The 2 seconds of
`fAIWalkAwayTimerForConversation` come after the last phase only. OpenSky does not read the
setting. A pause of a conversation scene ends only when the reason is gone and the pair stands
together.

A partner with no loaded body does not stop the walk. When a loaded cell holds the partner's
place, the speaker walks there once, and the same distance rule decides. An actor without a body
has no lines, so its lines end at once.

## Facing the listener

A dialogue action with the "face target" flag tests the speaker's head before its line, in any
scene. The listener is the action's look target, or the other partner of a conversation scene. The
angle is flat. It lies between the front of the posed head bone, with the head tracking turn on top,
and the line to the listener. The limit is 20 degrees, or 80 while the speaker walks.

Outside the limit the line waits only when `HeadTrackingCoordinator` says that the neck cannot reach
the listener. That needs a race with graph head tracking, a head that nothing holds still, and a
target more than `fTrackXY` (60 degrees) from the front of the body. The body then turns, and the
test runs again each frame. A target more than 120 degrees to the side is waited for only when it is
the speaker's own partner. A listener past `fAIMaxHeadTrackDistance` is not waited for, nor one that
rides the same mount, nor a pair of seated NPCs. A speaker that the streamer cannot turn starts its
line at once ([unverified values](../unverified-values.md)).

The trace of `openskycli game state scenes` shows "waiting for its partners to meet" and "speaker
turns to the listener".
