---
type: Game Behaviour
title: Death and ragdoll
description: How an actor at zero health dies and hands its skeleton to physics, how a corpse is looted, bleedout, decapitation, player death, and knockdown.
tags: [engine, physics, havok, ragdoll, actors, animation, persistence]
---

# Death and ragdoll

An actor whose health reaches zero raises the death events its behaviour graph declares. When
the graph reaches its ragdoll hand-off, the skeleton's Havok bone bodies are created at the pose
the animation holds.

## Death and the hand-off

Every name here came from the behavior census over the local install
([behavior runtime](../animation/behavior-runtime.md)):

| Direction | Names |
| --- | --- |
| Raised when health reaches zero | `bleedOutStart`, `DeathAnim` |
| Watched for as the hand-off | `AddRagdollToWorld`, `NPCAddRagdollToWorld`, `Ragdoll`, `RagdollInstant` |

Death does not stop the graph ([when a graph
stops](../animation/actor-state-graph.md#when-a-graph-stops)).

The game keeps the pose of each bone of a corpse: it captures each body's pose from the live ragdoll
in the same form as a placed reference's `XRGD` ([placed
references](../formats/placed-references.md)). It does so when the 3D of a dead or knocked-down actor
that physics has moved is released, for example when it is disabled. The next load puts the pose back
on the bones and the bodies. Without a stored pose, a dead actor falls from its start pose.

A change of worn items, such as looting a boot, rebuilds only the worn models. The skeleton, the
graph, and the bodies stay, so the corpse never stands up for a frame.

