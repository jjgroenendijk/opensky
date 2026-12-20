---
type: Subsystem
title: Death and ragdoll
description: How an actor at zero health dies and hands its skeleton to physics, how the
  simulated pose reaches skinning, what is saved about a corpse, and how a corpse is looted.
tags: [engine, physics, havok, ragdoll, actors, animation, persistence]
---

# Death and ragdoll

An actor whose health reaches zero raises the death events its behavior graph declares. When
the graph reaches its ragdoll hand-off, the skeleton's Havok bone bodies are created at the pose
the animation holds. The joints are then solved on the fixed physics step
([ragdoll joint solver](ragdoll-solver.md)). The simulated bones write back through the
same pose path skinning reads. The corpse settles, its resting place is saved, and using it opens
a container over its inventory.

## Death and the hand-off

Every name here came from the behavior census over the local install
([behavior runtime](behavior-runtime.md)):

| Direction | Names |
| --- | --- |
| Raised when health reaches zero | `bleedOutStart`, `DeathAnim` |
| Watched for as the hand-off | `AddRagdollToWorld`, `NPCAddRagdollToWorld`, `Ragdoll`, `RagdollInstant` |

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

A death whose graph never hands off costs one death component and no bodies. That is wrong in a
visible way: the actor is dead and still standing, not dead in a pose the engine made up.

The death events go to the player's graph only, though NPCs run graphs too
([actor graphs](actor-graphs.md)). So no NPC graph takes them, and an NPC's hand-off happens
at once. The two routes are counted separately, so a
session can tell "the graph drove this" from "the engine had to".

## Writing the pose back

The pose path ends in one skeleton-space matrix per bone name, which skinning reads
([actor animation](actor-animation.md)). A simulated bone writes into the same table. The
scene keeps one ragdoll pose per corpse `ACHR`, laid over the clip's pose during the animation
update. So a corpse reaches skinning through the same call as an idle animation, and the renderer
knows nothing about physics.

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
([save chunks](../formats/opensky-save-actor-chunks.md)).

The resting root transform is saved. The pose of each bone is not. The game does keep it: it
captures each body's pose from the live ragdoll in the same form as a placed reference's `XRGD`
([placed references](../formats/placed-references.md)). 18 bodies is 144 floats per
corpse, and each would have to survive a save, a load, and a cell rebuild.

A player can see the result: a corpse reloads at the place and facing where it came to rest, but
in the skeleton's rest pose, not in the exact shape it died in. A body that fell face down across
a stair comes back face down at the foot of the stair, lying straight. Saving the full pose later
would add a field to the component, not change its shape.

## Looting a corpse

There is no new menu and no new session type. A container session opens over any inventory
owner. An `ACHR`'s inventory starts from its `NPC_` `CNTO` list, just like a chest's
([interaction](interaction.md)).

The crosshair finds actors by their capsules, as it does for Talk. A living actor gets the Talk
prompt; a dead one gets the Search prompt with its name, and the use key opens the container menu
on its inventory, with the race's loot sounds ([actor sounds](actor-sounds.md#loot-sounds)). A
dead actor is a Search target whatever its faction, so a dead enemy can be looted too. A body is no
one's property, even in an owned inn or shop: the prompt is never the red Steal from, and what the
player takes is not marked stolen (UESP, "Skyrim:Crime" and "Skyrim:Drelas' Cottage"). Opening the
container menu with nothing under the crosshair, as the readout does, picks the nearest dead actor.

## Behavior modifiers

Three ragdoll modifier classes are decoded ([behavior node classes](../formats/hkx-behavior-nodes.md)):

| Class | Status |
| --- | --- |
| `hkbRigidBodyRagdollControlsModifier` | Used: gives `m_durationToBlend` as the hand-off blend time |
| `hkbPoweredRagdollControlsModifier` | Used: gives the motor that holds the bones during the blend |
| `BSRagdollContactListenerModifier` | Used: its `m_contactEvent` fires when a ragdoll first touches the world |

`m_bones` is not read. The ragdoll is every bone the skeleton NIF has a body for. That is the same
set on every vanilla character, and it comes from the physics data, not the graph. The game works
the same way: only a bone with a rigid body gets physics, and the other bones follow it. A powered
modifier's bone weights set how hard each body is pulled toward the animated pose; they never take
a body out of the simulation (clean-room read of `SkyrimSE.exe`, 2026-11-07). `0_master.hkx`
has exactly one instance of the class, `DriveRagdollRB`, which blends over 0.5 seconds. A session
with no graph uses that value.

