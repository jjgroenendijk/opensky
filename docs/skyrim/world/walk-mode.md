---
type: Game Behaviour
title: Walk mode
description: How the game moves a character - speeds and jump height from the movement types and settings, control in the air, encumbrance, breath and drowning, water reactions, the step rule, and border regions.
tags: [engine, world, terrain, collision, movement, streaming, locomotion]
---

# Walk mode

## Settings

Sprint, sneak, and swim have no game setting. They come from the `MOVT` movement types
([records](../formats/records.md)), found by editor ID across the load order. `fMoveCharRunBase` is
not in `Skyrim.esm` and falls back to 370, which is exactly what `NPC_Default_MT` gives as its
forward run.

Jump takeoff is derived: `fJumpHeightMin` (76 units in `Skyrim.esm`, 64 built in) is a height, and
reaching height `h` under gravity `g` needs `sqrt(2 g h)`. So the top of the jump stays at the
written height if either value changes. The height is multiplied by the actor's [full
scale](../actors/actor-resolution.md#height), and by `fJumpSwimmingMult` (2) while swimming at the
surface. A Nord jumps 78.3 units and a male Wood Elf 74.5. No run or sprint bonus
applies, and `fJumpDoubleMult` is never read. The world gravity is a constant of the program, the
same in every worldspace and interior.

Example: at scale 1 the jump leaves the ground at 323.0 units/s and tops out 76 units up after
0.4705 s. Falling 366 units from there at 1.35 × gravity takes 0.889 s, so the player is 1.36 s in
the air. Running at 370 units/s covers 503 units in that time.

## Who moves the capsule

In the game, a non-player actor with its 3D loaded is a character rigid body in the physics
simulation, and the floor holds it up through its contacts in the physics step. The player, and an
actor whose race has flag `0x1000000`, use a proxy controller instead
([race data](../formats/race-data.md)). Actors at the Middle-low and Low
[process levels](../ai/ai-process-levels.md) have no 3D, so they have no collision shape; their
package moves are simple moves.

otherwise. Vanilla always takes the second path: none of the 2,654 HKX files
under `meshes\actors\character\` contains an `hkaAnimatedReferenceFrame`, and every
`hkaSplineCompressedAnimation` in the movement clips leaves `m_extractedMotion` null. Skyrim's
movement clips animate in place, and the engine supplies the travel.

## Gaits, jump, and swim

In the air the character keeps some control. Each controller update moves the horizontal velocity
30 % of the way toward the wanted velocity: the input direction at the ground speed. The share
is `fJumpMoveMult` × 1 + `fJumpMoveBase`, built-in 0.3 and 0, not in `Skyrim.esm`. So a player who
holds forward keeps the run speed, and one who lets go slows by 30 % per update. The game runs one
controller update per frame above 20 frames a second, so the share depends on the frame rate.

In the game a character runs on after a landing. The landing itself sends only the land action
([locomotion graph](../animation/locomotion-graph.md#how-the-game-drives-the-graph)). The graph then
goes back to moving by itself: `iSyncIdleLocomotion` is 1 while the character moves, so after
`JumpLandEnd` the graph enters its moving state and not its standing one.

Water height is `CELL` `XCLW` over the worldspace default ([sky and water](../sky/water.md)).
Interiors report none: a vanilla interior places its water as geometry, not as a plane.

The player's float level is 1.3 in first person and 1.6 in third person. Neither changes how it
swims: only a float level below 0.5 does, the 0.1 of a
[water walker](../physics/ground-and-water-contact.md#water-walkers).

Worn armour weight slows the player's run and sprint, but never below the walk; the walk keeps
its speed. The weight is the armour weight after perks.
The factor is `1 - effect x (min(weight, fMoveWeightMax) + fMoveWeightMin) / (fMoveWeightMax -
fMoveWeightMin)`. The effect is `fMoveEncumEffect` (0.3) with a weapon drawn, and
`fMoveEncumEffectNoWeapon` (0.15) without one. No plugin sets `fMoveWeightMin`, so it is 0. For
example, 115 weight with a sword drawn leaves 70% of the run speed. The `SpeedMult` actor value
scales every gait first: 120 moves at 1.2 times, and 0 counts as 100. NPCs follow the same rules
([navigation](../ai/navigation.md#npc-path-following)).

An NPC turns at its movement type's rotate speed, else at `fActorDefaultTurningSpeed` radians a
second ([navigation](../ai/navigation.md#npc-path-following)). A package with a preferred fast
walk or jog moves at walk + (run - walk) x `fFastWalkInterpolationBetweenWalkAndRun` (0.15) or
`fJogInterpolationBetweenWalkAndRun` (0.65).

## Breath and drowning

An actor is under water while at least 0.875 of its height, measured from the feet, is below the
water surface. Each frame under water, the breath drops by the frame time. In any frame that is
not under water, the breath is full again at once; there is no refill rate. The breath also stays
full while the `Water Breathing` actor value is above 0, which a water breathing effect or the
Argonian racial ability raises, and while the player is in god mode. A race that swims but neither
walks nor flies loses breath out of water instead. The settings come from the CK wiki
"Category:Settings" page (<https://ck.uesp.net/wiki/Category:Settings>):

| Setting | Meaning | Value |
| --- | --- | --- |
| `fActorSwimBreathBase` | seconds of breath, before the next term | 10, the program default; `Skyrim.esm` does not set it |
| `fActorSwimBreathMult` | adds 50 times its value in seconds | 0.2 in `Skyrim.esm`, so 10 more seconds |
| `fActorSwimBreathDamage` | fraction of base health lost each second | 0.08 in `Skyrim.esm` |

The breath lasts 10 + 50 x 0.2 = 20 seconds; the factor 50 is fixed in the program. The breath
stops at 0. Only the player drowns: an actor that is not the player takes no damage at 0 breath.

### Drowning

Each frame at 0 breath, the player loses the whole-number base `Health` x 0.08 x the frame
seconds, scaled by the difficulty's damage-taken multiplier. Example: with 100 base health, a 26
second dive costs 6 seconds at 8 health a second, which is 48 health at the Adept difficulty. In
god mode the player loses nothing. Each damage frame also starts a
[pain reaction](../combat/hit-reactions.md#pain-reaction), without a spoken line.

The drowning sound `NPCHumanDrowning` is an `SNDR` that plays one of its 3 files once, in 3D at
the player. Each frame at 0 breath, a new one starts when the last has ended, so the clips play
one after another with no gap and no timer. Nothing stops a clip early: surfacing, water
breathing, and death let it finish. It is cut off only when the player's object is removed.

### Other water reactions

- An actor with an AI process, the player included, that is alive and not water walking, and
  that rises above the 0.875 line after at least 4 s of one unbroken stay below it, says a
  random `LWBS` leave-water-breath line whose conditions pass, a gasp, with the player as target.
  The timer goes back to 0 whenever the actor is above the line. The 4 s is fixed in the program.
  There is no chance roll and no cooldown. The line is dropped while the actor's voice plays.
- An actor splashes when it falls into water. Each frame all of these must hold: it is not water
  walking; it is newly wet, with a submerged share of 0.01 or more after drying below 0.01 since
  its last splash; the share is still below 0.7; it has been in the air for more than 0.5 s; it
  moves down faster than 1 Havok unit a second, about 70 game units a second; and it has 3D.
  The player splashes too.
  - It plays `CWaterHumanoid` at the actor. The volume is `x^3`, with `x = 0.02 x` the fall speed
    in Havok units a second, at most 1, so full volume needs about 3500 game units a second.
  - When the cell's [water type](../formats/water.md#water-type) is not damaging, it shows
    `sSplashParticles` at the actor's x and y and the water height, at scale 1, with a random
    yaw, for 1 s.
  - The size is the radius of the world bound of the actor's current 3D; the player in first
    person uses the first-person model. A size above `fSplashSoundHeavy` (35) plays
    `CWaterLarge` at particle scale 1, above `fSplashSoundMedium` (20) `CWaterMedium` at 0.75,
    and above 5 `CWaterSmall` at 0.4. The 5 is fixed in the program. At 5 or less no sound plays,
    but the particle still shows, at scale 1.
  - That size sound and a second particle, with a random yaw, go at the actor's feet: its x, y,
    and foot height, not the water height. The second particle shows only when the player's
    cell water is not damaging. One [water ripple](../rendering/water.md#rain-and-wading)
    starts at the same point.
  - Example: an NPC whose bound radius is 60 jumps off a dock and enters the water falling at
    350 units a second, 5 Havok units a second. It plays `CWaterHumanoid` at volume
    `0.1^3 = 0.001` and `CWaterLarge`, with a particle at its feet at scale 1. Wading in slowly
    plays nothing, because the actor is not in the air.
  - Both particles start in one update and [share one
    model](../physics/impulses.md#shared-splash-models), so only the one at the feet shows when both
    may show.
- In damaging water, an actor loses the water type's damage value x the frame seconds of health each
  frame. Any wetness of 1 % of its height or more counts, and water walking stops it. The player and
  NPCs alike lose it, scaled by the difficulty: the damage taken by the player, or the damage dealt
  by the player to an NPC. The player loses nothing in god mode or as a ghost; the player's base
  Invulnerable flag is not read. An NPC loses nothing with the base `ACBS` Invulnerable flag
  (0x80000000), or as a ghost (base flag 0x20000000, or set by a script). No actor loses health
  during a kill move. Essential and protected actors are not spared. Water breathing does not help.
  The loss has no attacker, so it gives no kill credit and no `OnHit`. When the damage x the frame
  seconds is above 0, a [pain reaction](../combat/hit-reactions.md#pain-reaction) with the Hit line
  follows, also for a spared actor. Example: at the Adept difficulty, whose multiplier is 1, water
  with damage 20 costs the player 20 health a second.
- An actor that is not the player and loses breath starts a surface package when its breath
  after this frame is below 1.5 x (water height - foot height) / swim speed + 1 seconds. The
  swim speed is the race's swim movement type's forward walk speed, walking or running, times
  the reference scale and |`SpeedMult`| / 100; a `SpeedMult` of 0 counts as 100. The test runs
  each frame, only while the breath after this frame is still 0 or more. It is skipped for a
  race that only swims and for an actor already surfacing. The package is put on top of the
  actor's packages. It walks the actor to the point 25 units above the surface at its x and y,
  radius 25, and asks for the path again whenever it ends or fails; the swim movement pitches
  the actor up along it. It ends when the breath is full, which is the frame the actor rises
  above the 0.875 line. Water breathing keeps the breath full, so it never starts. Example: at
  2.5 s of breath left, 300 units deep, with a swim speed of 120, the threshold is
  1.5 x 2.5 + 1 = 4.75 s, so the actor heads up.

## Collision response

The game's step rule decides which treads count:

- A tread up to the step height above the feet is a step. Below that height the game's probe,
  31 units up, passes over the edge and finds nothing.
- A higher tread is a step only when its `MATT` material has the Stair flag. Then it is a step at
  any height ([steps](../physics/ground-and-water-contact.md#steps)).
- Any other higher tread is a wall.

Example: a tread 34 units above the feet is a wall on `MaterialWoodMedium` and a step on
`MaterialStairsWood`, which has the Stair flag. The same holds for a tread 44 units up.

The plank stair from the Riften canal to the market has `MaterialWoodMedium` collision, with no
Stair flag. Marise walks up it to her stall at 8:00 with the 31-unit step height.

## Border regions

A border region is a `REGN` with record flag `0x40` (xEdit "Border Region") in the current
worldspace. Its `RPLD` outline is the edge of the playable world: `BorderRegionSkyrim` rings
Tamriel with 173 points.

The game tests the player once per player update, after the movement:

- While the tested place is inside an outline, the game remembers it as the last good place, with
  its cell or world.
- When it is outside every outline, the game puts the actor back at the last good place. The step is
  made and then undone. X and y always go back. The height goes back only while the actor has ground
  support, so a player in the air keeps the height of the jump.
- A player who is outside already goes back in the next update too. If there is no last good place
  yet, nothing moves the player.
- When the player enters a new cell outside the outlines, more than 2048 units from the last good
  place or in another world, the game queues a move back to that place.

While the player rides, the game tests the mount and puts the mount back, with the same result and
the same message. A mount that flies is not tested. On the ground the normal rule holds for it.

The game asks for the HUD line `sPlayerLeavingBorderRegion` ("You cannot go that way.") in every
update outside. The HUD drops a repeat while the same line is at most 5 seconds old. So the line
shows at once, and again about every 5 seconds while the player keeps pushing. A worldspace without
border regions holds nobody.
