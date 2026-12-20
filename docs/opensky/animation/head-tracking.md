---
type: Subsystem
title: Head tracking
description: How OpenSky turns the neck and head on top of the clip an actor plays.
tags: [engine, animation, actor, dialogue, scenes, app-ui]
---

# Head tracking

The game's rules for what an actor looks at are on [the Skyrim
page](../../skyrim/animation/head-tracking.md).

The turn is drawn on top of
the clip the actor plays, so it works with any idle, walk, or combat clip. It needs each actor to
have its own skinning palette ([actor animation](actor-animation.md)).

## In OpenSky

The social pass picks the default target by the game's rules
([random conversations](../dialogue/random-conversations.md)), with the first valid
candidate in place of the score, and the player tested first. OpenSky reads "level 1 or more" as
its own `GetDetected` test: the looker has detected the player. The flag that keeps a tracked
player is the line-of-sight result of OpenSky's last detection evaluation of the pair.

## How the head turns

The look is two angles measured from the body's forward axis: yaw to the side and pitch up or
down. The target is taken into the actor's own frame through the drawn transform, and the
angles are measured from an eye point 120 units up. So the turn does not depend on how each
bone's own axes point.

The limits and the speed come from the game settings, read again from `Skyrim.esm` with `openskycli
gmst list`. Two more rules are OpenSky's own: a target further round than 108 degrees is behind, so
the actor looks ahead; the neck takes 40 percent of the turn and the head the rest.

Between the two speed angles the speed is a straight blend, capped at `fTrackSpeed`. The axis
with more to turn moves at that speed, and the other by the same share of its own turn, so the
head moves in a straight line and both angles arrive together. A head at rest does not move while
its goal stays inside the dead zone. Once the goal leaves it, the head turns until it arrives.
A head with no target always turns back to forward.

[WARNING] The wiki gives these settings no units. OpenSky reads the angles as degrees and the
speeds as degrees per second, because a 60 degree yaw matches what an actor does in the game.
The pitch range is wider than the 30 degrees OpenSky used before; it was not compared with the
game. The behind angle and the neck share are OpenSky's own.

### Glances

While an actor looks at a target, it can glance away. Each cycle lasts the reset timer. At the
start of the cycle the actor looks straight at its target. After the pick timer it glances by a
random offset on each axis, with a random sign, for a random stay time. Then it looks back. In
dialogue the `fAIHeadTrackDialogue...` settings apply, else the `fAIHeadTrack...` ones.

Each actor's cycle starts at a point taken from its form ID, so a crowd does not glance
together.

[WARNING] Every offset is 0 in vanilla, so a vanilla actor never glances, and the game could
not be observed to confirm this reading. How the timers fit together, and degrees as the unit,
are OpenSky's reading of the names.

The neck bone `NPC Neck [Neck]` turns first, about its own position, with every bone under it.
Then `NPC Head [Head]` turns about its new position, with every bone under it, such as the eyes.
A skeleton without these bones, such as a horse, is left as it is.

A speaking actor's [lip track](lip.md) adds a small pitch, yaw, and roll on top of
the look, through the same two bones and shares. Roll tilts around the forward axis. The lip
track's turn has no limit and no speed: it follows the recorded curve.

The eyes move as face morphs, not as bones ([face morphs](../actors/face-morphs.md)).
