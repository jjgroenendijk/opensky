---
type: Tool
title: Benchmark tour
description: The one benchmark for load time, frame time, and GPU time - a camera tour through
  cities, wilderness, interiors, and DLC worlds in the live game window, how to run it from the
  launcher and the CLI, what each scene measures, and the result shape.
tags: [tool, performance, benchmark]
---

# Benchmark tour

The benchmark flies a camera through a fixed list of places in the live game window and
measures every frame. One tour serves the launcher, the CLI, and the agent socket, so their
numbers compare. A second benchmark definition would give numbers that do not compare, so
every performance change measures its win with this one.

## Run it

| From | How |
| --- | --- |
| Launcher | The Benchmark page: pick a length, then Run Benchmark. The page shows the newest result |
| CLI | `openskycli benchmark [--preset quick\|standard\|full]` opens the app hidden and muted, and waits for it to quit |
| Make | `make benchmark ARGS='--preset quick'` builds Release and keeps the output in `.logs/benchmark/` |
| Make, no build | `make benchmark ARGS='--no-build --preset quick'` runs the Release app that is already built |
| Running app | `openskycli game benchmark quick` starts the tour in the open game window |
| App flag | `OpenSky.app --benchmark-request '<json>'`; this is what `openskycli benchmark` passes |

A run writes `result.json` and `summary.txt` into its folder. The default folder is
`~/Library/Application Support/OpenSky/Benchmarks/<UTC time>Z/`; `--out <folder>` picks
another. The launcher and the Diagnostics page read the newest folder there.

CLI options:

| Option | What it does |
| --- | --- |
| `--preset` | `quick` (3 scenes), `standard` (every base-game scene), or `full` (DLC worlds too) |
| `--scenes a,b` | These scene ids only, in tour order; `--list` prints every id |
| `--set id=value,...` | Overrides player settings for this run only, comma-separated: `--set a=on,b=off` |
| `--no-overlay` | Starts with the readout hidden |
| `--capture <id>` | Writes a GPU trace (`.gputrace`) of that scene's first measured frame |
| `--screenshots` | Saves the window at the start, middle, and end of each shot as PNGs in the run folder |
| `--windowed` | Shows the tour in the window. By default the tour runs hidden: no window comes on the screen |
| `--full-screen` | Fills the screen for the tour; the window comes back after it |
| `--size WxH` | The frame size in pixels of a hidden or windowed run. A hidden run takes 1920x1080 by default; a windowed run keeps the window's size. A full-screen run takes the display's size and does not take this option |
| `--sound` | Plays the game's sound. By default the tour is muted |
| `--no-load-passes` | Skips the cold and warm load passes |
| `--evict` | Drops the game data and the asset cache from the page cache first, so the loads read from disk |
| `--keep-open` | Leaves the app open after the tour |
| `--app <path>` | Which `OpenSky.app` to open. The default is the app that holds the `openskycli` you run, else the one beside it in the build folder, else the installed one |

The CLI exits 1 when a scene fails, and such a result does not compare with a clean run.

`--set` takes the ids of the player settings catalog. A toggle takes `on` or `off`, a choice
takes its option text, and a number takes a number. For example:
`--set rendering.gpuCulling=off`, `--set rendering.renderScale=67%`,
`--set rendering.meshShaderGrass=on`, `--set assetOptimisation.directLoad=off`. The override
lives only in the app's memory and is never saved. A setting therefore compares on and off
with one build: `make benchmark ARGS='--set loading.parallelDecode=on'`, then
`make benchmark ARGS='--no-build --set loading.parallelDecode=off'`.

`--evict` uses `msync` with `MS_INVALIDATE`, the method of `vmtouch -e`, and needs no `sudo`.

## While it runs

A run from the CLI, from `make benchmark`, from `make profile`, or from `game benchmark` is
hidden and muted unless it asks otherwise, so a person can keep working at the machine.
The launcher page shows the tour full screen by default, because a person pressed the
button there; its Display menu picks Full screen, Window, or Hidden, its Resolution menu picks the frame
size of a hidden or windowed run, and "Play sound" turns the sound on.

