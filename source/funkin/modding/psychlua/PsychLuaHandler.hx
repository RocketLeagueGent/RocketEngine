package funkin.modding.psychlua;

import funkin.Conductor;
import funkin.Highscore;
import funkin.Paths;
import funkin.Preferences;
import funkin.audio.FunkinSound;
import funkin.modding.PsychModHandler;
import funkin.play.PlayState;
import flixel.tweens.FlxTween;
import flixel.util.FlxTimer;

#if cpp
import llua.State;
import sys.FileSystem;
#end

using StringTools;

/**
 * Central registry and lifecycle manager for Psych Lua scripts.
 *
 * The class itself is unguarded so ungated call sites (PlayState, InitState, LuaEventBridge)
 * can reference it on every target; all internals live behind `#if cpp` and become no-ops on
 * HTML5 (browsers/TVs/consoles), where Lua is unavailable by design.
 *
 * Responsibilities:
 * - Script lifecycle: boot (global + per-song), teardown with `onDestroy` notification.
 * - Live hot-reload: `pollScriptChanges` watches each live script's file mtime and re-creates
 *   the Lua state when a save settles (2 consecutive polls), so modders see edits mid-song.
 * - Shared registries: lua-created objects, tweens, timers, tagged sounds.
 * - Psych special properties (`health`, `score`, `misses`, `combo`, preferences, conductor).
 * - Dynamic globals (`game`, `boyfriend`, `dad`, `girlfriend`, cameras, icons...) refreshed
 *   onto every script so `getProperty('boyfriend.x')` resolves against the live PlayState.
 */
class PsychLuaHandler
{
  /** Sentinel returned by getSpecialProperty when a name is not a special property. */
  public static final NOT_SPECIAL:Dynamic = {};

  #if cpp
  /** Objects created by makeLuaSprite/makeLuaText/etc, keyed by tag. */
  public static var luaObjects:Map<String, Dynamic> = new Map();

  /** Live tweens started by doTweenX/Y/..., keyed by tag. */
  public static var tweenMap:Map<String, FlxTween> = new Map();

  static final timerMap:Map<String, FlxTimer> = new Map();
  static final soundMap:Map<String, FunkinSound> = new Map();

  /** Last observed file mtime per script path (ms since epoch). */
  static final scriptMtimes:Map<String, Float> = new Map();

  /** mtime observed on the first poll that detected a change (debounce). */
  static final pendingMtimes:Map<String, Float> = new Map();

  static var pollElapsed:Float = 0;

  static final POLL_INTERVAL:Float = 0.5;
  #end

  /**
   * Boot-time init. Script loading is deferred to PlayState (loadPlayStateScripts);
   * this only confirms the handler is online.
   */
  public static function initialize():Void
  {
    #if cpp
    trace('[PSYCH LUA] Handler initialized.');
    #end
  }

  /**
   * Load global scripts + this song's scripts into fresh Lua states.
   * Safe to call repeatedly; tears down any previous session first.
   */
  public static function loadPlayStateScripts(songId:String):Void
  {
    #if cpp
    stopPlayStateScripts(false);

    for (path in PsychModHandler.globalScripts)
    {
      bootScript(path);
    }

    var normalized:String = PsychModHandler.normalizeId(songId);
    if (normalized != '' && PsychModHandler.songScripts.exists(normalized))
    {
      for (path in PsychModHandler.songScripts.get(normalized))
      {
        bootScript(path);
      }
    }

    // Stage companion scripts (stages/<stageId>.lua) run alongside the song's scripts.
    var stageName:String = PlayState.instance?.currentStage?.stageName ?? '';
    var normalizedStage:String = PsychModHandler.normalizeId(stageName);
    if (normalizedStage != '' && PsychModHandler.stageScripts.exists(normalizedStage))
    {
      for (path in PsychModHandler.stageScripts.get(normalizedStage))
      {
        bootScript(path);
      }
    }

    trace('[PSYCH LUA] ${LuaScript.allScripts.length} script(s) live after load.');
    #end
  }

  /**
   * Stop every live script. When `notify` is true each script receives `onDestroy` first.
   * Also clears object/tween/timer/sound registries so the next song starts clean.
   */
  public static function stopPlayStateScripts(notify:Bool = true):Void
  {
    #if cpp
    var snapshot:Array<LuaScript> = [for (s in LuaScript.allScripts) s];
    for (script in snapshot)
    {
      if (notify) script.call('onDestroy');
      script.stop();
    }

    cancelAllTweens();
    cancelAllTimers();
    stopAllSounds();
    luaObjects.clear();
    scriptMtimes.clear();
    pendingMtimes.clear();
    pollElapsed = 0;
    #end
  }

