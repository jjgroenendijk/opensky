---
type: Subsystem
title: Animation events
description: The clip annotations that ask the engine, not the behaviour graph, to act - sounds,
  camera shake, head tracking, and animation objects - which ones the graph handles itself, and
  which ones OpenSky leaves alone.
tags: [engine, animation, audio, camera, behavior-graph]
---

# Animation events

An animation clip carries annotations: a time and a text, such as `0.4 SoundPlay.NPCHumanClap`
([animation](../formats/hka-animation.md)). When playback passes the time, the text is raised as an
event. The behaviour graph reacts to many of them itself. Combat, archery, ragdolls, and footsteps
react to their own ([footstep sounds](footstep-sounds.md),
[combat graph names](combat-graph-names.md)). The events on this page ask for a sound, a
camera shake, or a head tracking change.

The text is `<event>` or `<event>.<payload>`. The event part is compared without case, because the
clips use `SoundPlay` and `soundPlay` both.

The Creation Kit wiki lists the events the game raises for a humanoid, in the order they fire for a
bow shot, a sword swing, a spell, and a sneak
(<https://ck.uesp.net/wiki/Animation_Events>). It confirms `SoundPlay`, `SoundStop`,
`HeadTrackingOff` and `HeadTrackingOn` around an attack, and `MRh_SpellFire_Event` as the release of
a fire-and-forget spell. The payload shapes below come from the install's clips.

## Sources

Five runtimes raise annotations, and all five send them to `AnimationEventCoordinator`:

- the player's third-person graph, through its event queue. The first-person graph runs the same
  clips, so it is not read, or every sound would play twice;
- the NPC idles. A player idle runs on the player's graph, so the idle runtime's copy of its
  events is not sent;
- the object graphs, such as the sawmill and traps;
- each NPC's and creature's own graph ([actor graphs](actor-graphs.md)). Its idle events
  are not sent again by the idle runtime;
- the graphs of the effects on an actor ([effect graphs](effect-graphs.md)). Their
  events count as the actor's.

The coordinator first passes every event on to the graphs of the effects on its source, so a
hand effect hears its caster's release event.

A graph declares only some of these names as events. The vanilla player graph declares about a
hundred `SoundPlay` names, such as the weapon draw sounds its states raise. When a clip loads, each
annotation's text is matched against the declared event names, without case. The names come from
one table per behaviour project, shared by every character that uses the project. The table also
holds the names that only a nested behaviour file of the project declares:

1. The whole text is tried, such as `SoundPlay.NPCHumanClap`.
2. Otherwise the part before the first dot is tried, such as `SoundPlay`, and the rest of the text
   becomes the event's payload.
3. Otherwise the annotation is dropped, with no message.

When the clip starts, the event is mapped through the clip's own graph's event table. A graph that
does not know it drops it, with a warning in the game's log. The warning names the behaviour
project by its root file, or prints "unknown" when it has none. So a name that only another file
of the project declares is dropped too: a listener hears only events the clip's own graph
declares, and an annotation that graph does not declare does nothing
([behavior clips](behavior-clips.md)). Example: a graph that declares `SoundPlay` but
not `SoundPlay.NPCHumanClap` raises `SoundPlay` with the payload `NPCHumanClap`; a graph that
declares neither plays no sound.

OpenSky matches against the clip's own graph only, with the same two tries. A text matched by its
part before the dot raises that event with the payload, and its whole text also reaches the
listeners. It writes no warning for a dropped name.

The action happens at the source's feet: the player's capsule, an NPC's moved or placed position,
or an object's placed position. A source that is not loaded does nothing.

## Events

| Event | Payload | Action |
| --- | --- | --- |
| `SoundPlay` | Sound name (`SNDR` or `SOUN` editor ID) | Plays the sound at the source |
| `SoundPlayAt` | Sound name (`SNDR` or `SOUN` editor ID), then a node name | Plays the sound at that bone of the source: an actor's skeleton bone, or a bone of an object graph, such as a trap's blade |
| `SoundStop` | Sound name (`SNDR` or `SOUN` editor ID), maybe a node name | Ends that source's loop of the sound |
| `SoundRelease` | Sound name (`SNDR` or `SOUN` editor ID), maybe a node name | Lets that loop finish its current pass, then end |
| `SoundAnimationEnd` | any | Ends every loop the source started through these events |
| `enum_idle`, `enum_aware`, `enum_attack`, `enum_hit`, `enum_death`, `enum_weapon`, `enum_movement`, `enum_awake` | none | Plays the actor's sound type of that name ([creature sounds](actor-sounds.md#sound-types)) |
| `CameraShake` | Strength, such as `0.3` | Shakes the camera; a far source shakes it less |
| `HeadTrackingOn`, `HeadTrackingOff` | none | Lets the head turn, or holds it forward |
| `FlightLandingEffect`, `FlightForcefulLandStart`, `FlightCrashLand*` | none | Dust and touchdown of a landing dragon ([dragon flight](dragon-flight.md#clip-events)) |

The editor ID of a `SoundPlay` event may also name a `SOUN` sound marker, which plays its
descriptor. An actor's sound plays only when the actor is within the sound's audible distance
of the listener on each axis.

The game tries each event in a fixed order and stops at the first that takes it: the sound
events above, then a footstep tag, then the sound type events.

A `SoundPlay` key means the same in a NIF text key ([NIF sequences](../formats/nif-sequences.md)).
A door mesh's sequences write a sound as `Sound: <editor ID>` instead, which plays the same way
([sequence doors](object-animation.md#sequence-doors)).
A `SoundPlay` sound is attached to the source's root, so it follows the source as it moves. A
`SoundPlayAt` payload is split at its dot: the first part is the descriptor, the second a node
in the source's 3D. The sound attaches to that node and follows it, for example the end of a
bridge as it lowers. With no node part the root is used.

The game tracks these sounds per source and per exact event text. The same event on the same
source replaces the sound it tracked before, and `SoundStop` and `SoundRelease` act on the
tracked sound. A descriptor whose `LNAM` loops keeps playing until the same source stops it. A
one-shot is not tracked. A `SoundStop` for a sound that is not looping does nothing.

## Animation objects

An animation object is an `ANIO` record: a model an animation holds for a while, such as the
skeleton key the player shows in the Thieves Guild
(<https://ck.uesp.net/wiki/AnimObject>). A clip names one in its annotations:

| Event | Payload | Action |
| --- | --- | --- |
| `AnimObjLoad` | `ANIO` editor ID | Nothing. OpenSky loads the model at the draw |
| `AnimObjDraw` | `ANIO` editor ID | Shows the object on the actor that plays the clip |
| The object's `BNAM` event | none | Takes the object off again, such as `AnimObjectUnequip` |

The idle runtime runs these, because it holds the clip and the actor's skeleton. When an idle plan
loads, it reads the annotations of its clips and resolves each named `ANIO` to a model and a bone,
the same way as the prop the graph names ([idle runtime](idle-runtime.md#prop)).

An actor shows one prop, so a drawn object replaces the graph's prop. The player has no playback
of its own, so a player idle shows no object.

The execution clips at the chopping block name `DecapitationHeadGore` and `DecapitationNeckGore`.
No record in the vanilla load order has those editor IDs, so nothing is drawn.

## Events the graph handles

A behaviour graph raises an annotation that it declares as one of its own events
([behavior clips](behavior-clips.md)). A transition, an event-driven modifier, or another
node can wait for it, and the graph acts without the engine. Examples on the install:

- `weaponDraw` and `weaponSheathe` in the equip clips switch modifiers in `0_master.hkx`.
- `AttackWinStart` and `AttackWinStartLeft` take transitions in `1hm_behavior.hkx`.
- `FlapThrustBegin` and `FlapThrustEnd` switch a modifier in the dragon graph.

`make rank-gaps` counts such an event as done when a graph of the clip's own folder waits for it
([gap report](../tools/gaps.md)). A graph of another folder does not count. A door graph waits for
`Open`, and so does the Helgen tower wall, which hears it from the dragon on it
([furniture graphs](furniture.md#the-furniture-graph)).

## Release events

The player's cast and shout release wait for their annotation, so the spell leaves on the frame
the clip throws it:

- `MLh_SpellFire_Event` and `MRh_SpellFire_Event` release a fire-and-forget spell from the left or
  right hand, and `Spellfire` on the staff release clips releases a staff
  ([spellcasting](spellcasting.md#casting-cues)).
- `Voice_SpellFire_Event` on the exhale clip fires the shout ([shouts](shouts.md)), and
  the dragon's breath ([dragon flight](dragon-flight.md)).

The magic and shout effect graphs, such as `dragonmouthfire.hkx`, hear the same events
([effect graphs](effect-graphs.md)).

## Function events

`Func.<name>` sends `<name>` to the source's scripts as an animation event, the same way
`OnAnimationEvent` receives a graph event (<https://ck.uesp.net/wiki/OnAnimationEvent_-_Form>).
The install shows it:

- The dragon graphs declare the bare `DragonBiteEffect`, and the giant and lurker graphs declare
  `GiantStompEffect`. Their clips carry `Func.DragonBiteEffect` and `Func.GiantStompEffect`.
- Scripts call `RegisterForAnimationEvent` with `dragonbiteeffect` and `giantstompeffect`.

So the prefix only routes the event to the scripts. A script registered for the name runs its
`OnAnimationEvent`; with no registration, nothing happens.

`RegisterForAnimationEvent` fails and returns false when the target is None (a script error)
or has no 3D or no graph. An empty event name still registers and returns true, but events
match registrations by exact name and every graph event has one, so it never fires. It is not
"any event". When the graph goes away, such as when the 3D unloads, every registration on the
reference is cleared. The Helgen tower wall's `dragonTowerWallScript` registers for its unset
`myEvent` property, so it never sets its stage.

`make rank-gaps` also counts an event as done when a script registers for it, because the
script VM delivers it ([gap report](../tools/gaps.md)).

## Footsteps no record answers

Some creature clips carry footstep names that no `FSTP` tag matches: `FrontFoot` and `BackFoot`
on the riekling boar, the misspelled `FootFornt`, `FottFront`, `FrootBack` and `FoorRight`, and
`FootBack` and `FootRight` with a line break after the name. The footstep lookup compares whole
tags, so these play nothing. OpenSky does not correct them, because no source says the game does.

## Head tracking

`HeadTrackingOff` is in one creature attack clip. It holds the head forward, so the attack points
where the body faces, until `HeadTrackingOn`.

## Where OpenSky differs

- A source without the named bone plays a `SoundPlayAt` sound where it stands.
- `CameraShake` lasts `CameraShake.defaultDuration`. The payload gives only the strength, and no
  setting gives the length ([kill cam](kill-cam.md#camera-shake)).

## Furniture graphs

While an actor uses a furniture, every event its graph raises or receives also goes to the
furniture's own graph, by name ([furniture graphs](furniture.md#the-furniture-graph)). No
response-file line is involved.

## Paired clips

While an actor plays a half of a paired clip, such as a kill move, each event of the clip
that has its half's `2_` or `NPC` prefix is raised again in the same graph without it, when the
graph declares the rest. Clip events without the prefix are dropped. The listeners (sounds,
scripts, effects) hear only the name without its prefix, and nothing when the graph does not
declare it. So `2_SoundPlay` and `NPCSoundPlay` play the sound once, at the actor whose half sent
it. The match is case-sensitive, and the prefix comes off once
([paired animations](paired-animations.md#whose-event-is-it)).

Outside a paired clip, a listener hears only events the graph declares, by the match in
[sources](#sources).

## Not handled yet

These annotations need a system OpenSky does not have. `make rank-gaps` lists them under "Animation
events" ([gap report](../tools/gaps.md)).

- An NPC's cast release frame. An NPC's spell is timed by a clock and does not wait for
  `MLh_SpellFire_Event` or `MRh_SpellFire_Event`. The player's release does wait
  ([release events](#release-events)).

## Events the game ignores

Some events reach no graph listener and no engine system. The game takes no action on them,
so OpenSky does not either, and `make rank-gaps` counts them as done. A wolf fighting a bandit in the
reference game was recorded through the bridge, observed 2026-11-04
([reference game](../tools/reference-bridge-probes.md#recording-graph-variables)):

- `StartAnimationDriven`, sent by about 29 creature attack clips. The wolf sent it at the hit
  frame of each power attack, and its `bAnimationDriven` stayed 0 before and after. The graph
  variable, not the event, says whether the animation moves the actor
  ([graph outputs](actor-state-graph.md#outputs-the-graph-publishes)).
- The sync markers `SyncLeft`, `SyncRight`, `SyncPoint`, `SyncRun`, `SyncB_Right`, and
  `SyncF_Left`. The wolf sent them on each walk and run step. They mark points in the clip for
  the graph's own clip sync. OpenSky keeps blended clips in phase by their length instead
  ([behavior clips](behavior-clips.md)).
- Creature sound cues with no `SoundPlay` prefix, such as `NPCScribAttack1`, `NPCDogIdleSniff`,
  and `BenthicAOE`, and the storm atronach's `L1_Start`, `L1_Stop`, `R1_Start`, and `R1_Stop`.
  The canine bite clip carries the cue of every canine at once: each wolf bite sent
  `NPCWolfAttackA`, `NPCDogAttack`, `NPCDogHuskyAttack`, and `NPCDogDeathHoundAttackA`, and each
  is a `SNDR` editor ID. If the game played a bare name as a sound, a wolf would bark like a
  dog and a death hound on each bite.

A bare creature cue is still heard when it is a tag in the actor's own footstep set. A wolf's
set answers `NPCWolfAttackA` and none of the dog cues, so it plays one sound
([creature sounds](actor-sounds.md)).