| Display | What happens |
| --- | --- |
| Hidden | The game window never comes on the screen. An open window leaves the screen and comes back after the tour. `openskycli benchmark` opens the app with `open -g`, and the app runs without a Dock icon, so the app in front keeps the focus |
| Window | The tour draws in the game window. `--size` sets its size for the run |
| Full screen | The window fills the screen for the tour and comes back after it. A window that was already full screen stays so |

The tour draws with no frame cap. For the whole run the app stops the view's own timer, which
paces to the display, and draws the next frame as soon as the last one is encoded. It also turns
off display sync on the layer, so a present does not wait for the screen, and it ignores the
frame rate cap setting. A frame then waits only for a free frame slot on the GPU. Frames per
second show what the engine can do, not the display's refresh rate. The world still steps by a
fixed 1/60 s each frame, so a faster run plays the same shots in less wall time.

This is the same hidden or on the screen: `MTKView` keeps drawing in a window that is not on the
screen, and its drawables come back without a wait. The app holds a `ProcessInfo` activity for
the whole tour, so App Nap does not slow a run in the background. Runs before this change were
capped at 60 frames per second, so their frame rates do not compare with newer runs; their CPU
and GPU times do.

A run from the CLI also keeps the Mac and its display awake until the tour ends, because a
sleeping display stops the frame loop. A watchdog ends the app when the tour has not started
10 minutes after launch, or when the GPU drew no frame for 4 minutes, such as when its queue
is stuck. The CLI then reports that the app wrote no result, and the `Benchmark` log
category of the app says why.

The frame size is written in the result as `frameWidth` and `frameHeight`. A hidden run and
a windowed run with the same `--size` therefore compare.

Muting silences only the output mixer. Every sound still starts and mixes, so the `audio`
CPU phase costs the same with and without sound. The result writes `display` and
`audioMuted`, and the summary prints them on its `Display:` line.

The Play window gets a toolbar with two buttons for the length of the run. The overlay
button shows or hides the readout: the scene, its number, its progress, and the frame rate.
The stop button ends the tour and keeps the scenes measured so far; the result then says
`stopped`. The Developer window keeps both buttons in its own toolbar.

The tour takes over the game for its length. It switches to fly mode, freezes the game
clock, hides the in-game HUD, and steps the world by a fixed 1/60 s each frame. At the end it
gives back the movement mode, the clock, the HUD, the camera, and the weather.

## The scenes

Each scene has a place, a time of day, a weather, and a camera shot. A scene with no weather
of its own drops the weather the scene before it forced, and shows the weather its place
picks. Each shot runs 16 s, so every scene weighs the same in the tour total. Four shot kinds
give different loads:

- `dolly`: the eye follows a spline and looks along a second spline, as through a street.
- `orbit`: a circle around a point, so the view sweeps the whole area.
- `flyover`: a straight, fast flight that streams cells in on the way.
- `pan`: the eye stands still and turns. Interiors use it.

| Group | Scenes |
| --- | --- |
| Cities | Whiterun, Solitude, Riften, Markarth, Windhelm |
| Wilderness | Whiterun plains, Rift forest, Falkreath pines, Throat of the World, Hjaalmarch marsh, Winterhold coast, Blackreach |
| Interiors | Dragonsreach, Bleak Falls Barrow, Mzinchaleft, Blue Palace, Ragged Flagon |
| DLC worlds | Forgotten Vale, Soul Cairn (Dawnguard); Raven Rock, Tel Mithryn (Dragonborn) |

The quick preset takes one scene each of a city, the wilderness, and an interior.

