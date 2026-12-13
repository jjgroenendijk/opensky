---
type: Subsystem
title: Lip sync
description: How a voice line's lip track drives one actor's FaceGen expression morphs on the
  audio clock, the fallback clock, and the release to the bind pose.
tags: [engine, dialogue, voice, lip-sync, facegen, audio]
---

# Lip sync

Every loaded actor with FaceGen expression targets has a lip sync player beside its face morph
player ([face morphs](face-morphs.md)). The track format is on the
[.lip](../formats/lip.md) page, and the voice container on the [.fuz](../formats/fuz.md) page.

## Starting a line

Starting a `.fuz` voice line decodes its `.lip` part, if there is one. The line goes to the speaker
of the open conversation, or else to the actor under the crosshair. That actor's player starts. It
never stops the audio.

Starting another line replaces the current one.

## The clock

The audio source is the clock. The audio engine publishes the source's elapsed time through a
small lock-protected clock. The render animation reads it at 30 Hz and maps the file's numbered
slots to named TRI targets.

If the source stops publishing, the line switches once to the render animation clock, anchored
at the line's original start. It does not switch back if a late audio time appears. Switching
back would make the mouth jump in the middle of a sentence.

## Weights

The face morph player keeps manual debug weights and lip weights apart. It adds them and clamps
the sum when it updates the actor's morph buffers. Turning lip sync off clears only the lip part.

When a line ends normally, the mouth does not hold its last shape. The last weights fade in a
straight line to the bind pose over 0.15 seconds.

## What is shown

The file stores numbered slots, not names. So the mapping is made visible. A snapshot shows the
actor, the line, which clock is in use, the track time, the live mapped weights, active slots
with no mapping, and whether the release fade is running.

## The game's lip clock

In the game the lips follow the frame time, not the audio. When a voiced line starts, the lip
track goes on the face at time 0, and the audio starts later:

- the delay is `fSpeechDelay` (0.1 s in `Skyrim.esm`) plus the track's lead, capped at 10 s;
- the lead is the track's negative start offset: a start of −N frames delays the audio by N/30 s.
  Vanilla tracks lead by 3 to 9 frames, mostly 5 (0.167 s).

So the mouth moves about 0.1 s before the authored timing. Each frame adds its frame time to the
track time; a long frame moves the lips by the whole frame. The lip time stops while the game is
paused. Nothing reads the audio position back, so there is no resync. A frame that skips the
actor's face update leaves the lips behind for the rest of the line.

The track plays at 30 frames per second with no blend between frames: the frame shown is the
track time times 30, rounded down. A frame has 16 phoneme weights, and some tracks add a second
set of 17. The track stays on the face until its frame count / 30, plus the lead, plus 0.2 s;
the last frame holds until then. Then every weight drops to 0 at once.

A line with no lip file, or with the response flag for no lip file, starts its audio after
1 ms, with no `fSpeechDelay` and no lead. The mouth gets no phonemes.

Example: a line with a 5-frame lead starts the lip track at 0 s and the audio at
0.1 + 5/30 = 0.267 s.

## How long a line lasts

Every line, from a scene, the AI, a script's `Say`, or the dialogue menu, uses one speech timer
per actor. The timer counts down in frame time, so it stops while the game is paused.

- When the audio length is known, the timer is the audio length plus `fGameplayVoiceFilePadding`
  (0.5 s in `Skyrim.esm`). A per-actor switch turns the padding off. The game turns it on just
  before an actor says a breath or shout topic: out of breath, the sprint breath, the bow-zoom
  breath on zooming in and out, the gasp on leaving water, and the shout start and end topics.
  It goes off when the shout ends or is cancelled, and when the actor has no speech pending.
- When the length is not known, the timer is the number of text characters times
  `fAIDefaultSpeechMult`, plus the padding. A line with no text counts as 20 characters.
- The timer is set while the voice file loads, so it already runs during the start delay. A line
  therefore ends at about audio end + padding − start delay: about 0.23 s after the audio for a
  line with a 5-frame lead. When the delay is longer than the padding, the line ends before its
  audio does.