The modifiers run each graph update. When a modifier stops running, its setting stops applying.

The powered modifier gives `m_tau`, `m_damping`, `m_maxForce`, and the two recovery velocities.
During the blend, a motor pulls each bone body back toward the pose it had at the hand-off. Each
step changes the body's velocity toward a target speed: `m_proportionalRecoveryVelocity` times the
distance, plus `m_constantRecoveryVelocity`. `m_tau` is how much of the gap one step closes, and
`m_damping` slows the body's own motion. The pull fades as the simulation takes over, and stops
when the blend ends. The force and the constant speed are in metres in the file, so OpenSky scales
them by the Havok-to-engine scale.

This differs from the game. Havok drives the bones with constraint motors toward the pose the
animation holds now. OpenSky changes velocities toward the hand-off pose. The result is the same
kind of motion: a corpse sags over the blend instead of dropping at once.

The contact listener fires once when a ragdoll begins touching the world. It fires again only
after the ragdoll has left the ground. OpenSky counts contacts per ragdoll, not per bone, so the
modifier's `m_bones` list is not used.

## Death effects

The install's game settings drive what a death leaves besides the fall. The Creation Kit wiki
lists their values but not their rules (<https://ck.uesp.net/wiki/Category:Settings>), so each
use below is OpenSky's reading. Confirm the look in a play test.

| Setting | Value in `Skyrim.esm` | OpenSky's use |
| --- | --- | --- |
| `fDeathForceDamageMin`, `...Max` | 1, 40 | Melee damage range of the push |
| `fDeathForceForceMin`, `...Max` | 4, 12 | Push for that range, blended and held at the ends |
| `fDeathForceRanged...` | 1, 50; 10, 30 | The same for arrows and bolts |
| `fDeathForceSpellImpactMult` | 2 | A spell pushes as a ranged hit times this |
| `iDeathDropWeaponChance` | 100 | Chance in percent that the dead drop a drawn weapon |
| `iCombatDismemberPartChance` | 50 | Chance in percent that a qualifying kill cuts the head |
| `iRemoveExcessDeadCount` | 15 | More dead than this loaded, and the oldest go |
| `fRemoveExcessDeadTime` | 10 | Seconds a body must be dead before it can go |

The push:

- The last landed hit counts for 2 seconds. A later death, such as from bleeding, pushes nothing.
- A spell's damage is the sum of its magnitudes. It pushes from where it landed.
- The push is a Havok impulse on the heaviest bone body. It points away from the attacker and
  leans up by a quarter, so the body lifts a little as it falls back.

The weapon drop puts the right-hand weapon on the ground under the hand. The drop changes the
actor's inventory, so its cell rebuilds and the body is drawn without the weapon.

## Decapitation

Decapitation is the only dismemberment in Skyrim. The head is body part type 1
(<https://ck.uesp.net/wiki/Skyrim_bodyparts_number>). In the game, a standing power attack can
decapitate when the attacker has the Savage Strike (one-handed) or Devastating Blow (two-handed)
perk (<https://en.uesp.net/wiki/Skyrim:One-handed>, <https://en.uesp.net/wiki/Skyrim:Two-handed>).
The perk only lets a kill move play, and the kill move's clip raises the `Decapitate` animation
event. That event is the only place the game cuts a head, so every cut follows the armour rule
of that event ([idle runtime](idle-runtime.md#playback)). No code reads
`iCombatDismemberPartChance`.

OpenSky also rolls `iCombatDismemberPartChance` on such a kill, with any blade, axe, or mace,
because it has few kill moves. The roll cuts only an actor that the `Decapitate` rule would cut.
The game equips the armour as a worn item and unequips the worn items whose slots it shares.
The cut:

- The node of the race's `BPTD` head part is kept in the death state. The write rebuilds the
  cell, and the build draws the actor as two pieces. A loaded save shows them the same way.
- The part's severable explosion plays unless the race has the no-blood-spray flag. This is
  OpenSky's choice: the game plays the race's blood effect for 5 s instead.
- The race's `NAM7` decapitation art is attached. Without it, `sDismemberParticleDefault` plays,
  which `Skyrim.esm` leaves empty.
- The default blood decal goes on the ground unless the race has the no-blood-decal flag.

The two pieces come from one look. The race's `DNAM` armour gives the gore. In `Skyrim.esm`,
`NordRace` names `DecapitatedHead`, whose armatures cover slot 51 (`DecapitatedNeckAA`, the
neck stump) and slot 50 (`DecapitatedHeadAA`, the cap on the cut head).

- The body keeps every worn piece that covers more than the head, the neck stump, and the
  weapons. It loses the pieces that cover only head slots (30, 31, 41, 42, 43, and 50).
- The head keeps the head-only pieces and the cap.
- The face, the head parts, and a piece on both sides, such as a hood, are drawn on both. Each
  side hides the triangles of the other side's partitions in `BSDismemberSkinInstance`
  ([NIF skinning](../formats/nif-skinning.md)). The head side is body parts 30, 31, 41 to 44, 50,
  55, 130 to 132, 141 to 143, and 150, from nif.xml `BSDismemberBodyPartType` and the CK wiki
  page above. The neck, 230, stays with the body. A mesh without partitions goes with the head
  when it is part of the face, and with the body when it is a worn piece.

Probed in the install: a FaceGen head (`facegeom\skyrim.esm\0001327c.nif`) has partitions 230
(154 triangles), 130 (1,466), and 143 (74). `DecapitatedNeck_1.nif` is all 51, and
`DecapitatedHeadGoreHumanoidMale_1.nif` is all 150.

The head falls as one sphere body, 10 units in radius and 5 kg, against the static collision the
ragdolls use. It starts at the head bone as the body is drawn, ragdoll included, so a head cut
from a fallen body starts at its neck on the floor. It keeps the pose it was cut in. It flies 120
units per second away from the blow and 160 units per second up, and turns at 6 radians per
second about the axis across the blow. The game throws the head at `fDecapInitialSpeed:Combat`
(250) units per second, from the head's parent node toward the head, with a share of the
direction from the killer, and lets it bleed for 5 s. It throws nothing when the actor sits or
sleeps, and nothing when a cut body loads again. The split of the speed and the turn are
OpenSky's choice. When the game restores the actor, it takes one decapitation armour off and puts
the head back.
Once the head body sleeps, its resting place goes into the death state, and a save keeps it
with the cut node. A cut body that loads with no resting place, such as one saved while the head
still fell, drops its head from the neck. The head lasts as long as the body.

To see it, kill an NPC with `openskycli game debug kill <ref>`, then cut it with
`openskycli game debug decapitate <ref>`. `openskycli game state actors` shows `severed`.

A body is kept from removal while any quest alias holds it. Removal deletes the reference.

## Bleedout

An essential actor does not die. When its health falls below its bleedout threshold, or reaches
zero, it kneels in bleedout instead (Creation Kit wiki [Class](https://ck.uesp.net/wiki/Class)).
The threshold is in health points:

- with `ACBS` flag `0x40000`: the signed `ACBS` bleedout override, a plain number of points;
- otherwise: the class's bleedout default times the actor's permanent maximum Health. An NPC
  with no class uses `fBleedoutDefault`, 0.20 by default; `Skyrim.esm` sets 0.15.

Example: a class default of 0.1 and 300 maximum Health give a threshold of 30 points.

A protected actor does the same, unless the player dealt the last blow. A kneeling actor
leaves combat, and its scripts get `OnEnterBleedout()`. A script's
`SetEssential` or `SetProtected` wins over the base flag. After `fEssentialDeathTime` seconds the
actor stands up with full health (UESP "Skyrim:Essential NPCs" and "Skyrim:Protected NPCs").
While it kneels, health comes back at `threshold / fBleedoutRate` points per second, so
`fBleedoutRate` (15) is the seconds to refill to the threshold. The time left is
`max(0, (threshold - health) / threshold * fBleedoutRate)`. The other settings are
`fBleedoutMin` (5), `fBleedoutRecover` (0.05), and `fEssentialDeathTime` (20 seconds).
Sources for the events: the Creation Kit wiki pages
[OnEnterBleedout](https://ck.uesp.net/wiki/OnEnterBleedout_-_Actor) and
[StartDeferredKill](https://ck.uesp.net/wiki/StartDeferredKill_-_Actor).

`SetNoBleedoutRecovery(true)` keeps a kneeling actor down until a script clears it.

`StartDeferredKill` holds the death of an actor at zero health. The actor stays alive until a
script calls `EndDeferredKill`; the next zero-health frame after that kills it.

To see it in the running game, set an essential actor's health near zero with
`openskycli game debug av Health --value 1 --ref <id>`, then read its `bleedingOut` flag with
`openskycli game state scripts <id>`.

A quest alias that makes an actor essential or protected is not read. When a teammate kneels,
the HUD shows its name and `sEssentialCharacterDown`.

## Player death

At zero health an essential player kneels in bleedout with the rules above, and the HUD shows
`sBleedingOutMessage`. Hits on the kneeling player are multiplied by
`fCombatPlayerBleedoutHealthDamageMult`. Any other player dies: every control locks, the HUD shows
`sMiscPlayerDeadMessage`, and `fPlayerDeathReloadTime` seconds later the newest save loads. With
no save, a message box offers `sMiscPlayerDeadLoadOption` and `sMiscPlayerDeadMenuOption`. The
order of the message and the load is OpenSky's reading. `openskycli game state player` shows the
phase under `death`.

The dead player's body falls as a ragdoll, through the same path as an NPC's. The death events go
to the player's graph, and its hand-off starts the bodies; a graph that takes neither starts them at
once. The last hit pushes the body as it pushes an NPC's. Unlike an NPC, the player gets no death
component: the reload brings the player back, so nothing about the fall is saved. The player body is
drawn apart from the cell's actors, so its simulated bones go to that body, not to the scene.

A first-person view sits inside the head, so the view steps out to third person when the player
dies. `state player` shows `ragdoll` true while the body is simulated. The load or the main menu
removes the ragdoll and returns the body to its graph.

## Knockdown

A living actor can fall as a ragdoll and get up again. The rules come from a clean-room read of the
game's behaviour; the graph names come from the install's character graph. Every knockdown goes
through one path: a melee or explosion knockdown ([impulses](impulses.md)),
`PushActorAway`, a cloak knock such as Shield Charge
([magic archetypes](magic-archetypes.md#cloak-knock)), and a Grab Actor throw.
`KnockAreaEffect` is not a knockdown: it staggers
([papyrus session natives](papyrus-session-natives.md)).

- A race with the "No Knockdowns" flag (RACE 0x400000) staggers instead.
- The death ragdoll starts at the animated pose, or wakes if the actor already lies. Every body
  then gains `magnitude` Havok metres a second away from the source, times its share: the torso
  and head all of it, the upper limbs 0.75, the lower limbs 0.5, and the hands and feet 0.25.
  A negative magnitude pulls.
- The graph takes `RagdollInstant`, which enters its `FullyRagdoll` state, and the movement
  runtime holds the actor where it fell. A knocked-down actor does not fight.
- It gets up when the faster of its pelvis and spine moves slower than 0.025 m²/s² in Havok units
  (about 11 units a second), or after `fExplosionKnockStateExplodeDownTime` (15) seconds.
- To get up, it stands over its pelvis, on its lowest body, and faces from its pelvis to its neck.
  The graph takes `GetUpStart`, which enters `GetUpFromRagdoll`. Its `iGetUpType` pose matcher
  picks 1 on land and 2 in water ([actor state graph](actor-state-graph.md)).
- The ragdoll pose fades into the get-up clip over the `hkbGetUpModifier` duration, or over
  1 second when the graph runs none. Then the ragdoll ends and the hold lets the actor go.
- An actor that dies while down stays a corpse.

`openskycli game debug knockdown <ref> [magnitude]` knocks an actor down away from the player.
`openskycli game state impulses` lists each knockdown under `knockdowns`, with its `phase`
(`down` or `gettingUp`) and the seconds `remaining` or `elapsed`.

[WARNING] The share of each limb is read from the game's part order and mapped to bone names by
OpenSky, and the 1 second fallback is OpenSky's. Both are in the
[unverified values](unverified-values.md).

The player falls the same way. The view steps out of first person, the controls lock as they
do in bleedout, and the player's own graph takes the two events. At the get-up the player stands
over the pelvis and keeps the camera's facing. A player who dies while down stays down.

## Not done yet

- Paralysis does not ragdoll.
