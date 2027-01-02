---
type: Game Behaviour
title: Paired animations
description: How two actors play one synchronized clip, such as a kill move or a feed, which event and
  which events each actor takes, how a kill move is chosen, and how a pair ends.
tags: [engine, animation]
---

# Paired animations

A paired animation is one clip that animates two actors at once: a kill move, the vampire
feed, the vampire lord feed, the werewolf mauling, the mount. The clip file is named
`Paired_<name>.hkx`. Track 0 is `PairedRoot`. The other tracks are named after the bones of
both actors: one actor's plain, such as `NPC Root [Root]`, and the other's with `2_`, such as
`2_NPC Root [Root]`. Each graph state plays the clip through a `BSSynchronizedClipGenerator`,
whose `m_SyncAnimPrefix` names the tracks that state reads
([behavior clips](behavior-clips.md#clip-synchronization)).

The facts on this page were read from the install.

## Which event each actor takes

An `IDLE` whose event starts with `pa_` is a paired idle, such as `1HMKillMoveC`
(`pa_KillMoveC`) or `IdleVampireStandingFront` (`pa_VampireFeedStanding_Front`). The lead,
the actor that starts it, takes the event. The partner takes the same event with `pa_`
toggled. Each event enters its own state, and each state reads its own half of the clip:

| Graph | Event | State |
| --- | --- | --- |
| `1hm_behavior.hkx` | `pa_KillMoveC` | `Player_KillMoveC` |
| `1hm_behavior.hkx` | `KillMoveC` | `NPC_KillMoveC` |
| `0_master.hkx` | `pa_VampireFeedStanding_Front` | `VampireFeedStanding_Front_Player` |
| `0_master.hkx` | `VampireFeedStanding_Front` | `VampireFeedStanding_Front_Victim` |
| `werewolfbehavior.hkx` | `pa_KillWerewolfPairedMaulingWithHuman` | `pa_KillWerewolfPairedMaulingWithHumanClip` |
| `0_master.hkx` | `KillWerewolfPairedMaulingWithHuman` | `KillWerewolfPairedMaulingWithHumanClip` |
| `0_master.hkx` | `HorseEnter` | `MountSynced` |
| `horsebehavior.hkx` | `pa_HorseEnter` | `MountSynced` |

The mount goes the other way round: the rider takes `HorseEnter` and the horse
`pa_HorseEnter` ([riding](../world/riding.md)). Toggling `pa_` covers both.

## Starting a pair

1. The idle tree runs with the target as the condition Target and picks the idle.
2. The lead's graph takes the event. If it does not, no pair starts.
3. The partner's graph takes the partner event. If it does not, the lead plays alone. An actor
   past the graph distance setting runs no graph, so it plays no half.

These start a pair:

| Source | Lead | Partner |
| --- | --- | --- |
| `PlayIdleWithTarget` | The actor | The target, or else the actor's combat target ([CK wiki](https://ck.uesp.net/wiki/PlayIdleWithTarget_-_Actor)) |
| `StartVampireFeed` | The vampire | The target, through the `IdleVampireFeed` tree |
| A killing swing ([kill moves](#kill-moves)) | The attacker | The actor in front |

`StartVampireFeed` plays the tree under `IdleVampireFeed`. Its children test the target and
pick the bed, bedroll, or standing feed. Only the standing feeds are paired; the bed feeds
play on the vampire alone. `StartCannibal` plays the tree under `IdleCannibalFeed`, which
picks the standing or the crouching feed. Neither is paired.

## Kill moves

A kill move is a paired idle that a killing swing plays instead of the swing. The idle rules
come from the vanilla idle tree.

1. A normal or power attack starts. A bash never plays a kill move.
2. The actor nearest in front, inside the swing's reach, is the target. The swing's hit on it
   is worked out with every perk and block term, and then with difficulty.
3. The attack kills when that hit takes the target's health to 0 or below and zero health
   kills the target. An essential actor never dies, and a protected one dies only to the
   player. A dead target is never killed again. The CK wiki page
   ([ShouldAttackKill](https://ck.uesp.net/wiki/ShouldAttackKill)) suggests the reverse for a
   dead target; the game answers false.
4. The idle tree runs under `ActionRightPowerAttack` for a power attack, else under
   `ActionRightAttack`, with that answer as `ShouldAttackKill`. A left or dual strike uses its own
   action ([attack input](../combat/attack-input.md#kill-moves)). The subject is the actor of the
   action and the target is the action's target. A condition with a null reference reads that target
   ([the other reference](../scripting/conditions.md#the-other-reference)). The kill-move roots sit
   before the attack idles, and their other conditions test the angle, the target's height, the
   `KillMove` global, and the last-enemy rule for the player.
5. When the chosen idle is paired, the pair starts and the swing does not. Otherwise the swing
   plays as usual.
6. The victim dies when its half sends `2_KillActor`.

An NPC on the ground reaches a kill move only through the idle search of the attack it picks
the normal way; no behaviour walks it toward a kill. The "next hit kills" test passes when the
target is not dead, the attacker may kill it (the essential and protected rules apply), and a test
hit with the attacker's current weapon would kill. No test that the weapon is drawn was found.
Three things use the test: the `ShouldAttackKill` condition, the kill cam, and a combat behaviour
for flying attackers. That behaviour flies a path to the target and locks it, and turns off the
normal attack choice. Every 0.5 s it fails again when the target has moved more than 256 units
from where it was. The target can be the player. No chance roll, cooldown, camera rule, or
first-person rule was found that stops an NPC kill move on the player; the target must be able to
die and the hit must kill.

While either actor plays a kill
move, it leaves the fight, and any other hit on it deals ten times its damage. A player kill
move always shows the [kill cam](../camera/kill-cam.md).

### The player as the victim

- A kill move starts when a paired idle whose animation event begins with `pa_Kill` starts. Both
  actors enter a kill move state, and the victim records the attacker as its partner. A failsafe
  timer of 10 seconds starts.
- While the victim is in that state, every hit on it deals ten times its damage.
- The victim dies from an event its own graph sends, not from a hit: its half sends `KillActor`
  (as `2_KillActor`). On it, the game asks for the victim's death with damage 0. The other actor
  of the pair is the killer. The request is queued and runs later in the frame, and a second
  request while one waits is ignored.
- On `KillMoveEnd`, when a killer is recorded, the game asks for the death again, and the kill
  move state clears. `KillMoveStart` does nothing.
- `KillMoveEnd` only does this kill-move bookkeeping. It does not end the pair
  ([ending a pair](#ending-a-pair)).
- When the player is the victim and the camera is in first person, the game switches to the
  third-person camera.

For the death of either actor:

- At the start, the death of both actors waits, the killer's too. A death asked for while it
  waits does not happen; the game only notes that a death was tried. A safety timer of 15
  seconds (`fBetaDeferredKillTimer`, INI section `General`) runs beside the 10 second kill move
  timer (`fKillMoveMaxDuration`). The 15 s timer counts only while the actor is not flying.
- Three things end the wait. `KillActor` on the victim ends it and then asks for the victim's
  death, with the partner as killer. `KillMoveEnd` asks for the death again when a partner is
  recorded, and then ends it. The 15 s timer ends it too.
- When a death was tried during the wait, ending the wait first asks for that death with the
  player as killer. The partner's request that follows waits behind it and is dropped, so the
  player is recorded as killer. At the end of the 15 s, an actor whose death was never tried
  stays alive.
- A script's own deferred kill also makes the timer wait. That hold never times out, and a kill
  move does not end it.
- The weapon kill moves keep their victim states, such as `NPC_KillMoveShieldBashSlash`, only in
  `1hm_behavior.hkx`, next to the lead's `Player_KillMove_...` states. That file runs while the
  weapon is out. So the victim takes the event only with its weapon drawn; with it sheathed, the
  graph is in `mt_behavior.hkx`, which has no such state.
- The camera switch happens only when the killer is known, the kill camera is not playing, and the
  camera is in one of the basic modes, such as first person.
- There is no death menu. Once the player is dying or dead, a 5 second timer runs, and then the last
  save loads. So the reload comes about 5 seconds after the death, at or after the end of the pair.
- No code was found that locks the player's movement, look, attack, or menus during the move.

```mermaid
sequenceDiagram
    participant N as NPC attacker
    participant P as Player victim
    participant C as Camera
    N->>P: paired idle starts (event pa_Kill...)
    Note over N,P: both in kill move state, 10 s failsafe
    P->>C: first person? switch to third person
    N->>P: the clip's hit, damage × 10
    P->>P: KillActor ends the wait
    Note over P: player dies, killer = NPC
    N->>P: KillMoveEnd
    Note over N,P: kill move state cleared
    Note over N,P: first synchronized clip stops, pair ends
```

Whether an NPC may pick the player is decided by the idle data in `Skyrim.esm`. The kill-move
roots `KillMoveFrontSideRoot` (under the power-attack root) and `KillMoveFrontSideRoot00` (under
`NonMountedCombatRight`) hold these conditions. All are joined by AND, except one pair joined by
OR.

| Run on | Condition | Meaning |
| --- | --- | --- |
| Attacker | `GetTargetHeight` from −35 to 35 | The target stands at about the same height |
| Attacker | `GetGraphVariableInt IsEquipping` ≠ 1 | Not drawing a weapon |
| Attacker | `IsWeaponMagicOut` = 1 | The weapon is out |
| Attacker | `GetGlobalValue KillMove` = 1 | Kill moves are on |
| Attacker | `GetEquippedItemType` (right hand) ≠ 12 | Not a crossbow |
| Attacker | `GetAttackState` ≠ 6 | Not in that attack state |
| Attacker | `IsStaggered` ≠ 1 | Not staggered |
| Attacker | `ShouldAttackKill` = 1 | This swing kills |
| Attacker | `GetRelativeAngle` from 90 to 270 | The two headings differ by more than 90° |
| Target | `GetPairedAnimation` = 0, and ≠ 1 | Not in a paired idle already |
| Target | `IsFurnitureAnimType` ≠ 1, 2, and 4 | Not sitting, sleeping, or leaning |
| Target | `GetIsID AstridEnd` = 0 | Not Astrid at the end of her quest |
| Attacker OR target | `GetIsID Player` = 0, OR `IsLastHostileActor` = 1 | The attacker is not the player, or the target is the last enemy |
| Target | `GetActorValue Paralysis` = 0 | Not paralysed |

So the last-enemy rule binds only the player as attacker. No condition stops an NPC from choosing
the player as victim. The race and weapon idles below these roots test the target's race and
keywords, `IsEssential`, and `GetRandomPercent`.

Example: a bandit with a sword swings at the player, on level ground. The swing would kill. If the
`KillMove` global is 1, every row passes, and the idle tree may pick a kill move.

## Reaching the mark

### The mark

Each actor has two tracks for its place in the clip. The **parent track** holds one fixed place,
measured from `PairedRoot`. The **root track** moves the actor from there. The parent track is
`NPC` for the half without a prefix, and the prefix itself, such as `2_`, for the other half. The
name must match exactly. A half without a parent track starts at `PairedRoot`.

When the last actor has joined, the game picks the lead and works out a mark for each other actor:

`mark = lead's transform × inverse of the lead's parent track × own parent track`

These are whole transforms, height included, with the parent tracks read at time 0. The marks do
not change during the clip. No ground probe takes part, so an actor's height follows the lead's.
The lead stays where it stands. In vanilla data the `2_` half nearly always leads: the victim, the
horse, or the dragon.

Example: in the giant's kill move `NPC` is zero and `2_` is (0, 121, 0) with a turn of 180 degrees.
The giant is the `2_` half and leads. The killer's mark is 121 units in front of the giant, and the
two face each other.

### The way to the mark

Once the graph of an actor that does not lead runs its `BSSynchronizedClipGenerator`, the actor goes
to its mark in one of two ways:

- With `m_bReorientSupportChar` set, as in every vanilla generator, its position and scale move
  linearly from where it stood to the mark over the generator's `m_fGetToMarkTime`, with no easing.
  Its progress grows by the frame time divided by that time, up to 1. It turns from its own heading
  to the mark's along the shorter way, normalised. It is in place when its translation, scale, and
  all four rotation components each lie within `m_fMarkErrorThreshold` of the mark.
- Without it, the actor's wanted position is the mark at once, with no move over time, and it
  keeps its own heading. It is in place only when `m_fGetToMarkTime` has run out and its root lies
  within `m_fMarkErrorThreshold` of the mark on each axis, x, y, and z.

The threshold's default is 0.1. A get-to-mark time of 0 passes the time test at once. The lead
is the first actor whose generator has `m_bLeadCharacter` set, or else the first actor. When the
actor that started the pair has no lead flag and the partner's generator has it, the partner leads:
the starter moves to its mark. When the player is in the pair,
the player's heading is set to the mark's heading.

Until every actor is in place, no generator updates its clip. The clip's time stays where it was
when the generator started, so each actor shows the clip's first pose, and the clip's events at
time 0 fire on the first update after the wait. A waiting generator is still running, so the wait
does not end the pair. Example: a kill move whose victim needs 0.3 s to reach the mark holds both
actors in their first pose for 0.3 s, then both clips play.

The wait has a limit. 3 s after the last actor joins the pair, every actor counts as in place,
wherever it stands. The INI default sets the 3 s. The 3 s run on a real-time clock in milliseconds:
it keeps running in menus, so a menu can use up the wait. It stops only while the game window is not
active, unless an INI "always active" switch is on. Example: a partner with a get-to-mark time of 10
s starts its clip after 3 s, short of the mark.

### The test for room

After an idle with a target is picked, and before any actor gets its event, the game tests that the
body of each actor that will move has room. It runs only when the lead's generator has no
`m_bApplyMotionFromRoot`, and it skips each actor whose own generator has that flag. So getting on
or off a mount is not tested here. The same things block as for
[getting off](../world/riding.md#the-test-before-the-player-gets-off), but not a floor or a drop.

1. The body is put at the mark with its present turn. It must not be more than 7 units deep in
   something that blocks, or 0.9 times its radius when that is smaller.
2. The body moves in a straight line from its present place to the mark. Where a touch begins, it
   must not be deeper than that limit. So a thin wall between the two refuses nothing. It does
   refuse a dismount, where a touch is enough.

When the test fails, no actor gets an event and no other idle is tried:

- The player's attack is done again at once without a target, so a normal swing plays.
- An NPC's special attack fails, and its combat goes on.
- An idle from a script or a package does not play.

## Synced movement

The generator's `m_bApplyMotionFromRoot` says what the root track moves.

| | Flag off | Flag on |
| --- | --- | --- |
| The actor at its mark | stays there for the whole clip | is at `mark × root track`, worked out from the start each frame |
| The root bone of the pose | the whole root track | not moved |
| After the pair | the body slides back over the actor while the clip blends out | the actor stays where the clip took it |

So the body is drawn at the same place either way. Of the 537 vanilla generators 13 have the flag:
the rider's half of getting on and off a horse and a dragon, the wolf spirit that leaves a cured
werewolf, `pa_KillMove_Ground_Bite_Grapple`, and `Ground_Mount_Dragon`. Until an actor is at its
mark, its pose shows the root track at time 0. The rest here is about an actor that moves.

An actor that joins a pair is marked as synced, and so is its character controller. The
controller is not frozen and not keyframed. Each frame, while the actor's graph bool `bIsSynced`
is true, the game takes the frame's root motion from the graph and turns it into the actor's own
frame. The controller turns it back by the heading and divides it by the frame time, so the
velocity is the world displacement divided by the frame time. On the ground the vertical part is
set to zero, so the height is not included. The turn goes to the heading directly, a change of
pitch goes to the actor's pitch, and roll is not used. An actor that gets on or off a mount is the
exception: its position takes the whole change, height included, with no collision. When the pair
ends, the marks clear and the controller's stored velocity is set to zero.

The move to the mark takes the same path: the generator writes its blended mark transform as the
graph's world transform, and the frame's change becomes the velocity. The position is set
directly only for an actor that is dead, ragdolled, or knocked down in a pair, or whose cell is
not attached. Then its position, heading, pitch, and roll come from the pair's transform each
frame.

The game refuses every action an actor asks for while `bIsSynced` is true and the actor is in a
pair: `Jump`, `Fall`, and `Land`, and also drawing and sheathing a weapon. So a victim that drops
a little on the mark does not fall, its graph stays in the paired state, and a killer told to
sheathe keeps its weapon out until the half ends. A refused sheathe leaves the weapon state as it
was. `bAnimationDriven` plays no part in this.

In the vanilla graphs, `bIsSynced` is the output of each kill move machine in
`1hm_behavior.hkx`, such as `NPC_KillMoveBehavior` and `Player_KillMove_SneakBackA_Behavior`.
The machine's `isActive` writes it, so it is true exactly while a half plays.

```mermaid
sequenceDiagram
    participant G as Victim graph
    participant E as Engine
    participant C as Controller
    G->>E: bIsSynced = true (kill move machine runs)
    loop every frame
        E->>C: velocity from the synced clip
        E--xG: Fall / Land refused
    end
    G->>E: KillActor
    E->>E: kill the victim, killer = the other actor
    G->>E: PairEnd
    E->>C: stored velocity = 0
```

## Whose event is it

The kill-move clips hold no annotations. The clip triggers in each half's graph state send
the events, and each half has its own prefix. In `pa_KillMoveC` the lead's half sends
`NPCSoundPlay.NPCKillMelee`, `NPCHitFrame`, `NPCKillMoveEnd`, and `NPCpairedStop`. The
victim's half sends `2_DeathEmote`, `2_KillActor`, `2_KillMoveEnd`, and `2_PairEnd`.

A synchronized clip generator stores its half's prefix: `2_` for the second actor, and none
for the lead, which means `NPC`. While it plays, an event from its clip that starts with that
prefix is raised again in the same graph without the prefix, when the graph declares the rest.
`PairEnd` passes unchanged, when the graph declares it. Every other clip event is dropped. So
`NPCpairedStop` reaches the lead's graph as `pairedStop`, `2_KillActor` reaches the victim's as
`KillActor`, and `NPCSoundPlay.NPCKillMelee` plays the sound at the killer, once, because
`0_master.hkx` declares `SoundPlay.NPCKillMelee`.

- Every match is case-sensitive: `npcpairedStop` and `2_pairend` are dropped.
- The prefix comes off once. `NPCNPCfoo` becomes `NPCfoo`, if the graph declares it.
- `2_PairEnd` becomes `PairEnd`. It is an ordinary graph event; it does not end the pair.
- The filter covers the events made while the generator updates its child: its clip, and the
  clips and modifiers below it. It does not cover state entry and exit events, transition
  events, events from nodes outside the generator, or events the game sends, such as `PairEnd`.
- The filter takes the oldest events in the queue. If events already waited when the generator
  updated, those are filtered, and the same number of new ones pass as they are.
- Outside a synchronized clip nothing takes a prefix off, because creature graphs send their
  own names that start with `NPC`. No event passes from one actor of the pair to the other.

The animation event listeners (sounds, scripts, effects) hear only what the graph raised. So
they hear the name without its prefix, and nothing when the graph does not declare that name
([animation events](animation-events.md#paired-clips)).

`2_` is the only stored prefix on the install. The human, horse, dragon, werewolf, troll,
draugr, falmer, giant, hagraven, frostbite spider, spriggan, and centurion graphs hold it, and
so do the quadruped graph of the bear and the sabre cat and several Dawnguard and Dragonborn
creatures. The vampire lord graph stores none, so it only plays the lead's half. No pair has
more than two actors.

The creature clips do hold annotations, on the human's `NPC Root [Root]` track: the vampire
lord feed has `NPCSoundPlay.NPCVampireLordFeed`. The mount clip holds one annotation,
`SoundPlay.NPCHorseMount` at 0.0 on the `NPC Root [Root]` track. It has no prefix, so it is
dropped under both halves. The rider's `MountSynced` state sends `NPCSoundPlay.NPCHorseMount`
when it is entered. A state event is not filtered, so it goes out with its prefix.

Each actor hears every annotation of the clip, whatever track it is on; the prefix filter alone
decides which ones it raises.

`PlayAnim01` is on the human's root track of `Paired_WW_PairedMaulingWithHuman.hkx`, five
times between 1.667 s and 3.333 s. No graph on the install has a transition on it, so it
changes no graph state. [WARNING] What else the game does with it is not known.

## Ending a pair

No event ends a pair. The pair ends the first time a synchronized clip generator of any of its
actors stops: its graph leaves the state that runs it. An event such as `pairedStop`,
`HorseExitOut`, or `KillMoveEnd` counts only because it moves a graph out of that state.
Leaving early, such as a hit, a death, or a stagger, ends the pair the same way, for both actors
at once. Later stops send nothing more.

When the pair ends, the game goes through its actors in the order the pair lists them:

1. Each actor gets `PairEnd`, the dead victim of a kill move too.
2. An actor whose graph does not take `PairEnd`, while no actor of the pair is dead, then gets
   `PairedStop`. A graph takes the event when one of its active nodes handles it, so that a
   transition fires; declaring the name is not enough. The send also fails when the name is not in
   the project's table, or when the graph is not active. When several graphs listen on the actor,
   any one that takes it is enough.
3. The synced marks of each actor clear ([synced movement](#synced-movement)).

A [kill cam](../camera/kill-cam.md) can run while the player is in a kill move. If a generator stops
before 20% of its clip has played, and the kill cam runs with the player in the pair, the game
cancels the kill cam. The 20% compares the generator's time with the length of the clip bound to
it. To cancel, the game drops the queued kill cam shots, starts the kill cam exit timer, sets the
game speed back to 1, and clears the player's attack state. It does not set the camera view
itself. Example: a hit on the killer 0.4 s into a 3 s kill move ends
the pair early, and the kill cam leaves at once.

While a pair plays, `GetPairedAnimation` is 1 for both actors
([condition functions](../scripting/condition-functions.md)). `IsInKillMove` is true when the
pair's event starts with `pa_KillMove`.

## Clips that store a NaN

About 25 vanilla kill-move clips store a NaN on one translation track.