A dead or knocked-down actor starts no idle, from a package or from `PlayIdle`. The human graph sends
`AnimObjectUnequip` when it enters a death clip or the ragdoll, so a held [animation
object](../animation/animation-events.md#animation-objects) disappears at the moment of death.

A death has two moments. At "dying" the kill happens and the body can be looted. "Dead" comes when a
timer ends ([dying and dead](../scripting/papyrus-actor-natives.md#dying-and-dead)). The timer does
not start the ragdoll. An actor far from the player goes straight to dead, with no ragdoll, and stays
where it is.

The kill step does this, in order:

1. The path and the movement orders end at once, with no slow-down. A mount gets the same order.
2. The actor is "dying". Its movement capsule leaves the physics world.
3. The bodies of the ragdoll enter the physics world and get a push. A hit force from the killer is
   the push. Without one, every body gets 35 units per second in the direction the actor moved, or
   faced when it stood. A runner and a walker get the same.
4. The graph takes the death action.

A human then plays a death clip or falls at once: by chance, just under 50%, it falls at once. During
a clip the bodies follow the clip, and they fall freely when the graph enters its full ragdoll state.
The clip's root motion moves the actor, turned by its heading, with no collision test. The human clip
lasts 1.17 s and moves it 24.9 to the right and 99.3 back.

## Where a ragdoll is

While an actor is a full ragdoll, its position and heading follow the root body, which is the first
body of the ragdoll. For a human that is the pelvis. The rule is the same for a corpse and for a
living actor that is knocked down.

- The position is the origin of that body, its height too. No ray finds the ground below it. A human
  pelvis stands 68.9 units above the feet, so the position jumps up by that much when the fall
  starts. A lying body has its position a little above the ground.
- The heading is the Z angle of that body's rotation. The X and Y angles do not change.
- Both follow after the physics step, in each frame in which the graph updates. There is no smallest
  distance. A body that lies still changes nothing, and a later push or drag moves the position again.
- The same step writes the lying pose to the bones, from the same state of the bodies. The
  animation never writes the bones during a full ragdoll. Only the bodies of an actor that gets up
  follow it. So no frame shows a standing pose, or an old pose at a new place.
- An actor far away updates less often. Its pose and its position then wait together.
- This is the normal position of the actor. Scripts, distance checks, and the save use it.
- When the body crosses into another cell, the actor moves to that cell shortly after.

Example: a human walks north at (1000, 2000, 0) and is killed. The walk stops, and the bodies move
north at 35. One physics step later the position is about (1000, 2000, 69). It follows the pelvis
down, for example to (1010, 2040, 12). Dragged 300 to the east, the body is at (1310, 2040, 12).

## Looting a corpse

A living actor gets the [Talk prompt](../world/interaction.md#prompt-of-an-actor); a dead one gets
the Search prompt with its name, and the use key opens the container menu on its inventory, with the
race's loot sounds ([actor sounds](../audio/actor-sounds.md#loot-sounds)). A dead actor is a Search
target whatever its faction, so a dead enemy can be looted too. The cast that finds it tests the
body it hits, and the distance goes to that point. A body is no one's property, even in
an owned inn or shop: the prompt is never the red Steal from, and what the player takes is not
marked stolen (UESP, "Skyrim:Crime" and "Skyrim:Drelas' Cottage").

## Ragdoll modifiers

The game works the same way: only a bone with a rigid body gets physics, and the other bones follow
it. A powered modifier's bone weights set how hard each body is pulled toward the animated pose;
they never take a body out of the simulation.
`0_master.hkx` has one rigid body control, `DriveRagdollRB`, which blends over 0.5 seconds. It also
has two powered modifiers. `PoweredRagdollNoMatching` has a force of 0, so a corpse is limp.
`PoweredRagdollMatching` has a force of up to 200. It pulls the bones toward the pose of the animation
while the actor gets up.

A corpse stops moving by the [rest rule](rest.md): all its bodies rest in one step, and no timer after
the death does it.

## Death effects

The install's game settings drive what a death leaves besides the fall. The Creation Kit wiki
lists their values but not their rules (<https://ck.uesp.net/wiki/Category:Settings>).

| Setting | Value in `Skyrim.esm` |
| --- | --- |
| `fDeathForceDamageMin`, `...Max` | 1, 40 |
| `fDeathForceForceMin`, `...Max` | 4, 12 |
| `fDeathForceRanged...` | 1, 50; 10, 30 |
| `fDeathForceSpellImpactMult` | 2 |
| `iDeathDropWeaponChance` | 100 |
| `iCombatDismemberPartChance` | 50 |
| `iRemoveExcessDeadCount` | 15 |
| `fRemoveExcessDeadTime` | 10 |

## Decapitation

Decapitation is the only dismemberment in Skyrim. The head is body part type 1
(<https://ck.uesp.net/wiki/Skyrim_bodyparts_number>). In the game, a standing power attack can
decapitate when the attacker has the Savage Strike (one-handed) or Devastating Blow (two-handed)
perk (<https://en.uesp.net/wiki/Skyrim:One-handed>, <https://en.uesp.net/wiki/Skyrim:Two-handed>).
The perk only lets a kill move play, and the kill move's clip raises the `Decapitate` animation
event. That event is the only place the game cuts a head, so every cut follows the armour rule
of that event ([idle runtime](../animation/idle-runtime.md#playback)). No code reads
`iCombatDismemberPartChance`.

The game equips the armour as a worn item and unequips the worn items whose slots it shares.

The two pieces come from one look. The race's `DNAM` armour gives the gore. In `Skyrim.esm`,
`NordRace` names `DecapitatedHead`, whose armatures cover slot 51 (`DecapitatedNeckAA`, the
neck stump) and slot 50 (`DecapitatedHeadAA`, the cap on the cut head).

In the install, a FaceGen head (`facegeom\skyrim.esm\0001327c.nif`) has partitions 230
(154 triangles), 130 (1,466), and 143 (74). `DecapitatedNeck_1.nif` is all 51, and
`DecapitatedHeadGoreHumanoidMale_1.nif` is all 150.

The cut happens in the frame of the `Decapitate` event or the next one. The game copies the head bone
and everything below it, at the head bone's present place and rotation in the pose that plays. The
copy hangs in the cell's 3D, but it is no reference of its own. The skin moves over by its partition:
100 to 199 stay on the head, those below 100 stay on the body, and those from 200 show on neither.
The body's own head bone is hidden and goes on with the clip.

The copy is made before the worn models are built again, so that rebuild never moves the start.
The head's body is a copy of the skeleton's body for the head bone, without its joints, on layer 32
(`L_DEADBIP`). For a human:

| Value | Human head |
| --- | --- |
| Shape | Capsule, radius 8.587, 0.8 units between its end points |
| Centre, from the head bone | (-0.014, 2.758, 3.364) |
| Mass | 4 |
| Friction, rolling friction, restitution | 0.8, 0, and 0.8 |
| Linear and angular damping per second | 0.1 and 0.25 |

It meets land, statics, clutter, and other corpses. It passes through living actors and its own
body, except for the forearms and hands once that body is a corpse. Nothing special stops it: it
[rests](rest.md) like every other body, so on a slope it may roll for some time.

From that frame this body moves the head, with no speed at the start, and the actor's
animation no longer has a part in it. The body plays its clip on. When the actor then dies, the
ragdoll starts from the body's present pose, and the head stays where physics put it.

The game throws the head at `fDecapInitialSpeed:Combat` (250) units per second. The direction is the
sum of two directions of equal weight: from the head's parent node to the head, and the way the
killer's weapon moves. Without a killer, only the first counts. The same vector is the spin: the
head turns about the line it flies on, at about 3.57 radians per second. The head is not thrown when
the actor sits or lies on furniture; it only drops, as at the chopping block in Helgen. When the
game restores the actor, it takes one decapitation armour off and puts the head back.

The blood is the decapitation effect of the actor's race (`RACE` `NAM7`), for example
`BloodSprayDecap01` for `NordRace`. It plays on the actor's body, not on the flying head, for 5 s,
a time built into the program. A race without that field gives no blood. When the model of an
actor with a cut head loads again, the game cuts the head again. The head is not thrown that time,
but the blood plays again. An INI setting that turns off all gore stops the cut of the head, the
throw, and the blood. The decapitation armour is still put on.

## Bleedout

An actor in bleedout kneels or lies on the ground. There are two states that look alike and follow
different rules: plain bleedout, and a down state for an essential actor. (The Creation Kit wiki
names the threshold on its [Class](https://ck.uesp.net/wiki/Class) page.)

| | Plain bleedout | Essential actor down |
| --- | --- | --- |
| Who | Any actor that is not essential, also a protected one | An essential actor, the player too when essential |
| When | A hit leaves `Health` above 0 but low enough (below) | `Health` would reach 0, not at the threshold |
| Never | The player, or a dead, sitting, sleeping, unloaded, or reanimated actor | An unconscious or restrained actor: its `Health` is set to 30% of its base value instead |
| The fight | Goes on. It stays on its foes' target lists | Its combat stops, and it [leaves the lists](../combat/detection-dialogue.md#when-a-group-drops-a-target) |
| Potions | [Healing potions](../combat/npc-potions.md) work | It can use no item |
| Attack, block, cast | Ordered, but a human body does nothing | No |
| Flight | The flee test does not name this state | It counts as fleeing but lies still |
| Movement | It crawls and turns | None |
| Death | At 0 `Health` it dies, and the last attacker is the killer. A protected one: see below | It cannot be killed |

A protected actor whose `Health` reaches 0 goes down like an essential one, unless the player dealt
the last blow: then it dies (UESP "Skyrim:Protected NPCs"). A script's `SetEssential` or
`SetProtected` wins over the base flag. The scripts of an actor that goes down get
`OnEnterBleedout()`. `SetNoBleedoutRecovery(true)` stops the recovery and keeps the actor down until
a script clears it. The sources for the events are the Creation Kit wiki pages
[OnEnterBleedout](https://ck.uesp.net/wiki/OnEnterBleedout_-_Actor) and
[StartDeferredKill](https://ck.uesp.net/wiki/StartDeferredKill_-_Actor).

### The threshold

The threshold also sets how fast `Health` comes back. It is in health points:

- with `ACBS` flag `0x40000`: the signed `ACBS` bleedout override, a plain number of points. 396
  vanilla records use it: 387 have 0, which means never, and 9 have 50;
- otherwise: the class's bleedout default times the actor's permanent maximum Health. An NPC
  with no class uses `fBleedoutDefault`, 0.20 by default; `Skyrim.esm` sets 0.15.

Example: a class default of 0.1 and 300 maximum `Health` give a threshold of 30 points.

| Class value | Vanilla classes | `NPC_` records |
| --- | --- | --- |
| 0.1 | 131 | 5,703 |
| 0.25 | 10 | 340 |
| 0 (never) | 16 | 361 |
| 0.5 | 1 | 41 |
| 0.01 | 1 | 17 |

The classes with 0 are dragon priest, falmer, falmer shaman, dragon, frostbite spider, dwarven
centurion, dwarven sphere, dwarven spider, giant, mudcrab, bear, horse, gargoyle, Miraak, seeker,
and ash guardian.

### Plain bleedout

The time down is `(threshold - health) / threshold * fBleedoutRate`, with `fBleedoutRate` 15 s. The
state starts only when that time is at least `fBleedoutMin`
(5 s). So `Health` must be at or below two thirds of the threshold, and the time is 5 to 15 s. There
is no chance roll.

Example: a bandit with 100 `Health` and the class value 0.1 has a threshold of 10. It goes down when
a hit leaves it with more than 0 and at most 6.67 `Health`.

It ends in one of these ways:

- The time runs out. The NPC stands up with the `Health` it has.
- Healing brings its `Health` up to the threshold.
- A hit brings its `Health` to 0, and it dies.

What a player sees on a human body: going down breaks off a running swing or cast. The NPC crawls at
20 units a second forward, 16.5 back, and 22 sideways, and walk and run are the same. Attack, block,
and spell orders do nothing. It can still be hit, but it does not stagger, draw, or sheathe. The
player has special kill moves for a target in bleedout. Other creatures were not checked.

### Essential actor down

`Health` comes back at `threshold / fBleedoutRate` points each second. `fBleedoutRate` is 15, so
that is the number of seconds to refill to the threshold. These change the rate:

- In combat it is multiplied by the actor's combat health regeneration value. A value of 0 counts as
  0.75.
- Perks for health regeneration, and `HealRateMult` divided by 100, multiply it too.
- An essential or protected NPC out of combat gets 5 points a second more, a number built into the
  program. Nothing multiplies it, and the NPC gets it
  [when it stands](../progression/actor-value-store.md#regeneration) too. The player never does.

`Health` while down is never below -30, which is built in.

The actor stands up when its `Health` rises and is then 1 or more. An NPC also stands at once when it
leaves the [High level](../ai/ai-process-levels.md). An NPC can also stand up earlier, by a timer of
`fEssentialDeathTime` (20 s in `Skyrim.esm`). It gets the timer only when it was fighting the
player, or was hostile to the player, as it went down. When the timer ends, its own combat stops. A
hostile NPC can start the fight again a second or two later.

| How the actor stands up | `Health` after that |
| --- | --- |
| The timer of an NPC ends | Full |
| `Health` reaches 1, out of combat | About 1. It then rises at the normal rate |

A [dragon grab](../world/dragon-grab.md) puts an NPC down with full `Health`. Without the timer,
nothing rises, so it lies there until it is hurt and recovers, or leaves the High level [likely].

Not tested: an NPC with the timer whose `Health` reaches 1 before the timer ends, and a protected
NPC.

Example: a player with 300 maximum `Health` has a threshold of 30, so 2 points come back each
second. From -9 to 1 takes 5 seconds out of combat.

Example: an essential bandit has the override flag with the value 0, so its threshold is 0. A blow
puts it at -30.

- In a fight with the player no points come back. It lies at -30 until the timer ends, and stands up
  with all its `Health`.
- Out of combat only the 5 points a second come back. It stands up after about 6 seconds with 1 or
  2 points.

`fBleedoutRecover` is 0.05. How these rules use it is not known.

### Deferred kills and teammates

`StartDeferredKill` holds the death of an actor at zero health. The actor stays alive until a
script calls `EndDeferredKill`; the next zero-health frame after that kills it.

When a teammate goes down, the HUD shows its name and `sEssentialCharacterDown`.

## Player death

At zero health an essential player kneels in [bleedout](#bleedout):

1. The current action stops, and the player counts as down.
2. `bleedOutStart` goes to both graphs of the player. In third person a fall clip plays, then the
   kneeling state, with `iState` 5. The first-person graph has a bleedout state, but no tag for
   `iState`. The game writes no graph variable for this.
3. `OnEnterBleedout` is sent.
4. Health starts to come back.
5. The camera goes to a special third-person view, also from first person, and the HUD shows
   `sBleedingOutMessage`.

The camera stands 200 units from the player and looks down 30 degrees, from a random side. When that
side is blocked, it tries the next quarter turn, up to four. The mouse does not move it. Other
sounds are lowered, and a slow-time loop plays.

When health is back to 1 or more, or a script restores it, the normal state returns. `bleedOutStop`
is sent, unless the player lies as a ragdoll. The camera goes back to the old view in 0.5 seconds.
When the body loads while the player is already down, `bleedOutStart` is sent again.

Hits on the kneeling player are multiplied by `fCombatPlayerBleedoutHealthDamageMult`. It is 0 in
`Skyrim.esm`, so they do nothing.

Any other player dies: every control locks, the HUD shows `sMiscPlayerDeadMessage`, and
`fPlayerDeathReloadTime` seconds later the newest save loads. With no save, a message box offers
`sMiscPlayerDeadLoadOption` and `sMiscPlayerDeadMenuOption`.

## Knockdown

A living actor can fall as a ragdoll and get up again. The graph names come from the
install's character graph. Every knockdown goes
through one path: a melee or explosion knockdown ([impulses](impulses.md)),
`PushActorAway`, a cloak knock such as Shield Charge
([magic archetypes](../magic/archetypes.md#cloak-knock)), and a Grab Actor throw.
[Paralysis](#paralysis) is one more way in.
`KnockAreaEffect` is not a knockdown: it staggers
([papyrus session natives](../scripting/papyrus-session-natives.md)).

- A race with the "No Knockdowns" flag (RACE 0x400000) staggers instead, with the size of the push
  as the strength, at most 1. A push of 0 or less gives no stagger. The normal horse race has it.
- A dead or restrained actor and one of an Immobile race (0x200) get neither. `PushActorAway` also
  needs an actor at the [High level](../ai/ai-process-levels.md).
- An actor on furniture or on a mount leaves it at once, with no clip, before the ragdoll starts
  ([off at once](../world/riding.md#off-at-once)).
- The death ragdoll starts at the animated pose, or wakes if the actor already lies. Every body
  then gains `magnitude` Havok metres a second away from the source, times its share: the torso
  and head all of it, the upper limbs 0.75, the lower limbs 0.5, and the hands and feet 0.25.
  A negative magnitude pulls.
- The graph takes `RagdollInstant`, which enters its `FullyRagdoll` state. The actor's position
  [follows its pelvis](#where-a-ragdoll-is) until it gets up. A knocked-down actor does not fight.
- It gets up when the faster of its pelvis and spine moves slower than 0.025 m²/s² in Havok units
  (about 11 units a second), or after `fExplosionKnockStateExplodeDownTime` (15) seconds. The 15
  seconds count from the moment the ragdoll has taken over, not from the hit.
- To get up, it stands over its pelvis, on its lowest body, and faces from its pelvis to its neck.
  The graph takes `GetUpStart`, which enters `GetUpFromRagdoll`. Its `iGetUpType` pose matcher
  picks 1 on land and 2 in water ([actor state graph](../animation/actor-state-graph.md)).
- The ragdoll pose fades into the get-up clip over the `hkbGetUpModifier` duration, or over
  1 second when the graph runs none. Then the ragdoll ends and the hold lets the actor go.
- The clip sends `GetUpEnd`, and the knock state ends in the same or the next frame. The state
  numbers are on [actor
  states](../scripting/condition-functions-states.md#knock-state-recoil-stagger-and-bleedout).
- An actor that dies while down stays a corpse.

### The walk and the package

From the fall to `GetUpEnd` the package stands still: its running step, its [15-second count and
hour check](../ai/package-schedules.md#when-to-pick-again), and its branch checks. The actor keeps
its path but does not follow it, and no check of the path runs. A path search that already runs goes
on.

Getting up picks no package and asks for no path. The next update goes on where it stopped, from the
nearest point ahead on the old path. The checks then see the new place:

| Where a person of radius 20 lands that walked 80 units a second for over 2 s | Result |
| --- | --- |
| 60 units beside the path | It goes on with the old path |
| 120 units beside it, more than 5 × the radius | [A new path](../ai/navigation.md#off-the-path) to the same goal; the step hears nothing |
| 200 units away, more than 0.9 × the 160 units it wanted to walk in 2 s | The [stuck check](../ai/failed-paths.md#the-stuck-check) fails the path, and the step asks again by its own rule |

A stagger is different. The package goes on, only the walk pauses for the clip.

## Paralysis

A paralysed living actor falls as a ragdoll at once. The body starts from the pose it has, and no
push is added. An actor on furniture or a mount leaves it first. The [package and the
walk](#the-walk-and-the-package) wait as in a knockdown. An actor that already lies or falls from a
knockdown gets no second fall and stays down. An actor that is getting up falls again.

The actor stays down as long as it is paralysed. The 15 s limit of a knockdown does not raise it.
After the effect ends, the actor gets up when it is alive and the player does not hold it with
Grab Actor. The wait for a still body belongs to a knockdown timer, and a paralysis does not start
that timer. So the actor normally gets up at once, even while the body still slides. It gets up
the same way as after a knockdown, with the same get-up clip.

When a downed actor leaves the High AI level, for example because the player goes away, it is put
back on its feet at once. This does not happen while it is paralysed. A paralysed actor that dies
stays a corpse.
