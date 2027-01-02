---
type: Tool
title: Run output layout and make prune
description: Where a script's transcripts, captures, and result bundles go - one
  timestamped run directory per run with a latest symlink - and how make prune deletes
  stale worktree caches and aged-out run output without touching sources.
tags: [tool, make, logs, disk, retention]
---

# Run output layout and make prune

The gitignored `.logs/` holds everything a run of the tooling produces: transcripts,
captures, and `.xcresult` bundles. It grows
without bound, which fills a disk mid-session: one build cache per linked worktree runs to
about ten gigabytes, and the worktree for a merged branch leaves its cache behind. The
convention below makes each run a single directory, and `make prune` deletes the runs and
caches nothing needs any more. The session-end hook in `.claude/settings.json` runs it when a
Claude Code session closes, so nobody has to remember it.

## The run directory convention

Every script that writes output a human reads later allocates one directory per run:

```text
.logs/<script>/<UTC timestamp>/          for example .logs/probe/<YYYYMMDDTHHMMSSZ>/
.logs/<script>/latest -> <UTC timestamp>
.logs/test-<PLAN>/<UTC timestamp>/test-<PLAN>.xcresult
```

Result bundles stay outside `src/`. Xcode watches the Swift package folder while it runs
tests, and a result bundle that grew inside it made Xcode resolve the package again in the
middle of the run, which crashed `xcodebuild test` with a `DVTInvalidation` assertion.
`.logs/` is at the repository root, outside the package folder.

The timestamp is `date -u +%Y%m%dT%H%M%SZ`, so directory names sort in time order — that
is how "newest run" and "older than the retention age" are both decided, without consulting
modification times that a backup or a copy can rewrite. `tools/run-dir.sh` creates the
directory, repoints `latest`, and prints the absolute path:

```sh
run_dir="$("$root/tools/run-dir.sh" probe)"   # under .logs/
```

Two rules follow from this and matter when adding a script:

* **Print the run directory.** A PR body links the run directory, not a loose file, so the
  whole evidence of one run travels together. Captures embed the user's game assets and
  stay gitignored (AGENTS.md "Legal and IP boundary"); the link is a local path.
* **A script that calls another script exports `OPENSKY_RUN_DIR`.** `tools/xcodebuild.sh`
  writes into that directory instead of opening its own, so a script keeps every
  transcript it starts in one place. A
  wrapper that does not export it gets a separate run directory per inner script, which is
  the thing this convention exists to avoid.

Collisions inside the same second get a `-1`, `-2` suffix rather than sharing a directory.
The allocation is a bare `mkdir` retried on failure, not a `[ -e ]` test followed by
`mkdir -p`. Creating a directory is atomic, so exactly one racing caller can
win a name; testing first and creating after lets two callers both see the name free and
both succeed, which hands them the same directory. That matters because concurrent runs in
one checkout are normal here — two agents running targeted tests can collide on
`one.xcresult`, and `xcodebuild` reports it as `Existing file at -resultBundlePath`, which
reads like a stale file rather than contention.

## Which scripts write where

| Producer | Run directory | Contents |
| --- | --- | --- |
| `make build-app`, `build-cli`, `build-tests`, `install` | `.logs/<target>/` | xcodebuild transcript, `.xcresult` |
| `make test PLAN=<plan>` | `.logs/test-<plan>/` | xcodebuild transcript, `.xcresult` |
| `make check`, `fix`, `format`, `lint` | `.logs/<target>/` | one log per check |
| `tools/probe.sh` | `.logs/probe/` | `probe.log` and every PNG the probe renders |
| `tools/vendor-astcenc.sh` | `.logs/vendor-astcenc/` | configure and build log, only when it actually builds |

`python3 tools/xcresult_summary.py <bundle>` prints a bundle's errors, warnings, and failed tests
again.

## make prune

```sh
make prune                          # retention 1 day
make prune ARGS=--dry-run           # print the plan, delete nothing
make prune ARGS='--days 7'          # keep a week
```

`tools/prune.sh` builds a plan, prints every entry with its size and the reason it is in
the plan, deletes them, and reports the space freed. Four rules produce the plan, and a fifth step runs
beside it:

1. **Stale worktree caches.** Every directory under the main checkout's
   `.claude/worktrees/` that `git worktree list --porcelain` no longer names loses its
   `DerivedData/`, `build/`, and `.logs/`, and every build tree under the main checkout's
   `.cache/Build/` whose checkout is not a live worktree goes too, as does every build tree left
   in `~/Library/Caches/OpenSky/` (the app's `AssetCache` there stays). This is the
   rule that frees gigabytes: removing a worktree often leaves the directory behind precisely
   because those trees are untracked, so git's own `worktree prune` never reaches them.
2. **`build/install`**, the private Release tree `make install` used before it started
   sharing the main derived-data cache.
3. **Aged-out runs** under `.logs/`: a run directory whose
   timestamp is older than the retention age goes, except that the newest run of each
   script is always kept, so `latest` still resolves after a prune. A `latest` symlink left
   dangling by a prune is removed.
4. **Pre-convention leftovers**: loose files directly under `.logs/` older than the
   retention age.
5. **Test defaults domains.** `tools/prune-test-defaults.sh` deletes the preference files
   unit tests left in `~/Library/Preferences/`. Removing a defaults domain leaves an empty
   plist, which `defaults domains` still lists; on 2026-12-12 there were about 23,000. Only
   the names tests used match, a test prefix with a UUID, so the app's own settings stay. It
   prints a count instead of a plan line each. Tests now take a `ScratchDefaults` from
   `OpenSkyFormatsTesting`, which deletes its domain and file when the test releases it.

## What prune will not touch

The plan is built from that fixed set of path shapes and nothing else — there is no
"delete everything untracked" rule, and no rule reaches a source directory. Every entry is
checked before deletion to sit inside this checkout, the worktree home, or the cache root, and the checkout
roots themselves are refused outright; a path that fails the check aborts the run instead
of being deleted. Sources, `src/config/Build/Local.xcconfig`, and the shared `src/.vendor/astcenc` prefix
are out of scope.

`make clean` remains the way to empty the current checkout: it deletes this checkout's
build tree and its SwiftPM `src/.build/` outright, whatever their age. The compilation cache stays,
unless `make clean ARGS=--deep` runs.
`prune` is for what no checkout owns any more. It keeps the app's asset cache, which shares
the cache root.
