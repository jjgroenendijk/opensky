---
type: Subsystem
title: Opening cart ride
description: How OpenSky treats actor bodies, the horse that tows a cart, and the title timing in the
  opening cart ride.
tags: [engine, quests, actors]
---

# Opening cart ride

The game's cart ride is on [the Skyrim page](../../skyrim/world/opening-cart-ride.md).

## Tullius at the gate

In OpenSky, as in the game, actor bodies are solid to every walker
([navigation](../ai/navigation.md#blocked-walks)). A horse that tows a cart does not meet the actors
on or pulling the same carts. It does not wait behind a body or plan a path round it: it walks on
into the body, and its push moves the actor away at a quarter of the horse's speed ([character
contacts](../physics/character-contacts.md)). It never gives up its path because of actors. At the
unloading point this matters: the Imperial captain and Hadvar can stand on cart 2's last stretch. A
horse that waited for them would never end Patrol5, so stage 39 would never be set and `MQ101Scene3`
would hold at "Wait for cart 2 to stop".