- A talking activator or a plain reference with no voice file lasts `fSubtitleSpeechDelay` (8 s).

When the timer runs out, the actor stops talking, but the audio plays on to its end. A scene
dialogue action ends on the first update where its speaker no longer talks and no line still
waits to start. So the padding is part of a scene line. In the dialogue menu, the next response,
or the next menu step, starts when the timer runs out, not when the audio ends. Each response
waits again for `fSpeechDelay` plus its lead before its audio starts.

Example: two responses with a 5-frame lead each. The second response's lip track starts
0.5 − 0.267 = 0.233 s after the first audio ends, and its audio 0.267 s after that.

## What stops a line

The voice stops at once, with no fade, only when:

- the speaker drops out of full AI processing, as when it gets far from the player, its cell
  unloads, or it is disabled or deleted;
- the game interrupts the speaker's current speech on purpose.

When a line is cut, its lip track is removed, the face blends back to rest over 0.75 s (the
phonemes and the expression modifiers go to 0), and the actor stops talking at once.

The end of the speech timer and the end of a scene dialogue action do not cut the audio.

These cut a line:

- A scene dialogue action that starts while its speaker still talks. The voice stops at once,
  the speaker's current response is cleared, and the new line starts on a later update. The old
  line can come from a hello, idle chatter, a script's `Say`, or another scene. The lines of one
  scene do not cut each other, because an action ends only after its speech timer ends
  ([scene actions](scenes.md#actions)).
- In the dialogue menu: closing the menu, picking a topic while the actor speaks, and a plain
  skip in the middle of a topic while the speaker talks. That cut moves the menu to the next
  response. A skip on the last response does not stop the voice: it plays to its end, until the
  player picks a topic, or until the menu closes.

A line from the AI, such as a hello, a combat bark, or a detection line, is dropped when its
actor is still talking or its voice still loads. Nothing is queued, and no kind of line has
priority at this check. Different actors may talk at the same time.

A script's `Say` is dropped the same way. Before that check, `Say` sets the actor's speech timer
to −1, so the old line ends, with its lip track removed and its face reset, on the first update
after its audio stops. With "speak in player's head" set, `Say` cuts the old line at once and
plays the new one.

A line is never started when the speaker is farther than the voice output model's maximum distance
from the listener on any one axis, a box rather than a sphere. A distance equal to the maximum
counts as too far. The listener is the audio listener, which follows the player camera. The
speaker's point is its reference origin, at the feet. Then the line has no audio and no length. The
test applies outside scenes and in interruptible scenes; a speaker in a scene that is not
interruptible skips it. A speaker in dialogue with the player skips it too. The player is not
exempt.

The voice output model is the `INFO`'s own model when the `INFO` has flag 0x2000. Otherwise an
NPC uses the "Dialogue Output Model (3D)" default object, `SOMDialogue3DDefault` in `Skyrim.esm`,
whose maximum distance is 3000. The player uses "Dialogue Output Model (2D)", `SOMDialogue2D`,
which has no `ANAM` and so no limit. The voice type plays no part.

Voices close to the listener are made easier to hear. A voice within 250 units of the listener
counts as highlighted; every other voice is in a non-highlighted group. While any highlighted
voice plays, the non-highlighted group is turned down by 12 dB; otherwise it plays at full volume.
The change takes 0.5 s, and a voice leaves the highlighted list 0.5 s before its audio ends. The
player's dialogue partner is left out of these groups: it moves to the dialogue sound category
with a 1 s fade. These lower the volume only; they never stop a line.

## Where OpenSky differs

- The distance test measures from the speaker's head, not its feet. An NPC's range is the
  `SOMDialogue3DDefault` maximum of 3000, fixed, not read from the default object. A line
  that fails the test in an interruptible scene still keeps its length, so the scene waits for
  it. A speaker whose body is not loaded gets a line of 0 s.
- A script's `Say` with "speak in player's head" set is dropped like any other `Say`.
- Voices are not grouped by distance. While the player is in dialogue, OpenSky lowers the other
  voices to half their level and the music to 0.4, whatever the distance.
- A track whose lip data does not decode still delays the audio by `fSpeechDelay`.
