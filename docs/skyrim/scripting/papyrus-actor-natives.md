---
type: Game Behaviour
title: Papyrus actor natives
description: When OnDying and OnDeath are sent, what the kill natives do, what the sneak and combat natives change, and how fast PathToReference moves an actor.
tags: [engine, papyrus, actors, combat]
---

# Papyrus actor natives

"Not loaded" means that the actor has no body in the world. Where a rule names no difference, it is
the same for the player, a loaded NPC, and an actor that is not loaded. The faction and relationship
natives are on [their own page](papyrus-faction-natives.md).

## Dying and dead

A death has two moments:

- **Dying** is the kill step. `OnDying` is sent here.
- **Dead** is the end of a timer. `OnDeath` is sent here.

The timer is the longer of 2.0 seconds and the length of the death clip. The 2.0 seconds is the game
setting `fDyingTimer`; it is built in, and `Skyrim.esm` does not set it. The timer counts game time
and stops in a paused game. Nothing tests the end of the animation or the start of the ragdoll, and
the clip length is the only upper limit. An actor whose graph has a ragdoll uses only the 2.0
seconds, also when a death clip plays. Every creature graph in the install that was checked has one.

The dead moment comes at once, in the same step as `OnDying`, when:

- the actor is not loaded, has no body, or is far from the player;
- the death goes straight to a ragdoll, as when a dragon drops its victim.

It also comes at once when the body unloads, is disabled, or is deleted during the timer, and when
the actor leaves the High [process level](../ai/ai-process-levels.md).

A save keeps the seconds that are left, and the count goes on after the load. When the game was
saved just as the ragdoll began, `OnDeath` comes during the load.

| Case | `OnDying` | `OnDeath` |
| --- | --- | --- |
| Killed by a hit | At the hit that empties Health | After the timer |
| Kill move | At the kill moment inside the clip. A Health of 0 is held until then | After the timer |
| `Actor.Kill`, `KillSilent`, `KillEssential` | In the same or the next frame | After the timer |
| Magic effect | When the effect empties Health. The caster is the killer | After the timer |
| Not loaded | In the kill step | In the same step, after `OnDying` |
| Death animation | At the start of the clip | After 2.0 s, or the longer of the clip and 2.0 s for a graph with no ragdoll |

