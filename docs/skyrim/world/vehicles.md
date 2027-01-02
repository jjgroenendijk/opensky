---
type: Game Behaviour
title: Vehicles
description: How a reference rides another in the game - a cart towed by a horse, a rider on a cart or on a horse - and how a rider leaves a vehicle.
tags: [engine, papyrus, actors]
---

# Vehicles

A vehicle is a reference that carries another reference. There are three kinds of link:

- A cart towed by a horse: `TetherToHorse(horse)` on the cart.
- A rider on a vehicle: `SetVehicle(vehicle)` on an actor. `SetVehicle(None)` takes the actor
  off again.
- A rider on a horse: a placed actor whose `ACHR` has an `XHOR` field ([placed
  references](../formats/placed-references.md)) gets on that horse when a package with "Ride Horse
  if possible?" on passes a test ([NPC riding](npc-riding.md)).

`SetVehicle` with an actor does not seat the rider. It makes that actor the rider's own horse.

Sources: <https://ck.uesp.net/wiki/SetVehicle_-_Actor> and
<https://ck.uesp.net/wiki/TetherToHorse_-_ObjectReference>.

## Towing

A towed cart is a set of physics bodies pulled by the horse
([the game's tow rig](cart-tow-rig.md)). The cart does not steer or brake by itself: it
is dragged, so a cart stops because its horse stops. Its bodies collide like any other physics
body, so in a line of carts nothing but the horses' own stopping places keeps a cart from running
into the one in front.

`TetherToHorse` first moves a standing horse 200 units ahead of the cart's origin, on the cart's
+Y axis, facing the cart's way. A horse that walks at that moment stays where it is.

Plugins place carts a little above the terrain (`Cart1` sits 11.5 units up) and the game's
physics settles them.

The game's cart bobs: its 36-sided, off-centre wheel hulls lift the axles by up to about 0.4 units,
and the ground moves the wheels. The horse's gait does not reach it
([how the cart moves up and down](cart-tow-rig.md#how-the-cart-moves-up-and-down)).

A tethered cart never rests. Its bodies stop being simulated only in two cases: a script gives the
cart a held motion type, as stages 42 and 43 of `MQ101` do for the parked carts, or its model
unloads. A save does not keep the tether.

## Wheels

The wheels are free hinge bodies in the physics simulation: contact and friction with
the ground roll them, with no separate ground queries. The cart's six bodies and five joints are
all simulated ([cart tow rig](cart-tow-rig.md)).

## Collision

The cart has no rolling sound of its own. Its physics bodies play only impact sounds, as every
physics body does: a new contact slower than 60 units a second is silent; above that, each side
plays its own material's impact sound, the heavy sound above 160 units a second when the material
has one, and each material pair plays at most once every 150 ms. The steady creak of the opening
ride is a quest sound (sounds).

## Riders

`SetVehicle` puts the rider's root on the vehicle's root. Each update, the root takes the vehicle's
physics body transform, or the vehicle node's world transform when there is no body, with no
offset and the full rotation. The position and heading are copied back to the rider's reference.
For a rider that is not the player, `SetVehicle` also sets the root's own scale to 1.0. The rider's
seat idle then moves the body into its seat. In the cart idles, such as `IdleCartPrisonerCIdle`,
the root bone has no offset and the `NPC COM` bone carries the seat, for example
(-33.5, -199.6, 138.8) for seat A, in the cart's frame. This was read from the clips on the
install.

A seat idle holds: its state in `0_master.hkx` plays a looping clip (`m_mode` 1), so the rider stays
seated until another idle, such as a cart exit, replaces it ([idle
runtime](../animation/idle-runtime.md)).

The player follows the same rule, for both of the player's skeleton roots: the third-person one
and the first-person one. The first-person eye is the `Camera1st [Cam1]` node of the first-person
skeleton, wherever the first-person graph puts it, so the seat clips place the view. While the
player has a vehicle link, the first-person position spring and the camera collision are off
([camera on a vehicle](../camera/vehicle-camera.md)).

A horse rider's root sits on the horse's `SaddleBone`, a node of `meshes\actors\horse\character
assets\skeleton.nif` (read on the install). The bone comes from the horse's live pose every frame,
so the rider moves with the horse's gait. In the game the rider hangs under the saddle node with no
offset and no turn of its own: it takes the bone's whole world position and rotation, in first and
third person. The saddle node is the `saddle` entry of the mount's body part data, or `SaddleBone`
without one ([riding](riding.md#mounting-and-dismounting)).

The link starts when the mount animation is asked for. The path the horse was on ends then, or
earlier for an NPC, when it starts its walk to the horse. While the link lasts, the horse runs no
package of its own ([ridden mounts](../ai/ai-process-levels.md#ridden-mounts)). Neither the distance
between the two nor their cells end it. Each of them changes cell by its own position, so for a
moment they can be in two cells.

The horse walks the rider's package, so it is the horse that enters triggers. At Helgen this
matters: the gate triggers fire only for the riders' horses, never for the cart horses
([opening cart ride](opening-cart-ride.md#the-gate-triggers)). The rider plays the
clips in `meshes\actors\character\animations\horse_rider\`: `idle.hkx` while the horse stands, and
`walkforward.hkx` or `runforward.hkx` as the horse walks or runs. A clip that does not load leaves
the rider in the clip it plays.

The mounted pose comes from the rider's own behaviour graph. Mounting sends the rider's graph a
mount event, or an instant mount event that skips the mount animation, and puts the rider in the
same sit state as a cart passenger. The horse drives no pose of the rider.

`MQ101` calls `Game.SetHudCartMode` for the ride, which hides the HUD but keeps the subtitles
([HUD modes](../ui/hud.md#hud-modes)).

## Leaving a vehicle

A rider leaves its vehicle in one of four ways:

- `SetVehicle(None)`, or `SetVehicle` with the rider itself, as the
  [Creation Kit wiki](https://ck.uesp.net/wiki/SetVehicle_-_Actor) says.
- The rider's graph sends `ExitCartEnd`. This is the rule for cart passengers.
- A step of a horse rider's package does not ride: "Ride Horse if possible?" is false or missing. A
  static-pathing patrol never does this. The rider then [gets off with the
  clip](riding.md#an-npc-gets-off). A rider that dies, is disabled, or drops to a low process level
  comes [off at once](riding.md#off-at-once). `MoveTo` on the rider does not take it off.
- The player dismounts a horse ([riding](riding.md)).

The cart exit idles lead to a state of the `Cart` machine in `0_master.hkx`. The state sends
`ExitCartBegin` when it starts and `ExitCartEnd` when it ends, and it ends with its clip, which
plays once (`m_mode` 0). This holds for `IdleCartPrisonerAExit` to `IdleCartPrisonerDExit` and
`IdleCartDriverExit` (read on the install).

The `ExitCartEnd` rule comes from the vanilla scripts. Three scripts on the install
call `SetVehicle` (read on the install):

- `QF_MQ101_0003372B` seats ten riders on the two cart rides of the opening and never takes them
  off. It waits for each rider's `ExitCartEnd`.
- `CarriageSystemScript`, the paid carriage ride on quest `DialogueCarriageSystem`, seats the
  player and up to three passengers. To let them off it plays an exit idle and waits for
  `ExitCartEnd`. It never calls `SetVehicle(None)`. Its properties give the player seat
  `IdleCartPrisonerCExit`, the passengers `IdleCartPrisonerAExit`, `IdleCartPrisonerBExit`, and
  `IdleCartPrisonerDExit`. A ride with fast travel can use the [quick exit](#the-quick-exit).
- `CartDriverScript` is the only caller of `SetVehicle(None)`: the carriage driver leaves its seat
  with it, then plays `IdleCartDriverExit`.

So the game ends a link on its own at `ExitCartEnd`. A seat's exit state sends that event when it
ends.

While seated, a rider reads `GetSitState` 3, and its 3D follows the cart's physics body.
`ExitCartBegin` stops that and stops the actor's movement tween. The link and sit state 3 stay.
From then on the rider moves by its root motion, not in the cart's frame. `ExitCartEnd` acts as
`SetVehicle(None)`: the sit state goes back to 0 and the link clears. Neither event places the
rider, and nothing snaps it to the ground.

`SetVehicle` with a vehicle sets sit state 3 through the same state change as furniture, so the
rider's controller collides with nothing and its body is on layer 33 in the vehicle's collision
group ([furniture](furniture.md#sitting-down-and-standing-up)). `ExitCartBegin` removes only the
rider's attachment to the cart's 3D, in first and third person, and resets its movement handler.
So between the two events the rider moves directly by its root motion in its heading frame:
no controller step, no gravity, no ground following, and no collision with the cart bed or
anything else. From the frame after `ExitCartEnd` the controller collides again and applies
gravity, and the rider drops to the ground below.

### The quick exit

The script uses the quick exit only for a ride with fast travel, and only while the global
`CartQuickExit` is 1. Its default is 0. The script then waits 3 seconds, makes the cart keyframed,
and plays `IdleCartExitInstant`, but not when the ride is only pausing. In every other case it
plays the seat's exit idle at once.

`0_master.hkx` does not declare this event. It reaches a rider in `Cart_State` as a
[global wildcard](../animation/behavior-state-machines.md#global-wildcards) two file references
down: `mt_behavior.hkx`, then `idlebehavior.hkx`. The top machine leaves `Cart_State` with a blend
of 0.033 s. The selector `MT_Idle_MSG` on the path picks its child by `i1stPerson`. That variable is
0 in the graph of every NPC and in the player's third-person graph, and there the rider enters the
state `SpecialCartExitIdle`. In the player's first-person graph it is 1, so that graph ends in the
plain idle and sends neither of the two events below.

That state sends `ExitCartBegin` and then `ExitCartEnd`, both in the update in which it is entered.
It sends nothing when it is left. Its clip is the normal standing idle, so there is no exit
animation. It sends no `HeadTrackingOff` and no `ZeroOutCameraPitch`.

At `ExitCartEnd` the rider's script plays the `OffsetStop` idle and turns the controls and the
first-person body on. If a fast travel waits, it starts the fade and the travel.

### How an exit state ends

This section is about the exit states of the seats. Such a state plays its clip once and then
holds the last frame. It sends `ExitCartEnd` only when the graph leaves it. Each exit clip carries
one trigger near its end that makes the graph leave:

| Seat | Clip length | Trigger | At | Root motion over the clip | Turn |
| --- | --- | --- | --- | --- | --- |
| A | 8.5 s | `OffsetBoundStandingStart` | 8.3 s | (-16, -380, -2) | about 170 degrees |
| B | 11.0 s | `OffsetBoundStandingCartStart` | 9.0 s | (21, -375, -2) | about -170 degrees |
| C | 15.67 s | `OffsetBoundStandingCartStart` | 15.47 s | (-8, -330, -2) | about 167 degrees |
| D | 18.0 s | `OffsetBoundStandingCartStart` | 17.8 s | (11, -288, 0) | about 180 degrees |
| Driver | 5.67 s | `CartExit` | 5.47 s | (106, 6, 6) | about 100 degrees |

The root motion is in the actor's own space: -Y is backwards. The times and the motion are in
the clips and in `meshes\animationdatasinglefile.txt`.

The exit starts at the place and heading the cart's root had in the last seated update. The travel
and the turn count in full from the first frame. Only the pose blends in, over 0.5 s, on a smooth
curve. The first frame of an exit clip is the seated pose, so nothing jumps.

The clip's pose works against the travel: the root slides and turns under the body while the feet
stay still in the world. For example, at seat A the left foot stands at (-4.9, -185.0, 112.6) from
the cart's root at 0 s and at (-4.0, -185.9, 112.6) at 0.5 s. In that time the root moved 11.7 units
back and turned 7 degrees. So a body hangs or swings in the air when the travel is late, is scaled
by the blend, or comes without the turn.

The cart's root is at ground level, and the heights are in the pose:

| Part | Height above the cart's root |
| --- | --- |
| Foot bone on the bed | about 112; the sole is about 6 lower |
| Body centre, seated | 139 |
| Body centre, standing on the bed | about 170 |
| Foot bone on the step | 58 to 60 |
| Foot bone on the ground at the end | about 6 |

So on flat ground the feet meet the ground. A root above the ground leaves the rider that much too
high until `ExitCartEnd`, and then it falls. The moments of each clip, to about 0.5 s:

| Seat | First visible move | Stands | On the step | On the ground |
| --- | --- | --- | --- | --- |
| A | 0.1 s | 1.5 s | 3 to 3.5 s | 4.5 s |
| B | 1 s | 2.5 s | 5.5 to 6 s | 6.5 to 7 s |
| C | 1 s | 2 to 2.5 s | 9.5 s | 12.5 to 13 s |
| D | 1.3 to 2 s | 3.5 s | 14.5 s | 17 s |

For the driver, `CartExit` is a plain transition from `Cart_State` to `Root`. For a prisoner,
the trigger is an event of the arm layers in `mt_behavior.hkx`: the machines
`CarryLeftArmBehavior` and `CarryRightArmBehavior` have wildcard transitions on it to their
bound standing states. These transitions are global wildcards (transition flags 0xd00). While the
rider sits, those machines are inactive. The first active machine above them is the top machine, so
it leaves `Cart_State` for the state that leads to the arms. So the same event that binds the arms
takes the prisoner out of the cart state.

The same rule is the only way into `Cart_State`: the top machine has no transition to it. The
`Cart` machine's wildcards on `IdleCartPrisonerCIdle`, the four `IdleCartPrisoner?Sway` events,
`IdleCartDriverIdleStill`, and `IdleCartDriverSway` are global. Those on the A, B, D, and driver
idle events are local (flags 0x900), so a script must send a sway or the C idle first.

```mermaid
sequenceDiagram
    participant Q as Script
    participant G as Graph
    participant E as Engine
    Q->>G: exit idle, such as IdleCartPrisonerCExit
    Note over G: exit state starts, 0.5 s blend
    G->>E: ExitCartBegin, HeadTrackingOff
    Note over E: stops pinning the rider to the seat
    Note over G: the clip's root motion carries the rider off
    Note over G: the clip's trigger fires near its end
    Note over G: leaves Cart_State for Root, arms go to the bound pose
    G->>E: ExitCartEnd, then HeadTrackingOn
    Note over E: ends the vehicle link, the rider no longer sits
    E->>Q: ExitCartEnd
    Note over Q: counts the rider, gives it its next package
```

While the `Cart` machine is active, the graph variable `bAnimationDriven` is true, so the clip
moves the actor. When the machine is left, the variable is false again, and normal movement and
collision start from where the root motion left the actor. The game does not move the actor to
a marker.

The first-person graph has only seat C: its idle, sway, and exit states, and the same arm
wildcards. So the player always rides in seat C. `IdleCartPrisonerCIdle` puts the player's
camera in a cart view mode, and `IdleCartPrisonerCExit` ends it. The mode changes how
the view turns on a slope. The C exit state also sends
`ZeroOutCameraPitch`, which blends the look pitch to level over 0.75 s. Both rides turn the
looking control off before the exit, so the seated yaw offset runs back to the seat's facing
([camera on a vehicle](../camera/vehicle-camera.md#getting-out)).

The exit clips themselves keep the root still: only the body moves. The travel in the table above is
in the project's motion table ([animation data](../formats/animation-data.md)). In the game, from
the frame after `ExitCartBegin` the rider is drawn with its own heading and its own tilt, normally
0: the cart's pitch and roll are gone ([actor tilt](../actors/actor-tilt.md#riders-and-passengers)).

Worked example: seat A starts at the cart's root facing the cart's way, and ends 380 units behind
it and 16 to its left, turned about 170 degrees, at the back of the cart.

`ExitCartEnd` clears the link and the sitting state and does not place the rider anywhere: it
stays where the travel left it, and from then on normal movement lets it fall onto the ground
below.

`ExitCartEnd` sets the seated yaw offset to 0 at once, so the view faces the way the clip turned
the body.

## Saving

A script disables saving during the opening ride. In any other ride the save keeps the vehicle of
each actor, and the load puts the actor, the player included, on that vehicle again. The tether of a
cart to its horse is not saved. A script has to call `TetherToHorse` again after a load.

A load first ends every vehicle link of the game it replaces. No load starts while the player has a
vehicle ([which rows can be chosen](../ui/system-menu.md#which-rows-can-be-chosen)). Carts that
carry only other actors do not stop it.
