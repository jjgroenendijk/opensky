---
type: Subsystem
title: Death and ragdoll
description: How OpenSky hands a dying actor's skeleton to physics, how the simulated pose reaches skinning, what is saved about a corpse, and how it uses the death settings.
tags: [engine, physics, havok, ragdoll, actors, animation, persistence]
---

# Death and ragdoll

The game's rules for death, bleedout, and knockdown are on [the Skyrim
page](../../skyrim/physics/ragdoll.md).

The joints are then solved on the fixed physics step
([ragdoll joint solver](ragdoll-solver.md)). The simulated bones write back through the
same pose path skinning reads. The corpse settles, its resting place is saved, and using it opens
a container over its inventory.

One frame runs in this order:

1. Zero health becomes a death. The engine writes the death component and asks the graph to play
   the death. It does not decide when the animation ends.
2. The fixed steps advance the graph, and the graph fires its events.
3. A hand-off event creates the bodies. `RagdollInstant` asks for no blend. The other three blend
   over the `m_durationToBlend` of the controlling `hkbRigidBodyRagdollControlsModifier`.
4. The live ragdolls step. Any that came to rest write their resting transform into their death
   component.

The bodies start on the body the frame drew: at the actor's live position, not its plugin
placement, and at its scale times its height. A walked dog's bodies otherwise started about 245
units away, where it once stood, and a chicken of height 1.3 started at its unscaled size.
`openskycli game state actors` lists each ragdoll body's bone and world position.

The two routes are counted separately, so a
session can tell "the graph drove this" from "the engine had to".

## Writing the pose back

The pose path ends in one skeleton-space matrix per bone name, which skinning reads
([actor animation](../animation/actor-animation.md)). A simulated bone writes into the same table.
The scene keeps one ragdoll pose per corpse `ACHR`, laid over the clip's pose during the animation
update. So a corpse reaches skinning through the same call as an idle animation, and the renderer
knows nothing about physics.

A pose is relative to the actor's place, so the world tick writes both together, right after it
steps the bodies. A later step of the same tick can replace the drawn scene, for example when an
idle puts a prop in a hand. The new scene takes over the poses of the old one, because without a
pose a corpse is drawn standing in its idle clip. A new session starts with none.

The ragdoll pose names only the simulated bones. A bone the ragdoll does not simulate (a finger,
a clavicle, the skirt chain, a weapon node) moves with its nearest simulated ancestor in the
skeleton, and keeps its animated offset to it. So a hand's fingers stay on the hand. If such a bone
kept its animated matrix, its skin would stretch from the standing pose to the body on the floor.
During the blend, the two poses mix per simulated bone: translation by linear interpolation,
rotation by spherical interpolation. After it, only the simulated pose is used.

## Saving a death

Death is its own world state component, beside actor values, not inside them. Current health is
rewritten every regeneration step. Death is a latch that only a resurrection clears. It is saved
in its own `DETH` chunk. A build that does not know the chunk skips it and loads the rest
([save chunks](../formats/save-actor-chunks.md)).

Death is its own world state component. 18 bodies is 144 floats per
corpse, and each would have to survive a save, a load, and a cell rebuild.

Saving the full pose later
would add a field to the component, not change its shape.

## Looting a corpse

There is no new menu and no new session type. A container session opens over any inventory
owner. An `ACHR`'s inventory starts from its `NPC_` `CNTO` list, just like a chest's
([interaction](../world/interaction.md)).

The crosshair finds actors by their capsules, as it does for Talk. Opening the
container menu with nothing under the crosshair, as the readout does, picks the nearest dead actor.

## Behavior modifiers

Three ragdoll modifier classes are decoded ([behavior node
classes](../animation/hkx-behavior-nodes.md)):

| Class | Status |
| --- | --- |
| `hkbRigidBodyRagdollControlsModifier` | Used: gives `m_durationToBlend` as the hand-off blend time |
| `hkbPoweredRagdollControlsModifier` | Used: gives the motor that holds the bones during the blend |
| `BSRagdollContactListenerModifier` | Used: its `m_contactEvent` fires when a ragdoll first touches the world |

`m_bones` is not read. The ragdoll is every bone the skeleton NIF has a body for. That is the same
set on every vanilla character, and it comes from the physics data, not the graph. A session
with no graph uses the blend time of `0_master.hkx`.

The modifiers run each graph update. When a modifier stops running, its setting stops applying.

The powered modifier gives `m_tau`, `m_damping`, `m_maxForce`, and the two recovery velocities.
During the blend, a motor pulls each bone body back toward the pose it had at the hand-off. Each
step changes the body's velocity toward a target speed: `m_proportionalRecoveryVelocity` times the
distance, plus `m_constantRecoveryVelocity`. `m_tau` is how much of the gap one step closes, and
`m_damping` slows the body's own motion. The pull fades as the simulation takes over, and stops
when the blend ends. The force and the constant speed are in metres in the file, so OpenSky scales
them by the Havok-to-engine scale.

The contact listener fires once when a ragdoll begins touching the world. It fires again only
after the ragdoll has left the ground. OpenSky counts contacts per ragdoll, not per bone, so the
modifier's `m_bones` list is not used.

## Death effects

Each use below is OpenSky's reading. Confirm the look in a play test.

