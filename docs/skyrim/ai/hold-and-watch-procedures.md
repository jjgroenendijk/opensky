---
type: Game Behaviour
title: HoldPosition and KeepAnEyeOn procedures
description: How a HoldPosition package keeps a fighter in an area, and how a KeepAnEyeOn package makes an actor follow a target that goes out of sight.
tags: [engine, ai, packages, combat]
---

# HoldPosition and KeepAnEyeOn procedures

## HoldPosition

The procedure stores its location for combat and does nothing else
(<https://ck.uesp.net/wiki/HoldPosition_(Procedure)>). Outside a fight the actor does not walk,
turn, or look, and takes no marker heading. The procedure works the same at every [process
level](ai-process-levels.md). It never succeeds, and it fails only when its location cannot be
found. The walk to the place is a Travel step of the templates `HoldPositionWithTravel16`, `512`,
and `1024`.

In a fight the place is a sphere round its reference or point. The radius is the input's radius, but
at least 256 units. The centre is read again every 0.25 s, so it follows the reference, but not when
the reference is the actor's own combat target. The area goes before the other combat areas.

- **A goal outside.** A combat walk whose goal is outside the sphere goes to the edge instead, on
  the straight line from the actor. When that line does not cross the sphere, the goal becomes the
  actor's own place.
- **An actor outside.** It goes back when its 3D distance to the centre is at least the area's
  radius plus [its own radius](#the-radius-of-an-actor). The game tests this when it chooses the
  next combat movement, after the rule to leave water, so most likely it does not break off a
  movement. The walk goes toward the centre and stops at the first navmesh spot inside the plain
  radius, most likely within about one navmesh triangle of the edge. It goes all the way only when
  there is no such spot. Then normal combat movement goes on. When the path fails, the area no
  longer counts.

The area does not count in these cases, which are tested about once a second:

- the reference is gone;
- the actor flees;
- the longest range of its usable weapons and spells is below 1,024 units.

So in practice it holds only ranged fighters. Whether an area that was switched off comes back
before the procedure starts again is not known; most likely it does not. The area goes away when the
procedure ends. The 256 and 1,024 are built into the program.

Example: an archer holds a tower with radius 128. The sphere has a radius of 256. A swordsman with
the same package runs out to his target.

## KeepAnEyeOn

The inputs are the target, which can be a list, the observation area, and the end pursuit area
(<https://ck.uesp.net/wiki/KeepAnEyeOn_(Procedure)>). The procedure itself never turns the head.
Only the pursuit does, in look slot 1.

It works only at the High level, at each update, with no timer. It takes the first target of the
list for which all of these hold:

- it is an actor, and not the actor itself;
- it is not disabled, dead, dying, knocked down, paralysed, or unconscious;
- it is inside the observation area and not inside the end pursuit area;
- the actor has detected it at least once before;
- the actor has no line of sight to it now.

Then a pursuit package starts on top of the package. The sandbox beside the procedure stops, and a
seated actor gets up.

```mermaid
stateDiagram-v2
    [*] --> Watching
    Watching --> Following: a target passes the tests
    Following --> Standing: target in view
    Standing --> Following: target out of view
    Following --> Watching: target in the end pursuit area,<br/>or outside the observation area
    Following --> Watching: target dead, disabled, or deleted
    Standing --> Watching: target dead, disabled, or deleted
```

- "In view" means inside the view cone and with line of sight.
- The actor follows up to 150 units between the two positions, at the normal speeds of a follower.
  It says no line. With two or more followers of the same target, a follower stands no nearer than
  the distance of the follower before it, plus the radius of both followers, plus
  `fFollowSpaceBetweenFollowers`. The size of the target is not used.
- The walk follows the rules of Follow, with one more condition: the target is out of view. At each
  update the actor asks for a new path when no path runs, no request waits for an answer, and it is
  too far away or still moves at 5 units a second or more. The target does not have to move.
- A failed path does not end the pursuit. The actor asks again at the next update, with no wait.
  Some Follow packages give up after 30 s far from the target; the pursuit does not. The rule for
  [three failures at one place](failed-paths.md#counting-failures) most likely holds here too.
- The pursuit succeeds when the target is out of view, and is in the end pursuit area or outside the
  observation area. It fails when the target is dead, disabled, or deleted. The normal package then
  goes on, and a new pursuit can start at once.
- A target outside the observation area changes nothing: the procedure keeps running.
- Without an observation area the procedure fails at each update.
- Without an end pursuit area no target counts as inside it. The game does not handle this case
  safely once a pursuit starts, and every vanilla package has the input.

Example: a shopkeeper with `SandboxAndKeepEyeOn` stands at her counter. The player walks behind a
shelf, out of sight. She leaves the counter, walks up until she sees the player, and stops there.

## The radius of an actor

The radius in these rules is half the longer flat side, width or depth, of the actor's bounding box,
times its scale. It is at least 16 units. The box is the first of these that exists: the one the
game keeps for a loaded actor, the bounding box in the model, and the `OBND` box of the base record.
The scale is the reference's scale times the actor's height.

Example: a box 60 wide and 40 deep at scale 1 gives 30. With an area radius of 256, the actor goes
back when it is 286 units or more from the centre.
