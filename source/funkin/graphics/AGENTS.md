# source/funkin/graphics — sprites, cameras, shaders (39 hx)

## OVERVIEW
Drawing primitives: FunkinSprite family, camera stack, GLSL shaders, framebuffer effects, video.

## STRUCTURE
```
direct: FunkinSprite, ScriptedFunkinSprite, FunkinAnimationController,
        FunkinCamera, FunkinCameraFrontEnd
shaders/ (24)     # GLSL — acid/grayscale/graphics-dunce-style filters, wormhole, etc.
framebuffer/ (6)  # render-to-texture helpers
video/ (3)        # video playback (FEATURE_VIDEO_PLAYBACK, hxvlc)
rendering/ (1)
```

## WHERE TO LOOK
| Task | Location |
|------|----------|
| Custom sprite class | extend `FunkinSprite` (not raw FlxSprite) |
| New shader / camera filter | `shaders/` |
| GPU texture caching (FPS-Plus GPUBitmap port, DONE) | `GPUBitmap.hx`; wired via `FunkinMemory` (`toGPU` on cache) |

## CONVENTIONS / GOTCHAS
- Non-persistent sprites get destroyed on state switch (flixel `removeUnused`) — graphics must be re-cacheable via `FunkinMemory`. The FPS-Plus ImageCache semantics (permanent tier + 2-switch grace) live IN `FunkinMemory` (current/previous maps + `initialCache`); the AudioCache port is `audio/AudioCache.hx`.
- Shader uniforms follow the existing `shaders/` naming (`uTime`, `uCameraBounds`) — match it.

## SESSION MISSION — Track G: FPS-Plus ports
Goal: finish and verify the FPS-Plus port streams and deliver measured menu-load/FPS numbers — this track owns the "menu-load optimization" stream.

Streams:
- GPUBitmap: DONE — `GPUBitmap.hx`, wired via `FunkinMemory.toGPU` on cache.
- ImageCache: semantics (permanent tier + 2-switch grace, current/previous maps + `initialCache` warmup) live in `FunkinMemory` — integration/verification pending.
- AudioCache: `audio/AudioCache.hx` (audio half) — verification pending; the session may be opened in `audio/`, in which case read this mission file for the full goal.

Constraints: boot warmup (`FunkinMemory.initialCache`) exists because flixel destroys non-persistent graphics on every state switch — keep warmup keys consistent or menus regress to disk reloads; optimizations active in debug AND release (no `#if !debug` gating); purge hooks in `FunkinMemory` are load-bearing for state switches — don't remove them.

Coordination: `FunkinMemory.hx` is shared with the root session — leave a `SESSIONS.md` handoff before editing it. Cross-file notes for the audio half live in `audio/AGENTS.md`.

Ownership: `source/funkin/graphics/**`, `source/funkin/FunkinMemory.hx`, `source/funkin/audio/AudioCache.hx`. Build lock: root `.build.lock` (see `SESSIONS.md`).
