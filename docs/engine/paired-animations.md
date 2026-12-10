---
type: Engine
title: Paired animations
description: How two actors play one synchronized clip, such as a kill move or a feed, which
  event and which events each actor takes, and where OpenSky differs from the game.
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

The facts on this page were read from the install with `openskycli hkx` and
`openskycli animation` (see [Checking it](#checking-it)).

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
`pa_HorseEnter` ([riding](riding.md)). Toggling `pa_` covers both.
[WARNING] The `pa_` rules are OpenSky's reading of the vanilla names and graphs.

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
| `openskycli game debug paired` | The first actor | The second actor |

`StartVampireFeed` plays the tree under `IdleVampireFeed`. Its children test the target and
pick the bed, bedroll, or standing feed. Only the standing feeds are paired; the bed feeds
play on the vampire alone. `StartCannibal` plays the tree under `IdleCannibalFeed`, which
picks the standing or the crouching feed. Neither is paired.

## Kill moves

A kill move is a paired idle that a killing swing plays instead of the swing. The rules come
from the vanilla idle tree and a clean-room read of the game.

1. A normal or power attack starts. A bash never plays a kill move.
2. The actor nearest in front, inside the swing's reach, is the target. The swing's hit on it
   is worked out with every perk and block term, and then with difficulty.
3. The attack kills when that hit takes the target's health to 0 or below and zero health
   kills the target. An essential actor never dies, and a protected one dies only to the
   player. A dead target is never killed again. The CK wiki page
   ([ShouldAttackKill](https://ck.uesp.net/wiki/ShouldAttackKill)) suggests the reverse for a
   dead target; the clean-room read says false.
4. The idle tree runs under `ActionRightPowerAttack` for a power attack, else under
   `ActionRightAttack`, with that answer as `ShouldAttackKill`. A left or dual strike uses its
   own action ([attack input](attack-input.md#kill-moves)). The subject is the actor of
   the action and the target is the action's target. A condition with a null reference reads
   that target ([the other reference](conditions.md#the-other-reference)). The kill-move
   roots sit before the attack idles, and their other conditions test the angle, the target's
   height, the `KillMove` global, and the last-enemy rule for the player.
5. When the chosen idle is paired, the pair starts and the swing does not. Otherwise the swing
   plays as usual.
6. The victim dies when its half sends `2_KillActor`.

An NPC reaches the idle tree by another way. Its normal melee swing carries its own animation
event and no target, so the swing skips the idle tree. Instead, a combat behaviour checks
whether the next hit would kill the combat target. If so, the NPC closes in and performs
`ActionRightPowerAttack` with the combat target as the action's target. The target can be the
player. No chance roll, cooldown, camera rule, or first-person rule was found that stops an NPC
kill move on the player; the target must be able to die and the hit must kill.

While either actor plays a kill
move, it leaves the fight, and any other hit on it deals ten times its damage. A player kill
move always shows the [kill cam](kill-cam.md).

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

Read from the game program, for the victim's side:

- At the start, the victim's death waits. A safety timer of 15 seconds (`fBetaDeferredKillTimer`,
  INI section `General`) runs beside the 10 second kill move timer (`fKillMoveMaxDuration`).
- The weapon kill moves keep their victim states, such as `NPC_KillMoveShieldBashSlash`, only in
  `1hm_behavior.hkx`, next to the lead's `Player_KillMove_...` states. That file runs while the
  weapon is out. So the victim takes the event only with its weapon drawn; with it sheathed, the
  graph is in `mt_behavior.hkx`, which has no such state.
- The camera switch happens only when the killer is known, the kill camera is not playing, and the
  camera is in one of the basic modes, such as first person.
- At the end of the pair, the flag clears. When the kill was set off during the move, the victim
  dies now.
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
    Note over P: player dies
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

Every track is relative to `PairedRoot`, so two actors on the same root line up. The mark is the
lead's feet and heading. Once the partner's graph runs its `BSSynchronizedClipGenerator`, it goes
to the mark in one of two ways:

- With `m_bReorientSupportChar` set, its position and scale move linearly from where it stood to
  the mark over the generator's `m_fGetToMarkTime`, with no easing. Its progress grows by the frame
  time divided by that time, up to 1. It turns from its own heading to the lead's along the
  shorter way, normalised. It is in place when its translation, scale, and all four rotation
  components each lie within `m_fMarkErrorThreshold` of the mark.
- Without it, the partner's wanted position is the mark at once, with no move over time, and it
  keeps its own heading. It is in place only when `m_fGetToMarkTime` has run out and its root lies
  within `m_fMarkErrorThreshold` of the mark on each axis, x, y, and z.

The threshold's default is 0.1. A get-to-mark time of 0 makes the time test pass at once. The lead
is the first actor whose generator has `m_bLeadCharacter` set, or else the first actor. When the
actor that started the pair has no lead flag and the partner's generator has it, the partner leads:
the mark is the partner's transform, and the starter moves to it. When the player is in the pair,
the player's heading is set to the mark's heading.

Until every actor is in place, no generator updates its clip. The clip's time stays where it was
when the generator started, so each actor shows the clip's first pose, and the clip's events at
time 0 fire on the first update after the wait. A waiting generator is still running, so the wait
does not end the pair. Example: a kill move whose victim needs 0.3 s to reach the mark holds both
actors in their first pose for 0.3 s, then both clips play.

The wait has a limit. 3 s after the last actor joins the pair, every actor counts as in place,
wherever it stands. The INI default sets the 3 s. Example: a partner with a get-to-mark time of
10 s starts its clip after 3 s, short of the mark.

- [WARNING] OpenSky moves the partner to the mark by placement, not by a velocity on its
  controller. A partner whose graph shows no synchronized clip after one update stands on the mark
  at once, and counts as in place.

The game waits until every actor has joined the pair. Then it picks the lead. Each other actor's
target is the lead's whole world transform, height included, combined with the clip's start
offsets. No ground probe takes part, so the partner's height follows the lead's. When the player
is in the pair, the player's heading is set to match.

## Synced movement

An actor that joins a pair is marked as synced, and so is its character controller. The
controller is not frozen and not keyframed. Each frame, while the actor's graph bool `bIsSynced`
is true, the game takes the frame's motion from the synced clip, the height and the turn
included. It hands that motion to the controller as a velocity. When the pair ends, the marks
clear and the controller's stored velocity is set to zero.

The game asks for the actions `Jump`, `Fall`, and `Land`, and the idle data turns them into
graph events. It refuses every such action while `bIsSynced` is true and the actor is in a pair.
So a victim that drops a little on the mark does not fall, and its graph stays in the paired
state. `bAnimationDriven` plays no part in this.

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
changes no graph state. OpenSky sends it, like every annotation, to the scripts and effect
graphs that listen on the actor. [WARNING] What else the game does with it is not known.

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

A [kill cam](kill-cam.md) can run while the player is in a kill move. If a generator stops
before 20% of its clip has played, and the kill cam runs with the player in the pair, the game
cancels the kill cam. The 20% compares the generator's time with the length of the clip bound to
it. To cancel, the game drops the queued kill cam shots, starts the kill cam exit timer, sets the
game speed back to 1, and clears the player's attack state. It does not set the camera view
itself. Example: a hit on the killer 0.4 s into a 3 s kill move ends
the pair early, and the kill cam leaves at once.

- OpenSky learns whether a graph handled `PairEnd` after the graph's next update, so it sends
  `PairedStop` one update later than the game. The player's graph always counts as handling it.
- [WARNING] A pair whose synchronized clips never stop ends after
  `PairedAnimationCore.maximumSeconds` (30 s). The game has no time limit.
- OpenSky counts the 3 s mark limit from the start of the pair, because both actors join it in
  the same frame. [WARNING] Whether the game's 3 s clock stops while a menu is open is not known.
  OpenSky's clock is game time, which stops.

While a pair plays, `GetPairedAnimation` is 1 for both actors
([condition functions](condition-functions.md)). `IsInKillMove` is true when the
pair's event starts with `pa_KillMove`. [WARNING] OpenSky's reading of the event names.

## Clips that store a NaN

About 25 vanilla kill-move clips store a NaN on one translation track. OpenSky reads that part
as its identity, so the clips play ([animation](../formats/hka-animation.md#vector-track)).

## Checking it

- `openskycli hkx <graph> --transitions <text>` lists each transition event with that text
  and the states it enters.
- `openskycli hkx <graph> --raise <event>` prints `paired clip <prefix>|<clip>` for each
  paired clip the event reaches.
- `openskycli animation <clip> --annotations` prints the track groups and each annotation
  with its track.
- `openskycli game debug paired <ref> <target> <idle>` plays a paired idle in the running
  game, and `state paired` shows each pair: its idle and event, and each actor's paired
  clips.

## Where OpenSky differs

- An NPC's killing swing on the player may play a kill move, as in the game. The camera leaves
  first person for third person. [WARNING] The player dies at its half's `KillActor`, not at the
  end of the pair: OpenSky has no waiting death and no 15 second safety timer.
- The partner moves to the mark by placement, not by a velocity on its controller. The player's
  graph hears no `JumpFall` or `JumpLand` while it reports `bIsSynced`, and none on the step that
  starts the idle, because that step may move the player before `bIsSynced` is set.
- An NPC that seeks a kill move keeps trying it through its windup, while its weapon reach is
  short of the target. Its weapon stays out while the pair plays, because a sheathe would take
  its graph out of the paired state.
- The dual-wield and left-hand kill moves, such as the DLC2 heart rip, are not tried. A
  swing tests only the right-hand action trees.
