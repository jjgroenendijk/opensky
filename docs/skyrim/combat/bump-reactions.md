---
type: Game Behaviour
title: Bump reactions
description: What a calm NPC does when the player walks into it, and which game settings time it.
tags: [engine, ai, packages, dialogue]
---

# Bump reactions

When the player, or the horse the player rides, walks into a calm NPC, the NPC says a line, steps
aside, and then goes back to its package. The settings come from the install. The CK wiki table
(<https://ck.uesp.net/wiki/Category:Settings>) names them without a use.

| Setting | Install | Use |
| --- | --- | --- |
| `fBumpReactionSmallDelayTime` | 1 s | How long a small bump must touch the NPC before the reaction starts |
| `fBumpReactionIdealMoveDist` | 125 | How far the NPC steps, straight away from the player |
| `fBumpReactionMinMoveDist` | 75 | The step is never shorter than this |
| `fBumpReactionSmallWaitTimer` | 3 s | How long the NPC stays out of its package after the step. Also the wait before the same NPC says another bump line |

The player touches an NPC when the two capsules overlap on the ground, and their feet are less
than one player height apart. The NPC must be alive, not
fighting, not in a scene, and not the one the player talks to.

A bump is big when the player sprints, or when the speed is at least 600 units a second. A big bump
has no delay: the reaction starts at once. Every other bump is small.

## The steps

1. A small bump touches the NPC for 1 second. A big bump skips this step.
2. The NPC leaves its package and says a line of the `DIAL` subtype `ACAC`, as its conditions
   allow, looking at the player.
3. It walks to a point the step distance away from the player.
4. After the hold time, its package starts again.

An NPC that stands after a [conversation with the player](../dialogue/mode.md#when-the-menu-closes)
can be bumped too. The reaction takes the place of the stand, and the stand does not come back.

An NPC that is already reacting does not start a second reaction.
