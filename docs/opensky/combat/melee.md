---
type: Subsystem
title: Melee combat
description: How OpenSky drives one melee swing from the behavior graph's events: the listeners, the
  attack phase, combos, the cone, targets, stagger, and input.
tags: [engine, combat, melee, behavior-graph, weapons, damage, gmst]
---

# Melee combat

The game's rules for a swing are on [the Skyrim page](../../skyrim/combat/melee.md).

This page covers one swing, from the key press to the health that comes off. The graph is on the
[behavior runtime](../animation/behavior-runtime.md) page, and the names it uses on the
[combat graph names](graph-names.md) page. The sweep comes from
[dynamic body contacts](../physics/dynamic-narrowphase.md). Health is on the
[actor values](../progression/actor-values.md) page.

## The graph decides

The engine raises `attackStart`, a power attack, or a bash event
([melee damage](melee-damage.md)). It does not decide that an attack began. The behavior graph
decides whether an attack state was entered, how long the windup lasts, and which frame connects.
It says so by firing events back. So every melee state is read from the graph, not timed beside
it.

The footstep sounds follow the same rule for the same reason. A phase from a separate clock drifts
away from the animation the player sees, and a hit on that clock lands when the swing is not
there. Also, there is no engine swing timer to cancel: a stagger that takes away the attack state
takes the phase with it.

One frame of melee, in order:

1. Input edges become raised events.
2. The fixed steps advance the graph.
3. The fired events move the melee state. On each hit frame, the sweep runs and damage applies.

## Graph events reach several listeners

The queue of fired graph events keeps one cursor per listener: footsteps and melee. Each listener
sees every name once, in order, however many frames apart it reads. A queue that is emptied by
reading cannot have two listeners: the first would take everything.

Cursors are positions in a sequence that only grows, not indexes into storage. So dropping old
names from the front cannot move anyone's place. A name is dropped once every listener has read
past it. The limit, 64, counts unread names, so a listener that stops reading loses only its own
tail. With no listener, names are dropped at once. So both cursors are created up front: a cursor
created on first read would find the queue already empty.

## Draw and sheath

The clip mark `weaponDraw` in the middle of some equip clips is easy to confuse with the engine's
own `weaponDraw`. The clip mark is earlier and wins when a clip has it. The transition keeps a
dagger from being stuck mid-draw. Whichever comes first moves the weapon, once.

A mark at the clip's very first frame is why the first update of a clip checks a closed interval
([behavior runtime](../animation/behavior-runtime.md)). Under the half-open rule of later updates,
`BeginWeaponDraw` at 0.0 could never fire.

## Attack phase

```text
idle -> windup (attackStart) -> swinging (preHitFrame) -> contact (HitFrame)
     -> recovery -> idle (attackStop)
```

Only a hit frame can hit. `preHitFrame` says a hit is near, so a listener has a frame to
prepare. Recovery starts at the end of the frame, so a swing that fires `HitFrame` and nothing else
does not stay in the hit phase forever.

