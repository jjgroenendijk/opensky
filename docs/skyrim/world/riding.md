---
type: Game Behaviour
title: Riding
description: How the player mounts, steers, and dismounts a horse or a tamed dragon, and how the two behaviour graphs, crime, and conditions follow.
tags: [engine, player, animation]
---

# Riding

The player mounts a horse or a tamed dragon with the use key. While mounted, the movement keys
drive the horse, and the use key dismounts. A dragon flies, and the rider gives it orders instead
([dragon flight](dragon-riding.md)). A cart rider, which the player does not
steer, is in [vehicles](vehicles.md).

## Who can be mounted

A keyword marks an actor as a mount: `ActorTypeHorse` (default object `HRSK`) or
`ActorTypeMount` (default object `MNTK`), on its race or on its NPC record. No vanilla race carries
either keyword. Every horse NPC of `HorseRace` carries `ActorTypeHorse`: the `EncHorse` horses,
the stable horses, `Shadowmere`, and the HearthFires and Dawnguard horses. The carriage horses
(`HorseForCarriageNew`, `MQ101CartHorse`) use `CartHorseRace` and carry no keyword, so the
player cannot ride them.

Mounting is refused when any of these holds:

- the mount is dead, or knocked down;
- the mount already has a rider, or a riding actor is linked to it;
- the rider already rides;
- the rider is more than 3000 units away, height included, or in another space.

