---
type: Game Behaviour
title: Character contacts
description: How one character's controller meets another character - the flattened contact, which one pushes which, and the push speed.
tags: [engine, physics, actors, collision]
---

# Character contacts

A character controller is the shape the game moves for a walking character. It comes in two kinds, a
proxy and a rigid body ([walk mode](../world/walk-mode.md#who-moves-the-capsule)). This page covers
what happens when two controllers touch.

Both controller kinds treat another character's controller as a wall:

- When the controller touches another character's controller body, the vertical part of the
  contact normal is set to 0 and the normal is made unit length again. The other character pushes
  only sideways and never counts as ground. So the player cannot stand on a horse's capsule or on
  any other actor's capsule.
- A character controller does not collide with `L_BIPED` hit bodies at all. The `L_CHARCONTROLLER`
  collision layer record in `Skyrim.esm` lists `L_CHARCONTROLLER` and `L_BIPED_NO_CC`, but not
  `L_BIPED` or `L_DEADBIP`. So the hit bodies of a race with `DATA` flag `0x40000`, on
  `L_BIPED_NO_CC`, do block characters: the player bumps into a dragon's wings and neck, not only
  its capsule ([race data](../formats/race-data.md)). A living actor's hit bodies are driven by
  its animation (keyframed); a dead actor's are dynamic. A hit body is ordinary world collision to
  a controller: its normal is not flattened, and a surface flat enough to walk on is ground. So a
  character can stand on a dragon's back.
- When the controller has no support, it casts down 1 Havok unit, about 70 game units. If the cast
  finds something, the controller keeps its state with 4 times gravity instead of starting a fall.
  This is what makes a character slide off another quickly.
- The contacts remove the part of the velocity that goes into them on every update, so a wedged
  character does not gain downward speed. After 1 s wedged, it counts as on the ground
  ([wedged in the air](ground-and-water-contact.md#wedged-in-the-air)).

Two bodies can already overlap, such as those of a horse and a rider that came [off at
once](../world/riding.md#off-at-once). The contact is flat then too, and it takes away only the
velocity that goes further into the other body. A character can walk out of an overlap. No rule turns
off the contact between a mount and the rider that just got off.

A character pushes the character it touches. Each controller gets a priority when it is built: 0
for the player and 1 for every other actor, humans, horses, and dragons alike. A push happens when
the touched character's priority is at or below the pusher's, and the touched controller has no
"do not push" mark. Race `DATA` flag `0x400` sets the mark. So:

| Pusher | NPC | Player | Dragon (`0x400`) |
| --- | --- | --- | --- |
| NPC | pushes | pushes | no |
| Player | no | - | no |
| Dragon | pushes | pushes | no |

The push velocity is

```text
push = -0.25 * (pusher horizontal speed + 20 Havok units/s while the pusher is in the air)
       * flattened contact normal
```

so the touched character moves away from the pusher, at a quarter of the pusher's speed. A pusher
in the air adds the 20 Havok units/s (about 350 game units/s) even when it does not move
sideways. The push is stored with a timer of 0.01 s, and a new contact replaces it only when the
new push is strictly larger. So a push of 0 is never stored.

A contact is any 3D physics contact between the two bodies. There is no test of the direction the
pusher moves in, and no minimum speed. A rigid-body controller keeps contacts up to its contact
tolerance of 0.1 Havok units, about 7 game units, away. A proxy keeps 0.05 Havok units (about 3.5
game units) away from what it touches, and keeps contacts up to 0.1 Havok units away.
In the on-ground step, the push is added to the velocity after the walk velocity is set, scaled by
the time left on the timer. It does not replace the walk. The timer counts down after the update,
and the push clears at 0. So one contact moves the character for about one update, and the
character's own walk takes over again on the next one. Example: an NPC that walks into another at
100 units/s pushes it away at 25 units/s while they touch.

Both controller kinds push by this rule; race flag `0x1000000` changes only the kind. A
rigid-body controller gets no contact with the player's proxy, so an NPC's own contacts do not
push the player; the proxy's contact with the NPC body does, and the player's priority of 0 keeps
the player from pushing back. Two proxies, such as the player and a dragon, meet through the
proxy-to-proxy contact, with the same rule. A proxy marked to pass through phantoms drops those
contacts. A controller in one of two "ignore push" states takes no push:

- The first is set again on every movement update and cleared at the end of each controller
  update. It is on while the actor is dead and not being reanimated, is in any knock state other
  than normal (ragdoll, knock-out, get-up, lying down), is unconscious, or is being reanimated.
  While it is on, the actor's own animation movement is replaced too.
- The second is set only when the player dies. It is cleared on resurrection, on leaving a
  furniture state, and when a save loads with no sit state. While it is on, the controller keeps
  the vertical part of the animation velocity, which is otherwise 0.

Neither state is set by a paired animation or by sitting.

A character that a moving long body ([character shapes](character-shapes.md#long-bodies)) pushes
turns away from it for 0.2 s. The touched character turns, not the one that touches:

- The pusher must be a long body that moves toward the touched character, and the push must pass
  the priority rule above. A biped pusher or a pusher with no speed starts no turn.
- The contact must lie on the touched body's rear part, more than 0.025 times its length behind
  its centre. The turn swings that rear away from the contact.
- With v the pusher's flat unit velocity, n the flat contact normal from the touched body to the
  pusher, a how far the contact lies behind the centre along the facing, and L the full body
  length, the rate is 2 x clamp((-v.n)(2a/L - 0.05), 0, 1) radians a second.
- The turn acts only while the touched character wants no velocity: it stands, or turns in place.
  Any wanted velocity above 0.05 units a second wipes it. Only a long body shows the turn.
- The turn is added to the heading the movement asks for, so the next path turn must turn it
  back. The rate drops by 0.05 rad/s on each update, whatever its sign. A new contact replaces a
  running turn only when its rate is larger. There is no cooldown.

Example: a standing cart horse that another walking horse bumps at its rear quarter, head on,
turns its rear away at about 1 radian a second for 0.2 s. Two horses that both stand never turn
each other.

## Contact with other moving bodies

A rigid-body controller, which every human NPC has, is a body of mass 100 that never tips over. Any
body that is not a character pushes it by ordinary contact solving, and the quarter-speed push above
does not apply. So a [towed cart](../world/cart-tow-rig.md#what-the-code-adds) shoves an NPC along:

- Each controller update writes the wanted velocity over the body's velocity, 0 for an NPC that
  stands. The physics step then solves the contact, so the NPC leaves the step at the cart's speed.
  It stops on the next update after the contact ends.
- A walking NPC keeps the part of its walk that goes along or away from the contact.
- The normal is the real one, not flattened. A contact steeper than 60 degrees whose normal points a
  little up also gives a second, upright wall contact, so the NPC is not squeezed up a steep face.
  Stairs material skips it.
- The controller's friction is 1 while it stands and 0 while it moves. A pair of bodies uses the
  square root of the product.
- Only a keyframed platform carries a character that stands on it. A dynamic cart does not.
- The NPC hardly slows the body down. Its force on a dynamic body is limited to 1000, in Havok
  units: when stopping the body needs more, its mass counts less for that contact, by the same
  factor. A static or keyframed body does not feel it at all.

Example: a cart rolls at 125 units (1.79 Havok units) a second into a standing NPC. To cancel that
speed in one step of 1/60 s, mass 100 needs a force of 1.79 x 60 x 100 = 10,700. So with one contact
point the NPC counts as mass 100 / 10.7 = 9.3.

The player's proxy puts no force on a dynamic body of mass 95 or more, so the player cannot push a
cart, whose bodies weigh 130 each.

Bodies that already overlap are pushed apart along the contact normal. Each step of 1/60 s takes off
the smaller of 5% of the depth left and 1.17 units (70 units a second). Velocity further in is
blocked, and a walk outwards adds to the push. The rule is the same for static, keyframed, and
dynamic bodies. An NPC 20 units deep in a cart is free after about 1 s.
