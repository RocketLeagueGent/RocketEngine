# source/funkin/modding — mod loading (22 hx)

## OVERVIEW
Two parallel mod systems: V-Slice (Polymod) and the in-progress Psych 1.0.4 port.

## STRUCTURE
```
PolymodHandler.hx    # V-Slice mod lifecycle; rules mirror assets/ paths
PsychModHandler.hx   # Psych 1.0.4 parity (NEW — ongoing)
ModStore.hx, PolymodErrorHandler.hx, IScriptedClass.hx
base/ (11)           # scripted-class base plumbing
module/ (3)          # hscript module glue
events/ (3)          # mod-facing event hooks
```

## WHERE TO LOOK
| Task | Location |
|------|----------|
| V-Slice mod rules / precedence | `PolymodHandler.hx` |
| Psych mod support (folders, data, audio) | `PsychModHandler.hx` + audio fallback in `audio/FunkinSound.hx`, `Assets.hx` |
| Scripted state/class API | `base/`, `IScriptedClass` |

## CONVENTIONS / GOTCHAS
- Mod paths mirror `assets/` exactly — a Psych folder layout differs from V-Slice; keep them isolated so both can coexist.
- Never break existing V-Slice mods when adding Psych support (root: DIRECTORY_REORG_PLAN warning applies here too).
- Example mods to test against: `example_mods/introMod`, `example_mods/testing123`.

## SESSION MISSION — Track M: Psych 1.0.4 parity
Goal: advance `PsychModHandler` toward Psych 1.0.4 parity — folder layout, data/song/script resolution, audio — while V-Slice mods keep working untouched.

Current state:
- Work in progress: `Paths.image`/`Paths.sound` consult `PsychModHandler.resolve('images/...')` FIRST under `#if sys` (in `Paths.hx`); `PsychModHandler.resolve` is the extension point for new asset kinds.
- The filesystem-audio fallback in `FunkinSound` deliberately bypasses flixel's `Assets.exists` probe (comments at :444/:526) — do not "fix" it back; Psych mods depend on it.

Rules: Psych and V-Slice layouts stay isolated so both coexist; never break `example_mods/introMod` / `example_mods/testing123`; the DIRECTORY_REORG_PLAN warning applies verbatim here.

Coordination: `Paths.hx` is shared with the root session (credits/loading work) — run `git status source/funkin/Paths.hx` and leave a `SESSIONS.md` handoff before editing it. `audio/FunkinSound.hx` is shared with the ports track (Track G).

Ownership: `source/funkin/modding/**`; shared files only per the coordination rule. Build lock: root `.build.lock` (see `SESSIONS.md`).
