# Story Preview Low-End Reliability Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stop repeatedly rebuilding known-unavailable story previews and ensure a failed preview build cannot leave asset resolution pointed at the wrong level.

**Architecture:** Keep the existing one-preview-per-level LRU and stage construction path. Track failed attempts by level and difficulty so idle preloading advances; restore `Paths` level context with `try/finally`. Do not rebuild previews when difficulty changes or alter the cache capacity without memory measurements.

**Tech Stack:** Haxe 4.3.7, HaxeFlixel, existing Windows debug build/runtime workflow.

**Cache keying:** successful previews are cached per LEVEL (`cache:Map<String, StoryStagePreview>`); failed attempts are tracked per LEVEL+DIFFICULTY (`StoryPreviewBuildState`). Re-entry into the menu (`disposeAll()`) clears both, so a new session re-attempts everything.

**Spec:** `docs/LIVE_STAGES_PLAN.md` (L1 caching and difficulty behavior); `docs/PERF_PLAN.md` (measure before memory tuning).

## Global Constraints

- Keep Story Mode's live stage preview and static-background fallback.
- Continue constructing previews with `new Stage(id)`; do not use shared `StageRegistry` instances.
- Preserve the established behavior that changing difficulty does not rebuild the preview.
- Do not lower `MAX_CACHED` or introduce device heuristics without measured memory/VRAM evidence.
- Do not touch Teams, assets, exports, or unrelated gameplay paths.

## Review Focus

- Repeated missing-stage/chart results must not retry every idle tick; verify the next eligible week is attempted.
- A failed attempt at one difficulty must not suppress a distinct difficulty's attempt.
- A successful preview remains cached per level across difficulty changes, preserving the documented no-rebuild behavior.
- `Paths.getCurrentLevel()` must be restored when preview construction returns or throws.
- `disposeAll()` must clear failure-attempt state so a new menu session can try again.

---

### Task 1: Make story preview preloading failure-aware

**Files:**
- Create: `source/storypreview/StoryPreviewBuildState.hx`
- Modify: `source/funkin/ui/story/StoryStagePreview.hx`
- Modify: `source/funkin/ui/story/StoryMenuState.hx:826-836`
- Test: `tests/StoryPreviewBuildStateTest.hx`

**Interfaces:**
- Add `StoryStagePreview.isAttempted(levelId:String, difficulty:String):Bool` for the idle preloader.
- Keep `isCached(levelId:String):Bool` as a successful-cache query for existing callers.
- Keep `fetchForLevel(levelId:String, difficulty:String):Null<StoryStagePreview>` and its one-preview-per-level semantics.

- [x] Write `StoryPreviewBuildStateTest` first. Cover independent failure tracking by difficulty, reset, and current-level restoration on both normal return and thrown error.
- [x] Run `haxe -cp source -cp tests -main tests.StoryPreviewBuildStateTest --interp`; confirmed the missing helper caused the expected RED failure.
- [x] Implement `StoryPreviewBuildState` with per-level/difficulty failed-attempt tracking and a scoped level-context wrapper that restores context on success and catch/rethrow.
- [x] Run the same Haxe test command; exit code 0 and all five assertions passed.
- [x] Wire `StoryStagePreview.isAttempted(levelId, difficulty)` to successful cache hits or failed attempts; make `fetchForLevel` avoid repeating a recorded failed build and clear attempts in `disposeAll()`.
- [x] Update `preloadNextUncachedWeek` to use `isAttempted(levelId, currentDifficultyId)` so a failed week cannot starve later preloads.
- [x] Use the scoped level-context wrapper in `build()`; preserve the existing exception behavior while restoring `Paths` before rethrow.
- [ ] Build with `haxelib run lime build windows -debug`; expected result is exit code 0.
- [ ] Runtime-check Story Mode: an unavailable preview is not retried on each idle tick, a later valid week still preloads, a different difficulty can attempt independently, and changing difficulty does not replace an already successful preview.

### Task 2: Measure before low-end cache or hot-loop tuning

**Files:**
- Review only: `source/funkin/ui/story/StoryStagePreview.hx`, gameplay note diagnostics, and existing `[PERF]` boot/load markers.
- Record results in the active work notes; do not change cache limits or gameplay loops in this task.

- [ ] Capture Story Mode peak memory/VRAM before and after idle prewarming on a long week list, including preview-cache count.
- [ ] Capture release-build gameplay `slowStrum`, `slowProc`, and `slowDraw` on a typical chart and a known dense chart.
- [ ] Capture release startup timings for asset enumeration and Psych mod scanning.
- [ ] Select the next optimization only from the measured dominant cost; keep it separate from preview correctness changes.
