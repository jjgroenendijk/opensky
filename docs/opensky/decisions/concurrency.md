---
type: Decision
title: Concurrency
description: Asset loading runs off the main actor and simulation stays on it - the isolation
  each subsystem uses, how loaded assets reach the frame loop, and the measurements behind it.
tags: [decision, concurrency, main-actor, streaming, audio, scripting, loading]
---

# Concurrency

Every package module except `OpenSkyCLIArguments` uses `defaultIsolation(MainActor.self)`. So all
code runs on the main actor unless it says otherwise. `OpenSkyCLIArguments` holds the `openskycli`
command declarations, which the argument parser needs nonisolated ([Swift Argument
Parser](swift-argument-parser.md)). This page splits the work into two kinds and gives
each kind its own default:

- **Loading** reads a file and decodes it: NIF, HKX, DDS, PEX, SWF, WAV, XWM, FUZ, and save
  files. Loading runs off the main actor by default.
- **Simulation** is the game rules, the coordinators, Papyrus, animation updates, and the render
  encode. Simulation runs on the main actor in a fixed order.

At 30 frames per second a frame is 33.33 ms. One read from an archive on an external disk, plus
a decode, can take a large part of that. A load that runs on the main actor the first time an
asset is needed makes a frame late, and the player sees a stutter (a hitch).

## Why loading is off the main actor by default

Large game engines, such as Unreal and Unity, load assets this way. The game thread asks for an
asset and gets a handle. A loader thread reads and decodes it. The game thread takes the
finished asset in a later frame. A synchronous load during gameplay counts as a bug there.

The old rule allowed a load on the main actor until a measurement showed a problem. A hitch from
a first-use load is rare and hard to measure, so such loads stayed on the main actor. The new
rule turns this around: a load stays on the main actor only with a written reason.

## Why simulation stays synchronous

Making the frame loop `async` would cause three problems:

- **Reentrancy.** Each `await` on the main actor lets other main-actor code run before the
  function goes on. Game state can change in the middle of an update. For example, an actor's
  health can change between the hit check and the damage step.
- **No fixed order.** Work that resumes after an `await` runs when the scheduler chooses. The same
  input then does not give the same result, so bugs do not repeat and tests become unreliable.
- **No gain.** The simulation is cheap. Papyrus takes 0.007 ms per frame on average and 0.465 ms
  at most. The audio tick takes 0.006 ms on average.

So no frame code uses `await`. Moving a simulation subsystem off the main actor still needs a
measurement.

## Three kinds of isolation

- **Main actor.** Simulation, the UI, and the drain of finished loads.
- **One serial worker with a `Mutex` mailbox.** Loading that runs during play, and long
  synchronous work that owns caches with no locks inside. One serial queue runs the work and owns
  the caches. Only values in a `Mutex` cross to the main actor. An actor is not used here, for the
  reasons in [cell streaming](../world/cell-streaming.md): the work has no `await` inside, and an
  actor would add `await` to the synchronous frame loop.
- **`@concurrent` function.** One-shot loading outside the frame loop, such as a record catalog
  or a save file. The function takes `Sendable` values and returns a `Sendable` value. A
  main-actor `Task` awaits it. The UI shows that the work is in progress.

No subsystem gets its own actor.

## How a loaded asset reaches the frame loop

A worker never calls into main-actor code. The main actor never waits for a worker.

1. **Request.** A coordinator on the main actor asks for an asset by path. The request carries
   only values, such as the path and a `WorldStateSnapshot`. The main actor posts the request and
   returns at once.
2. **Load.** The worker reads and decodes the file. It puts the result, or the error, into its
   `Mutex` mailbox. The result is a `nonisolated` `Sendable` value.
3. **Drain.** The frame tick drains the mailbox at one fixed point, for example
   `drainCompleted()` in `CellStreamer`. The drain takes what is there and never waits. So
   finished loads enter the simulation in a fixed place in the frame.

A framework callback on its own thread, such as an AVFAudio buffer completion, follows the same
rule. It sets a value behind a lock, and the main actor reads it on the next tick. A callback
that only sets one flag may instead hop with `Task { @MainActor in ... }`.

### Before the asset arrives