A later `HitFrame` of the same swing opens the contact phase again. Each one is a full blow with the
hand it names ([hit frames](../../skyrim/combat/hit-frames.md#blows)). So the graph event queue
keeps the event's payload for combat, as `HitFrame.Left`.

A sheath or a `staggerStart` drops the phase to idle. No swing starts with a sheathed weapon or
during a stagger.

## Combos

The graph owns the window and the next clip, so OpenSky adds no timer.

The engine follows the same two marks:

1. A press during a swing resolves as usual: a tap, or a hold into a power attack.
2. The resolved strike waits until the window opens, then its start event is raised. A press
   inside the window raises at once.
3. The graph fires the start event back. That begins a new swing, with a new swing number, so
   the next swing can hit the same target again.
4. A swing that ends before its window opens drops the waiting strike. The player returns to
   idle.

`state player` shows `melee`: the `attackPhase`, the `attackState` code, and `chainWindowOpen`.

## Reach and the hit volume

The contact frame tests each actor against the cone of the swing's `ATKD` attack data
([attack data](../../skyrim/combat/attack-data.md#the-hit-cone)). A swing without attack data uses
the default 35 degrees. Only the heading counts, so a target above or below is inside the cone.

The reach is the distance between the two body centres, less both radii. A radius is the forward
half size of the actor's bounds, as in the range check of the combat loop. The distance is in 3D.
It is flat when an NPC tests the actor it fights, the two overlap in height, and their feet are 48
units or more apart. A rider picks its target within 135 units.

The player also needs a clear line. OpenSky sends a thin ray from the top of the player's body to
the top of the target's, against the static collision and the land.

When the cone holds nobody, a cast along the swing can still hit an actor in front. It is a swept
capsule. A swing is a blade segment moving along an arc,
and a swept capsule is a safe outer shape for it. The arc is not rebuilt from the animation pose.
A hit from one sampled frame of a 30 Hz clip lands wherever that frame was, and the contact frame
is one mark, not a window. The volume uses the attacker's facing at the contact frame, which is
where the attacker aimed.

Two numbers of the cast are OpenSky's choices:

- Half height: 0.25 x capsule height, centered on the chest. It reaches a target on the same
  floor, but not one standing on a table.
- Radius: 0.75 x capsule radius. It stands in for the width of the arc, not for the blade.

The test against a target is capsule against capsule: the shortest distance between two segments
against the sum of the radii, which is exact. The sweep is sampled at 24 steps with no bisection. A
tunneling guard needs the exact moment of contact, but a swing only needs whether it hit and
roughly where.

## Targets

1. Only actors. The caller gives the target list, so a barrel is never in it. A swing that reaches
   no actor, or only a ghost, [strikes a wall or an object](#walls-and-objects).
2. Never the attacker. Matched by `ReferenceKey`, not distance. The swing starts inside the
   attacker's own capsule, so otherwise it would always be the nearest.
3. The player hits the actor with the smallest angle from its heading, not the nearest. It may be
   a dead one, whose cone is twice as wide. The player's own mount is left out.
4. An NPC tests only the actor it fights.
5. With Set Sweep Attack, the player also hits every other actor in reach and in twice the cone.
   These come first, and the main target comes last.
   An NPC with a sweep perk hits only its own enemies this way, and never the player as an extra
   target.
6. Never an ethereal actor.
7. At most one hit per swing per target. This is held by swing number, not time. A graph can fire
   two contact marks in one attack (the census shows `2_HitFrame` beside `HitFrame`), and it still
   lands once. The next swing can hit the same target again.

## Walls and objects

`SurfaceStrikes` moves the ball of a missed swing through the world, as the game does
([rules](../../skyrim/formats/footstep.md#a-melee-weapon-on-a-wall-or-an-object)). The player and
NPCs share it. It sends the struck object its `OnHit` event and asks for the impact with the
`strikeSurface` command. The runtime that swung then deals the object its damage. Before all that,
`SurfacePushes` pushes a loose object. It reads the grip from the posed `Weapon` node, or `Shield`
for the left hand, and stores it when the graph sends `preHitFrame`. The adapter leaves out the
particle and the sounds that the frame time and the distance rule out.

## Stagger

A hit that staggers writes `staggerMagnitude` on the target's graph, then raises `staggerStart`.
Writing first means the stagger reads this hit's magnitude, not the last one's.

A stagger on an NPC writes `staggerMagnitude` and raises `staggerStart` on that NPC's behaviour
graph ([actor graphs](../animation/actor-graphs.md)). An NPC that runs no graph, or whose graph
lacks the event, answers false, and the trace records the hit as not staggered.

## Impact sound

With no material, the hit uses the `IPDS`
default entry, the most frequent `IPCT` in the table. Every link is optional. A missing
link ends the chain with a silent hit, not an error. The `IPCT` also shows its impact model
and leaves its decal ([impacts and decals](../rendering/decals.md)).

## Input

| Key | Action | Kind |
| --- | --- | --- |
| `R` | Draw or sheath | One press, one binding for both |
| Left mouse | Attack | One press (the first click still captures the cursor) |
| Right mouse | Block, or the left attack with a weapon or a fist in the left hand | Held, raised on press and release |

These take the same input path as sneak, sprint, and jump. The fixed movement step never reads
them: attacking does not move the capsule. The graph does that, if its attack clips carry movement.

The game's two-button rules, with left, dual, and power attacks, are in
[attack input](attack-input.md).

Losing cursor capture drops the guard, because a block held through a lost mouse-up would stay up
forever. The drawn state stays, like sneak, because the player set it on purpose. An NPC with a
sword, dagger, war axe, or mace in each hand and a combat style rolls its attack chance for each
hand ([combat blocking](../../skyrim/combat/blocking.md#loops-that-run-together)). The right hand
rolls first, then the left, and the first to pass attacks. A right-hand pick of a dual-wield attack
swings both weapons. Such an NPC without a combat style swings right, then left, then with both, in
turn. Its hands follow the same left-hand rule as the player's. A left swing plays the left punch
clip, `h2h_attackleft.hkx`, the way a right swing plays the right punch clip.
