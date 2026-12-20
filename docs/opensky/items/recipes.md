---
type: Subsystem
title: Recipes (COBJ) in OpenSky
description: How OpenSky decodes and indexes COBJ recipes, and the condition functions its
  evaluator covers.
tags: [format, plugin, records, crafting]
---

# Recipes

The `COBJ` layout and the vanilla census are on [the Skyrim page](../../skyrim/formats/recipes.md).

The store reads a missing `NAM1` count as 1. A field that is too short is counted as
malformed, and the rest of the recipe still decodes. A field that is too short in a `FURN`
`WBDT` is counted as malformed too, and the rest of the record still decodes.

## How OpenSky indexes recipes

The recipe store keeps the winning definition of each COBJ in load order. It answers two
questions from two indexes: which recipes a station offers (by workbench keyword), and which
recipes make an item (by created object). Each list is in load order. A plugin that overrides
a recipe moves it to its new keyword and drops it from the old one. Component targets stay as
resolved FormIDs. A `FLST` component expands through the form-list store into its items, and any
mix of them counts toward the component's count. A craft takes the items in the list's order.

## Confirmed on the real install

The store holds 1,385 recipes. No vanilla component is a `FLST` or an `LVLI`, so no shared
leveled-list store is needed for recipes.

The OpenSky condition evaluator has every function in the table of condition functions on the
Skyrim page. How a session evaluates them is on [crafting](crafting.md).
