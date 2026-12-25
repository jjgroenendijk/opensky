---
type: Subsystem
title: Speech timers
description: How OpenSky applies the game settings that hold back the lines an NPC says on its own.
tags: [engine, dialogue, timers]
---

# Speech timers

The settings are on [the Skyrim page](../../skyrim/dialogue/speech-timers.md). How the others apply
is OpenSky's reading of their names.

A line is picked from the topics of its `DIAL` subtype, as the speaker's conditions allow. The clock
is the scene clock: the sum of the frame times.

Who speaks:

- A hello comes from the nearest NPC that detects the player with a line of sight inside the
  greeting distance, is not fighting, sleeping, in a scene, or in the conversation, and whose
  package allows hellos (`PKDT` interrupt flag 0x01). It looks at the player. In the game each NPC
  has its own greeting timer: after a hello it waits `fAIGreetingTimer`, and no NPC greets for
  `fAIExclusiveGreetingTimer`. Any line an NPC says to a target also restarts its own greeting
  timer.
- An idle line comes from a free NPC within 1000 units of the player. An NPC says idle lines
  only when its package has `PKDT` interrupt flag 0x80, it is not watching a fight, and no
  dialogue is active. Each NPC has its own idle line timer in the
  `fIdleChatterCommentTimer` window, and the line has no target. Each pass, one such
  NPC, picked by the seeded random source, looks for a line, so a crowd costs no more frame
  time than one NPC. The distance is OpenSky's; no setting names it. An NPC that finds no line
  waits the same seeded idle-line time before it looks again; that wait is OpenSky's choice.
  No hello and no idle line plays while the player is in a conversation.
- A taunt comes from any fighting NPC that is free, with no head turn.
- A comment on the player follows [the game's rule](../../skyrim/dialogue/player-comments.md). Each
  frame the game loop looks at what the player holds, pushes, stands on, aims at, and looks at, and
  records the acts. The strongest contact is the body that got the largest shove in the last
  movement step. The object he stands on is the first body under his feet.
- The reaction idle of a comment is left out while the NPC stands after a conversation or a comment,
  reacts to a bump, leaves its seat, pursues someone, or runs a guard's warning.
- An NPC that comments stands by the same 5 second countdown as after a closed conversation, and its
  own line ends the stand.

The ambient pass runs every 15 frames. A line chosen while the delay of `fSpeechDelay` runs is
queued; the queue is not saved.
