---
type: Subsystem
title: Cell streaming
description: How the camera position picks a grid of exterior cells, how cells build on one
  serial queue and stream in and out with a per-frame limit, and how assets and memory stay
  bounded.
tags: [engine, world, streaming, esm, concurrency]
---

# Cell streaming

Streaming has two halves:

- The grid manager decides which cells the camera wants. It is a pure value type with no Metal,
  no files, and no concurrency, so it is tested without a renderer.
- The streamer builds those cells off the main thread and hands the finished scenes to the
  renderer.

## Cell coordinates

One exterior cell is 4096 world units. Cell `(x, y)` covers world X from `x * 4096` up to (not
including) `(x + 1) * 4096`, and the same for Y ([coordinates](../decisions/coordinates.md)).

The coordinate is the floor of `position / 4096`, rounding down, not toward zero. A camera at
X = -1 must land in cell -1, not cell 0. Rounding toward zero would put every position just below
zero in cell 0, which is wrong for the whole negative quarter of the world.

## The desired grid

`uGridsToLoad` in the `[General]` section of the Skyrim INI is the full side length of the grid.
It is always odd in the game, and 5 by default (<https://ck.uesp.net/wiki/UGridsToLoad>). The
grid manager stores the number of rings around the center instead: `(uGridsToLoad - 1) / 2`,
which is 2. So the desired grid is the `(2 * radius + 1)` squared cells around the center: 25
cells by default. An even side rounds down, so 6 loads the same grid as 5.

OpenSky reads the setting from the layered INI files, and the player can change it on the
Graphics page as "Full-detail cell grid" ([graphics options](graphics-options.md)). The
value is read when a game starts. OpenSky allows at most 10 rings, a 21 x 21 grid, so a typo cannot
ask for thousands of cells; this limit is OpenSky's own. The distant LOD starts past the same
radius, and sound sources are stopped one ring past it ([audio](audio.md)).

## Who owns the loaded set

The grid manager tracks only its center. It does not track which cells are loaded. Loads run in
the background, can finish in any order, and can fail. A manager that tracked "loaded" itself
would need confirm, cancel, and retry calls, and would drift from the truth the first time a load
failed quietly.

Instead, every frame the caller passes in its own loaded set with the camera position. The
manager moves the center if needed, computes the desired grid, and compares:

```text
loads   = desired - loaded
unloads = loaded - desired
```

A cell that failed, or is still building, is still missing from the loaded set, so it shows up
in `loads` again next frame. No separate retry path is needed.

## Hysteresis at cell borders

A camera moving back and forth over a border would change the center, and the whole grid, every
time it crossed. So a new center is accepted only once the camera is at least 128 units (about
1.8 m) past the border it crossed. This is checked per axis. A diagonal crossing needs the margin
on both axes. 128 units is small next to a 4096-unit cell, but larger than jitter. So a clear
crossing moves the center on the next frame, and noise does nothing.

## The streamer

The streamer owns the grid manager, the set of loaded cell scenes, a bookkeeping core, and a
build runner. Once per frame, the renderer calls it with the camera position. That is the
player's own view: while a dialogue, kill cam, or map camera holds the screen, the grid stays
where the player's view is. The world map camera stands far from the player and draws from LOD
([world map](world-map.md#world-map)), so it must not move the grid. It:

1. collects finished builds;
2. updates the grid around the camera, requesting new cells and dropping cells that left;
3. adds at most one finished cell to the scene;
4. gives the new combined scene to the renderer, if anything changed.

Every build request carries a world state snapshot, taken on the main thread when the request
is made. That snapshot is the only way changeable runtime state reaches the build queue. A change
to a cell already on screen queues a rebuild. The cell stays loaded and keeps drawing its old
scene until the rebuild arrives ([runtime state](runtime-state.md)).

## One serial queue, no locks

The cell builder and the mesh and texture libraries are classes with changeable caches and no
locks inside. They are confined to one serial dispatch queue. Every build runs there, one cell
at a time. The main thread never touches them. It only receives finished cell scenes, which are
values. Creating Metal buffers and textures on that queue is safe.

A queue was chosen over an actor:

- A serial queue runs one block to the end before the next. An actor pauses at every `await`, so
  two builds could interleave there, and the "one thread, no locks" rule of the caches would have
  to be checked again at each `await`. A build is synchronous CPU work and GPU uploads, with no
  `await` inside. So a queue fits exactly.
- The build call was already synchronous and throwing. Wrapping it in `queue.async` needs no
  change to the caches.

Only the result buffers, the set of pending coordinates, and the build counts cross between
threads. The runner keeps them in two `Mutex` values, so the compiler checks both. No lock goes
into the caches. The main thread collects results once per frame.

A finished `CellScene` is `Sendable`. Two kinds of objects make that true:

- **Shared GPU resources.** `RenderModel`, `RenderMaterial`, and `ActorAnimationClip` stay in
  the build caches and are also held by resident scenes. They are immutable after the build
  uploads them. Metal buffers and textures are safe to use from more than one thread, but the
  SDK does not mark them `Sendable` yet. The files that store them in a `Sendable` type write
  `@preconcurrency import Metal`.
- **Per-cell playback objects.** Bone palettes on `RenderMesh`, `ParticlePlayback`,
  `FaceMorphBuffer`, and the animation playbacks change every frame on the main actor. Each one
  keeps that state in a `Mutex`. Only the main actor takes these locks, so they never wait.

A streaming session has two halves, so the builder and the main actor share nothing mutable:

- **The build half.** `BuilderCellSceneProvider` holds only the builder and the worldspace. The
  runner takes it as a `sending` parameter and keeps it in a `Mutex`. Only the build queue takes
  that lock, so it never waits. After the hand-over no other code holds the builder.
- **The data half.** `WorldDataStores` holds the record stores the game systems read on the main
  actor, such as the dialogue, faction, and sound stores. The build queue never reads them.

`CellSession` carries the runner and the data half to the app. The compiler checks the split:
the runner is plain `Sendable`, and using the builder after the hand-over is a compile error.

## Scheduling

The streamer keeps its own list of wanted cells, ordered from the center out, with a fixed
tie-break. It gives the runner at most one cell at a time. A new center removes stale requests
from the list before any file is read. A finished result is collected and added before the next
request goes out. So the queue stays short, unloads run before the next build, and stale work
cannot pile up behind a slow read from an external disk.

The runner also removes duplicates: a coordinate stays pending until the main thread collects
its result, not only until the build returns.

## Warm-up

A cold build waits for the disk. The asset cache measurements show a texture batch takes
about 7 times longer cold than warm ([asset cache](asset-cache.md#measurements)). So before
each build, the streamer queues a warm-up of the next two requested cells on the build queue.
It runs before the build. The build queue reads those cells' records and works out the files
their models will load. It then asks the kernel to read them, and returns at once. The disk
reads them while the current cell builds, and the later build finds them in the page cache.

The files come from records, before any mesh is read, in the order the game queues them
([model texture hashes](../formats/records.md#model-texture-hashes)):

1. the textures a model's `MODT` names, found by their
   [resource IDs](../formats/bsa.md#resource-ids) in the archives;
2. for each addon node index, that node's textures, `MODS` texture sets, and model, unless the
   node is always loaded;
3. the textures of each `TXST` in the model's `MODS`;
4. the model file.

A file with a cache entry is read from the entry, and any other file from the archive or the
loose file. A whole file is asked for with `F_RDADVISE`, and an archive file's byte range with
`madvise(MADV_WILLNEED)`, because archives are mapped.

Both calls wait for the read when the pages are not in memory. On the build thread they cost
about 780 ms per cold 3 by 3 block, more than they saved. So the build thread only works out the
plan (about 6 ms per block), and a queue of its own sends the hints, four at a time
([concurrency](../decisions/concurrency.md#decision-per-subsystem)).

The resource ID index is built once, during the world load with the other first-use indexes.
It hashes each folder once and each file name once, one archive per core: about 165 ms for the
base game archives.

Measured with `openskycli load-pass --scene whiterun --evict --runs 2`, archives only, two
alternating pairs on 2026-12-09 (Release). Each cold pass loads the 3 by 3 Whiterun block and
its distant LOD:

| Warm-up | Cold total | Texture phase |
| --- | --- | --- |
| On | 3307 to 3393 ms | 360 to 389 ms |
| Off | 3535 to 3696 ms | 711 to 746 ms |

The cold total holds the index build, because each pass opens the archives anew.

The warm-up only gives hints. It makes no GPU resource and does not change the mesh or texture
library caches, so a build gives the same result with it on or off. A wrong hint costs one read.
Page cache pages are clean file memory, so they do not count in the physical footprint.

Each requested cell is warmed once. A cell leaves the warmed set when its build is queued, or
when it is no longer requested.

The game does more than this: it loads the textures in full when a reference's 3D load job
starts. OpenSky keeps loads inside the cell build, so only the disk read moves earlier.

The setting `loading.textureWarmup` turns it off ([benchmark](../tools/benchmark.md)). The
benchmark's load pass warms up the same way before each cell of its block, and
`openskycli load-pass` prints how many files its cold pass asked for.

## Empty and failed cells

The bookkeeping core has four sets: resident (built), in flight (building), void (no `CELL`
record), and failed (the build threw). The grid manager's loaded set is all four together.

Because void and failed cells count as loaded, the grid never asks for them again. Empty slots
are common at the edge of a worldspace, and would otherwise be built and fail every frame.

An unload removes the coordinate from every set, so a later visit builds it fresh. A result for
a coordinate that is no longer in flight (unloaded during the build, or a late duplicate) is
dropped as stale.

## One new cell per frame

Adding a cell rebuilds the combined render scene, so at most one cell that draws is added per
frame. Void, failed, and stale results are cheap and are all collected at once. So 25 finished
cells take at most 25 frames to appear. Because requests go center-out, the start cell builds
first.

## The first camera

Until the first cell that draws arrives, the streamer keeps the start cell as its center and
ignores the renderer's placeholder camera. That first cell places the camera to frame it. Later
scene changes never move the camera.

## Assets and unload

Each cell scene lists the mesh and texture cache keys it used. A cached mesh remembers its
texture keys, so a cache hit still marks every texture the new cell uses. Collision uses the same
mesh keys ([static collision](collision-world.md)).

On unload, the cell is removed first. Then the keys it used, minus the keys any loaded cell
still uses, are evicted on the build queue. Assets shared with a neighbor survive. A build that
became stale is never shown, and its keys take the same eviction path.

A renderer scene swap prepares every allocation that can fail before it changes live state. Old
allocations stay until the GPU frames that use them finish, so a quick A, B, C change cannot free
memory B still needs.

## Script lifetime

The streamer announces when a cell joins and leaves the world, so the
[Papyrus world runtime](papyrus-world.md) can follow cells without the streamer knowing
about it. The join event has a flag that is true only when the cell really joined, and false when a
cell that never left was only rebuilt. So a rebuild does not fire load events again. A scene with no
known `CELL` identity is never announced, because subscribers file script instances by it.

A ring swap can put many cells on screen in one frame. Their joins are queued, and one goes out
per frame, so no single frame pays for the scripts of every cell. The picture does not wait for
them. A cell that leaves before its join went out is never announced at all. A rebuild of a cell
whose join is still queued goes out at once, as a first join.

## Distant LOD and coverage

Once the whole near grid is settled, the same queue builds one [distant LOD](distant-lod.md)
scene. It comes last, so its many first-load assets cannot delay near cells.

Each ring is built to leave out a set of cells, its hidden cells, because full cells draw there.
Every cell is drawn either as a full cell or by the ring, never both and never neither:

- A finished cell goes live at once when the ring on screen and the ring being built both leave
  it out. A rebuild of a drawn cell is one example.
- Any other finished cell waits off screen. Its ring hides it, and both swap in together.
- A drawn cell the grid no longer wants stays on screen while a ring leaves it out. It goes when a
  ring that covers it swaps in.
- A cell not built yet, and a void or failed slot, keeps its LOD.

One ring builds at a time. The next one leaves out every drawn or waiting cell the grid wants. It is
requested when no cell build is queued, or at once when a waiting cell is next to the player's cell,
so that cell does not wait for the rest of the grid. A finished ring swaps in even when the player
has moved on since it was requested, because it still covers exactly the cells it leaves out.
Otherwise a player that keeps moving faster than one batch would get no new cell. Waiting cells the
ring being built leaves out are kept, even when the grid no longer wants them. Waiting cells keep
their assets from eviction until the swap.

A ring that fails or has no LOD swaps in as no ring: every waiting cell shows, and no LOD draws.

The build queue runs at the `userInitiated` priority. At `utility`, a busy machine gave the
builds so little time that the player passed the cells the builds were for.

## Changing worldspace

The exterior streams one worldspace at a time. The build half holds its editor ID, and every
built cell and LOD ring carries the worldspace it was built for. Three things change it:

- A teleport or fast travel into another worldspace calls `enterWorldspace`. The streamer
  queues the change on the build queue, so builds queued before it still finish in the old
  worldspace.
- A door whose destination sits in another worldspace switches the build half itself while it
  builds the destination. The streamer then resets its exterior when the transition arrives.
- A save restores its worldspace with the player place.

On a change the streamer drops every exterior cell, staged cell, pending result, and the LOD
ring, and centres a new grid on the destination. A result that arrives later from the old
worldspace is dropped, and its assets are released. `onWorldspaceChanged` tells the weather,
which picks a new weather from the new climate. The map and fast travel read the current
worldspace when they open.

A child worldspace takes some data from its parent, as its `PNAM` flags say
([world records](../formats/world-records.md)). WhiterunWorld draws Tamriel's distant LOD and
shows Tamriel's map.

## Interiors

A door transition uses the same serial runner ([interiors](interiors.md)). The exterior
stays on screen while the interior builds. Once the interior is ready, the grid stops: no new
requests, no LOD, no unloads. The exterior scene is kept to return to. Leaving through a door
builds or replaces the destination cell, moves the camera to the door's `XTEL` pose, and restarts
the grid.

## Actors

Actors are part of a cell, not a separate stream. The cell build resolves and builds its `ACHR`
records on the same queue ([actor resolution](actor-resolution.md)). So actors follow the
same rules as statics: their body and head keys are cell assets, and a body shared by two loaded
cells survives when one leaves. Skeletons are kept by the mesh library outside cell assets,
because they are small and shared by everyone.

`ACHR` records in the worldspace's persistent cell are placed in streamed cells by position.

Each cell counts its actors exactly: found = drawn + disabled + failed. Every failure has a
reason. The fly benchmark fails on any count that does not add up, or any failure with no reason.

## Memory

`Data(contentsOf:options: .mappedIfSafe)` may copy a file instead of mapping it, especially on an
external disk. The Skyrim archives are about 14.6 GiB, so copying them would fill memory before
any cell loads. Archives and plugins are opened with `.alwaysMapped`. They stay read-only, and
pages load only when touched.

Streaming reports the Darwin physical footprint (`task_vm_info.phys_footprint`), not the resident
set size. Real-data tests have two guards: sampling inside the process, and `tools/memguard.sh`
outside it, which reads the same number with `/usr/bin/footprint` and kills the process if
sampling stops ([testing](../testing.md)).

Limits: 2500 MB for the fly benchmark, 3.5 GiB inside a real-data test, 4 GiB for the outside
watchdog, and a final settled footprint below 1.6 times the start.

The fly benchmark cap is the worst measured peak plus a fifth. It was 1 GiB when streamed cells
held only terrain and static meshes. Actors, grass, rain, particles, and collision now stream
with them. Three Release runs on 2026-10-07 settled at 947 MB, 1016 to 1102 MB, and 1101 to
1219 MB per waypoint, and peaked at 1145, 1272, and 1267 MB. GPU memory (`IOAccelerator`) grew
from 242 MB to 728 MB of that during the flight (run `.logs/fly-footprint/20261007T021651Z`).
The GPU features and the record coverage added after that raised it again. A Debug run on
2026-10-13 went 1837, 2077, and 1944 MB per waypoint, and 1219 MB of a 1903 MB sample was GPU
memory (`.logs/fly-footprint/20261013T124032Z` and `20261013T124232Z`). The heap stayed near the
older runs, so the growth is GPU memory.
The 1.6 times plateau check still fails a footprint that keeps growing.

### Freed memory the allocator keeps

Each cell build allocates and frees a lot of small memory. The live data stays the same over a
session, but the default macOS allocator keeps freed pages. The footprint counts them, so it grew
with each visit to the same places.

A Release tour on 2026-11-15 visited Whiterun, the plains, and Dragonsreach twice in one session.
The malloc heap held 1022 MB of live data after one visit and 1024 MB after two. But the regions
`vmmap` lists as "Malloc Small (empty)" and "Malloc Large (empty)" grew from 13 MB to 629 MB, and
the footprint at the last scene grew from 3311 MB to 3825 MB
(`.logs/memory-growth/20261115T091203Z` and `20261115T101831Z`).

The app starts with `MallocSpaceEfficient=1` (`LSEnvironment` in the app's Info.plist). The
allocator then returns freed pages sooner. The same tour then ended at 2099 MB instead of
3447 MB, the scenes measured 2189 to 2487 MB instead of 2847 to 3825 MB, and the frame times did
not get worse (`.logs/memory-growth/20261115T103015Z-space-efficient`). macOS applies the setting
only when `open` or Finder starts the app. `openskycli game launch` and the benchmark use `open`.
An app started from Xcode runs without it.