A mount without `ActorTypeHorse`, such as a dragon (keyword `ActorTypeDragon`), also needs the perk
entry point Allow Mount Actor (91) to return a value other than 0, with the dragon as the target
([perk entry points](../progression/perk-entry-points.md#activation)). For the player, the current
location must also be in the form list "Player Can Mount Dragon Here List".

The crosshair prompt over an actor follows these checks in order:

1. The actor can be mounted: `sRide` and its name, or `sSteal` when mounting it is a theft.
   Sneaking does not change this.
2. The actor carries the horse keyword but cannot be mounted: no prompt.
3. Otherwise the usual verbs: `sPickpocket` while sneaking, when the race allows it, else
   `sTalk`, or nothing while it fights the player
   ([interaction](interaction.md#prompt-of-an-actor)).

Example: the player sneaks up to a stable horse for sale. The prompt reads "Steal Horse", and
activation mounts it. A carriage horse shows no prompt, because its race allows neither talk
nor pickpocket.

Mounting a horse somebody else owns is a theft worth `iCrimeGoldStealHorse` (100), with the owner
as the victim ([crime](../crime/bounty.md)). No question comes first, so `sStealHorse` ("Do you
want to steal this horse?") never shows. The stolen horse does not become the player's last
ridden horse.

In the game:

- Mounting a horse the rider does not own is a theft, with the horse's base as the item and its
  owner as the victim. Ownership is checked as for any reference, faction rank included. A horse
  with no owner counts as the rider's.
- The theft costs a flat 100 gold, not the horse's value times a count.
- A theft by a follower is charged to the player.
- Only a horse the player owns becomes the player's last ridden horse. A stolen horse does not, and
  its owner stays the same. [What a save holds](#saving-and-loading) includes this value.
- A normal fast travel, with its loading screen, clears the last ridden horse when it is dead or the
  player may no longer use it.
- The game program holds the steal question's text, but no use of it was found.

Sources: <https://ck.uesp.net/wiki/Settings>, the game settings read on the install.

## The use key on a mount

Mounting comes after all the [checks of an actor](interaction.md#the-use-of-an-actor), so
`OnActivate` is sent first. A horse skips the pickpocket step and the fleeing refusal, and one that
fights can still be mounted. All of these must hold:

- The target has the mount keyword, is alive, does not fly, and has no rider.
- It is not in bleedout or a similar state.
- The player is not getting on or off already.
- The player is within 3000 units.
- A dragon also needs the perk entry point and a worldspace that allows it.

A seated player only stands up, also from the half states of getting in or out. The use is dropped,
and the player must use the mount again. The checks above come first, so when one of them fails, the
player stays seated. A failed try is silent. The theft of a mount is reported right after
the get-on clip has started, and the last ridden horse and the horse mode of the HUD change then
too. When the clip does not start, none of this happens.

## Mounting and dismounting

Both graphs play one paired clip. A paired clip holds the tracks of both characters. The horse's
clip generators store the prefix `2_`; the rider's store none, which means `NPC` ([paired
animations](../animation/paired-animations.md#whose-event-is-it)). A clip event that starts with its
generator's prefix is raised again in that graph without the prefix.

| Step | Rider graph (`0_master.hkx`) | Mount graph |
| --- | --- | --- |
| Mount | `HorseEnter`, leads to `MountSynced` | `pa_HorseEnter`, leads to `MountSynced` |
| Seated | `NPCpairedStop`, 0.2 s before the clip ends, is raised as `pairedStop`. It leads to `HorseRider_State`, which sets `bIsRiding` | `PairEnd` leaves `MountSynced` |
| Dismount | `HorseExit`, leads to `DismountSynced` | `pa_HorseExit`, leads to `DismountSynced` |
| Off | `NPCHorseExitOut`, at the end of the dismount clip, is raised as `HorseExitOut` and returns to `Default` | `PairEnd` leaves `DismountSynced` |

The horse leaves `MountSynced` and `DismountSynced` only on `PairEnd`, to `RootState` or
`SwimState`. The pair ends when the rider's synchronized clip stops: its graph has left
`MountSynced` on `pairedStop`, or `DismountSynced` on `HorseExitOut`, and any blend out of the state
is over ([ending a pair](../animation/paired-animations.md#ending-a-pair)). Then each actor gets
`PairEnd`. The rider's graph declares `PairEnd` and stays in `HorseRider_State` on it.

A dragon uses `DragonMountEnter`, `pa_DragonMountEnter`, `DragonMountExit`, `pa_DragonMountExit`,
and `DragonMountExitOut`. These names were read from the graphs on the install.

During both clips the rider is not linked to the mount. Its root track moves the rider itself
([synced movement](../animation/paired-animations.md#synced-movement)), from where the mount stood
when the pair began. The position is written directly, height included, with no collision and no
ground. A mount that moves during the clip does not take the rider along. This is the same for the
player and an NPC, and for a horse and a dragon.

| Clip | Parent track of the rider | Root track, from start to end |
| --- | --- | --- |
| `paired_mount.hkx` | (-63.5, 0, 0), turned 90 degrees to the horse | 0 to (-4.2, 65.2, 130.4) and a turn of 90 degrees |
| `paired_dismount.hkx` | (1.7, 4.4, 130.4), the saddle | 0 to (-113.3, -1.4, -130.3) |

So the rider climbs up from the left side to the saddle, and gets off to the ground on the left.
The bones blend for 0.2 s into and out of these states, but the rider's place does not: it is the
clip's from the first frame to the last. The link to the saddle begins at `pairedStop` and ends when
getting off begins. When mounted, the rider's model,
first person and third person, hangs under the mount's saddle node with no offset and no turn of
its own. The saddle node is the `saddle` entry of the mount's body part data, or `SaddleBone`
without one. So each frame the rider takes the bone's whole world position and rotation, gait
included.

The horse's graph works out its own speed: a `BSSpeedSamplerModifier` with goal `Speed` writes
`HorseSpeedSampled`, which drives `ForwardLocomotionBlend_Horse`. `iSyncIdleLocomotion` picks the
start state of `DefaultBehavior`, and `iSyncTurnDirection` that of `StandingBehavior`.
`bIsSynced` is true while `MountSynced` or `DismountSynced` runs.

The race's Mount Data holds three offsets: for `HorseRace` mount (-63.479, 0, 0), dismount
(-50, 0, 65), and camera (0, -300, 0).

### The test before the player gets off

Before the player gets off, the game tests that the place for the feet is free. That place is the
mount offset plus the dismount offset. Its x (right), y (forward), and z (up) are in the mount's own
frame, so the mount's heading, pitch, and roll turn it. Then it is added to the mount's position.

| Race | Mount offset + dismount offset |
| --- | --- |
| `HorseRace` | (-113.479, 0, 65) |
| `DragonRace`, `DLC2DragonBlackRace` | (-163.867, 195.154, 65) |

The test uses the player's own body, with its present turn. Both parts must pass:

1. The body is put at the place. The place is blocked when the body is more than 7 units inside
   something that blocks (at most 0.9 times the body's radius).
2. The body moves in a straight line from the saddle to the place. Anything that blocks on the way
   refuses the dismount.

| Blocks | Does not block |
| --- | --- |
| Statics, animated statics such as doors, transparent statics, trees | Actors, living or dead, the mount included |
| Terrain and ground | Clutter, weapons, props, projectiles, debris |
| Transparent walls, invisible walls, stair helpers | Water, triggers, traps, actor zones, gas, camera-only collision |

The place needs no ground, and the drop below it has no limit. There is one place and one try. When
it is blocked, the player stays seated and hears the default object `NASD`, `UIActivateFail`. No
message shows. A new press of the key tests again.

Example: a horse stands at (0, 0, 0) and looks along +y, with a wall 80 units to its left. The place
for the feet is (-113.479, 0, 65). The body meets the wall on its way, so the player stays on the
horse.

The checks come in this order:

1. A rider that already gets on or off is refused, with no sound.
2. A rider is refused with no sound while the mount falls or is thrown, or the rider is in a jump.
3. The player's place is tested.
4. The dismount starts. A drawn weapon is put away first, and the clip starts after that. The place
   is not tested again.

Speed, combat, and water refuse nothing. A dragon on the ground gets the same test as a horse. For
one in the air see [orders](dragon-riding.md#waiting-orders-and-the-travel-point).

### Where the rider stands

The rider stands where the clip has brought its body, not at the tested place. At the exit event
the game does all of this in one step:

1. The rider stops sitting, and its body collides as normal again.
2. The rider's reference takes the world x and y of its own `NPC COM [COM ]` bone. It keeps its own
   height, and then falls to the ground.
3. The link to the mount ends.

The bone is the one of the third-person body, in first person too. The rider keeps the heading and
the height that the clip gave it. The clip has already moved the reference, so step 2 moves it by
less than 1 unit.

Nothing looks for the navmesh, the ground, or a wall there. The player on a flying mount is the one
exception: a ray goes straight down at the new x and y, from one body height above the player to one
body height below. When it meets a static, an animated static, or the ground, the player is put 30
units above that point.

At the end of `paired_dismount.hkx` the bone is about 112 units to the left of the horse's origin
and 4 units ahead. So on land the rider always gets off on the left.

How an NPC gets on its horse is on the page [NPC riding](npc-riding.md).

### An NPC gets off

An NPC plays the same clip: 65 frames, 2.133 seconds. In water both use the swimming one, by the
event `HorseExitSwim`. No place is tested first, so an NPC is never refused for a wall. The other
checks are the same as for [the player](#the-test-before-the-player-gets-off).

Its package sends no walk until the clip is over ([leaving a
vehicle](vehicles.md#leaving-a-vehicle)).

### Off at once

A rider comes off with no clip when it dies, when it is disabled, and when the clip cannot start.
The place follows the same rule. The bone is then still at the saddle, so the rider stands inside
the horse.

The same happens when the mount is unloaded and its rider is not. The mount tests this at the end
of its next update at the Middle-low or Low [level](../ai/ai-process-levels.md): a rider at High or
Middle-high comes off, and any other stays on.

A [knockdown](../physics/ragdoll.md#knockdown) or a paralysis of the rider does the same, for an NPC
and for the player. Nothing tests for a free place. The push acts on the rider alone.

This also happens when the mount dies. Then the rider falls as a ragdoll with no push, unless it is
dead or in bleedout, or its race cannot be knocked down.

### Time limits

An actor counts as getting on or off for at most 8 seconds, and [cannot die](mount-death.md) in that
time. For an NPC that gets on, they start with its walk to the horse. An NPC on a flying mount gets
45. This limit only ends the mark. These limits take a rider off at once:

- The player, 3 seconds after the start of the dismount, when the clip has not started. The time in
  the air does not count.
- Any rider, after 15 seconds, when the clip has started and its exit event never comes.

## Steering

The mount runs its own graph and its own capsule. The rider's
graph only follows: it reads the mount's speed, turn, and sprint.

- The movement keys, read against the camera's yaw, name a direction: the angle of the key
  vector plus the camera yaw. So Left and Right mean "90 degrees left or right of the view", not
  "turn". The horse turns to face that direction and moves that way. The speed asked for is the
  key vector's length, times 2 while running.
- The horse turns with the race's angle controller ([movement
  types](../formats/movement-types.md#acceleration)), with `HorseRace` angular acceleration 0.25.
  `iHorseTurnDegreesPerSecond` (45) and `iHorseTurnDegreesRampUpPerSecond` (80) have no reader in
  the game.
- The horse's velocity moves in a straight line toward the wanted velocity, at its top speed
  per second, so a full stop or start takes 1 second.
- Walk and run speeds come from the movement type `Horse_Default_MT`; sprint uses the run speed of
  `Horse_Sprint_MT`.
- Jump raises `forwardJumpStart` while moving and `standingRearUp` while standing.
- The look limits depend on the mount and the rider's weapon, and are the same in first and
  third person:
  - On a horse, look input pitches the horse, and the rider's view follows it. The view may look
    up at most `fHorseMaxUpwardPitch` (25) degrees. It may look down at most
    `fMountedMaxLookingDown` degrees only while the rider's weapon is drawn or being put away.
    `Update.esm` sets that to 30; the program's default is 40. With the weapon sheathed, or while
    it is being drawn, the view may look 90 degrees down.
  - On a dragon (a race with the Flies flag), look input goes to the rider. The view may look up
    at most `fDragonMaxUpwardPitch` (45) and down at most `fFlyingMountedMaxLookingDown` (70)
    degrees, in every flight state and with any weapon state.
  - A seated player may look down at most `fSittingMaxLookingDown` (40) degrees and up 90.
  - Getting on and off does not change the limits. No data file sets the dragon, horse-up, or
    sitting values.
- The rider keeps melee weapons, bows, and crossbows. Sneak, block, shouts, and other attacks are
  dropped (UESP "Skyrim:Combat", Horse-Mounted Combat). A dragon rider keeps shouts and readied
  spells, and no weapon. Whether the rider's draw sends the horse its [stance
  event](../animation/actor-state-graph.md) is `[unknown]`.
- An automatic door is refused with `sNotAllowedToUseAutoDoorsWhileonHorse`, and a load door with no
  message ([doors and fast travel](mount-travel.md)).

## The camera on a horse

There is no first person on a horse. The view cuts to the horse camera, a kind of third person, in
the first frame of the get-on clip. It stays there until the exit event of the get-off clip. A
dragon has a camera of its own that starts and ends in the same way.

- The camera starts straight behind the mount and looks along its heading, whichever way the player
  looked before. The rider's look pitch is kept.
- It starts at the race's Mount Data offset at once, also with a weapon drawn.
- The horse camera and the dragon camera each have their own zoom. It starts at 0 and is kept from
  one ride to the next. The zoom on foot does not change.
- The Toggle POV key and the wheel only zoom. `Game.ForceFirstPerson` does nothing on a horse,
  because the camera's target is the horse. On a dragon the target is the player, so it works there,
  and getting off then changes no view.

The camera takes its offset from the race's Mount Data camera offset: for
`HorseRace` (0, -300, 0), so no side or height offset and 300 units further back. A dragon's camera
is [much farther away](../camera/player-camera.md#the-distance).
With a weapon drawn the offset is (0, -150, 90) instead
([when it changes](../camera/player-camera.md#the-third-person-pivot)).

- The camera's target is the horse, from the start of getting on until the exit event of getting
  off. So [its pivot](../camera/player-camera.md#the-third-person-pivot) does not follow the climb.
- The camera keeps its own world yaw while a moving horse turns: each frame it takes the horse's
  turn off its own offset from the horse's heading. When a horse with a speed of exactly 0 turns,
  the camera turns with it, and the first moving frame takes that turn off again.
- A dragon's camera always turns with the dragon, and the player may look all around.
- While the horse moves, that offset is held within 90 degrees either side. So the camera is
  dragged along only after the horse has turned more than 90 degrees away from it.
- While the horse stands, the player may look all around. The camera never swings back on its own.
- The mouse adds to the camera's yaw and pitch directly; a thumbstick adds the look input times 3
  times the frame time. The camera pitch is held between 25 degrees up and the rider's look-down
  limit ([steering](#steering)): 90 with the weapon sheathed, 30 with it drawn. Looking down below
  level pulls the camera back, by up to 100 units at 90 degrees down.

Example: the player sits still, looks 120 degrees to the left, and presses forward. The horse
turns toward the view and the camera stays where it looks. While the horse turns, the camera's
offset from the horse's heading shrinks from 120 degrees to 90, and from then on the horse's
turn moves the camera too.

### After the ride

At the exit event of the get-off clip, the view from before the ride comes back in a blend of 0.5 s.
The blend is linear in time. It starts at the last picture of the horse camera, which stands still.
The place moves in a straight line, and the rotation turns the short way. To first person it aims at
the live eye, and the first-person body appears when the blend ends. To third person it aims at the
camera on foot, as that moves.

When the view goes back to third person, after a horse or a dragon, it starts with a [free
turn](../camera/player-camera.md#the-free-turn) of 0.32 radians: 18.3 degrees to the right.

During the blend the player cannot use things, save, or walk. A knocked down rider gets no blend:
the view goes to third person at once, also when it was first person before the ride.

## Sprint and stamina

A ridden horse sprints on its own stamina, not the rider's (UESP "Skyrim:Horses"). Each second of
sprinting costs the same as the player's sprint at no worn weight: `fSprintStaminaDrainMult` times
`fSprintStaminaWeightBase`, 7 stamina on the install ([actor
values](../progression/actor-value-store.md)). When the stamina reaches 0, the sprint becomes a run.
The horse regenerates like any actor, and it may sprint again as soon as its stamina is above 0. The
rider's stamina is not spent.

While the player rides a horse, the HUD is in `HorseMode`, and its stamina meter shows the
horse's stamina ([HUD](../ui/hud.md)).

## Rider state

While mounted, the rider's `iState` is 60 when the horse stands, walks, or trots. It is 61 in a
sprint, 62 in a jump or fall, and 63 in water. The same holds for an NPC rider ([how `iState` is
picked](../animation/actor-state-graph.md#how-the-game-picks-istate)).

In the game the rider's own character body stays in the world while it rides or sits, but it
touches only trigger volumes. This holds during the clips of getting on and off too, up to the exit
event. From then on the rider also collides with the mount. The mount keeps its own long body. So a
ridden horse and its rider each enter a trigger volume by their own body, and each sends its own
`OnTriggerEnter` ([the game's test](../physics/trigger-volumes.md#the-games-test)).

## A ride far from the player

When the cells of a rider and its mount unload together, the ride stays. Only the tie to the saddle
ends. The rider's package moves both along: each path it asks for goes to the mount, and after each
update of the mount the rider gets its place, heading, cell, and worldspace.

When the cells load again, the rider sits in the saddle at once, with no clip and no test of the
horse, also in combat. The tie waits until both models are loaded.

A cell that leaves the grid round the player is only detached at first, and its actors keep their
models at the Middle-high level. An actor drops to Low when its cell [leaves
memory](cells-in-memory.md), or at a teleport to a cell that is not loaded.

## Saving and loading

A save is refused while the player gets on or off, so it holds a finished ride or none. It keeps
each ride: the rider, the mount, and whether the rider is tied to the saddle. Beside it, both actors
have their own place, sit state, package, and behaviour graph. It also keeps the player's last
ridden horse, or none.

After the load the rider sits on the mount at once, the player and an NPC alike. No mount clip
plays, no theft is reported, and the last ridden horse does not change:

1. The link comes back when all saved objects are read. A ride whose rider or mount no longer
   exists is dropped. Such a rider stands up at once, with no clip.
2. The saved graph goes on in its ridden state when the actor's model loads.
3. The rider is tied to the saddle once both models are loaded, however long that takes. The rider
   must be at the High or Middle-high process level. One that is not seated loses the ride at once.

The save keeps a ride of two unloaded actors too. The rider sits when its model loads later.

An NPC saved on foot stays on foot, also when its package has "Ride Horse if possible?" on.

A load first ends every ride of the game it replaces, with no clip and with nobody placed beside the
horse. The last ridden horse is always the save's, so it is none for a player who never rode. A new
game starts with none.

## Conditions and scripts

`IsRidingMount`, `IsBeingRidden`, and `IsPlayersLastRiddenMount` answer for the player too.
`IsOnFlyingMount` is 1 while the actor rides a mount whose race can fly, on the ground too ([world
condition functions](../scripting/condition-functions-world.md)). `Actor.Dismount()` starts the
dismount clips and returns true when it did. The same checks can refuse it, and a blocked place
plays its sound for the player.
