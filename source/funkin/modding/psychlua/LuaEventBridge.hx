package funkin.modding.psychlua;

#if cpp
import funkin.modding.events.ScriptEvent;
import funkin.modding.module.Module;
import funkin.play.PlayState;
import funkin.play.notes.NoteSprite;

/**
 * Bridges ModuleHandler script events into Psych Lua callbacks and drives live hot-reload.
 *
 * Registered once by `PsychLuaHandler.initialize()` (C++ targets only). Priority 500 so
 * the bridge observes cancelable events before default (1000) modules act on them.
 *
 * Locked dispatch map (Psych 1.0.4 parity):
 * - COUNTDOWN_START  -> `onStartCountdown()`            (Function_Stop cancels the countdown event)
 * - COUNTDOWN_STEP   -> `onCountdownTick(counter)`
 * - SONG_STEP_HIT    -> `onStepHit()`
 * - SONG_BEAT_HIT    -> `onBeatHit()`
 * - SONG_EVENT       -> `onEvent(name, value1, value2)` (Function_Stop cancels)
 * - NOTE_HIT         -> `goodNoteHit` / `opponentNoteHit` by strumline ownership
 * - NOTE_MISS        -> `noteMiss`
 * - NOTE_GHOST_MISS  -> `onGhostTap`
 * - UPDATE           -> `onUpdate(elapsed)` plus `PsychLuaHandler.pollScriptChanges`
 */
class LuaEventBridge extends Module
{
  public function new():Void
  {
    super('psych-lua-bridge', 500);
  }

  override public function onUpdate(event:UpdateScriptEvent):Void
  {
    if (!PsychLuaHandler.hasLiveScripts()) return;
    PsychLuaHandler.pollScriptChanges(event.elapsed);
    PsychLuaHandler.callOnLuas('onUpdate', [event.elapsed], true);
  }

  override public function onCountdownStart(event:CountdownScriptEvent):Void
  {
    if (!PsychLuaHandler.hasLiveScripts()) return;
    if (PsychLuaHandler.callOnLuas('onStartCountdown')) event.cancelEvent();
  }

  override public function onCountdownStep(event:CountdownScriptEvent):Void
  {
    if (!PsychLuaHandler.hasLiveScripts()) return;
    PsychLuaHandler.callOnLuas('onCountdownTick', [countdownIndex(event.step)], true);
  }

  override public function onCountdownEnd(event:CountdownScriptEvent):Void
  {
    if (!PsychLuaHandler.hasLiveScripts()) return;
    PsychLuaHandler.callOnLuas('onCountdownTick', [4], true);
  }

  override public function onStepHit(event:SongTimeScriptEvent):Void
  {
    if (!PsychLuaHandler.hasLiveScripts()) return;
    PsychLuaHandler.callOnLuas('onStepHit', [], true);
  }

  override public function onBeatHit(event:SongTimeScriptEvent):Void
  {
    if (!PsychLuaHandler.hasLiveScripts()) return;
    PsychLuaHandler.callOnLuas('onBeatHit', [], true);
  }

  /** Psych's onCountdownTick counter: 0=THREE, 1=TWO, 2=ONE, 3=GO. */
  function countdownIndex(step:funkin.play.Countdown.CountdownStep):Int
  {
    return switch (step)
    {
      case THREE: 0;
      case TWO: 1;
      case ONE: 2;
      case GO: 3;
      default: -1;
    }
  }

  override public function onSongEvent(event:SongEventScriptEvent):Void
  {
    if (!PsychLuaHandler.hasLiveScripts()) return;

    var name:String = event.eventData != null ? event.eventData.eventKind : '';
    var value1:String = '';
    var value2:String = '';

    var value:Dynamic = event.eventData != null ? event.eventData.value : null;
    if (value != null)
    {
      if (Std.isOfType(value, Array))
      {
        var arr:Array<Dynamic> = cast value;
        if (arr.length > 0) value1 = Std.string(arr[0]);
        if (arr.length > 1) value2 = Std.string(arr[1]);
      }
      else if (Reflect.isObject(value))
      {
        var v1:Dynamic = Reflect.field(value, 'value1');
        var v2:Dynamic = Reflect.field(value, 'value2');
        if (v1 != null) value1 = Std.string(v1);
        if (v2 != null) value2 = Std.string(v2);
        if (v1 == null && v2 == null) value1 = Std.string(value);
      }
      else
      {
        value1 = Std.string(value);
      }
    }

    trace('[PSYCH LUA] onEvent("$name", "$value1", "$value2")');
    if (PsychLuaHandler.callOnLuas('onEvent', [name, value1, value2])) event.cancelEvent();
  }

  override public function onNoteHit(event:HitNoteScriptEvent):Void
  {
    if (event.note == null) return;
    if (!PsychLuaHandler.hasLiveScripts()) return;

    var args:Array<Dynamic> = [event.note.direction, event.note, event.note.isHoldNote];
    var callback:String = isPlayerNote(event.note) ? 'goodNoteHit' : 'opponentNoteHit';
    if (PsychLuaHandler.callOnLuas(callback, args)) event.cancelEvent();
  }

  override public function onNoteMiss(event:NoteScriptEvent):Void
  {
    if (event.note == null) return;
    if (!PsychLuaHandler.hasLiveScripts()) return;
    if (PsychLuaHandler.callOnLuas('noteMiss', [event.note.direction, event.note, event.note.isHoldNote])) event.cancelEvent();
  }

  override public function onNoteGhostMiss(event:GhostMissNoteScriptEvent):Void
  {
    if (!PsychLuaHandler.hasLiveScripts()) return;
    if (PsychLuaHandler.callOnLuas('onGhostTap', [event.dir])) event.cancelEvent();
  }

  /**
   * Player vs opponent ownership: notes are still members of their strumline's group
   * when NOTE_HIT is dispatched (PlayState hits the note only after the event).
   */
  function isPlayerNote(note:NoteSprite):Bool
  {
    var instance:Null<PlayState> = PlayState.instance;
    if (instance == null || instance.playerStrumline == null || instance.playerStrumline.notes?.members == null) return false;
    return instance.playerStrumline.notes.members.indexOf(note) != -1;
  }
}
#end
