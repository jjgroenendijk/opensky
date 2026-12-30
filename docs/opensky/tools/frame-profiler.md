---
type: Tool
title: Frame profiler
description: The built-in frame profiler - how to record a live session to SQLite from the
  launcher or openskycli, which stages it times, the database layout, and how to read
  and compare recordings with openskycli profile.
tags: [tool, performance, profiling, sqlite]
---

# Frame profiler

The frame profiler records where each frame of a live session spends its time. It needs no
outside tool such as `sample` or Instruments. Each recording is one SQLite file, so two runs
can be compared, before and after a change.

For each frame it stores:

- the time from the previous frame's start (the frame time), the main-thread time of the
  frame, and the GPU time Metal reported;
- the main-thread time of each engine stage, with the number of times the stage ran;
- the GPU time of each render pass;
- the game context: game days passed, the worldspace, the cell, the camera position, and the
  stage of the running main quest.

SQLite ships with macOS, so the profiler needs no new dependency.

## Record

| From | How |
| --- | --- |
| Settings page | "Record frame profile" in the Developer group (shown with "Show details"). It is the player setting `developer.frameProfiler`, off by default. On starts a recording of the running game, and of each game that starts while it stays on. Off stops it |
| Diagnostics page | The same "Record frame profile" switch, a line with the newest recording, and "Open Recordings", which shows that recording in the Finder |
| CLI | `openskycli game debug profile on [--out <file>]` starts, `openskycli game debug profile off` stops |
| State | `openskycli game state profile` answers `recording`, `path`, `frames`, and `stages` |

A recording from the CLI goes to `.logs/frame-profile/<UTC time>/profile.sqlite` in the
checkout the command runs in, unless `--out` names a new file. The app cannot know a
checkout, so a recording from the launcher goes to
`~/Library/Logs/OpenSky/frame-profile/<UTC time>/profile.sqlite`. The `off` reply and
`state profile` both give the path. A file that exists already is never overwritten.

Example, for the opening cart ride:

```sh
openskycli game launch --app /Applications/OpenSky.app
openskycli game debug profile on
# ... let the cart ride play ...
openskycli game debug profile off
openskycli profile report .logs/frame-profile/latest/profile.sqlite --quest MQ101
```

## Record a fixed start

`openskycli profile record` makes a recording that a later run can repeat, for a before
and after pair. It opens the app in a window, starts a new game, and waits until the loading
cover and any screen fade lift. The cart ride opens on a black fade of about 20 seconds.
It then pauses the game and steps every frame at 1/60 s of game time: first the warm-up
frames, then the recorded ones. So two runs record the same game moments, whatever each
frame costs on the machine. Last, it saves the frame on screen as `frame.png`, beside
`profile.sqlite`, and quits the app.

| Option | What it does |
| --- | --- |
| none | Picks New on the title menu, even when a save exists: the opening cart ride, `MQ101` |
| `--at <start>` | Starts at a place, as `game debug newgame --at` takes it, without the race menu. Example: `cell:RiftenRaggedFlagon` |
| `--frames <n>` | Frames to record, 600 by default |
| `--warm-up <n>` | Frames to step after the load and before the recording, 60 by default |
| `--set <id=value,...>` | Player settings for this run only, as `game debug setting` takes them |
| `--out <dir>` | A new folder for the two files. Default: `.logs/profile-record/<UTC time>/` |
| `--hidden` | Keeps the window off the screen |
| `--keep-open` | Leaves the app open |

Example, a setting off and on:

```sh
openskycli profile record --out .logs/ao-off --set graphics.bSAOEnable=off
openskycli profile record --out .logs/ao-on --set graphics.bSAOEnable=on
openskycli profile compare .logs/ao-off/profile.sqlite .logs/ao-on/profile.sqlite
```

## The stages

A stage is a named span of main-thread work. A stage that runs inside another one is stored
under it, as a path such as `simulation/frameSteps/streaming/physics`. Its parent's total
holds it, so the report can give each stage's own time and the own times add up to the
frame.

