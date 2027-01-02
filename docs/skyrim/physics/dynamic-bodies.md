---
type: Game Behaviour
title: Dynamic rigid bodies
description: What the game does with movable clutter - which motion systems the install uses, the push of the player on a body, and how a body and a character treat each other.
tags: [game, world, physics, havok, collision]
---

# Dynamic rigid bodies

## Which bodies simulate

The motion byte, the mass, the layer, and the base object decide it together
([fixed, keyframed, or moving](../formats/nif-rigid-body.md#fixed-keyframed-or-moving)). Most static
geometry in vanilla has motion number 5, which is fixed, with `MO_QUAL_INVALID` and zero mass.

The Creation Kit's clutter tutorial says statics "cannot be moved,
interacted with, or otherwise influenced by the player"
([source](https://ck.uesp.net/wiki/Bethesda_Tutorial_Clutter)). A script's `SetMotionType`
still wins.

When a moving body stops being simulated is on [how bodies come to rest](rest.md).

## The player's shove

The game scales the push of the player by the body's mass and collision layer.
The mass is that of the touched body alone, also in an
[object with several bodies](objects-with-several-bodies.md). Masses are in kilograms, which Havok
uses too:

| Body | Factor |
| --- | --- |
| Mass 0 or below, or 95 or more | 0, no push |
| Layer 6, projectile | 0 |
| Layer 10, props | 0.1 above 47.5 kg, else 3 |
| Layer 14, trap | 0.1 |
| Any other layer, such as clutter and weapons | 2 |

When the push before the factor would move the body faster than 1,000 Havok units per second, the
factor shrinks by the same ratio. The game's own contact impulse is not known.

## A body against a character

A body touching a character's capsule is handled by its layer and mass, as the game's character
controller does:

| Body | Blocks the character | Moves the character |
| --- | --- | --- |
| Layer 4, 5, or 6 (clutter, weapon, projectile) under 95 kg | No | No |
| The same layers at 95 kg or more | Yes | Yes, by its velocity |
| Layer 10, props | Yes | No |
| Layer 19, small debris | No, they do not touch | No |
| Any other layer | Yes | Yes, by its velocity |

So the player walks through a bucket or a plate, and the shove above is the only thing that moves
it. A heavy crate stops the player. When it moves, the player standing on it rides along, and one
moving into the player pushes them. The carry is the whole velocity of a body under the feet, and
the part of another body's velocity that points at the capsule. NPCs walk with the same rule, and
the third-person camera uses it too. The use-key ray still sees every body.

The game makes no default body for a model without collision (players also
report it).
