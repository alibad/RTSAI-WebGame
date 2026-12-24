# Memory and drawing budget

Measured on 13 October 2026 with the live build (RTX 5090, 1080p, Chromium, three Saudi Arabia vs Iran skirmishes in a
row), before and after the fixes below.

| | Before | After |
|---|---|---|
| Sprite sheets on the GPU, matches 1 / 2 / 3 | 34 / 65 / 96 (592 MB / 1.09 GB / 1.58 GB) | 34 / 35 / 36 (447–479 MB) |
| Chrome's GPU memory, matches 1 / 2 / 3 | 0.9 / 1.54 / 2.17 GB | about 0.4 GB, flat |
| Left on the GPU after leaving a match | 31 sheets (496 MB) | 1 sheet per match played (16 MB, see below) |
| Frames drawn in a match (144 Hz screen) | 144 a second | 60 a second |
| Frames drawn behind the menus | 144 a second (the last battlefield, hidden) | none |

With Chrome's graphics acceleration off, WebGL is drawn on the CPU (WARP). There a match cost about 13.5 of 24 cores
before the fixes and about 8.3 after. An endlessly drifting menu backdrop alone cost about 8 cores there (about a quarter
of a core with the GPU): the backdrops now push in once and stay still, and `gpu.ts` tells players whose browser draws
without the GPU how to turn acceleration on.

## Rules the code now follows

- **Restored sprite sheets are freed with their map.** Sheets restored from the prebaked sprite cache
  (`SpriteStore.TryRestore`) belong to no `SheetBuilder`, so `SpriteCache.Dispose` never frees them. `SpriteStore`
  keeps them per cache, and `SimHost` releases them wherever a map is disposed (`DisposeMap` when another map is
  prepared, and `EndGame`). The page then deletes their GPU textures.
- **Texture ids are never reused.** The renderer remembers freed ids: a late upload for one is dropped (a sheet still
  downloading when its map went away). `SpriteBake.forget` also stops fetching it.
- **Stale samplers are not textures.** The engine rebinds only the samplers a batch uses, so the others keep whatever an
  earlier batch, even one from an earlier world, bound. `WebShader.TextureId` reports a disposed texture as unbound, and
  `drawCaptured` binds nothing for a freed id instead of skipping the batch. (Before these fixes, nothing was ever
  freed, so this never showed.)
- **Shipped sheets hold only their used rows.** About 46% of each 2048×2048 shipped sheet is empty. `uploadSheetRows`
  allocates only the used rows, and the combined fragment shader scales v by `uRowScale[sampler]`
  (full height / allocated rows). **Any new shader or pass that samples sprite sheets must apply the same scale**:
  the icon raster does, by scaling the cameo's uv. The voxel pass samples model sheets, which are never trimmed.
- **Draw only what can be seen, and only when it changed.** `Game.frame` draws only while the phase is `playing` (the
  canvas is hidden otherwise), at most 60 frames a second (`?fps=N` overrides; `?fps=0` draws every refresh), and
  skips a frame identical to the last one drawn (`Game.shouldDraw`: a new or still-interpolating tick, camera, overlay,
  canvas size, or `Renderer.version`, which every texture, sprite, shroud and model change bumps). A paused or idle
  view redraws 4 times a second as a safety net. The perf HUD's fps is now frames drawn.
- **Leaving a match clears it.** `SimClient` drops its snapshots and `Renderer.clearWorld` frees the terrain buffers on
  `end`. `setStartInfo` also frees the previous match's terrain buffers.

## Starting a match without regrowing memory

WebAssembly memory grows but never shrinks, so the tab keeps the highest point any load reached. Each match start used
to rebuild the same large assets and raise that point: 331 → 397 → 476 MB over three matches. The timings now record,
for every timed load step, the WebAssembly memory after it (`mem.<step>`), what it allocated (`alloc.<step>`) and the
live managed memory (`live.<step>`). They showed that `new World` allocated about 165 MB every start: 85 MB to build
the tileset's tile cache (`TerrainRenderer`) and 79 MB to load every voxel model (`VoxelCache`).

- **Engine (`alibad/OpenRA` `53424ddb79`, on `rtsai/engine`):** `TerrainRenderer` shares one `DefaultTileCache` per tileset across worlds, counting its
  users; `VoxelCache` shares its loaded models while the model rules are the same and the map ships no `.vxl`/`.hva`
  of its own. The last cache used is kept for the next world; one no world uses is freed when another replaces it.
  `VoxelLoader` also disposes the sheet builders it retires on a sheet overflow (the first voxel sheet used to leak,
  16 MB per match).