| Setting | OpenSky's use |
| --- | --- |
| `fDeathForceDamageMin`, `...Max` | Melee damage range of the push |
| `fDeathForceForceMin`, `...Max` | Push for that range, blended and held at the ends |
| `fDeathForceRanged...` | The same for arrows and bolts |
| `fDeathForceSpellImpactMult` | A spell pushes as a ranged hit times this |
| `iDeathDropWeaponChance` | Chance in percent that the dead drop a drawn weapon |
| `iRemoveExcessDeadCount` | More dead than this loaded, and the oldest go |
| `fRemoveExcessDeadTime` | Seconds a body must be dead before it can go |

The push:

- The last landed hit counts for 2 seconds. A later death, such as from bleeding, pushes nothing.
- A spell's damage is the sum of its magnitudes. It pushes from where it landed.
- The push is a Havok impulse on the heaviest bone body. It points away from the attacker and
  leans up by a quarter, so the body lifts a little as it falls back.

The weapon drop puts the right-hand weapon on the ground under the hand. The drop changes the
actor's inventory, so its cell rebuilds and the body is drawn without the weapon.

## Decapitation

Only the `Decapitate` animation event cuts a head. No hit, damage, or dismember roll does.

The cut:

- The node of the race's `BPTD` head part is kept in the death state. The write rebuilds the
  cell, and the build draws the actor as two pieces. A loaded save shows them the same way.

- The race's `NAM7` decapitation effect plays on the body for 5 seconds. A race without it shows
  no blood.

- The body keeps every worn piece that covers more than the head, the neck stump, and the
  weapons. It loses the pieces that cover only head slots (30, 31, 41, 42, 43, and 50).
- The head keeps the head-only pieces and the cap.
- The face, the head parts, and a piece on both sides, such as a hood, are drawn on both. Each
  side hides the triangles of the other side's partitions in `BSDismemberSkinInstance`
  ([NIF skinning](../rendering/nif-skinning.md)) by the body part ranges of the
  [game's cut](../../skyrim/physics/ragdoll.md). A mesh without partitions goes with the head
  when it is part of the face, and with the body when it is a worn piece.

The head falls as the skeleton's own body of the head bone, against the static collision the
ragdolls use. A skeleton without one gives it a ball with the human values. The rebuild takes some
frames. Until the scene draws the two pieces, the head stays on the neck and follows the clip. Then
it starts at the head bone as the body is drawn, ragdoll included, so a head cut from a fallen body
starts at its neck on the floor. It keeps the pose of that moment. It flies 250 units per second
along the sum of two directions of equal weight: from its parent node to the head, and the way the
killer's weapon moves. The killer is the lead of the paired animation, or else the attacker of a
recent hit. OpenSky reads the weapon's motion from its place in the last two frames. The head only
drops when the actor sits or lies on furniture. When a cut body loads again, the head only drops
too, and the blood plays again. Once the head body sleeps, its resting place goes into the death
state, and a save keeps it with the cut node. A cut body that loads with no resting place, such as
one saved while the head still fell, drops its head from the neck. The head lasts as long as the
body.

With gore off, the actor keeps its head. The death state only marks that the decapitation armour is
on, and the body rebuilds with that armour in place of the worn pieces whose slots it shares.

To see it, kill an NPC with `openskycli game debug kill <ref>`, then cut it with
`openskycli game debug decapitate <ref>`. `openskycli game state actors` shows `severed`.

A body is kept from removal while any quest alias holds it. Removal deletes the reference.

To see it in the running game, set an essential actor's health near zero with
`openskycli game debug av Health --value 1 --ref <id>`, then read its `bleedingOut` flag with
`openskycli game state scripts <id>`.

## Player death

The
order of the message and the load is OpenSky's reading. `openskycli game state player` shows the
phase under `death`.

The dead player's body falls as a ragdoll, through the same path as an NPC's. The death events go
to the player's graph, and its hand-off starts the bodies; a graph that takes neither starts them at
once. The last hit pushes the body as it pushes an NPC's. Unlike an NPC, the player gets no death
component: the reload brings the player back, so nothing about the fall is saved. The player body is
drawn apart from the cell's actors, so its simulated bones go to that body, not to the scene.

When the player dies, the view changes to third person, and the [bleedout
camera](../../skyrim/physics/bleedout.md#the-bleedout-camera) takes the picture. It is an override
on top of the player's own view, as the conversation camera is: the simulation never sees it. `state
player` shows `ragdoll` true while the body is simulated. The load or the main menu removes the
ragdoll and returns the body to its graph.

`openskycli game debug knockdown <ref> [magnitude]` knocks an actor down away from the player.
`openskycli game state impulses` lists each knockdown under `knockdowns`, with its `phase`
(`down` or `gettingUp`) and the seconds `remaining` or `elapsed`.

[WARNING] The share of each limb is read from the game's part order and mapped to bone names by
OpenSky, and the 1 second fallback is OpenSky's. Both are in the
[unverified values](../unverified-values.md).

A paralysed actor falls the same way with no push, and leaves its furniture first. It lies as long
as the paralysis runs. After that it gets up at once, unless Grab Actor holds it. An actor that is
getting up falls again. The code gives it a down time of 0, so a paralysis adds no wait for a
still body.

The player falls the same way. The view steps out of first person, most controls lock as they
do in bleedout, and the player's own graph takes the two events. At the get-up the player stands
over the pelvis and keeps the camera's facing. A player who dies while down stays down.
