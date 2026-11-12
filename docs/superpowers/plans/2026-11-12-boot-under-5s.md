# Plan: Boot to title in ≤ 5 seconds (Windows, debug + release)

**Started:** 2026-11-12
**Baseline (boot_times.log, 2026-11-12):** TOTAL 33.9s Main-constructor → title-ready.

## Measured budget (baseline, biggest first)

| Phase | ms | Attack |
|---|---|---|
| polymod: Polymod.init (3 dirs) | 9333 | profile internals; lazy redirect/index build |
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
- 2026-11-12 (user request): week menu (story) optimization queued — StoryStagePreview is already the big lever there; profile StoryMenuState create/prewarm next, feed into the [STORY-PREVIEW] measurement.
