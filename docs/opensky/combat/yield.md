---
type: Subsystem
title: Yielding
description: How OpenSky turns a sheathed weapon into a surrender or into peace with a combat group.
tags: [engine, combat, crime]
---

# Yielding

The game's rules are on [the Skyrim page](../../skyrim/combat/groups.md#yielding).

`MeleeCombatRuntime` notes the player's own order to draw or to sheathe when the change begins. A
sheathe that the game does by itself, such as for a new weapon in the hand, is no order.
`CombatFrameSteps` hands the order to `CombatLoopRuntime.noteReadyOrder(draws:)` in the same frame.

`YieldSteps` then decides. It reads who refuses, and asks for everything outside the fight, through
the port `CombatPeaceWorld`. `CombatPeaceAdapter` answers it from the crime, faction, package, and
social parts of the session.

| Question or request | Answered by |
| --- | --- |
| Does a guard seek the arrest? | `CrimePort.surrender(to:)` |
| Is a member hostile with Aggression 0? | Its anger, a guard's bounty line, and the attack on sight mark |
| Delete the crimes of the last 10 s | `CrimePort.forgiveCrimes(against:)` |
| Stop those that flee or watch | `PackagePort.endFlights(from:)`, `SocialEventPort.endWatches()` |

The rest of 600 s counts in seconds of the combat loop, and a loaded game clears it.
