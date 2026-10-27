# source/funkin/audio — sound & music (17 hx)

## OVERVIEW
Sound wrappers, channel grouping, waveform/spectrum visualization.

## STRUCTURE
```
FunkinSound.hx    # main sound wrapper: cache, Psych filesystem-audio fallback,
                  # waveformData, loadEmbedded probe bypass
FlxStreamSound.hx # streamed large audio (songs)
SoundGroup.hx     # SFX channel group (playing/volume bookkeeping)
VoicesGroup.hx    # vocals; legacy shared-Voices.ogg path still supported
visualize/ (10)   # spectrum/spectrogram visualizers (SpectogramSprite etc.)
waveform/ (3)     # waveform rendering
```

## WHERE TO LOOK
| Task | Location |
|------|----------|
| Play a game sound | `FunkinSound.play`/`playMusic` patterns (callers across `ui/`) |
| Psych mod audio (filesystem .ogg) | `FunkinSound` fallback + `Assets.hx` / `Paths.sound` |
| Song streaming | `FlxStreamSound` + `play/song/` |
| Visualizer | `visualize/` |

## CONVENTIONS / GOTCHAS
- `FunkinSound` deliberately bypasses flixel's `Assets.exists` probe for filesystem audio (comments at :444/:526) — don't "fix" it back; Psych mods depend on it.
- Volumes are centralized in `SoundGroup`/`VoicesGroup`; `Preferences` writes go through them (no raw `FlxG.sound` in UI code).

## SESSION MISSION — Track G (audio half)
The ports track's mission lives in `source/funkin/graphics/AGENTS.md` (## SESSION MISSION — Track G) — read it first; this session owns the audio side of that goal: `AudioCache.hx` verification, plus `FunkinSound`/`FlxStreamSound` memory behavior (streamed song audio is the largest native audio consumer).

Standing guards: the Psych filesystem-audio probe bypass (:444/:526) must survive; volumes stay centralized in `SoundGroup`/`VoicesGroup`.

Coordination: `FunkinSound.hx` is shared with modding work (Psych audio fallback) — `SESSIONS.md` handoff before editing. Build lock: root `.build.lock`.
