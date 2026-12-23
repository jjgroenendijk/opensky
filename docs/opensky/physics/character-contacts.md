---
type: Subsystem
title: Character contacts
description: How OpenSky's walkers touch and push each other.
tags: [engine, physics, actors, collision]
---

# Character contacts

The game's rules are on [the Skyrim page](../../skyrim/physics/character-contacts.md).

In OpenSky every walker's capsule is a wall to every other walker and to the player, and the
player's capsule is one to the walkers. The wall's contact normal is flattened as above. A walker
that touches another pushes it by the priority rule and the formula above. Each body is an upright
capsule from its feet to the top of its controller, and two characters touch when their capsules
are less than 0.1 Havok units (about 7 game units) apart in 3D. A long body tests each of its
spheres as such a capsule. The push direction is the flattened line between the two touching parts.
A walker counts as in the air when it is off the ground and moves up or down, so a walker that has
not run its first fall step does not add the airborne speed. Their ground tests read only the
world's collision, not other actors. A dragon's hit bodies follow its animated skeleton in the
player's collision. The same holds for an actor that sits or rides a vehicle: the player meets the
posed body, and the actor's capsule is no wall. A dead or ragdolled actor has no walking
controller, so it takes no push, as in the first ignore-push state.