A DLC scene names the plugin it needs. When the load order lacks it, the scene is `skipped`
with a note, and the result still compares. The positions come from the install's map
markers and cell lists, read with `openskycli record show` and `openskycli cell --refs`
(`--cell <editorID>` lists an interior). An exterior shot's points are offsets from the
ground under the scene's position. Solitude and Windhelm stand on meshes, and their cells
hide the terrain under them, so no ground sample exists there. Those scenes give a street
height instead, read from the `cell --refs` positions of doors and floors. An interior
shot's points are cell coordinates in the cell's main room, because the door often opens
into a side passage.

The origin is taken again once streaming settles, because at arrival the ground under it
may not be resident yet.

An exterior eye stays at least 300 units above the ground. It also keeps an 80-unit sphere clear
of static collision, such as rocks, walls, and roofs, by rising in 100-unit steps. A sphere deep
inside a large rock touches no triangle, so the eye also rises while the line from its last
position to the next one hits collision. It keeps 600 units of open view along its level look
direction, so a shot does not end against a cliff. These checks also run on the path 2 s
ahead, so a flight climbs before a hill or a rock instead of cutting into it. The camera rises
smoothly and sinks back slowly. Interior shots get none of this, because a rising eye would
go through the ceiling; they are placed by hand. Tree crowns have no collision, so a
shot over a forest is written high enough to clear them. The tour hides the HUD on every frame,
because a loading screen shows it again when it ends.

## What a scene measures

Every scene runs the same steps:

1. Arrival: the camera teleports to the place, and the time until streaming is done counts
   as `arrivalMS`. Streaming is done when no cell is in flight, queued, or waiting to finish.
   Its cell builds split into load phases (below). An arrival that takes over 150 s fails.
2. Warm-up: 120 frames at the first pose of the shot, so first uploads and pipeline creation
   do not land in the measured frames. Settling has its own 45 s limit.
3. Measuring: the shot plays, one 1/60 s step a frame. Every frame is recorded.

Per scene the result holds:

- `frameTime` and `gpuTime`: average, 95th and 99th percentile, the worst frame, and the 1%
  low frame rate. GPU time is the time between Metal's start and end of each frame's command
  buffer, so it leaves out the CPU encode and the wait.
