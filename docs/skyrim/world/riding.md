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
- the rider is more than 3000 units away.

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
  its owner stays the same.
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
player stays seated. A failed try is silent. The theft of a mount is reported when the
player has finished getting on.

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

During the clip the player's root is linked to the mount's root. When mounted, the rider's model,
first person and third person, hangs under the mount's saddle node with no offset and no turn of
its own. The saddle node is the `saddle` entry of the mount's body part data, or `SaddleBone`
without one. So each frame the rider takes the bone's whole world position and rotation, gait
included.

The horse's graph works out its own speed: a `BSSpeedSamplerModifier` with goal `Speed` writes
`HorseSpeedSampled`, which drives `ForwardLocomotionBlend_Horse`. `iSyncIdleLocomotion` picks the
start state of `DefaultBehavior`, and `iSyncTurnDirection` that of `StandingBehavior`.
`bIsSynced` is true while `MountSynced` or `DismountSynced` runs.

The race's Mount Data holds three offsets: for `HorseRace` mount (-63.479, 0, 0), dismount
(-50, 0, 65), and camera (0, -300, 0). Before the player gets off, the game tests that the place at
the dismount offset is free, by its x (right) and y (forward). When it is blocked, a message shows
and the player stays seated.

### Where the rider stands

The rider stands where the clip has brought its body, not at the dismount offset. At the exit event
the game does all of this in one step:

1. The rider stops sitting, and its body collides as normal again.
2. The rider's reference takes the world x and y of its own `NPC COM [COM ]` bone. It keeps its own
   height, and then falls to the ground.
3. The link to the mount ends.

Nothing looks for the navmesh, the ground, or a wall there. In `paired_dismount.hkx` the rider's root
moves by (-113, -1, -130), and at the end the bone is about 112 units to the left of the horse's
origin and 4 units ahead. So on land the rider always gets off on the left.

### An NPC gets off

An NPC plays the same clip: 65 frames, 2.133 seconds. In water both use the swimming one, by the
event `HorseExitSwim`. The differences from the player are:

- No place is tested first, so an NPC is never refused for a wall.
- It puts its weapon away first, and a flying mount lands first.
- It is refused while it already gets on or off, and while the mount is in a jump.

Its package sends no walk until the clip is over ([leaving a
vehicle](vehicles.md#leaving-a-vehicle)).

### Off at once

A rider comes off with no clip when it dies, when it is disabled, when the clip cannot start, and
when the [process level](../ai/ai-process-levels.md) of the rider or the mount drops to Middle-low or
Low. The place follows the same rule. The bone is then still at the saddle, so the rider stands
inside the horse.

### Time limits

An actor counts as getting on or off for at most 8 seconds. An NPC on a flying mount gets 45.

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
- The rider keeps melee weapons, bows, and crossbows. Sneak, block, shouts, and attacks with
  anything else (fists, staves, spells) are dropped. Source: UESP "Skyrim:Combat", Horse-Mounted
  Combat. A dragon rider keeps shouts and readied spells instead, and no weapon. Drawing a weapon
  writes `iCombatStance` on the mount ([actor state graph](../animation/actor-state-graph.md)).
- A door is refused with `sNotAllowedToUseAutoDoorsWhileonHorse`
  ([interaction](interaction.md)).

## The camera on a horse

In third person the camera takes its offset from the race's Mount Data camera offset: for
`HorseRace` (0, -300, 0), so no side or height offset and 300 units further back than on foot.
With a weapon drawn the offset is (0, -150, 90) instead
([when it changes](../camera/player-camera.md#the-third-person-pivot)).

- The camera keeps its own world yaw while the horse turns: each frame it takes the horse's turn
  off its own offset from the horse's heading.
- While the horse moves, that offset is held within 90 degrees either side. So the camera is
  dragged along only after the horse has turned more than 90 degrees away from it.
- While the horse stands, the player may look all around. The camera never swings back behind
  the horse on its own.
- The mouse adds to the camera's yaw and pitch directly; a thumbstick adds the look input times 3
  times the frame time. The camera pitch is held between 25 degrees up and the rider's look-down
  limit ([steering](#steering)): 90 with the weapon sheathed, 30 with it drawn. Looking down below
  level pulls the camera back, by up to 100 units at 90 degrees down.

Example: the player sits still, looks 120 degrees to the left, and presses forward. The horse
turns toward the view and the camera stays where it looks. While the horse turns, the camera's
offset from the horse's heading shrinks from 120 degrees to 90, and from then on the horse's
turn moves the camera too.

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

## Conditions and scripts

`IsRidingMount`, `IsBeingRidden`, and `IsPlayersLastRiddenMount` answer for the player too.
`IsOnFlyingMount` is 1 while the actor rides a mount whose race can fly, on the ground too
([world condition functions](../scripting/condition-functions-world.md)).
`Actor.Dismount()` starts the dismount clips and returns true when it did.