  /**
   * Whether any Lua script is currently live. The Psych event bridge and every
   * `callOnLuas` fan-out short-circuit on this so a session with no Lua mods
   * (the common case) pays only an int comparison instead of timing-global syncs,
   * array allocation, and per-script calls.
   */
  public static inline function hasLiveScripts():Bool
  {
    #if cpp
    return LuaScript.allScripts.length > 0;
    #else
    return false;
    #end
  }

  /**
   * Invoke a global Lua function on every live script.
   * @return True when a script returned Function_Stop and `ignoreStops` is false.
   */
  public static function callOnLuas(callback:String, ?args:Array<Dynamic>, ignoreStops:Bool = false):Bool
  {
    #if cpp
    if (LuaScript.allScripts.length == 0) return false;
    if (args == null) args = [];
    syncTimingGlobals();
    var stopped:Bool = false;
    for (script in [for (s in LuaScript.allScripts) s])
    {
      var result:Dynamic = script.call(callback, args);
      if (result == LuaScript.Function_Stop && !ignoreStops)
      {
        stopped = true;
        break;
      }
    }
    return stopped;
    #else
    return false;
    #end
  }

  /**
   * Whether any live script defines a global function (e.g. `onEvent`).
   * Used to detect Lua-only custom event handlers.
   */
  public static function hasAnyCallback(callback:String):Bool
  {
    #if cpp
    if (LuaScript.allScripts.length == 0) return false;
    for (script in [for (s in LuaScript.allScripts) s])
    {
      if (script.has(callback)) return true;
    }
    #end
    return false;
  }

  /** Find the script owning a Lua state (used by CallbackHandler for local callbacks). */
  #if cpp
  public static function scriptForState(l:State):Null<LuaScript>
  {
    for (script in LuaScript.allScripts)
    {
      if (script.lua == l) return script;
    }
    return null;
  }
  #end

  #if cpp
  /**
   * Push live engine references into a script's globals.
   * Called from LuaScript's constructor before the file body runs (Psych parity:
   * FunkinLua sets these before dostring), and again after a hot-reload.
   * Cpp-only: the `LuaScript` type itself only exists on C++ targets.
   */
  public static function refreshDynamicGlobals(script:LuaScript):Void
  {
    var instance:Null<PlayState> = PlayState.instance;
    var stage = instance != null ? instance.currentStage : null;

    script.setGlobal('game', instance);
    script.setGlobal('boyfriend', stage != null ? stage.getBoyfriend() : null);
    script.setGlobal('dad', stage != null ? stage.getDad() : null);
    script.setGlobal('girlfriend', stage != null ? stage.getGirlfriend() : null);
    script.setGlobal('camGame', instance != null ? instance.camGame : null);
    script.setGlobal('camHUD', instance != null ? instance.camHUD : null);
    script.setGlobal('iconP1', instance != null ? instance.iconP1 : null);
    script.setGlobal('iconP2', instance != null ? instance.iconP2 : null);
    script.setGlobal('healthBar', instance != null ? instance.healthBar : null);
    script.setGlobal('songName', instance?.currentSong?.id ?? '');
    syncTimingGlobals();
  }

  /**
   * Push Psych timing globals (`curBeat`, `curStep`, `curDecBeat`, `curDecStep`, `crochet`,
   * `stepCrochet`, `bpm`, `curBpm`, `songPosition`) into every live script.
   * Psych parity: these are bare Lua globals that must hold fresh values whenever a callback
   * runs — without them, scripts reading `curBeat` raise nil-arithmetic errors.
   */
  public static function syncTimingGlobals():Void
  {
    var conductor:Conductor = Conductor.instance;
    if (conductor == null) return;
    for (script in [for (s in LuaScript.allScripts) s])
    {
      script.setGlobal('curBeat', conductor.currentBeat);
      script.setGlobal('curStep', conductor.currentStep);
      script.setGlobal('curDecBeat', conductor.currentBeatTime);
      script.setGlobal('curDecStep', conductor.currentStepTime);
      script.setGlobal('crochet', conductor.beatLengthMs);
      script.setGlobal('stepCrochet', conductor.stepLengthMs);
      script.setGlobal('bpm', conductor.startingBPM);
      script.setGlobal('curBpm', conductor.bpm);
      script.setGlobal('songPosition', conductor.songPosition);
    }
  }
  #end

