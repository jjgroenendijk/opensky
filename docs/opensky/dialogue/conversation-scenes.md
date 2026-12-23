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
seconds. It holds its actors, sends its begin fragment, and asks the [social
pass](../../skyrim/dialogue/random-conversations.md#walking-together) to bring the pair together.
`SocialState.askers` marks each actor whose own `ADIA` started a quest. A marked first partner
walks to the second. In every other case the second walks to the first. The scene is then in the
stage `held`, with no time limit. It goes on when the walker is nearer than the talk distance and
its path ends within 100 units of the partner. The walker then takes its last steps while the scene
plays, and turns its body to the partner where it stops. It ends when a partner dies or gets
another current package.

A marked first partner is refused when the second is on its way into or out of a seat. Nobody walks
then, and the scene stays `held` until something else stops it. A save does not keep the refusal, so
after a load the scene asks for the walk again.

The gap is 0 again when the scene ends, so the next waiting pair can start at once. The 2 seconds of
`fAIWalkAwayTimerForConversation` come after the last phase only. OpenSky does not read the
setting. A pause of a conversation scene ends only when the reason is gone and the pair stands
together.

The end of the scene also ends the conversation of the pair, so both are free for the next one.

A partner with no loaded body does not stop the walk. When a loaded cell holds the partner's
place, the speaker walks there once, and the same distance rule decides. An actor without a body
has no lines, so its lines end at once. A walker with no loaded body stands still. The scene then
waits until it is near its partner.

## Facing the listener

A scene line starts at once, and `HeadTrackingCoordinator` turns the head to the listener. For an
action with the "face target" flag, `StorySceneFacingAdapter` also turns the body while the line
plays. Each frame it takes the angle between the front of the posed head bone and the line to the
listener. It asks `HeadTrackingCoordinator` whether that angle is out of the head's reach, turns the
body until it faces the listener within 5 degrees, and lets go when the line ends. The
[rules](../../skyrim/dialogue/scenes.md#facing-the-listener) say who does not turn.

A line waits only when the speaker still looks at the player as its dialogue target. The trace of
`openskycli game state scenes` then shows "speaker turns to the player". It shows "waiting for its
partners to meet" for a pair that still walks.