- **Web sim:** `SpriteStore` keeps the last restored packing for the next map with the same reservation key: same
  sprites, same sheets, already on the page's GPU, so the restore and the page's re-download and upload are skipped.
  `EndGame` clears every static reference into the ended world (the snapshot's renderables and view actors, spawned
  actors, sandbox and AI lab players, the map behind `MayReopen`) before its full collection, reported as
  `retainedAfterEndMB` in the engine's stats. A prepare starts from a collected heap (`prepare.collect`) and a start
  ends with one (`start.settle`).

Measured on the same build, six 15-second skirmishes in a row: WebAssembly memory 331 → 397 MB, then flat (it was
331 → 397 → 476 MB, then flat). From the second match on, world creation allocates nothing and takes about 30 ms
instead of about 900 ms; Start to playing went from 2.2 s to 0.4 s. SyncHash is unchanged on battle-50,
lebanon-swarm and battle-originals at 1500 ticks, and random-map ids are the same.

The rest is the garbage collector's normal working size: with `soft-heap-limit=200m` (`worker.ts`), the heap may
grow to about 200 MB of objects between full collections during play, and long runs of 200-unit battles still reach
476 MB. A lower limit (128m) kept skirmishes at 331 MB but made the battle's ticks about 40% slower, so the default
stays. `?gc=` overrides it.

The phone app's bundled game does use 128m (`mobile/lib/main.dart`). iPhone simulator on an M5 Max, 23 December 2026,
60 s each, peak WASM MB / median tick ms. The skirmish is the first match after launch in every run (6 runs at 200m, 8
at 128m, 6 at 96m); the battles ran alone in a fresh launch (one run of battle-originals, two of battle-200 per limit):

| Scenario | 200m | 128m | 96m |
|---|---|---|---|
| skirmish-public | 397-406 in all 6 / 2.0-2.1 | 338-339 in 6 of 8, else 397 / 2.0-2.2 | 338-339 in 4 of 6, else 397 / 2.1-2.2 |
| battle-originals | 476 / 2.9 | 476 / 3.0 | 476 / 2.8 |
| battle-200 | 476, 476 / 6.0 | 476, 476 / 5.8-5.9 | 476, 476 / 6.0-6.1 |

The memory grows in steps of about 20% (338, 397-406, 476-487, 571-584), so a limit only helps when it avoids a whole
step. The battles hold about 235 MB of managed objects at their peak at any of these limits, so they need less live data
or a smaller growth step, not a lower limit. The 40% slower battle ticks at 128m seen earlier did not appear here;
tick times on a real phone are still to be measured.

A phone runtime with smaller growth steps (`-p:MemoryGrowthStep=0.05`, at most 32 MB a step, instead of 20% and 96 MB)
trims the big battles further. Same simulator and 128m limit, 24 December 2026, each scenario alone in a fresh launch.
Both runtimes were built on the same Mac from the same sources (engine 8dfa3b12, mod 8c19af63); in `dotnet.native.js`
only the two step settings differ:

| Scenario | Default step, peak MB / median tick ms | 0.05 step |
|---|---|---|
| skirmish-public (3 runs) | 338-339 / 2.0-2.1 | 338-340 / 2.1 |
| battle-originals (2 runs) | 476, 476 / 2.9-3.0 | 422, 443 / 3.0-3.1 |
| battle-200 (2 runs) | 476, 476 / 5.9-6.9 | 442, 442 / 5.8-6.1 |

Ticks at the 95th percentile, frame rate and start time did not change. The web game keeps Emscripten's defaults.

## Art on demand (the phone app)

A match draws from few of the sprite sheets it loads. The website keeps them all, so the next match starts at once. A
phone cannot spare the memory, so the app opens the page with `?art=192` (`bundledArt` in `mobile/lib/main.dart`):

- A shipped sheet is fetched when something is first drawn from it (`SpriteBake.onDemand`, `Renderer.onMissingTexture`).
- Above 192 MB of shipped sheets, those not drawn for 15 seconds go, longest unused first (`Renderer.trimSheets`).
- Every shipped sheet goes when the match ends. The engine's own sheets (96 MB) stay.
- The loading screen stays until the first view has all its art, 4 seconds at most (`Game.firstView`).

iPhone simulator, 24 December 2026, the three battles one after another in one launch:

| Texture memory, MB | Before | `?art=192` |
|---|---|---|
| skirmish-public | 560 | 243 |
| battle-originals | 641 | 225 at most |
| battle-200 | 625 | 147 |
| After leaving a match | 544-625 | 96 |

