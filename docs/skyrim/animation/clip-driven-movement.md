---
type: Game Behaviour
title: Clips that move and turn an actor
description: What a clip's own travel and turn do to the player and the camera, and what the controls still do.
---

# Clips that move and turn an actor

Many clips carry their own travel and turn, called root motion. Two variables of the behaviour graph
decide who places the actor in a frame: `bAnimationDriven` and `bAllowRotation`.

| State | Travel | Turn |
| --- | --- | --- |
| Both false | The controls, or the AI | The controls, or the AI |
| `bAllowRotation` true, `bAnimationDriven` true or false | The clip | The clip's turn plus the turn of the controls or the AI |
| Only `bAnimationDriven` true | The clip | The clip |

- The clip replaces the movement of the controls completely. Movement keys add no speed while either
  variable is true.
- The clip's turn is added to the heading in every frame. With several clips at once, the game uses
  their weighted average. A mirrored clip turns the other way.
- The clip's travel is multiplied by the scale of the actor.
- While the AI drives the player, as in `SetPlayerAIDriven`, the walk to furniture, or mounting, the
  rules for an NPC hold instead.

Example of both turns: a power attack in a mod turns 30 degrees left while the player looks 20
degrees right. The body ends 10 degrees to the left. The game's own clips of this state, such as
power attacks, sprint attacks, and dodge rolls, turn 0 to about 0.1 degrees.

## The graph of the view in use

The player has one graph for each view. The two variables, the travel, and the turn all come from
the graph of the view in use, and change at the moment the view changes. The two graphs hold
different motion for the same action:

| Clip | Third person | First person |
| --- | --- | --- |
| `1HM_StaggerBackLarge` | 82 units back | No travel |
| `H2H_StaggerBackLarge` | 152 units back | 152 units back |
| `BleedOut_TransIn` | Turns 100 degrees | Not in the project |
| `BumpedFromRight` | Turns 105 degrees | Not in the project |
| `Chair_FrontEnterVar1` | 2.83 s, 63.5 units forward, 180 degrees | 1.27 s, 39.5 units forward, 180 degrees |
| `Chair_LeftExit` | 52 units, 90 degrees | No travel, no turn |
| `CartPrisonerCExit` | 15.7 s, 330 units back, 167 degrees | 11.4 s, 280 units back, 179 degrees |
| Turns on the spot, such as `MT_TurnRight60` | 60 degrees | Not in the project |

## Look input during such a clip

With only `bAnimationDriven` true, look left and right is dropped in each frame. It is not stored
and not applied later. Look up and down never tests the two variables: it works as usual in both
views. Example: during a stagger the player moves the mouse right and up. Only the "up" has an
effect.

In third person the clip's turn also turns the camera, which
[follows the heading](../camera/player-camera.md#how-the-camera-follows-the-heading). The
[free turn](../camera/player-camera.md#the-free-turn) does not test the two variables. So in a clip
that does not travel, with the weapon away, look left and right turns the camera round the body.

In first person the clip's turn turns the view. The eye also follows the camera bone of the
first-person model, so the view is the heading, plus the camera motion of the clip, plus the look
pitch. A player who sits, mounts, or is driven by the AI has a separate view turn of at most 90
degrees to each side.

The player's pitch does not tilt the clip's travel. A root pitch in a clip would be added to the
look pitch, within its limits, but no clip of the player's two projects has one. While the AI drives
the player, the pitch of a clip is dropped.

## The end of the clip

The new heading stays, and the controls work again from the next frame. The third-person camera
closes what is left of its glide, which takes at most about 0.05 s. In first person nothing has to
catch up.

Example: a player with the weapon out, in third person, gets a clip that turns 180 degrees in 1.17
s. That is 154 degrees a second, slower than the camera, so the camera stays one frame behind.
Moving the mouse left or right changes nothing. A turn of 90 degrees in 0.1 s would leave the camera
up to 30 degrees behind.
