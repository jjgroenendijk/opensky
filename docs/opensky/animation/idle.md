---
type: Subsystem
title: Idle records reading
description: How OpenSky reads IDLE, ANIO and IDLM records and rebuilds the idle tree.
tags: [format, plugin, animation]
---

# Idle records reading

The fields of the records are on [the Skyrim page](../../skyrim/formats/idle.md).

An `IDLC` that differs from the `IDLA` length is tallied.

A child idle with no `DNAM` uses the file of its nearest ancestor that has one. This is
OpenSky's reading of the data; no spec states it.

## The tree

OpenSky rebuilds the tree once, when the store is built:

1. Each `AACT` action is a root node. Each idle goes under its parent. An idle whose
   parent is null, or names a record that is neither an idle nor an action, is a root.
   The second kind is also counted as an orphan.
2. Children of one parent are ordered by following the previous-sibling links from the sibling whose
   link is null. A group with more than one such start, or with a loop, is counted as a
   broken chain and keeps file order for the nodes the chain does not reach.
3. A node that no root reaches sits on or below a parent cycle. It is counted as
   unreachable. No walk follows a link twice, so a cycle never hangs.

The top idles are the root idles plus the children of each action. The store groups them
by action and by the `DATA` animation group section, and lists the idles
of an `IDLM` in `IDLA` order.
