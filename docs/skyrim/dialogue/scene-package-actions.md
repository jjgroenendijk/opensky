---
type: Game Behaviour
title: Scene package actions
description: Which package a scene's action gives its actor, when the action is done, what a replaced package does, and scenes that rest in a phase.
tags: [engine, dialogue, quests, ai, runtime-state]
---

# Scene package actions

A package action of a [scene](scenes.md#actions) makes its actor run an AI package, such as a walk
to a place. This page tells which package the actor gets and when the action is done.

## The package

The Creation Kit says a scene's package overrides every other package of the actor. When the action
starts, the game takes the first package of its list that can run: the package's conditions, its
template's conditions, and its schedule must pass. The package takes its place at once, at every
[process level](../ai/ai-process-levels.md), also for an unloaded actor.

- The other packages of the list do not run after it.
- The game chooses again only after a pause, or when something replaced the package. Conditions that
  turn false later do not take the package away and do not complete the action.
- While the actor holds a scene package it makes no picks of its own.
- A complete action keeps its package on the actor until the action's last phase has passed. Then
  the actor picks from its own packages again.

## The end of the action

The Creation Kit says: "Package actions are completed when the package reaches the Done state.
Actions with packages that have no Done state can never be completed." The Done state means that a
step with `FNAM` succeeded ([when a package ends](../ai/package-schedules.md#when-a-package-ends)).
A running action is complete then, or when its actor dies or is disabled. These do not complete it:
the end or a repeat of the tree without such a success, a failed step, and time. So a travel package
is done when the actor arrives, and a sleep package when the actor is in the bed. Sandbox, Eat,
Follow, GuardPost, and HoldPosition have no `FNAM` step. A failed last step runs again at each
update ([a step that fails](../ai/package-schedules.md#a-step-that-fails)), so the action can still
become complete later. When the alias becomes empty, the game no longer updates the action, and it
does not complete.

A phase without completion conditions waits for such an action with no time limit, until something
stops the scene. Until then the scene sends no end fragment. In the vanilla plugins 148 of 3,496
package actions have no `FNAM` step, and 19 of these end in a phase without conditions. Example: in
`MQ201ElenwenOfficeScene` the scene rests in its last phase while Gissur has his sandbox package.

## Replaced packages and fights

When something replaces the package while the actor stays in the scene, the next update of the scene
starts the action again from the top of its list. A complete action is then no longer complete. A
package that lies on top for a short time, such as a talk, only makes the action wait.

An action does not ask who replaced its package. So two package actions of one actor that share a
phase take the actor from each other at every update, and neither becomes complete. The last one in
the record has the actor after each update. No vanilla scene has such actions.

In a fight with no combat flag on the actor, the scene goes on, and the package stays but does not
run. The action waits until the fight is over. An actor whose combat override list has a package
that can run gets that package at the start of the fight, and the scene gives its own package back
at its next update. Both are inferred from parts that were read.

Two actions in a row can use the same package. When the first one stands earlier in the record, the
package is taken away and starts fresh. When the second one stands earlier, it finds the package
already ended and is done at once. This is inferred from the order of the steps.