Frame rate and tick times did not change. The web process itself is only about 35 MB smaller in the simulator, which
does not count textures there. Without `?art=` nothing changes.

iPhone 17 Pro Max, the same evening, one install, three finished launches (six battles):

| | Before | `?art=192` |
|---|---|---|
| Page process in a skirmish | 1.59 GB | 1.32 GB (1.5 GB in one launch) |
| Just after leaving a match | up to 1.93 GB | 1.2-1.45 GB |
| Highest at any time | 1.93 GB | 1.80 GB, for 3 seconds as battle-originals ended |
| iOS closed the page | skirmish 3 of 5, battle-originals 2 of 2 | 0 of 6 battles |
| Frame rate, ticks | 60 fps | 60 fps, median tick 6-15 ms |

So the phone seems to count textures. A fourth launch gave no result file; the phone was in use, and a page closed by
iOS would have left one. battle-originals ended at 38 seconds with the match left, which only a tap does; the simulator
plays it to the end. WASM memory still grows from match to match (406, 487, 583 MB), so a long session is still to be
measured.

The 3-second peak (1.57 to 1.80 GB) is probably the result screen: its turning rays are 1400 points square, about 70 MB
at the phone's 3x, with a mask as big, and a full-screen blur behind. The app now hides both (`mobile/assets/bridge.js`).
Not yet measured on the phone.

Building the runtime on an Apple silicon Mac: Grpc.Tools 2.69 ships only an Intel `protoc`, which needs Rosetta. Without
it, set `PROTOBUF_PROTOC` to a native protoc and `SKIP_PROTOC=1` (the engine's pre-generated files) for `dotnet publish`.

## Garbage per tick

Every byte a tick allocates is collected later. In the worker that collection pauses the tick. So the less garbage a
tick makes, the fewer and shorter those pauses are, and the less CPU the tab burns while the game plays. On 14 October a
native twin of the worker measured each phase of a tick, exactly as `worker.ts` runs them. It found that most of a
skirmish's garbage came from our own code, not the engine:

| MB per tick (native, 25 ticks a second) | Before | After |
|---|---|---|
| Skirmish, the human idle | 0.297 (7.4 MB/s) | 0.040 (1.0 MB/s) |
| Skirmish, both sides building | 0.431 (10.8 MB/s) | 0.087 (2.2 MB/s) |
| Original-art battle | 0.356 (8.9 MB/s) | about 0.22 with the engine change |

In the browser, `tools/release-smoke.mjs` measured 20 seconds of each match with the camera on the player's units.
Both runs used the same page and data; only the runtime differed:

| Garbage per second in the browser | Live runtime `rt-e41b29d7a092` | With these changes |
|---|---|---|
| Skirmish | 11.2 MB/s | 5.0 MB/s |
| Original-art battle | 15 MB/s | 13 MB/s |

The browser makes more garbage than the native measurement, above all in battles. That remainder was not profiled
yet; sound playback and JavaScript interop are the parts the native twin leaves out.

- **Ground layers (`Capture.AddQuads`).** Every terrain overlay layer of the whole map, ore and smudges included, comes
  through the ground pass every tick. It used to build a list and an array per layer: 60–86% of a skirmish's garbage.
  The visible quads now go straight into the capture buffer.
- **The production catalog (`Ui.State`).** It was rebuilt every tick, Fluent lookups included, only to be compared
  with the last one. The text that never changes during a game is cached per actor type (and dropped at `EndGame` and
  `Resync`). The catalog is written into a reused builder, compared in place, and turned into a string only when it
  changed.
- **Smaller items, each reused instead of made every tick:**
  - the state builder, the coach JSON (written straight into it) and the command flags;
  - the finalized-renderable list and the palette copy;
  - the ground-layer reflection and the sampler names;
  - the shader uniform arrays (`Capture.AddModelDraw` copies them at draw time);
  - the music chunk buffer (`worker.ts` copies the view).
- **Engine (`alibad/OpenRA` `85bb656374`, on `rtsai/engine`).**
  - Voxel bounding boxes (`Util.MatrixAABBMultiply`, render side, for every model on every tick) no longer allocate
    corner tables and vectors.
  - The frozen actor layer's shroud callback (synced, for every changed cell of every player) loops over its bin
    instead of an iterator, visiting the same items in the same order. Battle sync hashes are unchanged.

What is left is mostly the engine's own: the rest of the voxel matrix math (`float[16]` per operation) and combat and
bot LINQ in the synced tick. `tools/release-smoke.mjs` reports each match's garbage per second, from the worker's
`totalAllocatedMB`.