- `passes`: GPU time per pass, read from Metal counter heaps. Apple GPUs run the draws of one
  render encoder together, tile by tile, so a timestamp inside an encoder does not split its
  time. On an M1, marks inside the scene encoder put almost the whole pass on the first mark.
  The timer therefore marks only the boundaries between encoders, and the main pass is split
  where it already changes encoder:

  | Pass | GPU work |
  | --- | --- |
  | `setup` | Texture streaming and the ray-traced shadow build |
  | `shadows` | The sun cascades, focus shadows, point-light faces, and the rain view |
  | `opaque` | The main pass up to the scene depth copy: sky, opaque geometry, decals, grass |
  | `world` | Water, blended geometry, refraction, and particles |
  | `postCopy` to `screenBlur` | The steps of the image space chain, one pass each, such as `ambientOcclusion`, `reflection`, `depthOfField`, and `bloom` ([the full list](frame-profiler.md#the-stages)). A step that is off does not appear |
  | `imageSpace` | The image space composite, when it needs its own encoder |
  | `reactiveMask` | The temporal scaler's reactive mask: the held-out surfaces and the particles |
  | `upscale` | Motion vectors, the scaler, the thin-feature hold, and the interpolated frame |
  | `overlays` | Screen blood, the HUD, and the UI after upscaling |

  A pass whose split does not happen in a frame adds its time to the pass before it. Without
  water depth or refraction, `opaque` holds the whole world. For the cost of one layer inside
  a pass, compare two runs with that layer off, or read a `--capture` trace in Xcode.
- `cpu`: CPU time per subsystem: `simulation`, `animation`, `shadows`, `encode`, `scripts`,
  and `audio`. Each is read from the frame before.
- the average draw calls and drawn instances. Two runs with different counts drew different
  views.
- `gpuMemory`: memory read just before and just after the shot. `totalMB` is everything
  the Metal device allocated. `renderTargetMB`, `textureMB`, and `bufferMB` split the
  allocations in the residency set, and `residentCount` counts them. `processMB` is the
  app's physical footprint, CPU memory included. A read walks every resident allocation and
  can take over 100 ms in a large world, so it never runs inside a measured frame. The
  summary line shows `totalMB` at the end of the shot, so a tour that never frees memory
  shows a rising number.
- `gpuFaults`: only when a frame left no GPU time. `failedCommits` counts command buffers
  whose commit feedback held an error, with the newest one in `lastFailure`.
  `skippedFrames` counts frames the renderer did not encode, because the GPU had not
  finished the slot's frame from three frames before. A scene with frames but no GPU time
  gets a note with both counts.

The whole tour also gets a `frameTime` and `gpuTime` over every measured frame.

Each scene is an `OSSignposter` interval in the `Benchmark` category, so an Instruments trace
shows where each scene starts and ends. `make profile` records one
([testing](../testing.md), Profiling).

## Load time

A run from the CLI or the app flag times the app's own start: from the kernel's process
start until the world is ready (`processToWorldReadyMS`), each world load stage, and the
session start phases. A launcher run starts in a process that is already running, so it has
no app start.

`phases` cuts `processToWorldReadyMS` at each start step. The phases follow each other, so they
add up to the whole time, and the summary prints them on its `App start phases` line:

| Phase | From | Until |
| --- | --- | --- |
| `beforeMain` | The kernel's process start | The app's `main` starts: loading the executable and its libraries |
| `appLaunch` | `main` | AppKit has finished its launch |
| `beforeWorldLoad` | The launch | The world data load starts |
| `worldLoad` | The load start | The load end |
| `beforeSession` | The load end | The session start, such as making the game window |
| `session` | The session start | The first frame is drawn |
| `startArea` | The first frame | The world is ready: the start area streamed in behind the loading screen |

A phase whose end mark is missing is left out, and the next phase starts where the one before
it ended.

Before the first scene, unless `--no-load-passes` is given, a new cell builder with empty
caches builds the first scene's cells twice off screen: once cold, then again warm with its
caches full. An exterior builds the 3 by 3 block around its origin and its distant LOD. The
live streamer is not touched. A cold load here means cold OpenSky caches. The operating
system may still hold the archive bytes from an earlier run; `--evict` drops them. This
builder reads no asset cache, only the archives, so its cold pass is the load before the
cache is built. An arrival reads the asset cache, which is often on another disk than the
game; `--evict` drops both. The passes run while the game streams in its own first cells,
so both share the cores and the disks. `openskycli load-pass` runs the same passes without the
app, for a measurement of the builds alone.

### Load phases

Each load pass, and each arrival, splits its time into phases. A phase counts only its own
time. A mesh load that reads an archive gives the read to `archive`, and the rest to `mesh`.
A read inside a parallel decode stays in that decode's phase, because several workers read at
once ([concurrency](../decisions/concurrency.md#parallel-decode-inside-a-cell-build)).

| Phase | What it holds |
| --- | --- |
| `archive` | Reading loose files and archive entries, decompression included |
| `texture` | DDS parsing and the GPU texture upload |
| `mesh` | NIF parsing, flattening, and GPU buffer building, terrain included |
| `collision` | Static collision, trigger volumes, and dynamic bodies |
| `gpuRead` | Waiting at the end of a build for its direct GPU reads ([asset cache](../core/asset-cache.md#direct-gpu-loading)). A result from before this phase has no `gpuReadMS` |
| `recordIndex` | First-use record indexes: the load order's FormID index, and the index of each record type a build reads (`STAT`, `TXST`, `LIGH`, `WRLD`, and so on) |
| `actorIndex` | First-use actor indexes: the template and look resolvers over `NPC_`, `RACE`, `ARMO`, and their lists |
| `cellLookup` | First-use cell lookups: a worldspace's exterior cells by grid, and its persistent references |
| `lodBrightness` | Fitting a worldspace's terrain LOD brightness curve from sampled cells ([LOD shading](../rendering/lod-shading.md)) |
| `resourceIndex` | Indexing every archive file by its resource ID, on first use ([BSA](../../skyrim/formats/bsa.md#resource-ids)) |
| `warmup` | Working out the files of the next cells and asking the disk for them ([cell streaming](../world/cell-streaming.md#warm-up)) |
| `other` | Everything else: per-cell record decoding, actors, lighting, setup |

The four first-use phases run once per builder, so a warm pass shows them near zero. A result
from before them has none of their fields.

### Load optimisation switches

Each load-time optimisation has a `loading.*` player setting, on by default, and a checkbox
under Loading on the launcher's Graphics page. The app reads them at each world load, so one
build can measure each optimisation on and off. `openskycli load-pass --off <names>` turns
them off for one run, and `--off all` turns all of them off. Its `setup ms` column is the time
before the cold pass, which holds the index builds that `prebuildIndexes` moves there.

| Setting | What it does |
| --- | --- |
| `loading.pluginReadAhead` | Opening a plugin asks the kernel to read the whole file ahead |
| `loading.archiveReadAhead` | An archive read asks for the entry's whole byte range at once |
| `loading.parallelRecords` | The records of one type decode on every core, then merge in load order |
| `loading.parallelFormIDIndex` | Each plugin's FormID index, and each large group in it, builds on its own core |
| `loading.prebuildIndexes` | The cell builder builds its record and actor indexes during the world load |
| `loading.recordIndexCache` | Each plugin's FormID index is saved in the asset cache and read back while the plugin is unchanged |
| `loading.textureWarmup` | Before a cell builds, the files of the next two requested cells start reading into the page cache ([cell streaming](../world/cell-streaming.md#warm-up)) |

Every switch gives the same result as the path it replaces; only the time changes. The
parallel paths merge in load order, so a later plugin still wins.

A cell builder reports phases when a `LoadPhaseRecorder` is attached to it and its file
source is wrapped in `PhaseTimedFileSource`. Normal play attaches none and pays one nil check
per asset load. The app attaches one only when a tour will run.

## The result

`BenchmarkTourResult` is the one result shape. The JSON has sorted keys and ISO 8601 dates,
so two results diff line by line. It holds the machine, the build configuration, the preset,
the frame size, every setting that differs from its default, the overrides, the app start,
the cold and warm load, each scene, and the tour totals.

`isComparable` is true when no scene failed, the tour was not stopped, it wrote no screenshot,
and every load built.
Compare only two comparable runs on the same machine, preset, and build configuration. A
Debug build is much slower, and the result says which build ran it.

`schemaVersion` changes when a field changes meaning or goes away. A new field is optional,
so an older result still decodes. Version 2 is the tour; version 1 results do not decode.

## Screenshots

`--screenshots` (or "Save screenshots" on the launcher page) writes
`<number>-<scene id>-start.png`, `-middle.png`, and `-end.png` into the run folder, from the
frame the window presents. They show whether a shot frames its place. Writing a PNG takes
main-actor time inside the measured frames, so such a run is not comparable. The PNGs embed
game assets, so keep them in `.logs/` or the default folder and never commit them.

## GPU capture

`--capture <id>` sets `MTL_CAPTURE_ENABLED=1` for the app, because Metal allows a
programmatic capture only with it. The trace lands in the run folder as `<id>.gputrace`.
It embeds game assets, so keep it in `.logs/` or the default folder and never commit it.

## Where the code lives

`BenchmarkTourCoordinator` in `OpenSkyWorld` holds the tour rules: the phases, the timeouts,
the skipped scenes, and the result. It talks to the game through the `BenchmarkTourWorld`
port, so `BenchmarkTourCoordinatorTests` runs a whole tour against a fake world. The app's
`BenchmarkWorldAdapter` is the live game window behind that port.

The old fixed-path gates for streaming, walking, and sustained frame time are now real-data
tests: `FlyPathGateRealDataTests`, `WalkPathGateRealDataTests`, and
`SustainedRenderGateRealDataTests`. `make test PLAN=Perf` runs them.
