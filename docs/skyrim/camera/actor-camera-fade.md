---
type: Game Behaviour
title: Actor fade near the camera
description: "How the game picks the one actor the camera is too close to, how that actor and the player fade out and back in, and the other per-actor dither fades that share the same amount."
tags: [engine, camera, rendering, actors]
---

# Actor fade near the camera

An actor fades out while the camera is too close to it, so the view never shows the inside of a
body. The fade draws with the game's 4 x 4 screen-door pattern: a pixel with threshold `t` from
the pattern hides while the actor's visible share is below `t`. Distances below are in game
units.

## Which actor fades

Two tests run each frame, inside the camera's collision update for the actor the camera follows.
That actor is the camera target, normally the player.

Test A finds another actor between the pivot and the eye:

- One sphere sweeps from the pivot to the eye the camera wants this frame. The same sweep pushes
  the camera in front of walls. The sphere radius is 15, and 5 in the bleedout camera and while a
  kill-move camera runs.
- The pivot is the target's position plus a height. For the player, it is the unscaled [third-person
  pivot height](player-camera.md#the-third-person-pivot), 121 on the human skeleton. For any other
  target, a creature too, it is its [eye height](../ai/body-points.md#the-heights). The bleedout
  camera uses its own pivot.
- The sphere touches statics, animated statics, trees, terrain, traps, ground, large debris, the
  living ragdoll of an actor, and an actor's movement capsule. It does not touch a dead ragdoll.
  So a living actor is hit through its movement capsule or through a bone of its ragdoll.
- The hits are walked from the pivot outwards. A hit on the player's own collision is skipped. A
  hit whose scene node is hidden is skipped, and so is a hit with no scene node, unless it is on
  the ground layer.
- A hit on an actor does not stop the camera. That actor becomes the candidate, and the contact
  point is kept. A later actor hit replaces it, so the candidate is the actor nearest the eye.
- The first hit on anything else blocks: the walk stops, and the end point becomes that contact
  point. With no blocker, the end point is the wanted eye: the target's place plus the height, the
  shoulder offset, and the current zoom distance along the view line, before any wall push and
  before the smooth return after one. The sphere's centre ends there; nothing is added past it.
- After a hit that blocks, the camera goes to the point on the line from the wanted eye to the pivot
  that is closest to the contact point.
- The candidate stays only when its contact point is nearer to the end point than 30 plus the
  bounding-sphere radius of the scene node that owns the body it hit. For a ragdoll hit, that
  node is the bone. For a capsule hit, it is likely the actor's root node.

Test B asks whether the eye is inside the camera target itself. This is how the player fades:

- Normally a sphere of radius 20 sits at the camera point after the wall push. The target is
  "inside" when that sphere overlaps the target's movement capsule. When the eye is above the
  capsule's base, the test point first moves down by the target's height minus 124. The height
  is the bounding-box height times the scale.
- While the target uses furniture (sits, sleeps, likely also rides, and the dead player), the
  target is "inside" when the eye is within 45 of one body node, likely the head.
- When Test B says "inside" and Test A found no candidate, the player is the candidate.

Test A wins, so at most one actor is chosen in a frame.

## Which cameras start a fade

| Camera | Effect |
| --- | --- |
| Third person, horse, dragon riding, furniture, idle orbit, bleedout | Both tests run, and a new fade may start |
| First person, the kill-move camera | Both tests run, but no new fade starts: the old actor fades back in, and a player fading out fades back in |
| Free camera, iron sights, the inventory menu camera, a camera change in progress | No test runs; every fade keeps its state |

Entering or leaving the third-person, bleedout, horse, or dragon camera fades the stored actor
back in and forgets it. So does the start or end of a kill-move camera. The game has no special
case for the race menu, the dialogue camera, or scene cameras such as the opening cart. The cart
puts the player in first person, so no rider fades there.

## One actor at a time

The camera stores one faded actor.

```mermaid
stateDiagram-v2
    [*] --> Normal
    Normal --> FadingOut: chosen, fades may start, not the ridden mount
    FadingOut --> FadingOut: still chosen
    FadingOut --> FadingIn: another actor chosen, or none
    FadingIn --> Normal: amount reaches 1
    FadingIn --> FadingIn: chosen again (waits)
```

- The same candidate as last frame changes nothing.
- When the candidate changes, the old actor fades back in if it was fading out for the camera.
  The new one starts fading out, and is stored, only when a fade may start in this camera, it is
  in the normal state, and it is not the mount the player rides. An actor still fading back in
  is not stored; it is tried again each frame and fades out once its fade-in ends.
- Several actors can fade back in at the same time.
- A dead actor's ragdoll is not touched by the sweep, so a dead body neither fades nor blocks. A
  disabled actor has no visible node, so its hits are skipped. A non-actor object on an actor
  layer, such as large debris, blocks.

## How far an actor fades

The fade has two stages.

The fade amount goes from 1 (shown) to 0 (gone):

- It moves in a straight line, over 0.5 s for an NPC and 0.001 s for the player, both ways. These
  are the teleport fade times.
- It does not depend on distance. The tests only choose the actor.
- A fade-out that starts at 0 first resets to 1. A fade-in that starts at 1 or more first sets
  it to 0.

The drawn alpha follows the amount:

- The target alpha is `amount × (1 - 0.01 × invisibility)` (invisibility clamped to 0 to 100),
  times the script's alpha on the actor (0 to 1, normally 1). Example: amount 0.5, no invisibility,
  and script alpha 0.5 give 0.25.
- An actor with a [refraction](#refraction) gets that look, and its alpha is not updated.
- The player's target is never below 0.1, so the player stays a tenth visible. In first person the
  target and a refraction go to the first-person body and to the third-person body. No camera fade
  starts there, so only invisibility and the script alpha count.
- The drawn alpha moves toward the target at 1 per second, and at most 0.1 in one frame. A
  target above 1.5 asks for a snap: the drawn alpha jumps to the target minus 2. It moves only in
  frames that draw the actor, so an actor behind the camera stays where it was.
- Only actors in the high process level get the alpha. For any other actor the amount and the
  script alpha count as 1. The script alpha is remembered, and acts when the actor is high again. A
  dead actor in the high process level gets the same target; only the sweep skips it.

A script's alpha comes with a choice: fade to it or not. The game keeps both on the actor:

- Without the fade, the actor is drawn at the target at once, also in its first drawn frame. This
  holds again each time the actor gets a new 3D model.
- With the fade, a new model starts fully shown and moves to the target at 1 per second. Example: an
  actor set to alpha 0 with the fade, long before the player meets it, shows for a moment and then
  fades out over 1 s.

The call gives a script error when the actor has no AI data loaded.

Example: Test A chooses Ralof. His amount falls from 1 to 0 in 0.5 s. His drawn alpha follows at
1 per second, so he is gone after about 1 s. When the camera moves away, his amount rises back
to 1 in 0.5 s, and he is whole again about 1 s later.

## Refraction

An actor keeps one refraction strength: how much its body bends the light behind it. The
Invisibility effect sets it, and so does a script or console call for refraction.

- While an Invisibility effect runs, the target alpha is set to 1. So the
  body is not made thin; it is drawn as bent light, without a tint.
- The strength is `0.01 + (max - 0.01) × (1 - invisibility / 100)`, where `max` is the game setting
  `fInvisibilityMaxRefraction` (0.5 in `Skyrim.esm`) and invisibility is held to 0 to 100. The 0.01
  is the built-in value of a game setting that no vanilla plugin sets. Example: invisibility 100
  gives 0.01, almost nothing to see, and 50 gives 0.255.
- The strength is held to 0 to 1. At 0 or less there is no refraction.
- The strength is set only at the events below. A change of the invisibility value between them, such
  as by a script, does not change it.

| Event | Strength |
| --- | --- |
| An Invisibility effect starts | The effect first adds its magnitude to the value, then the formula |
| A saved game loads an actor with an Invisibility effect | The formula, or none with a value of 0 |
| An effect ends, and the value left is 0 or less | None, and the alpha formula works again |
| An effect ends, and some value is left | The formula with the invisibility divided by 100 once more |

An effect that its conditions hold back counts as one that ends, and it starts again when they pass.
At a load, a held-back effect counts too, and the formula uses the whole value of the actor.
An effect with the "no magnitude" flag, as the vanilla ones have, counts as magnitude 1.

Example: one vanilla effect gives a value of 1 and a strength of 0.4951. A second, different one
gives a value of 2 and 0.4902. When one of them ends, the value is 1 again, but the formula uses 0.01
and gives 0.49995. That stays until the next event. A load is one: it gives 0.4951 again.

The save does not hold the strength. So an actor with a value a script set, and no Invisibility
effect, has no refraction after a load. Within a session the actor keeps its strength when its cell
unloads and loads again, and when it gets a new model.

Several events in one update each set the strength, and the last one wins. The update goes through the
actor's effects sorted by name, then magnitude, then duration. Example with two effects of value 1,
where the old one ends as the new one starts: when the new one comes first the result is 0.49995, and
when the old one comes first it is 0.4951. A dispel outside the update acts at once.

The built-in value of `fInvisibilityMaxRefraction` is 1. The console command for refraction ignores
the typed number on a player with an invisibility value, and gives about 0.495.

So the invisibility part of the alpha formula counts only for an actor with an invisibility value but
no refraction, such as a value a script set.

### The bend image

The lit shapes of a refracted actor leave the normal pass. They are drawn only into an off-screen
image that holds, for each pixel, how far to move the picture behind it. This pass tests depth against
the scene and writes no depth. A drawn alpha of exactly 0 skips it. A shape whose own material has the
refraction flag keeps its own strength.

The image is cleared to (0.5, 0.5, 0, 0). A pixel of the actor writes:

| Value | Formula |
| --- | --- |
| T | `0.9 × clamp(2 × (t - 0.5), -0.1, 0.1)`, where `t` is the normal map's red and green, 0 to 1 |
| Nc | The vertex normal in view space (x right, y up), each part held to -0.1 to 0.1 |
| D | The larger of 1 and `0.8 + depth / 750` |
| Red, green | `0.5 + 0.5 × (T + Nc) / D` |
| Blue | strength × vertex alpha × distance fade |
| Alpha | 1 |

- A shape with a model-space normal map, such as skin, has no vertex normal here. The game uses the
  fixed direction (1, 1, 1), turned by the bone and the camera.
- A refraction shape of a mesh that is not an actor has no limits on T and Nc, and its T is
  `1.8 × (t - 0.5)`.
- The distance fade is one value for the whole actor in a frame. It falls in a straight line from 1
  at the start distance to 0 at the end: `(end - distance) / (end - start)`. It does not change over
  time.
- `start = 180 × M / V` and `end = 216 × M / V`. M is the player's actor fade multiplier, 6 when
  nothing sets it (the presets give 5, 7, 9, and 15). V is the world field of view in degrees
  divided by 80. With an M of 0 or less, start is 900 and end 1080 at any field of view.
- The distance runs from the camera to the centre of the sphere around the actor's whole model. The
  first-person body has no distance fade.
- Past the end, the refracted shapes draw nowhere: not in the bend image and not in the normal pass.
  A shape with the "no fade" flag skips the fade and this cut.
- An effect shader's membrane on the actor is still drawn over the refracted shape, up to the same
  end distance.

Example: with M 6 and V 1, a camera 1188 units away gives a fade of 0.5. A strength of 0.4 then writes
a blue of 0.2.

### The bent picture

Before tone mapping, each pixel at (u, v), with v downwards, reads the bend image:

1. `shift x = 0.1 × blue × (red - 0.5)` and `shift y = 0.1 × blue × (green - 0.5)`.
2. The pixel takes the scene colour at (u - shift x, v + shift y).
3. Near a screen edge each part `c` of that point changes. Above 0.85 it becomes
   `0.85 + 0.78 × (c - 0.85)`, and below 0.15 it becomes `0.15 - 0.78 × (0.15 - c)`. Blue is the
   share of this change that is mixed in.
4. When the bend image's alpha is 0 at that point, the pixel keeps its unbent colour.

The result is opaque. Example: a strength of 0.5 close to the camera moves the picture by at most about
0.00475 of the screen, 9 pixels of 1920. A strength of 0.01 moves it by about 0.2 pixels.

## Other dither fades of an actor

These use the same amount and the same drawn alpha:

- A teleport fades an NPC out over 0.5 s, moves it, and fades it back in over 0.5 s. The player
  is instant. Some actors skip the fade-in.
- A dismissed summon fades out over 1.5 s and is removed at 0.
- Another fade-out ends by disabling or removing the actor.
- A combat behaviour fades an actor out, waits 3 s, turns it, and fades it back in.
- While an actor is in a teleport, summon, or remove fade, the camera fade does not change it.

The distance fade of a reference, an actor included, is separate
(reference fade).
