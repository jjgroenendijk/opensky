---
type: Subsystem
title: Danger avoidance
description: How OpenSky builds the threat list for projectiles, scores it, and sidesteps a fighter.
tags: [engine, ai, combat, explosions, projectiles]
---

# Danger avoidance

The game's rules are on [the Skyrim page](../../skyrim/ai/danger-avoidance.md).

OpenSky builds the threat list for projectiles, the score, and the sidestep.

Each fighter looks at the threat list every 0.125 to 0.25 seconds. The list holds every
projectile in flight whose explosion passes the test above. A threat from the fighter's own side
does not count: the player and the player's followers are one side, and all other fighters the
other. A fighter that closes on its target is scored along the straight line to that target, as
far as it walks in 2 seconds. A fighter that stands is scored where it stands. With a score above
0 over the next 2 seconds, the fighter rolls its combat style's Avoid Threat Chance. On success
it takes the dodge step above and walks to the escape point. Its combat machine waits until the
move's time has passed.

`openskycli game state assist` shows the list under `danger.threats`, and under `danger.watches`
each fighter's last `score`, the `dodgePoint`, the `dodgeSeconds` left, and the count of `dodges`.
