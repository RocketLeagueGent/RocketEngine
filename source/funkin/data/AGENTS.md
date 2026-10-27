# source/funkin/data — registries & parsers (45 hx)

## OVERVIEW
Registry pattern + JSON parse/write for every game data type. This is the chart/song data home — the V-slice↔Psych converter's data layer lives here.

## STRUCTURE
```
BaseRegistry.hx, DefaultRegistryImpl.hx, IRegistryEntry.hx  # registry core
JsonFile.hx, DataParse.hx, DataWrite.hx, DataError.hx       # JSON plumbing
song/ (14)      # song/charts/metadata parse+write — converter source & target
dialogue/ (6), freeplay/ (6), event/ (2), notestyle/ (2),
stage/ (2), stickers/ (2), story/ (2), animation/ (1), character/ (1)
```

## WHERE TO LOOK
| Task | Location |
|------|----------|
| Song/chart parsing | `song/` (see also root `docs/FNFC-SPEC.md`) |
| Event data definitions | `event/` (runtime handlers are in `play/event/`) |
| Add a new data type | implement `IRegistryEntry`, register in `DefaultRegistryImpl` |
| Character/stage JSON shape | `character/`, `stage/` |

## CONVENTIONS / GOTCHAS
- Every entry carries a version rule — "if a version rule is not specified, do not check against it" (BaseRegistry/SongRegistry comments); respect it when extending.
- Parse errors throw `DataError` — do not swallow; callers decide fallback.
- Round-trip safety: anything you `parse` you must also be able to `write` back without losing fields (converter requirement).

## SESSION MISSION — Track D: boot heap & chart data
Goal 1 — cut the boot-time heap: floccinauci part1-6 register as *difficulties* and parse at boot (~2.26M notes) — design deferred/lazy parsing (parse on first play or difficulty select) with measured before/after numbers.
- The boot heap baseline is still unknown. Reuse the proven snippet from the credits row trace: `cpp.vm.Gc.memInfo(cpp.vm.Gc.MEM_INFO_USAGE)` guarded by `#if cpp`, traced once per boot phase; `BootTimer` already writes phase timings ("BOOT TIMINGS ... phases") to correlate against.
- Lazy entries must still satisfy the round-trip rule when eventually loaded; registry version-rule comment above applies unchanged.
- This goal also feeds the root session's credits-freeze hunt (round-12 `gc=` counters will reveal whether boot already starts the process heavy).

Goal 2 (standing) — V-slice↔Psych chart converter data layer in `song/` (spec: root `docs/FNFC-SPEC.md`).

Ownership: `source/funkin/data/**` (incl. `SongRegistry`). Coordination: boot-time glue outside `data/` — `InitState.hx`, `util/MemoryUtil.hx` — belongs to the root session; leave a `SESSIONS.md` handoff before touching it.

Builds: take the root `.build.lock` before `lime build` (see `SESSIONS.md` rules) — never build while another session holds it.
