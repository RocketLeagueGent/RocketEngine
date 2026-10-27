# source/funkin/play — gameplay core (77 hx)

## OVERVIEW
The gameplay loop: PlayState, notes, characters, events, cutscenes, scoring, pause/game-over.

## STRUCTURE
```
PlayState.hx        # THE gameplay state (largest file — read in sections)
event/ (24)         # per-song event system (dispatch + handlers)
notes/ (16)         # note types, strumlines, holds
character/ (7)      # character parsing/animation wrapper
cutscene/ (8)       # dialogue/cutscene playback
stage/ (6), components/ (5), song/ (2), scoring/ (1)
Countdown, PauseSubState, GameOverSubState, GitarooPause,
ResultState, ResultScore, PlayStatePlaylist  # direct
```

## WHERE TO LOOK
| Task | Location |
|------|----------|
| Note behavior / new note types | `notes/` |
| Song events | `event/` + registry glue in `data/event/` (`SongEventRegistry` warns on unhandled kinds) |
| Character logic | `character/` (JSON format work goes to `data/character/`) |
| Results/pause/game-over UI | direct files above |

## CONVENTIONS / GOTCHAS
- Gameplay timing = `Conductor` (root code map) — never re-derive BPM/step math locally.
- Events with no handler trace `WARNING: No event handler for event with kind` — add handlers in `event/`, not inline in PlayState.
- Psych-parity event mapping (future backlog) belongs in `event/` + `data/event/`.

## SESSION MISSION — Track P: finale spam wall
Goal: kill the ~60ms/frame unaccounted update cost on the finale UP/DOWN/LEFT/RIGHT spam wall so floccinauci hard (2.26M notes) runs at the 5-7ms baseline the rest of the game holds.

Current state:
- Round-9 instrumentation is compiled in: `slowStrum` (worst strumline call ms), `slowProc` (worst note-processing ms), `evtMs` (window sum of dispatchEvent) — read wall lines in `export/debug/windows/bin/note_diag.log` (round-9 lines append after line 474). `slowUpd`/`slowDraw`/`slowGap` are per-5s-window worsts; `focus=`/`pauseOcc=` mark idle time to discard.
- Math so far: wall ≈243 spawns/frame ≈18ms; ~60ms/frame still unaccounted ≈254 hits/frame × ~237µs → prime suspect is the hit-dispatch cascade (7 dispatcher hops incl. hscript per note).
- Next step: needs a finale playtest on an instrumented build (root session relays) → correlate `slowStrum`/`slowProc`/`evtMs` against `slowUpd` → design and implement the fix (vanilla-event fast path, fewer dispatcher hops).

Rules: no per-note `Timer.stamp`/time reads (catch-up deadline ban in effect); optimizations must run in debug AND release; `Conductor` owns all beat/step math; event work belongs in `event/` per the table above. Off-limits to this track: `credits/` UI and `Paths.hx` (root session has live work there).

Ownership: `source/funkin/play/**`, `source/funkin/util/NoteDiagnostics.hx`, reads of `note_diag.log`. Post handoffs in root `SESSIONS.md` — its build-lock rules apply to this session too.