  /**
   * Resolve an object-root special name (`boyfriend`, `dad`, `gf`, `game`, cameras, ...).
   * Returns null when the name is unknown or the object is unavailable.
   */
  public static function resolveSpecial(name:String):Dynamic
  {
    #if cpp
    if (name == null) return null;
    var instance:Null<PlayState> = PlayState.instance;
    var stage = instance != null ? instance.currentStage : null;

    switch (name)
    {
      case 'game' | 'this':
        return instance;
      case 'boyfriend' | 'bf':
        return stage != null ? stage.getBoyfriend() : null;
      case 'dad' | 'opponent':
        return stage != null ? stage.getDad() : null;
      case 'girlfriend' | 'gf':
        return stage != null ? stage.getGirlfriend() : null;
      case 'camGame':
        return instance != null ? instance.camGame : null;
      case 'camHUD':
        return instance != null ? instance.camHUD : null;
      case 'iconP1':
        return instance != null ? instance.iconP1 : null;
      case 'iconP2':
        return instance != null ? instance.iconP2 : null;
      case 'healthBar':
        return instance != null ? instance.healthBar : null;
      case 'currentStage' | 'stage':
        return stage;
      case 'playerStrumline':
        return instance != null ? instance.playerStrumline : null;
      case 'opponentStrumline':
        return instance != null ? instance.opponentStrumline : null;
      case 'playerStrums':
        var psStrum:Dynamic = instance != null ? instance.playerStrumline : null;
        return psStrum != null ? psStrum.strumlineNotes : null;
      case 'opponentStrums':
        var osStrum:Dynamic = instance != null ? instance.opponentStrumline : null;
        return osStrum != null ? osStrum.strumlineNotes : null;
      case 'boyfriendGroup' | 'bfGroup':
        return stage != null ? [stage.getBoyfriend()] : null;
      case 'dadGroup':
        return stage != null ? [stage.getDad()] : null;
      case 'girlfriendGroup' | 'gfGroup':
        return stage != null ? [stage.getGirlfriend()] : null;
      default:
        return null;
    }
    #else
    return null;
    #end
  }

  /**
   * Single-segment property specials (health/score/preferences/conductor values).
   * @return The value, or NOT_SPECIAL when `name` is not handled here.
   */
  public static function getSpecialProperty(name:String):Dynamic
  {
    #if cpp
    if (name == null) return NOT_SPECIAL;
    var instance:Null<PlayState> = PlayState.instance;

    switch (name)
    {
      case 'health':
        return instance != null ? instance.health : 0.0;
      case 'score':
        return Highscore.tallies.score;
      case 'misses':
        return Highscore.tallies.missed;
      case 'combo':
        return Highscore.tallies.combo;
      case 'downscroll':
        return Preferences.downscroll;
      case 'middlescroll':
        return Preferences.middlescroll;
      case 'naughtyness':
        return Preferences.naughtyness;
      case 'flashingLights':
        return Preferences.flashingLights;
      case 'zoomCamera':
        return Preferences.zoomCamera;
      case 'songPosition':
        return Conductor.instance.songPosition;
      case 'bpm':
        return Conductor.instance.bpm;
      case 'curBeat':
        return Conductor.instance.currentBeat;
      case 'curStep':
        return Conductor.instance.currentStep;
      case 'songName':
        return instance?.currentSong?.id ?? '';
      case 'defaultCamZoom':
        return instance != null ? instance.currentCameraZoom : 1.0;
      default:
        return NOT_SPECIAL;
    }
    #else
    return NOT_SPECIAL;
    #end
  }

  /**
   * Set a single-segment special property.
   * @return True when the name was handled (even if the write was a warned no-op).
   */
  public static function setSpecialProperty(name:String, value:Dynamic):Bool
  {
    #if cpp
    if (name == null) return false;
    var instance:Null<PlayState> = PlayState.instance;

    switch (name)
    {
      case 'health':
        if (instance != null) instance.health = value;
        return true;
      case 'score':
        Highscore.tallies.score = value;
        return true;
      case 'misses':
        Highscore.tallies.missed = value;
        return true;
      case 'combo':
        Highscore.tallies.combo = value;
        return true;
      case 'downscroll':
        Preferences.downscroll = value;
        return true;
      case 'middlescroll':
        Preferences.middlescroll = value;
        return true;
      case 'naughtyness':
        Preferences.naughtyness = value;
        return true;
      case 'flashingLights':
        Preferences.flashingLights = value;
        return true;
      case 'zoomCamera':
        Preferences.zoomCamera = value;
        return true;
      case 'defaultCamZoom':
        if (instance != null) instance.currentCameraZoom = value;
        return true;
      case 'songPosition' | 'bpm' | 'curBeat' | 'curStep' | 'songName':
        trace('[PsychLua] setProperty: "$name" is read-only.');
        return true;
      default:
        return false;
    }
    #else
    return false;
    #end
  }

  /** Remove a registered lua object from its parent (and optionally destroy it). */
  public static function destroyRegisteredObject(tag:String, destroy:Bool = true):Void
  {
    #if cpp
    if (tag == null) return;
    var obj:Dynamic = luaObjects.get(tag);
    if (obj == null) return;

    var parent:Dynamic = Reflect.getProperty(obj, 'parent');
    if (parent != null) parent.remove(obj);

    if (destroy) obj.destroy();
    luaObjects.remove(tag);
    #end
  }

