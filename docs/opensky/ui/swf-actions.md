---
type: Subsystem
title: SWF actions in OpenSky
description: How OpenSky decodes ActionScript bytecode - the DOUBLE word order, lenient strings,
  event flags, and the census command.
tags: [format, swf, ui, actionscript, scaleform]
---

# SWF actions

The bytecode layout and the vanilla census are on [the Skyrim page](../../skyrim/formats/swf-actions.md).

The [AS2 runtime](as2-runtime.md) runs the bytecode.

A missing `ActionEndFlag` at the end is not an error, and bytes after one are ignored.

OpenSky reads two UI32 values of a DOUBLE and joins them high word first.

STRINGs decode leniently ([string decoding](../decisions/string-decoding.md)).

OpenSky keeps `AllEventFlags` as written, even when it does not match the handlers.

The vanilla bytecode census is measured with `openskycli swf action-sweep`.