`OnDying` comes without `OnDeath` when the actor is resurrected during the timer, and at every later
death of an actor that a Reanimate effect raised
([the second death](../magic/raising-a-corpse.md#the-second-death)).

Example: a bandit dies from an arrow. `OnDying` comes at the hit, and the player can loot at once.
`OnDeath` comes 2.0 seconds later.

From the start of the fall, the position natives give the place of the ragdoll's root body, not of
the feet ([where a ragdoll is](../physics/ragdoll.md#where-a-ragdoll-is)).

### What happens at each moment

| Step | Moment |
| --- | --- |
| The combat ends, and the killer is stored | Dying, before `OnDying` |
| Death items are added, the weapon drops, and the dead count rises by 1 | Dying, just after `OnDying` |
| The body can be looted | From dying |
| The quest kill event, when it is no murder | Dying |
| The report of a murder | Dead, just before `OnDeath` |
| The quest kill event of a murder | Dead, inside that report. It says if the crime was reported |

At the second death of a raised actor no death items are added. The weapon drop and the dead count
still come, and the quest kill event comes at the dying moment, because the death is never a murder.
When the player is the killer, each person who is a friend or
better of the victim becomes a Foe (-2) of the player.

Between the two moments `IsDead` is true and the `GetDead` condition is 1, `IsInCombat` is false,
and `GetCombatState` is 0. The kill step does not change Health. After a death by damage it is 0 or
less, and after `Kill` it keeps its old value.

### The kill natives

They return nothing.

- `KillSilent` differs from `Kill` in one thing: the quest kill event is not sent. Both script
  events are.
- `KillEssential` turns off Essential on the base record, but only when the base is Unique. Then it
  calls `Kill`.
- An essential actor goes into [bleedout](../physics/bleedout.md#essential-actor-down), with no
  `OnDying` and no `OnDeath`. A protected actor does the same, unless the player is the killer.
  Both marks are off while the actor is raised.
- An invulnerable actor is not killed. The script log says "is invulnerable and cannot be killed.",
  after the actor's name.
- A child is not killed, and an actor that is already dying or dead is ignored. Neither writes to
  the log.
- During a deferred kill the death waits until the hold ends. The same happens while the actor [gets
  on or off a mount](../world/mount-death.md). The late death names the player as the killer, and a
  `KillSilent` loses its silence.

## SetNoBleedoutRecovery

`SetNoBleedoutRecovery(true)` works in both states of [bleedout](../physics/bleedout.md). The actor
stays down until a script clears it: the recovery timer does not count, and healing does not end the
state. A hit that empties `Health` still kills an actor in plain bleedout.

`OnEnterBleedout` is sent once, at the start of either state. A protected actor that goes from plain
bleedout to the down state gets no second event.

## StartSneaking

`Actor.StartSneaking` is a toggle. A standing actor that does not sprint starts to sneak, and any
other actor stands up. It returns nothing and logs nothing.

**An NPC loses it about one frame later.** Every update the game compares the wanted stance with the
real one and corrects a difference at once. Out of combat, an NPC wants to sneak in three cases:

- a script or another system forces it;
- its package has [Always sneak](../formats/packages.md);
- it is a teammate that follows a sneaking player.

`StartSneaking` sets none of these. With an "Always sneak" package the call makes the NPC stand up,
and the next update makes it sneak again. In combat the combat behaviour decides. A load does not
keep the stance, because the same check runs again. Example: a script calls it on an innkeeper with
a normal package. She crouches for about one frame and stands up.

**It does nothing** for an actor that is paralysed, dead, unconscious, knocked down, in a paired
animation, or not loaded. An actor on a mount cannot start to sneak. In a chair, while falling,
swimming, or attacking, and for a creature with no sneak animation, the animation graph decides.

**The player** keeps the stance until the next change. The native does not check the lock of the
sneak control.

A refused request is dropped, for an NPC and for the player. It is not kept for later.

## StartCombat

`Actor.StartCombat(akTarget)` returns nothing. It runs in the same or the next frame.

### When it is refused

| Case | Script log, after the actor's name |
| --- | --- |
| The target is `None` | "Cannot start combat with a None actor" |
| The caller is the player | "Actor is the player, cannot start combat" |
| The caller or the target is dead, dying, or in essential bleedout | "Actor is dead, cannot start combat" |
| The caller or the target has no AI data | "Actor has no AI process, cannot start combat" |
| The caller is in a dialogue package, and the target is not the player | "Actor is in a dialogue, cannot start combat" |

These refusals write nothing:

- the caller and the target are the same actor;
- the caller is restrained or unconscious;
- the caller, or anyone in the caller's combat group, does not
  [accept the target](../combat/groups.md#who-accepts-a-target). This refuses a friend or an ally,
  unless one side is frenzied;
- the target swims and the caller cannot, or the caller can only swim and the target is on land;
- the caller is a mount with a rider, and its race cannot fight mounted. An NPC rider gets the call
  instead;
- the player already fights the maximum number of actors;
- the caller is [arrested](#guards-groups-and-teammates);
- a guard or a teammate is the caller, in the cases [below](#guards-groups-and-teammates).

The game does not test for a disabled, commanded, or unloaded actor, a child, a ghost, or AI that is
off. An actor with its AI off gets the call but does not act. Being in the same faction matters only
when it makes the two friends or allies.

### Guards, groups, and teammates

- **Arrested.** `IsArrested` is true only for a player who yields to a guard.
- **A guard that runs an arrest package** refuses the player, unless the two are enemies or its
  Aggression is 1 or more.
- **A target in the caller's own combat group** is not added to the target list. The player is the
  exception: then the group splits.
- **A teammate against the player** refuses, unless it is angry with the player, or would attack for
  a crime and has an Aggression above 0.
- **A teammate against anyone else** accepts, and any NPC accepts a teammate as the target.
- **A caller in the player's combat group**: each member of the group is asked, and must accept.

### What changes

- The caller's package ends.
- The caller gets a combat group, and only the target goes on its
  [target list](../combat/loop.md#who-is-on-the-target-list).
- A loaded caller checks its detection of the target.
- `OnCombatStateChanged` is sent to the caller.
- The caller can get the ["started the fight" mark](../combat/loop.md#started-the-fight), by the
  same tests as at any other start. Against an NPC, that target must not be hostile to the caller
  and must have no mark itself. Against the player, the caller must be hostile without crimes as the
  reason.
- A guard that is sent against the player makes its crime faction an enemy of the player for 24 game
  hours.
- There is no bounty, no assault alarm, and no change of faction, Aggression, or relationship.
- The target is not told.

An actor flees instead when its race is non-hostile and its Aggression and Confidence are both 0. A
caller that is not loaded enters the simple combat of
[unloaded actors](../actors/unloaded-actors.md).

When the caller already fights the same target, nothing changes. Another target joins the list, and
the normal scoring chooses. There is no forced switch.

### How the fight goes on

- The target fights back when it detects the caller. An actor that fights you counts as hostile,
  unless it is your friend or ally. It also fights back when it is hit.
- The normal rule for [helpers](../combat/loop.md#who-an-assisting-actor-fights) decides who joins.
  A friend of the caller with morals can refuse, because of the "started the fight" mark.
- The game does not test hostility again for a target on the list. The fight ends when the target
  dies, enters essential bleedout, becomes unconscious, is disabled or deleted, or is lost, or with
  a stop call. So two neutral NPCs normally fight until one of these happens.

Example: two farmers have no faction link. `A.StartCombat(B)` makes A attack. B fights back when it
sees A, and they go on until one falls.

## StopCombat and StopCombatAlarm

| | `StopCombat` | `StopCombatAlarm` |
| --- | --- | --- |
| This actor's fight | An NPC stops at its next combat update, the player at once | Ends at once |
| The others that fight it | Groups of NPCs keep it as a target. The player's own group drops it when its fight ends | It leaves the target list of every combat group |
| Crimes that this actor saw | Forgotten | Not cleared directly |
| The "angry with the player" mark | Cleared | Cleared |
| Called on the player | Ends only the player's side | Does the same for all teammates, and [clears crime states](#stopcombatalarm-on-the-player) |

Both return nothing and log nothing. After either call, a hostile actor that detects the other can
start again at its next detection result of 0 or more, about 1 to 2 s later. There is no other wait.
An actor that was hostile only because of anger or crimes does not start again, because both are
cleared. When the fight of an NPC ends, `OnCombatStateChanged` is sent with `None` and
state 0.

`GetCombatTarget` returns the stored target, or `None`. `GetCombatState` returns 0 for no combat, 1
for a combat target, and 2 for searching. Both work the same for an NPC that fights an NPC.

Example: a wolf fights a guard. `wolf.StopCombat()` ends the wolf's side. The guard still attacks,
so the wolf starts again. `wolf.StopCombatAlarm()` also makes the guard lose the wolf, until it
detects the wolf again.

### `StopCombatAlarm` on the player

- The game forgets which reported assault or murder of the player is the latest. That is the crime
  guards take up at a [surrender](../crime/violent-crimes.md#the-surrender), so a later surrender
  brings no guard by itself. The crime stays and still waits for its witnesses.
- The surrender mark and the "escaped from jail" mark are cleared, and the count of guards that
  pursue goes to 0.
- The player gets the ["being arrested" mark](../crime/violent-crimes.md#the-being-arrested-mark).
  It soon ends the enemy state of the factions whose crimes a loaded actor knows.
- No bounty changes.

## PathToReference

`Actor.PathToReference(aTarget, afWalkRunPercent)` walks an actor to a target. The speed is
`afWalkRunPercent` times the **walk** speed of the actor's present
[movement type](../formats/movement-types.md). 1.0 is a full walk, and 0.5 is half of a walk. The
actor never runs, and the value is no blend of walk and run. With a walk speed of 0, as in
`WerewolfBeastSprint_MT`, the actor does not move at any value. The turning speed is the same value
times the walk turning speed of the movement type. Speeding up and slowing down use the rates of the
race. Example: with a walk speed of 80, 0.5 gives 40 units a second.

| Case | Result |
| --- | --- |
| Below 0 or above 1 | Returns false. The script log says "Could not build path" |
| Exactly 0 | Accepted, but both speeds are 0. The actor does not move or turn. The check for a stuck actor never acts, because the actor misses nothing of a wanted distance of 0. An actor that already stands at the target completes at once, and the call returns `true` |
| `None` as the target | Returns false. The script log says "Destination is none, cannot path to none" |

**The end of the call.** Only two things end it, at any speed: a complete path returns `true`, and a
path that cannot be built, or built again, returns `false`. When the path is cleared or replaced,
the call never returns, and the script waits for ever. A new package, combat, another path of a
script, a rest, or a death does this. After a `MoveTo` the path is built again from the new place.
What a waiting call does after a load, or when the actor only unloads, is [unknown].

**The feet.** The game sends the speed to the animation graph. The
[speed data](../formats/speed-data.md) of the install lists the real speed of each blend value, for
each state and direction. The game finds the blend value whose real speed is the wanted one, in a
straight line between two entries. Above the last entry, or with no data, it sends the wanted speed
unchanged.

- The movement speed comes from the movement type and never from the graph. An actor with one gait
  still moves at the wanted speed: `GiantDefault_MT` has 61.84 for walk and run, and 0.5 gives half
  of it.
- With a graph that has no speed input, the actor moves at the same speed, and its feet do not fit.
  [likely]