  /** Cancel and forget a tagged tween. */
  public static function cancelTween(tag:String):Void
  {
    #if cpp
    var tween:Null<FlxTween> = tweenMap.get(tag);
    if (tween != null) tween.cancel();
    tweenMap.remove(tag);
    #end
  }

  /** Start a tagged timer that broadcasts onTimerCompleted(tag, loopsLeft, loops). */
  public static function runTimer(tag:String, time:Float = 1, loops:Int = 0):Void
  {
    #if cpp
    cancelTimer(tag);
    // Do NOT remove from timerMap in the callback: infinite timers (loops=0)
    // fire repeatedly and must stay reachable by cancelTimer. Finite timers
    // are cleaned up by cancelTimer / cancelAllTimers (stopPlayStateScripts).
    var timer:FlxTimer = new FlxTimer().start(time, function(t:FlxTimer)
    {
      callOnLuas('onTimerCompleted', [tag, t.loopsLeft, t.loops], true);
    }, loops);
    timerMap.set(tag, timer);
    #end
  }

  /** Cancel and forget a tagged timer. */
  public static function cancelTimer(tag:String):Void
  {
    #if cpp
    var timer:Null<FlxTimer> = timerMap.get(tag);
    if (timer != null) timer.cancel();
    timerMap.remove(tag);
    #end
  }

  /** Play a named sound; broadcasts onSoundFinished(tag) when it completes. */
  public static function playTaggedSound(tag:String, sound:String, volume:Float = 1, loop:Bool = false):Void
  {
    #if cpp
    stopTaggedSound(tag);
    var snd:Null<FunkinSound> = FunkinSound.load(Paths.sound(sound), volume, loop, false, true, false, function()
    {
      soundMap.remove(tag);
      callOnLuas('onSoundFinished', [tag], true);
    });
    if (snd != null) soundMap.set(tag, snd);
    #end
  }

  /** Stop and forget a tagged sound. */
  public static function stopTaggedSound(tag:String):Void
  {
    #if cpp
    var snd:Null<FunkinSound> = soundMap.get(tag);
    if (snd != null) snd.stop();
    soundMap.remove(tag);
    #end
  }

  /**
   * Live hot-reload tick. Call every frame (LuaEventBridge.onUpdate).
   * Accumulates to POLL_INTERVAL, then stats each live script's file; a change must
   * persist across two consecutive polls before reloading, so half-written editor
   * saves are not picked up.
   */
  public static function pollScriptChanges(elapsed:Float):Void
  {
    #if cpp
    if (LuaScript.allScripts.length == 0) return;

    pollElapsed += elapsed;
    if (pollElapsed < POLL_INTERVAL) return;
    pollElapsed = 0;

    for (script in [for (s in LuaScript.allScripts) s])
    {
      var mtime:Float = statMtime(script.scriptPath);
      if (mtime < 0) continue;

      var known:Null<Float> = scriptMtimes.get(script.scriptPath);
      if (known == null)
      {
        scriptMtimes.set(script.scriptPath, mtime);
        continue;
      }

      if (mtime <= known)
      {
        pendingMtimes.remove(script.scriptPath);
        continue;
      }

      var pending:Null<Float> = pendingMtimes.get(script.scriptPath);
      if (pending != null && mtime >= pending)
      {
        reloadScript(script);
      }
      else
      {
        pendingMtimes.set(script.scriptPath, mtime);
      }
    }
    #end
  }

  #if cpp
  static function bootScript(path:String):Void
  {
    var script:LuaScript = new LuaScript(path);
    scriptMtimes.set(path, statMtime(path));
  }

  static function reloadScript(script:LuaScript):Void
  {
    trace('[PSYCH LUA] Reloading "${script.scriptName}" (file changed)');
    var path:String = script.scriptPath;
    script.call('onDestroy');
    script.stop();

    // Constructor re-runs the file, fires onCreate, and refreshes dynamic globals.
    var fresh:LuaScript = new LuaScript(path);
    scriptMtimes.set(path, statMtime(path));
    pendingMtimes.remove(path);
  }

  static function statMtime(path:String):Float
  {
    try
    {
      return FileSystem.stat(path).mtime.getTime();
    }
    catch (e:Dynamic)
    {
      return -1;
    }
  }

  static function cancelAllTweens():Void
  {
    for (tween in tweenMap) tween.cancel();
    tweenMap.clear();
  }

  static function cancelAllTimers():Void
  {
    for (timer in timerMap) timer.cancel();
    timerMap.clear();
  }

  static function stopAllSounds():Void
  {
    for (snd in soundMap) snd.stop();
    soundMap.clear();
  }
  #end
}
