---
type: Subsystem
title: Effect graphs
description: How OpenSky runs the behaviour graphs of effect art and armour addon models as an actor's sub-graphs, and how to read them.
tags: [engine, animation, behavior-graph, magic]
---

# Effect graphs

The game's rules are on [the Skyrim page](../../skyrim/animation/effect-graphs.md).

## How OpenSky runs them

`EffectGraphCoordinator` runs on the main actor, after the object graphs in the world update.

- Each live visual effect that draws an art model is a candidate, and so is each armour addon
  model a loaded actor or the player wears. The coordinator reads the model's NIF off the main
  actor and loads the project it names. A model that names no graph is remembered and not read
  again.
- An effect at a point, such as an explosion or an impact, also runs its graph. Its graph stands
  at the point and hears no actor's events.
- A new effect or addon starts its own graph instance. The project's decode and clips are shared
  by every effect of the same model. An effect that ends drops its graph.
- `AnimationEventCoordinator.handle` is the one place every animation event passes
  ([animation events](animation-events.md#sources)). It first sends the event to the
  graphs of the effects on the event's source, in effect order. So the graph hears it in the
  same frame.
- A graph that does not declare the event as one of its own events ignores it.
- Before each step, a sub-graph reads its actor's placement and the actor's own graph variables.
  Each variable that both graphs declare, matched by name without case, takes the actor's value.
  So `Speed` or `Direction` in a sub-graph reads the actor's speed and direction. An actor
  without a graph gives its placement only.
- `PlaySubGraphAnimation` sends its event the same way an actor event goes.
  `SetSubGraphFloatVariable` sets the variable on each sub-graph that declares it. From then on,
  that graph keeps the script's value and no longer takes the actor's.
- A `BGSGamebryoSequenceGenerator` the graph reaches names a NIF sequence of the effect's own
  mesh. The effect's particle systems play it ([particles](../rendering/particles.md#sequences)).
  A generator in a referenced behaviour file counts as its parent graph's.
- Each text key a played sequence passes goes to its graph as an event. A sequence the graph has
  just reached stands at 0 s. A clamped sequence passes each key once; a looped one passes them
  again on each lap.
- An event that an effect graph fires goes back to `handle` as an event of the actor. It does
  not go back to the effect graphs, so a graph cannot hear its own event twice.

## Bows and crossbows

The bow or crossbow of each actor in `ResolvedActorVisual.attachments` is a candidate too, drawn or
not. Each step copies `weaponSpeedMult` from the actor's graph. The places of the graph's bones, in
the space of the model's root, go to the meshes that carry a `MeshModelRig`, in both views of the
player. A model that names no graph keeps its rest shape.

## Armour addon poses

The addon's graph moves the actor's bones of the same name. A graph bone moves an actor bone only
when the bone's name and its parent's name both match, matched without case, so the local pose
means the same in both rigs. A root bone has no parent and moves nothing. The actor's pose buffer
keeps these bones on each pose the actor's own graph publishes, until the addon graph ends. An
actor without a running graph has no pose buffer, so its addon graphs move nothing.

## Reading them

`openskycli game state effects [ref]` lists each running sub-graph: the effect id or the armour
addon (`armorAddon`), the actor (null at a point), the point, the name, the project, the active
state, the last actor event the graph took, how many it took, and the NIF sequences the last step
played (`sequences`). With a reference, it lists
only the sub-graphs on that actor.
