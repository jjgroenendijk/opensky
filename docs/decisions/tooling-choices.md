---
type: Decision
title: Tooling follows each tool's defaults
description: Build and test tooling uses each tool's own defaults and layout, one make target
  per product, checked-in settings, and no compatibility code for old layouts.
tags: [decision, tooling, build, testing]
---

# Tooling follows each tool's defaults

Glue around a tool breaks when the tool changes, and it is one more thing to learn. So the
build and test tooling stays as close to each tool's defaults as it can.

## Decision

- Pick the layout that lets each tool run on its defaults. The Swift package sits in `src/`,
  so Claude Code keeps its `.claude/worktrees/` and Xcode's file watcher never sees them,
  instead of a worktree hook or symlinks. Before you add a hook, a symlink, or a setting to
  work around a tool, check whether a layout change lets the default work, and read the
  tool's current docs before you say an option does not exist.
- One `make` target builds one product: `build-app`, `build-cli`, and `build-tests`. A target
  that built the app, the CLI, and every test bundle in one call ran for about 50 minutes
  once, and it is slow to retry and hard to reason about.
- Test runs use Xcode's own features: test plans, tags, and `xcodebuild` flags, with no
  script between `make` and `xcodebuild`. The one guard kept is the memory watchdog for the
  real-data plans. A change that seems to need a wrapper script looks for a plan, a
  configuration, or a flag first.
- Build settings are checked in, such as the signing identity, with a gitignored file to
  override them (`src/config/Build/Local.xcconfig`). No script detects a value per machine,
  because a detection that comes up empty fails quietly.
- A change to the layout or a cache location carries no migration code: delete the old cache
  and let it rebuild. Other branches and worktrees need no compatibility either.
