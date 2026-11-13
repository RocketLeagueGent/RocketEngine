# Plan: Boot to title in ≤ 5 seconds (Windows, debug + release)

**Started:** 2026-11-12
**Baseline (boot_times.log, 2026-11-12):** TOTAL 33.9s Main-constructor → title-ready.
**Current (2026-11-13, commit f07d723fb):** TOTAL 12.7s.

**3D/Foxlite status (2026-11-13):** Foxlite REMOVED from the engine per user decision. Root cause: native ACCESS VIOLATION (0xC0000005) one frame after the first clean 3D draw (AMD Radeon 610M, OpenGL 4.6); three fix rounds (openfl TextureBase.dispose removal, FBO direct-bind, drawBuffers guard) did not change the signature. 3D goal (spike + bopeebo freecam) is PARKED until a renderer that survives our Lime/hxcpp stack. Dev-clone retained at `C:\Users\KRITIKOSAngelos\Downloads\foxlite-dev` (1.2 MB) with `[foxlite-patch]` comments and diag breadcrumbs for future reference.

**Parallel texture decode: RULED OUT for good (2026-11-13).** Two measured attempts:
1. lime `Image.loadFromBytes` futures: 0/116 settled in 15s. With `lime_threads` off the decode runs synchronously inside the future, but completion is delivered via the main event loop, which does not run during boot → spin-wait burned its timeout, boot regressed 13.3s → 35.9s.
2. Real hxcpp worker threads (`cpp.vm.Thread`) calling `Image.loadFromBytes`: throws **"Call new ThreadPool() only from the main thread"** — lime's decode always creates a ThreadPool internally. All 116 jobs failed in 2ms.
Sequential decode (~2.4s for the initialCache set) is the working path. `prewarmTexturesThreaded()` kept in FunkinMemory.hx as documentation, NOT called. To parallelize for real: decode PNGs with the pure-Haxe `format` lib on workers, construct pixels on the main thread.

## Next polymod batch (local haxelib edits — apply AFTER release build finishes, single rebuild round)

Root causes found in `.haxelib\polymod\git\polymod\backends\LimeBackend.hx` for the residual `TEXT list=2036ms` inside Polymod.init:

1. **O(n²) dedup** — `LimeModLibrary.list()` (~line 1293): `addItem` uses `items.indexOf(path) == -1` → quadratic over thousands of entries. Fix: Map-based `seen` set.
2. **Per-item `existsPoly()` probe** — aggregate `LimeBackend.list()` (~line 313): calls `modLibrary.existsPoly(item, type)` for EVERY item; `existsPoly` → `existsDefault` → `fallback.exists(id, type)` = a lime Assets probe per item, repeated across all 3 mod libraries for the same core ids. Fix: memoize `existsDefault` results in a `Map<String,Bool>` keyed `id+"\x00"+type` inside LimeBackend; clear it in `clearCache()` and when modLibraries is set/nulled (same lifecycle as `__listCache`).
3. Optional: skip the aggregate filter entirely for cached fallback results — the memoization makes it cheap; no behavior change.

Batch any further polymod tweaks into the same round (obj wiped → every rebuild is full ~16-20 min).

## Measured budget (baseline, biggest first)

| Phase | ms | Attack |
|---|---|---|
| polymod: Polymod.init (3 dirs) | 9333 → 5443 after script fixes; split measured: assets.init=791ms, **scripts=4652ms** | script parse dominates → async script load or parse caching (loadScriptsAsync / hscript cache) |
| initialCache: sounds + list sounds | 4278 | defer non-title sounds (countdown/missnote/offsetsLoop); music decode stays (title needs freakyMenu) |
| songs: psych block (8) | 3613 | already metadata-only+smallest-chart; later: defer to freeplay open |
| initialCache: menu images (84) | 2117 | background-thread PNG decode (hxcpp ThreadPool) |
| title: titleText atlas | 2083 | downscale? async after first frame |
| Assets.list(TEXT) | 1944 | FIXED by invalidateManifestListCache (2026-11-12) — re-walk eliminated |
| initialCache: explicit textures | 1820 | mostly freeplay art — candidate for deferral, but purge-mitigation trades hitch for boot; keep resident, parallelize decode |
| TitleState.startIntro | 1702 | includes deliberate 1s intro delay; timing freedom |
| initialCache: list images | 1639 | first mandatory walk; keep |
| title: bg+logo+gf atlases | 1185 | parallelize decode |
| app init (Save, FlxGame) | 859 | keep |
| songs: scripted (31) | 864 | keep |
| registries total | ~1200 | keep |

## Strategy (phased, measure after each)

1. **Quick wins (no threading):** manifest-only onChange invalidation (done); defer countdown/missnote/offsetsLoop sound decodes; defer psych block one beat. Target ~24s.
2. **Polymod deep-dive:** add finer BootTimer marks inside PolymodHandler.init + local polymod (haxelib is locally patched already); likely slow spots: per-file metadata parse, redirect table build over ~2214+ keys. Fix or lazy-build. Target ~15s.
3. **Parallel decode:** move PNG/OGG decode to worker threads; GPU upload stays on main thread. Target ≤ 8s.
4. **Title-stage trims:** titleText atlas review, intro delay placement. Target ≤ 5s.

## Constraints

- Optimizations must be active in debug AND release.
- Story-mode purge semantics (LIVE_STAGES_PLAN) and menu-resident art must not regress.
- Mod compatibility: Polymod behavior changes must keep all 3 current mods loading.

## Log

- 2026-11-12: baseline captured; manifest-only onChange fix implemented in Assets.hx (interim builds running). Psych block confirmed already-lazy (buildSongEntries → metadata only).
- 2026-11-12: BOOT 33.9s -> 16.6s debug (commit 59fb390d7). Release baseline build queued.
- 2026-11-12: psych block deferred (SongRegistry.loadPsychSongEntries, idempotent; title-screen 2.5s timer; Freeplay/Story sync guards) — pending build+measure.
- 2026-11-12 (user request): week menu (story) optimization queued - StoryStagePreview is already the big lever there; profile StoryMenuState create/prewarm next, feed into the [STORY-PREVIEW] measurement.
- 2026-11-12: polymod instrumentation (local haxelib edit): `assets.init=791ms scripts=4652ms total=5443ms` — script parse is the dominant Polymod cost, NOT the asset redirect scan. Psych deferral committed (844898303): psych block now fires 2.5s after title instead of on boot path.
- 2026-11-12: story-freeze root cause — StoryStagePreview.buildForLevel is a single-frame synchronous build (new Stage + CREATE event + 3x CharacterDataParser.fetchCharacter); Vs Nonsense mod stages are multi-second. Mitigation committed: prewarm interval 0.8s → 2.5s + [STORY-PREVIEW-BUILD] prewarm/select timing traces. Async/incremental builder deferred until timings measured.

## Future targets (user requests, not actionable now)
- Vulkan renderer: user asked for Vulkan over OpenGL. NOT feasible on Lime/OpenFL (no Vulkan backend; flixel+foxlite both GL-bound). Deferred to the long-term targets bucket with PS4/PS5/mobile.
