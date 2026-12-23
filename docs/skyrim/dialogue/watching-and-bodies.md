---
type: Game Behaviour
title: Watching fights and finding bodies
description: When an NPC stops to watch a fight or walks to a dead body it finds, what it does there, and which package lists of the actor replace that.
tags: [game, dialogue, ai, packages, detection]
---

# Watching fights and finding bodies

An NPC that is not fighting reacts to a fight and to a body near it. Both reactions run a package
that the game makes, or an [override package](#override-packages) of the actor. The timers and
settings are on the [random conversations](random-conversations.md) page.

## The detection pass

Each actor at the High level tests all other High actors every 1 to 2 s, a random time each round, and
the player last. In a very busy place it is 2.5 to 5 s. A result for one pair is used again for 1 to
2 s.

- The reactions run when the detection level is 0 or more.
- There is no separate line-of-sight test. Sight counts only as a part of the level.
- The reactions are tried in this order: arrest, fight, join an ally, approach, watch, flee, and last
  a body.

When both reactions meet, the body package lies on top. After it, the actor watches again. A fight
that starts to be watched during the walk to a body ends that walk at once.

## Watching a fight

Watching a fight is a reaction to [detection](#the-detection-pass). An actor starts to watch when it
detects a fighter and:

- the fighter is not the player, is alive, is in combat, and is not fighting the watcher;
- the watcher is not in combat, has no combat target, is not fleeing, and is not already
  watching;
- the watcher stands, sits, or sleeps, and runs a package with flag 0x04.

The watcher gets a [spectator override package](#override-packages) when it has one, otherwise a
Spectator package, unless it already runs a Guard-type package.

A watcher in a scene gets the Spectator package too, and the scene is told. The scene's "observing
combat" flags decide whether it pauses or ends ([scenes](scenes.md#actor-behaviour-flags)). The
player sees the actor leave its part, stand up, and look at the fight. Afterwards a normal scene
goes on, but a conversation scene that was paused does not. When the watcher gets its own spectator
override package, the scene is not told.

The Spectator package copies the interrupt flags of the package before it. A watcher is still not
free for a [random conversation](random-conversations.md), because the game made its package.

The Spectator package and the package of a body finder are built by the game. They are not forms in
the data.

### What a watcher does

The Spectator package has one step and never walks toward the fight. When it starts, the
watcher stands up from furniture if needed and ends any dialogue it is in.

The watcher keeps a list of threats: each attacker and its target. An entry is refreshed every
2 s while the watcher detects the attacker, and an entry not refreshed for
`fAISpectatorRememberThreatTimer` seconds (5 s in `Skyrim.esm`) is dropped.

The fight area is a box around every known attacker and target position. Each position is
widened by a threat distance: 512 units for melee and explosions, 256 for ranged attacks and
mines. The fight radius is the distance from the box's centre to the farthest participant, plus
that participant's threat distance.

```mermaid
flowchart TD
    A[Each AI update] --> B{"Threat list empty,<br/>or 2000 units or more<br/>from the fight centre?"}
    B -- yes --> C[Watching ends]
    B -- no --> D[Head-track the first threat's attacker]
    D --> E{"Comment timer at 0<br/>and not talking?"}
    E -- yes --> F["Roll the comment chance;<br/>on success say ObserveCombat,<br/>timer to 20 s"]
    E -- no --> G
    F --> G{"1.5 s since the last step<br/>and not moving?"}
    G -- yes --> H{"Inside the fight radius?"}
    H -- yes --> I["Sheathe the weapon, back off to<br/>the radius plus 128 units,<br/>end facing the centre"]
    H -- no --> J[Stay where it is]
```

The comment chance is `fAISocialchanceForConversation`, 10 percent in `Skyrim.esm`, indoors too.
The comment timer starts at 0, so the first comment can come as soon as watching starts. It
counts down only on updates that have a valid attacker. Watchers near the player update every
frame, so once the timer is over, a comment comes within a few frames.

### When watching ends

The watcher ends its dialogue, drops the Spectator package, and picks a new package in the normal
way: from its scene, then an alias, then its own list. There is no wait before it can watch again.
At the next detection of a fighter that passes the conditions, it watches again at once.

### Override packages

An actor base can name two lists of packages: one for watching a fight, and one for finding a body.
The first package in the list whose conditions pass is used. When none passes, the actor gets the
game's own package.

An override package can point at two references that the game fills in once, at the start. The
target has kind 5 and the location has kind 10, "reference of the interrupt". Index 0 is the
fighter, and index 1 is the body.

The override becomes the actor's normal current package:

- **Without "Must Complete"**, the next package evaluation replaces it, because the normal pick does
  not contain it. That comes after 15 s at the latest, at a new game hour, or when something asks
  for it.
- **With "Must Complete"**, it stays until its steps are done. The evaluation after that replaces
  it.

The [threat list and the 2000 units](#what-a-watcher-does) belong to the Spectator package, so they
do not stop an override.

In vanilla only `dunFellglow_LvlVampirePrisoner` and `dunFellglow_LvlVampirePrisoner02` have a
spectator override. It is `dunFellglow_PrisonersIgnoreCombat`, without "Must Complete". No actor
has an override for a body.

## Finding a body (`DEAD`)

Finding a body is also a reaction to [detection](#the-detection-pass). It needs:

- a dead body within 400 units, whose reference was not placed with the "Starts Dead" flag;
- a finder whose package has flag 0x08, that is not fighting, and that has no combat target and no
  alarm package;
- a finder that has not reacted to this body before;
- a finder that was in no fight group at the moment of the death. An actor that was in one never
  reacts to that body.

An actor in a scene can react too. Its scene is not told and goes on by its own rules. After the
reaction the scene's package runs again.

Then:

1. `DEAD` fires with `R1` the finder, `R2` the body, and the finder's location.
2. The finder ends any dialogue it is in.
3. The finder gets its dead-body [override package](#override-packages) when it has one, otherwise a
   ReactToDead package aimed at the body, with "Must Complete" on and its place near the body
   within 100 units.
4. The body's timer starts at 20 s. An override package does not start it. It is not proven that this
   timer holds other finders back: no test of it was found.

ReactToDead has three steps:

1. The finder goes to within 100 units of the body, at the preferred speed of its last package. When
   that package has none it walks, and it runs only when it always runs.
2. Within 400 units of the body, the finder says a `NoticeCorpse` line once, and waits while it
   speaks. The body's killer says nothing. Farther than 400 units, the finder skips the line. The
   step ends at once while the player waits or sleeps.
3. The finder stops any idle with the `ActionIdleStop` action, the package ends, and the finder
   picks a new package.

The finder does not stay at the body: there is no stay timer and no idle there.

### A body that cannot be reached

A loaded finder never gives up by itself. At each AI update, when it stands outside the 100 units
and has no path, it asks for a new one:

- With no path at all it stands where it is, and asks again.
- With a path that covers only a part of the way, it walks to the nearest point it can reach, stands
  there, and asks again.

There is no time limit, no limit on tries, and no jump to the body. The finder says no line, because
the line comes after the walk. Its package ends only when:

- it comes within 100 units, and then the package goes on as usual;
- the body is deleted;
- combat, a dialogue, an alarm, or another event removes the packages that the game made;
- the finder dies or unloads.

The pick after 15 s and the pick at a new hour do not replace it. A script's `EvaluatePackage` does.
Another actor may react to the same body. Below the High level, the walk follows the rules of [that
level](../ai/ai-process-levels.md).
