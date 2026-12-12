---
type: Subsystem
title: Actor behaviour graphs
description: How each NPC and creature runs its race's Havok behaviour graph, how far from the
  camera a graph updates, and what its events and variables reach.
tags: [engine, animation, behavior, ai, app-ui]
---

# Actor behaviour graphs

Each loaded NPC and creature runs the Havok behaviour graph its race names, the same kind of
graph the player runs ([behaviour runtime](behavior-runtime.md)). The graph poses the
skeleton, fires animation events such as `FootLeft`, and holds the variables that conditions and
Papyrus read.

## Finding the graph

The race record names one behaviour graph per sex, a path under `Data\meshes`, for example
`Actors\Canine\WolfProject.hkx`. A female actor uses the female path when the race has one, else
the male path. OpenSky resolves the actor's race through its template chain
([actor records](actor-resolution.md)).

The path is a project file. It names a character file, and the character file names the behaviour
graph, the rig, and the clips. Some projects list few clips and let the behaviour find the rest
by folder, so OpenSky also offers every clip under the project's `animations` folder.

All actors of one race share one decoded project, one rig, and one clip cache. Only the graph
state is per actor. Decoding and clip loading run off the main actor; the frame drains them.

Until the graph has a first complete pose, the actor keeps its own idle or walk clip. A graph
whose first update reaches a clip that still loads gives no pose, so a horse that starts to walk
while its clips load does not show its rest pose.

## Stepping

The graph steps in the world update, right after the idles, so an idle event raised this frame
reaches the graph in the same frame.

| Distance from the camera | Update |
| --- | --- |
| Up to half the full-rate distance (default 1,024 units) | Every frame |
| Up to the full-rate distance (default 2,048 units) | 30 times a second |
| Up to the graph distance (default 6,144 units) | 15 times a second |
| Further | Not at all; the actor keeps its last pose |

Both distances are settings, so a crowded scene can trade distance for frame time. The values
are OpenSky's; the game does not state its own. Movement, perception, and particles use the
same distances ([update bands](update-bands.md)).

Each step sets the locomotion variables from the actor's movement: `Speed`, `Direction`,
`TurnDelta`, `IsSprinting`, `IsSneaking`, `IsNPC`, and the player flags set to false. It sets
the three perspective flags to third person
([first person](first-person.md)); unset, a drawn weapon takes the first-person states. It also
sets `weapAdj` from the NPC's weight
([body-weight layer](behavior-clips.md#body-weight-layer)). A change of
movement raises `moveStart`, `moveStop`, `SprintStart`, `SprintStop`, `SneakStart`, or
`SneakStop`.

The [speed data](../formats/speed-data.md) of the actor's project turns `Speed` into the blend
speed the graph plays, and `TurnDelta` is in degrees per second
([locomotion graph](locomotion-graph.md#names)).

`Speed` is the actor's measured travel, divided by its scale and smoothed over 0.2 s, so one frame
without a move does not drop it to zero. The parametric locomotion blender reads it to pick walk or
run. A mover that asks to walk but stays under 10 units per second for 0.5 s is shown to its graph
as stopped: it gets `moveStop`, and `moveStart` again once it moves. Example: an NPC blocked by
another in a doorway stands instead of walking on the spot. The thresholds are OpenSky's.

## Pose

While a graph runs, it poses the actor. A combat or idle clip that overrides the pose still wins
while it plays.

The mover moves a walking actor; the graph's walk and run states keep `bAnimationDriven` false,
so the game also moves them by the movement speed. When the graph sets `bAnimationDriven`, as an
attack, an idle, or a turn in place does, its root motion moves and turns a standing actor. With
`bAllowRotation` also set, only the travel applies. Root motion does not move an actor that walks,
turns to a target, or flies, because those already place it.

A seated or sleeping actor (sit state 1 to 4, sleep state 5 to 8) is moved directly instead. The
clip's travel is turned by the actor's heading, for a non-player actor first tilted by its
pitch, and added to the position, its Z included. There is no ground test and no gravity, and
the controller is then placed at the new point and turned to the heading. The clip's turn still
changes the heading; while seated the look-down pitch is limited to `fSittingMaxLookingDown`
(40 degrees). In a paired animation at sit state 3 no root motion applies. Example: at Helgen
the player, still in the chopping block, moves 187 units back with the clip's own height
([furniture](furniture.md#sitting-down-and-standing-up)).

A standing actor's root motion goes through its character controller, the player and an NPC alike. Each
frame the motion of every active clip with weight above 0 is weighted and summed, divided by the
total weight, and scaled by the actor's scale. A mirrored clip negates its X travel and its turn.
The actor's pitch tilts the travel. The motion over the frame time is the controller's wanted
velocity. On the ground the controller lays it along the ground and adds gravity, so the clip's Z
does not lift or sink the actor: it stays on the collision it stands on, such as a stone platform
above the terrain. The Z counts only off the ground, as in flight or swimming. An actor that loses
its footing falls. The graph turns this on and off with the animation events
`StartAnimationDriven`, `StartMotionDriven`, and `StartAllowRotation`.

A rider on a horse does not run a graph. It plays the rider clip of its mount's gait instead.

## Events and variables

Every event a graph fires goes where the player's events go: sounds and effects
([animation events](animation-events.md)), Papyrus `OnAnimationEvent`, and footsteps.
`FootLeft` and `FootRight` play a footstep at the actor's feet
(<https://ck.uesp.net/wiki/Animation_Events>). The footstep set comes from the actor's own armour
addons ([footstep](../formats/footstep.md#arma-sndd)): worn feet pieces first, then every other part
it was drawn with, then the default set. A creature's skin names its set on a part with no feet
slot. Example: `SkinHorse` lists `NakedHorseAA`, whose set `NPCHorseFootFootstepSet` answers the
`FootFront` and `FootBack` events of the horse's walk and run clips. The skin also lists
`NakedDogAA`, but that addon is for `DogRace`, so a horse is never drawn with it.

A walking NPC's step uses the material its walk controller stands on, as the player's does, so a
horse on a stone road sounds different from one on snow.

A step farther from the listener than its sound's output model reaches is skipped before a voice
starts. Vanilla NPC steps use `SOMMono01800`, whose attenuation ends at 1,800 units, so the game
plays them silent there too. Starting a voice for every step in a full market halved the frame
rate in a Release benchmark.

`GetGraphVariableInt` and `GetGraphVariableFloat` read the actor's own graph
(<https://ck.uesp.net/wiki/GetGraphVariableInt>). Papyrus `PlayAnimation`,
`PlayAnimationAndWait`, `GetAnimationVariable*`, and `SetAnimationVariable*` reach the actor's
graph when the reference has no object graph.

An idle on a graph-driven actor is sent as its graph event, and the graph plays it. A held idle
ends with `IdleForceDefaultState`. No open spec names that event. The human graph of the install
declares it, next to `WeapEquip` (draw) and `Unequip` (sheathe).

## When an attack may start

The game starts an NPC's attack only when the actor is ready for it. With no attack running, the
graph bool `IsAttackReady` must be true. With an attack running, the attack state must be the
window for the next attack; bows and crossbows have their own window. The attack step does not
read `IsEquipping` or `WeapEquip_Out`. So an NPC waits for its draw only while its graph keeps
`IsAttackReady` false. In the vanilla graphs, a `BSIsActiveModifier` in `1hm_behavior.hkx` writes
it, and that file runs only once the weapon is out.

A combat change of the equipped items is allowed only while the graph bool `bEquipOk` is true.