Every asynchronous load has a defined behavior for the frames before its result arrives. The
caller writes it down next to the request. Examples:

| Asset | Behavior until it arrives |
| --- | --- |
| Animation clip | The actor keeps its current pose or clip |
| Behavior clip | The graph runs on; the clip has no pose until it arrives, and then plays from its start |
| Sound | The sound starts one or more frames late |
| Menu movie | The menu opens when the movie is ready |
| Papyrus script | The event waits in the queue of that script instance |

A failed load is remembered, so the next request for the same path does not read the file again.

### Prefetch

A need that is known early is loaded early, with `prefetch` on the loader. A behaviour graph holds
the clip sets its actor needs ([loading](../animation/behavior-clips.md#loading)), combat prefetches
the hit reactions of an opponent, and the sky prefetches its cloud and moon textures. A prefetch
runs after every needed load. The cell build does not prefetch play-time assets: an NPC's clips and
scripts load at first use, after the cell is in.

### Tests

The loader is a port. A unit test passes a loader that finishes each request at once, so the
asset is ready at the next drain. The test stays deterministic.

## Decision per subsystem

The per-frame numbers come from the fly-path streaming gate (`FlyPathGateRealDataTests`) on a Debug
build, 3026 frames at 1280x720 across 35 cells of Tamriel (measured 2026-09-30). Debug is slower
than Release, so the numbers are an upper bound.

| Subsystem | Isolation | Reason |
| --- | --- | --- |
| Cell streaming (grid, scheduling, scene swap) | Main actor | Simulation. It decides what to build and swaps finished scenes into the renderer |
| Cell builds | Serial worker, `Mutex` mailbox | Collision: average 81 ms, maximum 949 ms per cell. Actors: average 336 ms, 95th percentile 1532 ms. Many frames each |
| Asset decode for cells (NIF, DDS, meshes, textures, collision) | Inside the cell build worker, fanned out on all cores but two | Loading. It fills the same caches as the cell build, so the workers only turn values into values. See [parallel decode](#parallel-decode-inside-a-cell-build) |
| Distant LOD and door transitions | Inside the cell build worker | Loading. Same caches and same queue as cell builds |
| Cell warm-up read hints | Serial worker of its own, four lanes | A read hint waits for its read when the pages are not in memory: about 780 ms per cold 3 by 3 block on the build thread. The hints touch only the file system and the files, never the build caches ([warm-up](../world/cell-streaming.md#warm-up)) |
| Animation clips, behavior graphs, camera tracks | Serial worker, `Mutex` mailbox | Loading during play |
| Player behavior graph clips | Serial worker, `Mutex` mailbox | Loading during play. The clip sets of the actor load ahead ([loading](../animation/behavior-clips.md#loading)) |
| Papyrus script files | Serial worker, `Mutex` mailbox | Loading during play |
| Audio file read and decode | Serial worker, `Mutex` state | Loading during play. Decoders are not `Sendable`, and AVFAudio calls back on its own threads. See [audio](../audio/audio.md) |
| Audio tick (volumes, retire, purge) | Main actor | Simulation. Average 0.006 ms, maximum 0.450 ms per frame |
| Script execution (Papyrus) | Main actor | Simulation. Native functions read and write main-actor game state synchronously |
| Menu movies (SWF) and fonts | Serial worker, `Mutex` mailbox | Loading when a menu opens |
| Frame profile writes | Serial worker of its own, utility priority, `Mutex` around the database | A batch of 30 frames goes to SQLite while the game runs. Its own queue, so a write never waits behind an asset load or delays one ([frame profiler](../tools/frame-profiler.md)) |
| Script log lines | Serial worker of its own, utility priority | A script can write many lines in one frame, and each line is a file write. Its own queue keeps the lines in order and never delays an asset load. Only the end of a session waits for it |
| Save, load, and the save list | `@concurrent` function | Loading after a user action. The encoder and decoder are pure |
| Preview catalog and detail | `@concurrent` function | Loading for `openskycli preview`. Hundreds of thousands of records. The detail builder sits in a `Mutex`, because its mesh and texture caches have no lock. Only the offscreen render of the picture runs on the main actor |
| Launch setup (locate the install, settings) | Main actor | Reads a few small files before the first frame |
| Clips of a paired idle, for the test for room | Main actor, once per clip | The attack press must know at once whether the pair has room, because a refused kill move becomes a normal swing in the same press. Only these clips are read there, and only when they are not loaded |
| Session start (renderer, game systems, first frame) | Main actor | Wires every system to the loaded data and starts the start-game quests before the first frame. 8.8 s in a Release build: renderer setup 2.4 s, game systems 6.4 s (`game state load` under other load, measured 2026-12-19). The launcher names both steps before they start, because it cannot redraw while they run |
| MetalFX scaler and frame interpolator build | `@concurrent` function | MetalFX compiles a model through the Neural Engine compiler: seconds the first time, and the service can stop answering. The frame draws at full size until the build lands ([upscaling](../rendering/upscaling.md#building-the-scaler)) |
| World data load (archives, record stores) | `@concurrent` function with one child task per stage | Loading before the game window opens. 19.3 s on the main thread in a Debug build (measured 2026-10-04). The launcher shows each stage |

## The shared play-time worker

Loads during play use three serial queues, so a long list of one kind does not hold up another:

- `nl.jjgroenendijk.opensky.assetload` holds the loads a frame needs, such as meshes and textures.
  One queue keeps these loads from competing with the cell build worker for cores.
- `nl.jjgroenendijk.opensky.assetload.clips` holds the clips of every actor and of the player. Their
  loaders share one order, because the game puts the clip sets of all actors in one order
  ([clip loading](../../skyrim/animation/clip-loading.md#when-an-actor-holds-them)).
- `nl.jjgroenendijk.opensky.assetload.background` holds behavior graph projects, effect graph
  projects, and effect nodes. It has a lower priority.

Inside one loader, and between the clip loaders, a load that something waits for runs first.
Loads on different queues have no order between them. Each loader keeps its finished values and its
failures on the main actor, and `GameSession.assetDrains` drains them all at the start of the world
update.

The cell build worker hands its scenes over in a checked `Mutex`, because `CellScene` is
`Sendable`. It owns the builder alone: the main actor reads a separate set of record stores
([cell streaming](../world/cell-streaming.md)).

The render encode grew with the loaded cells in the same run: 0.6 ms at the start and up to 24 ms
with 25 cells loaded. That is a data layout question for the per-frame profile, not a reason to
leave the main actor.

## Parallel decode inside a cell build

A cell build is one task on one serial queue. Before a build loads its assets, it decodes the
new ones on all cores but two with `ParallelDecode.map`, a wrapper around
`DispatchQueue.concurrentPerform`. Then the serial loads find the work done. Six steps fan out:

| Step | What the workers do |
| --- | --- |
| Static meshes | Read the cache layout for direct GPU loading, or the converted model, or read and parse the NIF |
| Textures of those meshes | Read the cache entry or the archive file, parse the DDS, and fill a new texture on the CPU |
| Collision | Read the converted collision model, or read and parse the NIF |
| Actor parts | Read and parse the NIF of each body part, attachment, head part, and face |
| Record indexes | Decode runs of 64 records of one type from one plugin, in that plugin's FormID scope |
| FormID indexes | Walk the record headers of one plugin, or of one part of a group over 4 MiB |

The record decode merges the runs in load order on the build thread, so a later plugin wins
as in the serial decode, whatever run finished first. The FormID index sorts its parts by
FormID and then by file offset, so the first record of a FormID wins, as in the serial walk.
`ParallelDecode` lives in `OpenSkyFormatsCore`, so the plugin readers can use it.

A generated terrain LOD block reads its land and land textures on the build thread, then
bakes its mesh and maps on a worker, because the bake is a pure function of those values.

An actor part decodes against the actor's skeleton, so only the file read and parse run
ahead. The build first resolves the look of every actor in the cell, then reads all their
part files at once, then assembles the actors in their old order.

The workers take `Sendable` values and return `Sendable` values. The rest stays on the build
thread:

- Every cache write of the mesh, texture, and collision libraries. The caches keep the
  one-thread rule, so no lock goes into them.
- The GPU buffer upload of a mesh, the direct GPU read queue, and the sparse texture of a
  streamed texture. Filling a plain texture with `replace(region:)` may run on a worker,
  because each worker fills its own new texture.
- The load phase recorder. It keeps one stack of open phases, so a worker reads through
  `GameFileSource.untimed`, and the build thread times the whole fan-out as one phase. An
  archive read inside a fan-out therefore counts in the `mesh`, `texture`, or `collision`
  phase, not in `archive`.

Archive reads are safe on several threads: the file system keeps its archive list in a
`Mutex`, and an archive is a `Sendable` value over mapped memory.

`concurrentPerform` returns only when every item is done, so no work outlives the build that started
it. It is a fork and join, not a pipeline: the build thread waits at each join. A `TaskGroup` would
need `await` inside the build, and the build is synchronous. The workers inherit the
`.userInitiated` priority of the build queue, so the main thread, at the higher `.userInteractive`
priority, wins a core when both want one. The build queue is not lower than that: at `.utility`,
other processes on a busy machine took the cores, and the player moved past the cells it waited for.
Priority alone did not keep the frames smooth: with a worker on every core, the 95th percentile
frame time of the benchmark tour rose by about 1 ms in two on/off pairs on an M1. So the fan-out
runs on two threads fewer than the machine has cores, and each worker takes the next item until none
is left. Fewer than four items run serially, because the fan-out then costs more than it saves.

The result does not depend on the fan-out: the serial loads make the same decisions in the
same order, and only the values they read come from a worker. The setting
`loading.parallelDecode` ("Decode assets on every core" on the launcher's Graphics page)
turns the fan-out off at the next world load, so a benchmark can compare both
(`openskycli benchmark --set loading.parallelDecode=off`).

## The world data load

The record stores are built once, before the game window opens. The launcher starts the load
with a main-actor `Task` and draws the stages. Stores that do not read each other build in
`async let` child tasks. The stores that are classes without `Sendable`, such as the sound
stores, build in the parent task while the children run. The session is not `Sendable`, so the
function returns it as a `sending` value: no other code holds it. Each stage reports its start
and end through a `@Sendable` closure into an `AsyncStream`, and a main-actor task reads that
stream. Cancel cancels the task. A stage that already runs finishes, and no new stage starts.

### Records decoded on first use

Some record data is read by few sessions, or only when a menu opens, such as the playable
races, the race menu's head parts, the map markers, and the System page's lists. Such data is
not decoded during the load. A `FirstUseValue` holds how to decode it, and the first read
decodes it on the reading thread and keeps it. Its value sits in a `Mutex`, so two first reads
at the same time decode it once. Example: the menu stage reads only the settings; the races
are decoded when the save list or the race menu first asks for a race.

Data that the first frame or a first message box needs stays in the load, because a decode on
the main actor at that moment shows as a stall.

## Rules for new code

- Do not read or decode a file on the main actor after the first frame. A load that must stay
  there needs a row in the table above with the reason.
- Do not use `await` in frame code. A loaded asset reaches the frame through a drain.
- Do not add `@unchecked Sendable`, `Task.detached`, `DispatchQueue.main`, or a semaphore.
- A new `DispatchQueue` needs a row in the table above. Prefer an existing worker over a new
  queue.
- Shared state off the main actor lives in a `Mutex`, so the compiler checks it.
- Data that crosses threads is a `nonisolated` `Sendable` value type.
- Work that fans out inside one build goes through `ParallelDecode.map`. A worker writes no
  cache and times no load phase.
- In a per-frame loop on the main actor, walk a list with a `for` loop, not with `map`,
  `filter`, `allSatisfy`, or `Optional.map`. The standard library is built in the Swift 5
  language mode, so Swift 6 adds a run-time executor check (`swift_task_isCurrentExecutor`) at the
  start of each main-actor closure passed to it. The check runs once per element: 2.7% of the
  main thread in `.logs/profile/20261114T174723Z`. A closure passed to a function of an OpenSky
  module gets no check, and neither does a `@Sendable` closure.

The structural rules (`tools/lint/syntax-rules.sh`) `unchecked_sendable`, `detached_task`, and
`main_queue_or_semaphore` fail the first three in `src/Sources/`. The rule
`new_dispatch_queue` fails a queue created outside the files that hold the queues in the
table above. A new queue adds its row here and its file to
that rule. Tests may still use a semaphore to hold a worker at a known point.
