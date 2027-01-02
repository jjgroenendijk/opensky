---
type: Game Behaviour
title: Animation events
description: "Which animation clip annotations the game raises as events, how a graph matches them, and what each event does: sounds, camera shake, head tracking, animation objects, function events, and paired clips."
tags: [engine, animation, audio, camera, behavior-graph]
---

# Animation events

An animation clip carries annotations: a time and a text, such as `0.4 SoundPlay.NPCHumanClap`
([animation](../formats/hka-animation.md)). When playback passes the time, the text is raised as an
event. The behaviour graph reacts to many of them itself. Combat, archery, ragdolls, and footsteps
react to their own ([footstep sounds](../audio/footstep-sounds.md),
[combat graph names](../combat/graph-names.md)). The events on this page ask for a sound, a
camera shake, or a head tracking change.

The text is `<event>` or `<event>.<payload>`. The event part is compared without case, because the
clips use `SoundPlay` and `soundPlay` both.

The Creation Kit wiki lists the events the game raises for a humanoid, in the order they fire for a
bow shot, a sword swing, a spell, and a sneak
(<https://ck.uesp.net/wiki/Animation_Events>). It confirms `SoundPlay`, `SoundStop`,
`HeadTrackingOff` and `HeadTrackingOn` around an attack, and `MRh_SpellFire_Event` as the release of
a fire-and-forget spell. The payload shapes below come from the install's clips.

## Sources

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
does not know it drops it, with a warning in the game's log. The text is
`<clip generator>: Could not find event <number> (<event name>) in graph <graph name>`, followed
by one space. The event name reads "unknown" when the number is out of range, and the graph
name is empty when there is none. So a name that only another file
of the project declares is dropped too: a listener hears only events the clip's own graph
declares, and an annotation that graph does not declare does nothing
([behavior clips](behavior-clips.md)). Example: a graph that declares `SoundPlay` but
not `SoundPlay.NPCHumanClap` raises `SoundPlay` with the payload `NPCHumanClap`; a graph that
declares neither plays no sound.

## Events

| Event | Payload | Action |
| --- | --- | --- |
| `SoundPlay` | Sound name (`SNDR` or `SOUN` editor ID) | Plays the sound at the source |
| `SoundPlayAt` | Sound name (`SNDR` or `SOUN` editor ID), then a node name | Plays the sound at that bone of the source: an actor's skeleton bone, or a bone of an object graph, such as a trap's blade |
| `SoundStop` | Sound name (`SNDR` or `SOUN` editor ID), maybe a node name | Ends that source's loop of the sound |
| `SoundRelease` | Sound name (`SNDR` or `SOUN` editor ID), maybe a node name | Lets that loop finish its current pass, then end |
| `SoundAnimationEnd` | any | Ends every loop the source started through these events |
| `enum_idle`, `enum_aware`, `enum_attack`, `enum_hit`, `enum_death`, `enum_weapon`, `enum_movement`, `enum_awake` | none | Plays the actor's sound type of that name ([creature sounds](../audio/actor-sounds.md#sound-types)) |
| `CameraShake` | Strength, such as `0.3` | Shakes the camera; a far source shakes it less |
| `HeadTrackingOn`, `HeadTrackingOff` | none | Lets the head turn, or holds it forward |
| `FlightLandingEffect`, `FlightForcefulLandStart`, `FlightCrashLand*` | none | Dust and touchdown of a landing dragon ([dragon flight](../world/dragon-flight.md#clip-events)) |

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
searched in the source's whole model. The sound attaches to that node and follows it, for
example the end of a bridge as it lowers. A payload with no dot plays nothing. When the node is
missing, the sound still plays, but it follows nothing and gets no position.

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
| `AnimObjLoad` | `ANIO` editor ID | Loads the model and attaches it, hidden |
| `AnimObjDraw` | `ANIO` editor ID | Shows the object that an earlier load attached |
| The object's `BNAM` event | none | Takes the object off again, such as `AnimObjectUnequip` |

The events come from the actor's graph: from a clip's annotation or from a state's own events, as
`<event>.<editor ID>` or as an event with a payload. Starting an idle attaches nothing by itself.

- The model hangs on the node its `Prn` value names. When it names none, or the skeleton has no such
  node, it hangs on the root of the skeleton.
- A second load of an object the actor already has is ignored.
- A draw with no earlier load shows nothing. When the model is still loading, the object shows as
  soon as it is ready.
- An actor can hold several objects, one for each `ANIO`. A new one does not replace another.
- An object stays until the graph sends its `BNAM` event, which takes off every object of the actor
  that names it, or until the actor's 3D is released. A second idle keeps it, unless its clips or
  transitions send that event. After a release only new events from the graph bring an object back.
- The human graph sends `AnimObjectUnequip` when it enters a death clip, the ragdoll, or bleedout.
  All vanilla objects name that event but two: `AnimObjectSeekerBook` names `AnimObjUnequip`, and
  `AnimObjectLog` names none.
- A name that matches no `ANIO` record does nothing, and the objects shown stay.

For example, the headsman at the chopping block gets his axe from the state he waits in. The chop is
another idle, and the axe stays in his hands. Hadvar's list and quill come from furniture: he uses
the marker `HadvarWriteLedger`, and the state his enter idle leads to loads and draws
`AnimObjectLedger` and `AnimObjectQuill`. Both leave with `AnimObjectUnequip` when he gets up. The
execution clips also name `DecapitationHeadGore` and `DecapitationNeckGore`. No record in the
vanilla load order has those editor IDs, so nothing is drawn.

### Objects on the player

The player has two skeletons, one for each view. The model hangs on one of them only: the skeleton
of the view in use when the model has finished loading. The load runs in the background, so the view
at the event does not count.

While an object hangs there, hidden or shown, the player cannot change the view:

- The view key and the zoom into the other view do nothing, and `Game.IsCamSwitchControlsEnabled`
  returns false.
- The switch works again when the last object is taken off, or when the player's 3D is released.
- This block is separate from that of `DisablePlayerControls`. Each can block alone.
- `Game.ForceFirstPerson` and `Game.ForceThirdPerson` still change the view. The object stays on the
  old skeleton and is hidden with it. It shows again when the old view comes back.

Example: the player plays the lute in third person. From the load on, the view key does nothing.
When a script forces first person, the player sees no lute. `AnimObjectUnequip` removes it, and the
key works again.

## Events the graph handles

A state also raises events when it is entered or left. For example, `attackStop` comes from some
clips, and also from entering the ready state of `1hm_behavior.hkx`.

A behaviour graph raises an annotation that it declares as one of its own events
([behavior clips](behavior-clips.md)). A transition, an event-driven modifier, or another
node can wait for it, and the graph acts without the game code. Examples on the install:

- `weaponDraw` and `weaponSheathe` in the equip clips switch modifiers in `0_master.hkx`.
- `AttackWinStart` and `AttackWinStartLeft` take transitions in `1hm_behavior.hkx`.
- `FlapThrustBegin` and `FlapThrustEnd` switch a modifier in the dragon graph.

## Release events

A cast and a shout release wait for their annotation, the player's and an NPC's alike, so the
spell leaves on the frame the clip throws it:

- `MLh_SpellFire_Event` and `MRh_SpellFire_Event` release a fire-and-forget spell from the left or
  right hand, and `Spellfire` on the staff release clips releases a staff
  ([spellcasting](../magic/spellcasting.md#casting-cues)).
- `Voice_SpellFire_Event` on the exhale clip fires the shout ([shouts](../magic/shouts.md)), and
  the dragon's breath ([dragon flight](../world/dragon-flight.md)).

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

## Footsteps no record answers

Some creature clips carry footstep names that no `FSTP` tag matches: `FrontFoot` and `BackFoot`
on the riekling boar, the misspelled `FootFornt`, `FottFront`, `FrootBack` and `FoorRight`, and
`FootBack` and `FootRight` with a line break after the name. The footstep lookup compares whole
tags, so these play nothing.

## Head tracking

`HeadTrackingOff` is in one creature attack clip. It holds the head forward, so the attack points
where the body faces, until `HeadTrackingOn`.

## Furniture graphs

While an actor uses a furniture, every event its graph raises or receives also goes to the
furniture's own graph, by name ([furniture graphs](../world/furniture.md#the-furniture-graph)). No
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

## Events the game ignores

Some events reach no graph listener and no game system. The game takes no action on them. They
include:

- `StartAnimationDriven`, sent by about 29 creature attack clips. The graph
  variable, not the event, says whether the animation moves the actor
  ([graph outputs](actor-state-graph.md#outputs-the-graph-publishes)).

- The sync markers `SyncLeft`, `SyncRight`, `SyncPoint`, `SyncRun`, `SyncB_Right`, and
  `SyncF_Left`. An event counts as a sync point only when the graph flags it as one, up to 8 per
  clip ([clip synchronization](behavior-clips.md#clip-synchronization)).

- Creature sound cues with no `SoundPlay` prefix, such as `NPCScribAttack1`, `NPCDogIdleSniff`,
  and `BenthicAOE`, and the storm atronach's `L1_Start`, `L1_Stop`, `R1_Start`, and `R1_Stop`.
  The canine bite clip carries the cue of every canine at once: each wolf bite sent
  `NPCWolfAttackA`, `NPCDogAttack`, `NPCDogHuskyAttack`, and `NPCDogDeathHoundAttackA`, and each
  is a `SNDR` editor ID. If the game played a bare name as a sound, a wolf would bark like a
  dog and a death hound on each bite.

A bare creature cue is still heard when it is a tag in the actor's own footstep set. A wolf's
set answers `NPCWolfAttackA` and none of the dog cues, so it plays one sound
([creature sounds](../audio/actor-sounds.md)).