| Stage | What runs in it |
| --- | --- |
| `pacing` | The frame rate cap's wait |
| `simulation` | The game side of the frame, everything below |
| `simulation/camera` | Player movement and the camera |
| `simulation/frameSteps/<step>` | Each step of the frame hook, named after its `FrameStep` case, such as `streaming`, `melee`, or `hud` |
| `.../streaming/collectBuilds`, `integrate`, `dispatchBuilds` | Cell streaming: finished builds, the grid move and scene merge, and the next build |
| `.../streaming/doorTransition`, `interior` | A load door's cell change, and the frame's work inside an interior |
| `.../streaming/crosshairPick` | The crosshair pick and its activation |
| `.../streaming/triggers` | Trigger volumes and automatic doors |
| `.../streaming/physics`, `npcMovement`, `navigation` | The physics step, actor movement, and path searches |
| `simulation/gameClock` | The game clock |
| `simulation/worldSim/assetDrains/<drain>` | Loader results entering the game, one per `AssetDrain` case |
| `simulation/worldSim/worldTick/<step>` | Each world tick step, one per `WorldTickStep` case, such as `scripts`, `packages`, or `actorGraphs` |
| `simulation/weather`, `simulation/frameInput` | Weather and the render input |
| `adoptFrameInput`, `animation`, `particles` | The renderer's own frame steps |
| `audio` | The listener and the sound mix |
| `drawableWait`, `frameSlotWait` | Waiting for a drawable and for a free frame slot |
| `encodeSetup`, `encodeShadows`, `encodeScene` | Encoding the frame's GPU work |
| `commit`, `present` | Handing the frame to the GPU and the display |
| `purgeResources` | Freeing the GPU resources that no frame uses any more |
| `(untimed)` | Report only: frame time that no stage measured |

A frame hook step registered later gets its own stage with no other change, because the
frame schedule times every step by its phase name.

The GPU stages hang under one `gpu` root, one per `GPUPass`. The pass timer reads a frame's pass
times a few frames after it ran, so a GPU stage belongs to a frame a few frames back. The same holds
for the frame's GPU time. The main pass splits into `opaque`,
`snowSubsurface`, `motion`, `ambientOcclusion`, `ambientOcclusionBlur`, and `world`. The image-space
pass splits into `postCopy`, `volumetricLight`, `postSurface`, `indirectLight`, `indirectLightBlur`,
`reflection`, `volumetricLightApply`, `volumetricLightBlur`, `imageFlare`, `depthOfField`, `bloom`,
`screenBlur`, and the composite, `imageSpace`; a step that is off does not appear. A benchmark tour
that ends while a recording runs turns the pass timer off, and the GPU stages stop until the next
recording.

## Cost

While off, each stage is one branch. While on, each stage reads the clock twice and looks
its name up in a table. The frames go to the database in batches of 30, on a queue of their
own. The main quest is looked up once every 30 frames, because it walks every running
quest.

A perf gate (`make test PLAN=Perf`) keeps a recorded frame of 100 stages under 2% of a
60 fps frame (333 µs), on optimised code. A benchmark tour run with recording off and then
on cannot show this cost: on a machine with other work, the frame time of one scene moves by
more than 10% between two tours.

## The database

| Table | Columns |
| --- | --- |
| `recording` | `key`, `value`: `schema`, `started`, `app`, `dataRoot` |
| `stage` | `id`, `parent` (null at the root), `name`, `lane` (`main` or `gpu`) |
| `frame` | `frame` (from 0 in the recording), `render_frame`, `start_ms`, `interval_ms`, `cpu_ms`, `gpu_ms`, `game_days`, `worldspace`, `cell`, `x`, `y`, `z`, `quest`, `quest_stage` |
| `sample` | `frame`, `stage`, `ms`, `calls` |

The quest is the running main quest (`QUST DNAM` type 1) that the journal shows, else the one
with the highest stage. An interior frame has no worldspace, and its cell is the cell's name;
an exterior frame's cell is its grid, `x,y`.

A query can go past the report. The ten slowest frames and where they were:

```sql
SELECT frame, interval_ms, cell, quest, quest_stage FROM frame
ORDER BY interval_ms DESC LIMIT 10;
```

## Read a recording

| Command | Prints |
| --- | --- |
| `openskycli profile report <file>` | The frame, CPU, and GPU time, the top main-thread stages by own time, the top GPU passes, and each main quest stage the recording passed with its frames |
| `openskycli profile compare <base> <other>` | Both headers, then the stages whose own time changed most, with both values and the change |

Both take `--frames first-last`, `--quest <id>`, `--quest-stage <n>`, and `--top <n>`
(default 20). Each row is in milliseconds per covered frame: `own` without the stages inside
it, `total` with them, `calls` per frame, and `share`, the own time over the mean frame
time of its lane.
