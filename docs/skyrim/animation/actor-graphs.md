---
type: Game Behaviour
title: Actor behaviour graphs
description: "How each NPC and creature runs its race Havok behaviour graph, and what its events and variables reach."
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
the male path.

The path is a project file. It names a character file, and the character file names the behaviour
graph, the rig, and the clips. Some projects list few clips and let the behaviour find the rest
by folder.

## Pose

The mover moves a walking actor; the graph's walk and run states keep `bAnimationDriven` false,
so the game also moves them by the movement speed. When the graph sets `bAnimationDriven`, as an
attack, an idle, or a turn in place does, its root motion moves and turns a standing actor. With
`bAllowRotation` also set, its turn is added to the turn of the controls or the AI. For the player
the clip replaces the movement of the controls, and the two graphs of the player hold different
motion ([clips that move and turn an actor](clip-driven-movement.md)). Root motion does not move an
actor that walks, turns to a target, or flies, because those already place it.

A seated or sleeping actor (sit state 1 to 4, sleep state 5 to 8) is moved directly instead. The
clip's travel is turned by the actor's heading, for a non-player actor first tilted by its
pitch, and added to the position, its Z included. There is no ground test and no gravity, and
the controller is then placed at the new point and turned to the heading. The clip's turn still
changes the heading; while seated the look-down pitch is limited to `fSittingMaxLookingDown`
(40 degrees). In a paired animation at sit state 3 no root motion applies. Example: at Helgen
the player, still in the chopping block, moves 187 units back with the clip's own height
([furniture](../world/furniture.md#sitting-down-and-standing-up)).

A standing actor's root motion goes through its character controller, the player and an NPC alike.
Each frame the motion of every active clip with weight above 0 is weighted and summed, divided by
the total weight, and scaled by the actor's scale. A mirrored clip negates its X travel and its
turn. The actor's pitch tilts the travel. The motion over the frame time is the controller's wanted
velocity. On the ground the controller lays it along the ground and adds gravity, so the clip's Z
does not lift or sink the actor: it stays on the collision it stands on, such as a stone platform
above the terrain. The Z counts only off the ground, as in flight or swimming. An actor that loses
its footing falls. The graph turns this on and off with the animation events `StartAnimationDriven`,
`StartMotionDriven`, and `StartAllowRotation`.

A rider on a horse still runs its own graph. The graph runs the horse behaviour, which plays the
rider clip of the mount's gait ([the values](actor-state-graph.md#how-the-game-picks-istate)).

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
`GetGraphVariableInt` and `GetGraphVariableFloat` read the actor's own graph
(<https://ck.uesp.net/wiki/GetGraphVariableInt>). Papyrus `PlayAnimation`,
`PlayAnimationAndWait`, `GetAnimationVariable*`, and `SetAnimationVariable*` reach the actor's
graph when the reference has no object graph.

The player has two graphs, one for each view. Events and written values go to both. A value is read
from the graph of the view in use.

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

The draw is finished when the clip sends the event `weaponDraw`. Then the weapon goes to the hand,
and the actor counts as "weapon out". The player follows the same rule. When the draw is refused,
the actor keeps the wish and tries again. When a knockdown comes in the middle, the actor starts the
draw again after it stands up.

A combat change of the equipped items is allowed only while the graph bool `bEquipOk` is true.
