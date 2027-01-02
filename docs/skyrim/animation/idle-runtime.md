---
type: Game Behaviour
title: Idle runtime
description: How the game picks an idle from a marker's IDLE tree, plays its clip, fires its events, and
  shows its prop.
tags: [engine, animation, ai]
---

# Idle runtime

An idle is a short animation an actor plays while it waits: leaning on a wall, praying,
sweeping. Each idle is an `IDLE` record. An idle marker (`IDLM`) is a placed object that
lists the idles an actor may play there. The record layouts are in
[Idle records](../formats/idle.md).

The game plays an idle only by sending the idle's event to the actor's behaviour graph. There is
no other path, so an actor without a graph plays no idle.

## Marker claim

The game turns an actor on the spot to the marker's facing, the Z rotation of the marker reference.
Its first idle there starts when it faces within 1 degree; furniture uses 10 degrees and a heading
marker 5. The turn plays a [Path End
idle](../ai/path-animations.md#turns-on-the-spot) when one fits.

The walk there has a radius of 50 units, but it must end on the marker's exact place. So an actor
that walks from 300 units away ends on the marker. An actor that already stands within the 50 units
has arrived: it turns where it stands and is not moved. Example: an actor that stands 20 units from
a wall marker plays the idle 20 units from the wall. At lower AI process levels the radius is 25.

## Selection

The marker's `IDLA` list is the list of candidates.

- Flag 0x01 (run in sequence) tries the entries in order, starting after the last one that
  played, and plays the first that passes. Without it, every entry is tested and one of
  the passing entries is picked at random.
- Flag 0x04 (do once) skips an idle this actor already played at this marker.
- A candidate plays only when its conditions pass for the actor. A candidate with children
  in the `IDLE` tree hands over to its first passing child, in sibling order. It plays
  itself only when no child passes.
- A candidate without an animation event (`ENAM`) never plays itself.
- A candidate in a [tree](#trees) of another graph is skipped before its conditions are tested.

A flying dragon's landing and take-off path builders read the tree another way. They collect every
passing idle with an event, depth first, and predict each one's clips with the graph's blend weights
instead of the first clip generator ([dragon landing](../world/dragon-landing.md#candidates)).

The next pick happens after the longer of the clip time and the marker timer (`IDLT`),
and at least one second later, plus `fAIIdleWaitTime` (0.1 seconds).

## Trees

A pick under an action, such as `ActionActivate`, walks one tree. The game finds it by the action
and by the actor's own path.

- **The actor's path** is the folder of its race's behaviour graph project, for the sex of the NPC
  record, joined with the root behaviour file that the project names. For a wolf it is
  `Actors\Canine\Behaviors Wolf\WolfBehavior.hkx`. Men and women both have
  `Actors\Character\Behaviors\0_Master.hkx`.
- **The tree's path** is the `DNAM` of its top idle, as written. The two must be the same text,
  without regard to case. The same folder is not enough: wolves and dogs share
  `Actors\Canine\`, but a dog never plays a wolf's idle. The file of a sub-behaviour does not match.
- A tree whose top idle has no `DNAM` is never found. The `DNAM` of an idle below the top is never
  read. Below the top, only the conditions decide.
- Two top idles with the same `DNAM` and the same action: the last loaded one replaces the first.
  [`PlayIdle`](#papyrus-playidle) and the lists of markers and packages then refuse the first one
  and every idle below it. In the game data this happens once: the `DraugrSummonedStartRoot` of
  `Dragonborn.esm` replaces the one of `Dawnguard.esm`.
- A top idle without an action counts only with the `DATA` flag 0x01, and only for `PlayIdle` and
  the lists of markers and packages. All such idles with one `DNAM` are kept side by side, and none
  replaces another. `0_Master.hkx` has 341 of them, such as `IdleCartPrisonerCIdle`.
- `PlayIdle` and the lists go up from the idle to its top idle. That top idle itself must be one of
  those kept for the actor's path. The same path text is not enough.
- An actor without a tree for the action finds nothing. Bears, trolls, and giants have none under
  `ActionActivate`.

The wolf set holds `WolfRace`, `FoxRace`, and `C06WolfSpiritRace`. The dog set holds the dogs, the
huskies, the Bone Wolf, and the Nix-Hound. A male death hound uses the wolf project and a female one
the dog project.

## Package idles

A package can list idles of its own (`IDLF`, `IDLT`, `IDLA`, [packages](../formats/packages.md)).
An actor that has no marker and stands still in that package plays from the list, with the same
rules as a marker list: flag 0x01 plays in sequence, 0x04 plays each idle once, and the next pick
waits for the timer. A scene's package action plays its idles this way. When the actor walks off
or its package changes, the list stops; a playing idle finishes first.

## Playback

An `IDLE` names an animation event (`ENAM`), and the top idle of its [tree](#trees) names the
behavior file that knows the event. An NPC that runs its own graph ([actor graphs](actor-graphs.md))
gets the event, and the graph plays the idle.

The loop count comes from the idle's `DATA`: a random count between the loop minimum and
maximum. A zero maximum plays the clip once, unless the clip loops.

### Papyrus `PlayIdle`

`PlayIdle` returns false at once when the actor has no AI process (with the warning "has no AI
process"), is not in high processing, has sit state 1, 2, 4, 5, 6, or 8, is dead or in a blocking
knock state, when the idle's [tree](#trees) is not one of the actor's path, or when the idle's own
conditions fail. The action of the tree does not matter here. It also returns false when the actor
has no behaviour graph, such as before its 3D is built, and nothing is kept for later. Otherwise the
game looks up the [clip set](clip-loading.md#how-a-set-is-found) of the event; the present state of
the graph does not matter. With a set, the idle waits and `PlayIdle` returns true, also when the
clips are in memory. A project with only one set always gives one. With no set, the event goes to
the graph at once, and `PlayIdle` returns the graph's answer. A refused idle has no other effect,
except that a true `bForceIdleStop` graph variable stops the current idle first.

Each actor has one waiting idle, and a newer one replaces it. A step once per frame, before the
graph update, sends the waiting idles whose clips are ready, so a script's idle reaches the graph
in the next frame at the earliest. At that time the game checks again that the graph is there and
that the actor is not dead, knocked down, or in a paired animation. It does not check the sit
state or the idle's conditions again. When the graph refuses the event, the idle is lost, and the
script is not told. The waiting idle is also removed when the actor leaves the High level, when
its idle is stopped at once, and on a `Disable`. There is no time limit, and a clip file that does
not exist does not hold the idle back. An [instant furniture
entry](../world/furniture-instant-entry.md) waits in a place of its own.

A clip generator's `m_mode` says how its clip plays: 0 once, 1 in a loop, 3 back and forth
(`hkbClipGenerator` playback modes). A state whose clip loops does not end on its own in the game;
it holds until an event leaves it. So an idle whose clip loops and whose `DATA` gives no loop count
holds until another idle replaces it. The cart seat idles work this way: every seat and sway state
of the `Cart` machine in `0_master.hkx` loops, and every exit state plays once (read on the
install). A held idle sends its clip's annotations on every loop. When another idle replaces it, its
state's exit events fire. At a marker, the next pick comes after the marker timer, or one second.

A clip's annotations become animation events. Each annotation is a time and a name, such as
`CartExit`, and it fires once per loop at that time. An annotation past the end of the last loop
does not fire. A script that called `RegisterForAnimationEvent` on the actor gets
`OnAnimationEvent` with the name.

A clip generator's triggers (`hkbClipTriggerArray`) become animation events too, at their time in
the clip. A time marked "relative to end of clip" counts back from the end. A trigger that copies
an annotation (`m_isAnnotation`) is skipped, because the annotation already fires. Example from the
install: `AOExecutioneeChop.hkx` is 20 s long and raises `Decapitate` 8.161 s and `KillActor`
3.394 s before its end.

`KillActor` kills the actor that plays the clip. When that actor plays a paired idle, the other
actor of the pair is the killer; otherwise there is none. A killer who is a player teammate counts
as the player. The kill is an ordinary one, with damage 0 and the death event on. It does nothing
to a dead actor, and the protected and essential rules apply. The death clip plays, and the actor
becomes [dead](../scripting/papyrus-actor-natives.md#dying-and-dead) after the longer of the game
setting `fDyingTimer` (2.0 s, built in and not in `Skyrim.esm`) and that clip. This time decides
`OnDeath`, not the start of the ragdoll ([death](../physics/ragdoll.md#death-and-the-hand-off)). The
crime check runs. The kill goes through a queue and lands in the same frame or the next.

`Decapitate` does not kill. It equips the race's decapitation armour for the actor's sex, marks the
actor as decapitated, and cuts the head ([decapitation](../physics/ragdoll.md#decapitation)). It
does nothing at all, with no armour, no mark, and no cut, in these cases:

- the head is already cut;
- the race's `DNAM` names no armour for the actor's sex. There is no fallback to the other
  sex, so a female `DremoraRace` actor is never cut;
- no armature of that armour fits the race. An armature fits when its race or one of its
  additional races is the race's armour race (`RNAM`), or the race itself when it has no
  `RNAM`. `SnowElfRace` and `ManakinRace` name `DecapitatedHead`, but no armature fits them;
- the fitting armature has no model for the actor's sex. A female armature with no female
  model uses the male one.

The event does not test whether the actor is dead, does not read the race's body part data,
and does not read a perk. `bDisableAllGore:General` blocks only the visible cut: the armour
and the mark still happen.

After an idle stops, the actor holds its idle state for 1 s before another idle starts.

The state the idle's event leads to can also send events: its enter notify events fire when the
idle starts, and its exit notify events when it ends. The cart exit states send `ExitCartEnd`
this way; no clip annotation carries it.

## Furniture

When a package seats an actor on a furniture marker, the actor picks an entry idle from the tree
under the `ActionActivate` action (`AACT`). The tree's conditions read the seat through these
functions ([Condition functions](../scripting/condition-functions.md#furniture)):

- `GetSitting` is 2 (getting ready to sit) while the idle is picked, and 3 once it plays. It never
  answers 1: the raw states 1 and 2 both read 2, and every bed state reads 0. When the actor gets up
  it reads 4, the same tree picks the exit idle, such as `ExitChair`, and the actor reads 4 until
  that clip ends, then 0. [Without a usable exit](../world/furniture.md#without-a-usable-exit) it
  reads 0 at once, or 4 for up to 15 seconds after a hit.
- `IsFurnitureAnimType` is the recorded furniture's animation type from its `MNAM` flags: 1 sit,
  2 lie down, 4 lean. It reads the furniture before the actor sits, too.
- `IsFurnitureEntryType` is the one entry the actor uses. It is the allowed side of the marker
  that faces the actor most; "up" counts only when no side is allowed.
- The furniture reference is the Target. The executioner tree runs
  `HasKeyword FurnitureExecutioner` on the Target, and only the block has that keyword.
- The action also holds the trees of other graphs, such as the lever's `PlayerLeverActivate`. Only
  the tree of the actor's own path is walked ([trees](#trees)).

Example: on the chopping block, the prisoner's chain is `ActivateRootChar` > `Chair` >
`ExecutioneeRoot` > `IdleExecutioneeIdle`. Its event enters the executionee machine, which plays
`AOExecutioneeEnter.hkx` and then holds `AOExecutioneeIdle.hkx`. When the package lets the actor
stand up, the tree's exit branch plays.

## Dependents

`AddDependentAnimatedObjectReference` makes one actor a dependent of another. A dependent takes
every idle its owner is told to play, from the state its own graph is in. The chopping block script
adds the executioner and the guard to the prisoner, then plays the chop idle on the prisoner alone,
and the three machines each have a transition on that event. Bethesda documents no rule.

## Prop

A prop is a held object, such as a broom or a tankard. It is an `ANIO` record.

- The behavior graph sends an `AnimObjDraw` event with a string payload while the idle
  plays. The payload is the editor ID of the `ANIO`. The payloads are in the
  `HKBStringEventPayload` objects below the target state, and in the events the state
  sends as it is entered. The headsman's `Executioner_State` in `MT_Behavior.hkx` is the
  second kind: it sends `AnimObjLoad`, then
  `AnimObjDraw`, both with `AnimObjectExecutionerAxe`, on enter.
- The `ANIO` mesh holds a `NiStringExtraData` named `Prn`. Its value is the bone the prop
  rides on, such as `AnimObjectR` or `NPC R Hand [RHnd]`
  ([NIF](../formats/nif.md#nistringextradata)). A value without the bone's tag, such as
  `NPC R Hand`, takes the skeleton bone whose name starts with it.
- A clip can name an `ANIO` in its own annotations instead, as `AnimObjDraw.<editor ID>`. The
  object shows when the annotation passes.
- The object outlives the idle: it leaves at its unload event
  ([animation objects](animation-events.md#animation-objects)).

On the install, 48 idles of `0_Master.hkx` show a prop. The lute state in `mt_behavior.hkx`
sends `AnimObjLoad` and `AnimObjDraw` with the payload `AnimObjectLute`. That is the `ANIO`
`AnimObjectLute` (`00093643`), whose mesh is `AnimObjects\AnimObjectLute.nif`; it unloads on
`AnimObjectUnequip`. A payload that names no `ANIO` editor ID does nothing.

## What a save keeps

The game saves the animation part of each loaded reference that has a graph marked as changed. An
actor is saved only at the High [level](../ai/ai-process-levels.md), and no graph of an actor
survives an unload. The part holds, for each behaviour graph, the project name and the graph's
state. The state holds:

- the current state of each state machine, with any transition under way (an INI switch, on by
  default, saves every machine);
- the local time of each clip, written only in a real save game;
- the time of each mesh-sequence player;
- the flags of the event-driven modifiers;
- the limb IK and look-at values;
- the graph variables.

So a loaded graph can go on in the middle of a clip. A reference whose model is not loaded keeps the
animation part it had in the save. An actor near the player also saves the idle it plays and the
idle's target.

A load puts the state back in this order:

1. The number of graphs must be the same and the project names must match. If not, the part is
   skipped. A graph with no saved part starts from the beginning.
2. Each variable gets the start value of the file. Then the saved values are set by name. An unknown
   name is ignored, and a missing one keeps its start value.
3. State machines, clips, sequence players, and modifiers are found by name too.
4. The actor's process data follows.
5. The saved idle is played on its target as a new idle ([actor process
   data](../formats/ess-actor-process.md#high-block)). Its conditions are tested again, and it waits
   for its clips. So its event comes after the state of the graph.

An action that waited for clips is saved with its event, and runs when the clips are loaded. For a
paired idle, the partner must be loaded and alive and have the clip. If not, the whole idle is
refused: no event is sent, and the actor stays in the restored state.

The save keeps the furniture an actor uses, with its marker index, and the sit or bed state. On
load, an actor that sits or lies in bed but has no marker index stands up. The animation part
ends with the body-slot data, first in third person, then in first person, or a 0 when the two
are the same ([ESS change forms](../formats/ess-change-forms.md#references)).
