---
type: Subsystem
title: GameDelegate bridge
description: "How a movie calls OpenSky and OpenSky calls a movie through GameDelegate, the invoke log, and what driving the vanilla menus showed."
tags: [engine, swf, actionscript, ui, scaleform]
---

# GameDelegate bridge

The movies' own GameDelegate code and the contents of the vanilla movies are on [the Skyrim
page](../../skyrim/ui/as2-game-delegate.md).

OpenSky uses the shape of `gfx.io.GameDelegate` instead of inventing a bridge, because the movies
are not modified and a different bridge would mean they call into nothing. The interpreter is on the
[AS2 runtime](as2-runtime.md) page. The engine does not rebuild the delegate. It supplies the two
ends the delegate reaches for.

## Movie to engine

`ExternalInterface.call` and `fscommand` are player built-ins, so the engine provides them, and
`GameDelegate.call` goes through the first. A registered Swift handler answers. An unregistered name
is a logged no-op and a tally entry, the rule the [AS2 scope
decision](../decisions/swf-as2-scope.md) set. `ExternalInterface` is installed both as a bare global
and as `flash.external.ExternalInterface`, because AS2 spells it both ways.

A response ID cannot be told from an ordinary argument by its shape, so the engine uses the
delegate's own bookkeeping. A handler's value goes back through `GameDelegate.receiveResponse(id,
value)`.

## Engine to movie

The engine calls a callback the movie registered with `addCallBack`, through `receiveCall`. A movie
with no delegate falls back to a function on the root clip, so the engine has one entry point either
way. A name neither answers is a tally entry and an unhandled log entry.

A call can name the path of a named instance: the instance is found, and the function runs with it
as `this`. A missing path is a counted miss and an unhandled call, not a crash.

## The invoke log

Both directions go into one log. Each entry has the direction, name, arguments, result, and whether
it was handled. At most 256 entries are kept, oldest dropped first, and the totals (all, unhandled,
dropped) keep counting. Each argument summary is cut to 240 characters. An object is summarized by
its kind, not walked, because the log must not depend on an object graph that may have cycles.

## What the vanilla movies showed

`openskycli swf action-run` brings one movie up, ticks it, and prints faults, missing names,
registered classes, callbacks, the invoke log, and the display tree. `--dump-class` prints a
registered class's constructor and prototype, and `--dump-proto` walks a node's whole prototype
chain ([CLI](../tools/cli.md)). All 53 vanilla movies bring up and tick with no fault and no
unimplemented opcode, and register 305 classes.

An unregistered GameDelegate name, such as `myLog`, is a tally entry and an unhandled invoke
log row. CLIK fields and globals a movie reads before it sets them, such as `onButtonLoad`, are
unset names, not missing ones ([AS2 runtime](as2-runtime.md#the-tally)). Menu data is
published only where a feature needs it.

### tweenmenu.swf

Every call is handled. The misses left are the
gamepad focus path (`getControllerFocusGroup`, `findFocus`, `getControllerMaskByFocusGroup`) and
one-shot `_global` guard reads (`gfx`, `Shared`, `Components`).

### startmenu.swf

OpenSky answers with no saves, so the list has no `$CONTINUE` and `$LOAD` is disabled.

The outbound side needs six names: `myLog`, `PlaySound`, `PlayOKSound`, `StartState`, and
`currentState` as delegate functions, and `gfxProcessSound` as a plain `_global` native. `myLog`
alone is called 24 times, all from the movie's own `DoInitAction` blocks. That is why the host can
register functions before bring-up.

### inventorymenu.swf

Until characters could be imported from other movies, the whole list subtree created nothing and the
movie had 11 nodes. The movie holds no category list, so the menu groups items by OpenSky's record
families ([inventory menu](inventory-menu.md#list-data)).

### quest_journal.swf

An AS2 class keeps its methods on a prototype, and a widget gets most of its contract from a base
class the movie never registers. No node dump reaches either, which is why the two dump options
exist.

A long journal paragraph overlaps the objective list below it ([journal](journal.md)).
