---
type: Decision
title: ActionScript 2 census of the vanilla menus
description: What the vanilla Interface movies execute - the closed 56-opcode set, the opcodes
  that never appear, the host API name distribution, class registration, and the GameDelegate
  bridge - measured to bound the AS2 runtime.
tags: [decision, swf, as2, ui, scaleform, census]
---

# ActionScript 2 census of the vanilla menus

This page holds what the measurement behind the [AS2 runtime scope](swf-as2-scope.md) means for the
runtime. The measurement itself is on [the Skyrim page](../../skyrim/ui/swf-as2-census.md). The
numbers come from `openskycli swf action-sweep`, run over all 53 vanilla `Interface/*.swf` movies.
Its output is derived from game content, so it stays in `.logs/`. Run it with
`make run-cli ARGS="swf action-sweep"`.

## What the census means for the runtime

- The opcode set is closed. `tools/probe.sh` fails if an unknown opcode ever appears, so the claim
  is enforced.
- Each absence removes a whole subsystem from the interpreter.
- `ActionWith` never appears, so the scope chain is plain (locals, `this`, the target timeline,
  then `_global`) with no dynamic scope stack.
- `ActionTry` and `ActionThrow` never appear, so there is no unwinding. A runtime error is a logged
  diagnostic, not an AS2 exception.
- `ActionGetURL` and `ActionGetURL2` never appear, so nothing loads an external document or opens a
  browser, which also removes a class of security concern.
- The host API names, not the opcode count, are the real cost.
- Implementing the CLIK library once serves nearly every menu.
- OpenSky adopts the shape of `GameDelegate` instead of inventing a bridge, so the vanilla movies
  work unchanged.
