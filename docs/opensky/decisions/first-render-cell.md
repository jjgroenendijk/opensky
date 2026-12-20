---
type: Decision
title: First render cell — WhiterunExterior06
description: The default exterior cell for the CLI and first renders - probe criteria,
  candidate ranking, choice of Tamriel (6,-2) WhiterunExterior06.
tags: [decision, cell, rendering]
---

# First render cell

Which exterior cell to render first, and to use as the CLI default
(`src/Sources/OpenSkyCells/FirstRenderCell.swift`).

## Decision

Target = Tamriel worldspace, grid (6,-2), editorID `WhiterunExterior06`.

## Criteria

A recognizable textured cell with the smallest possible asset surface:

1. Small ref count (few draws, quick load).
2. Mostly STAT bases (the simplest base type to build).
3. Few distinct models (few NIF/DDS paths to validate).
4. Recognizable content.

## Probe

The probe, the ranked candidates, and the content of the chosen cell are on
[the Skyrim page](../../skyrim/world/first-render-cell.md).

## MODL path prefix (binds scene build)

Scene build / MeshLibrary must prepend `meshes\` before VFS lookup, because the STAT MODL
values carry no such prefix ([the probe finding](../../skyrim/world/first-render-cell.md#modl-path-prefix-probe-finding)).
