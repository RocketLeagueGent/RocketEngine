package funkin.modding.events;

import funkin.modding.IScriptedClass.IPlayStateScriptedClass;
import funkin.modding.IScriptedClass;
import funkin.modding.module.Module;

/**
 * Utility functions to assist with handling scripted classes.
 */
@:nullSafety
class ScriptEventDispatcher
{
  /**
   * Invoke the given event hook on the given scripted class.
   *
   * Every `ScriptEventType` maps to exactly one scripted-class "family" (note,
   * dialogue, BPM-synced, PlayState, etc.). We classify the event with a single
   * `switch` and then perform at most one `Std.isOfType` check for that family,
   * instead of walking an 8-branch interface chain (each with its own `isOfType`
   * plus a linear `.contains()` scan) on every dispatch. This keeps the hot
   * gameplay path (note hits/misses) cheap regardless of build type.
   *
   * Event types with no matching family (`KEY_DOWN`, `KEY_UP`) fall through to
   * `default` and throw, so unhandled types are still surfaced.
   *
   * @param target The target class to call script hooks on.
   * @param event The event, which determines the script hook to call and provides parameters for it.
   */
  public static function callEvent(target:Null<IScriptedClass>, event:ScriptEvent):Void
  {
    if (target == null || event == null) return;

    target.onScriptEvent(event);

    // If one target says to stop propagation, stop.
    if (!event.shouldPropagate) return;

    switch (event.type)
    {
      case CREATE:
        target.onCreate(event);
      case STATE_CREATE:
        if (Std.isOfType(target, Module))
        {
          var t:Module = cast(target, Module);
          t.onStateCreate(event);
        }
      case DESTROY:
        target.onDestroy(event);
      case UPDATE:
        target.onUpdate(cast event);
      case ADDED:
        if (Std.isOfType(target, IStateStageProp))
        {
          var t:IStateStageProp = cast(target, IStateStageProp);
          t.onAdd(cast event);
        }
      case DIALOGUE_START:
        if (Std.isOfType(target, IDialogueScriptedClass))
        {
          var t:IDialogueScriptedClass = cast(target, IDialogueScriptedClass);
          t.onDialogueStart(cast event);
        }
      case DIALOGUE_LINE:
        if (Std.isOfType(target, IDialogueScriptedClass))
        {
          var t:IDialogueScriptedClass = cast(target, IDialogueScriptedClass);
          t.onDialogueLine(cast event);
        }
      case DIALOGUE_COMPLETE_LINE:
        if (Std.isOfType(target, IDialogueScriptedClass))
        {
          var t:IDialogueScriptedClass = cast(target, IDialogueScriptedClass);
          t.onDialogueCompleteLine(cast event);
        }
      case DIALOGUE_SKIP:
        if (Std.isOfType(target, IDialogueScriptedClass))
        {
          var t:IDialogueScriptedClass = cast(target, IDialogueScriptedClass);
          t.onDialogueSkip(cast event);
        }
      case DIALOGUE_END:
        if (Std.isOfType(target, IDialogueScriptedClass))
        {
          var t:IDialogueScriptedClass = cast(target, IDialogueScriptedClass);
          t.onDialogueEnd(cast event);
        }
      case NOTE_INCOMING:
        if (Std.isOfType(target, INoteScriptedClass))
        {
          var t:INoteScriptedClass = cast(target, INoteScriptedClass);
          t.onNoteIncoming(cast event);
        }
      case NOTE_HIT:
        if (Std.isOfType(target, INoteScriptedClass))
        {
          var t:INoteScriptedClass = cast(target, INoteScriptedClass);
          t.onNoteHit(cast event);
        }
      case NOTE_MISS:
        if (Std.isOfType(target, INoteScriptedClass))
        {
          var t:INoteScriptedClass = cast(target, INoteScriptedClass);
          t.onNoteMiss(cast event);
        }
      case NOTE_HOLD_DROP:
        if (Std.isOfType(target, INoteScriptedClass))
        {
          var t:INoteScriptedClass = cast(target, INoteScriptedClass);
          t.onNoteHoldDrop(cast event);
        }
      case SONG_BEAT_HIT:
        if (Std.isOfType(target, IBPMSyncedScriptedClass))
        {
          var t:IBPMSyncedScriptedClass = cast(target, IBPMSyncedScriptedClass);
          t.onBeatHit(cast event);
        }
      case SONG_STEP_HIT:
        if (Std.isOfType(target, IBPMSyncedScriptedClass))
        {
          var t:IBPMSyncedScriptedClass = cast(target, IBPMSyncedScriptedClass);
          t.onStepHit(cast event);
        }
      case NOTE_GHOST_MISS:
        if (Std.isOfType(target, IPlayStateScriptedClass))
        {
          var t:IPlayStateScriptedClass = cast(target, IPlayStateScriptedClass);
          t.onNoteGhostMiss(cast event);
        }
      case SONG_START:
        if (Std.isOfType(target, IPlayStateScriptedClass))
        {
          var t:IPlayStateScriptedClass = cast(target, IPlayStateScriptedClass);
          t.onSongStart(event);
        }
      case SONG_END:
        if (Std.isOfType(target, IPlayStateScriptedClass))
        {
          var t:IPlayStateScriptedClass = cast(target, IPlayStateScriptedClass);
          t.onSongEnd(event);
        }
      case SONG_RETRY:
        if (Std.isOfType(target, IPlayStateScriptedClass))
        {
          var t:IPlayStateScriptedClass = cast(target, IPlayStateScriptedClass);
          t.onSongRetry(cast event);
        }
      case GAME_OVER:
        if (Std.isOfType(target, IPlayStateScriptedClass))
        {
          var t:IPlayStateScriptedClass = cast(target, IPlayStateScriptedClass);
          t.onGameOver(event);
        }
      case PAUSE:
        if (Std.isOfType(target, IPlayStateScriptedClass))
        {
          var t:IPlayStateScriptedClass = cast(target, IPlayStateScriptedClass);
          t.onPause(cast event);
        }
      case RESUME:
        if (Std.isOfType(target, IPlayStateScriptedClass))
        {
          var t:IPlayStateScriptedClass = cast(target, IPlayStateScriptedClass);
          t.onResume(event);
        }
      case SONG_EVENT:
        if (Std.isOfType(target, IPlayStateScriptedClass))
        {
          var t:IPlayStateScriptedClass = cast(target, IPlayStateScriptedClass);
          t.onSongEvent(cast event);
        }
      case COUNTDOWN_START:
        if (Std.isOfType(target, IPlayStateScriptedClass))
        {
          var t:IPlayStateScriptedClass = cast(target, IPlayStateScriptedClass);
          t.onCountdownStart(cast event);
        }
      case COUNTDOWN_STEP:
        if (Std.isOfType(target, IPlayStateScriptedClass))
        {
          var t:IPlayStateScriptedClass = cast(target, IPlayStateScriptedClass);
          t.onCountdownStep(cast event);
        }
      case COUNTDOWN_END:
        if (Std.isOfType(target, IPlayStateScriptedClass))
        {
          var t:IPlayStateScriptedClass = cast(target, IPlayStateScriptedClass);
          t.onCountdownEnd(cast event);
        }
      case SONG_LOADED:
        if (Std.isOfType(target, IPlayStateScriptedClass))
        {
          var t:IPlayStateScriptedClass = cast(target, IPlayStateScriptedClass);
          t.onSongLoaded(cast event);
        }
      case STATE_CHANGE_BEGIN:
        if (Std.isOfType(target, IStateChangingScriptedClass))
        {
          var t:IStateChangingScriptedClass = cast(target, IStateChangingScriptedClass);
          t.onStateChangeBegin(cast event);
        }
      case STATE_CHANGE_END:
        if (Std.isOfType(target, IStateChangingScriptedClass))
        {
          var t:IStateChangingScriptedClass = cast(target, IStateChangingScriptedClass);
          t.onStateChangeEnd(cast event);
        }
      case SUBSTATE_OPEN_BEGIN:
        if (Std.isOfType(target, IStateChangingScriptedClass))
        {
          var t:IStateChangingScriptedClass = cast(target, IStateChangingScriptedClass);
          t.onSubStateOpenBegin(cast event);
        }
      case SUBSTATE_OPEN_END:
        if (Std.isOfType(target, IStateChangingScriptedClass))
        {
          var t:IStateChangingScriptedClass = cast(target, IStateChangingScriptedClass);
          t.onSubStateOpenEnd(cast event);
        }
      case SUBSTATE_CLOSE_BEGIN:
        if (Std.isOfType(target, IStateChangingScriptedClass))
        {
          var t:IStateChangingScriptedClass = cast(target, IStateChangingScriptedClass);
          t.onSubStateCloseBegin(cast event);
        }
      case SUBSTATE_CLOSE_END:
        if (Std.isOfType(target, IStateChangingScriptedClass))
        {
          var t:IStateChangingScriptedClass = cast(target, IStateChangingScriptedClass);
          t.onSubStateCloseEnd(cast event);
        }
      case FOCUS_LOST:
        if (Std.isOfType(target, IStateChangingScriptedClass))
        {
          var t:IStateChangingScriptedClass = cast(target, IStateChangingScriptedClass);
          t.onFocusLost(cast event);
        }
      case FOCUS_GAINED:
        if (Std.isOfType(target, IStateChangingScriptedClass))
        {
          var t:IStateChangingScriptedClass = cast(target, IStateChangingScriptedClass);
          t.onFocusGained(cast event);
        }
      case CAPSULE_SELECTED:
        if (Std.isOfType(target, IFreeplayScriptedClass))
        {
          var t:IFreeplayScriptedClass = cast target;
          t.onCapsuleSelected(cast event);
        }
      case DIFFICULTY_SWITCH:
        if (Std.isOfType(target, IFreeplayScriptedClass))
        {
          var t:IFreeplayScriptedClass = cast target;
          t.onDifficultySwitch(cast event);
        }
      case SONG_SELECTED:
        if (Std.isOfType(target, IFreeplayScriptedClass))
        {
          var t:IFreeplayScriptedClass = cast target;
          t.onSongSelected(cast event);
        }
      case FREEPLAY_INTRO:
        if (Std.isOfType(target, IFreeplayScriptedClass))
        {
          var t:IFreeplayScriptedClass = cast target;
          t.onFreeplayIntroDone(cast event);
        }
      case FREEPLAY_OUTRO:
        if (Std.isOfType(target, IFreeplayScriptedClass))
        {
          var t:IFreeplayScriptedClass = cast target;
          t.onFreeplayOutro(cast event);
        }
      case FREEPLAY_CLOSE:
        if (Std.isOfType(target, IFreeplayScriptedClass))
        {
          var t:IFreeplayScriptedClass = cast target;
          t.onFreeplayClose(cast event);
        }
      case CHARACTER_SELECTED:
        if (Std.isOfType(target, ICharacterSelectScriptedClass))
        {
          var t:ICharacterSelectScriptedClass = cast target;
          t.onCharacterSelect(cast event);
        }
      case CHARACTER_DESELECTED:
        if (Std.isOfType(target, ICharacterSelectScriptedClass))
        {
          var t:ICharacterSelectScriptedClass = cast target;
          t.onCharacterDeselect(cast event);
        }
      case CHARACTER_CONFIRMED:
        if (Std.isOfType(target, ICharacterSelectScriptedClass))
        {
          var t:ICharacterSelectScriptedClass = cast target;
          t.onCharacterConfirm(cast event);
        }
      default:
        // If we reach this case, a script event was dispatched while not being properly handled.
        // Throw an error so we know to add additional fallbacks.
        throw 'No corresponding function called for dispatched event type: ${event.type}';
    }
  }

  public static function callEventOnAllTargets(targets:Iterator<IScriptedClass>, event:ScriptEvent):Void
  {
    if (targets == null || event == null) return;

    if (Std.isOfType(targets, Array))
    {
      var t = cast(targets, Array<Dynamic>);
      if (t.length == 0) return;
    }

    for (target in targets)
    {
      var t:IScriptedClass = cast target;
      if (t == null) continue;

      callEvent(t, event);

      // If one target says to stop propagation, stop.
      if (!event.shouldPropagate)
      {
        return;
      }
    }
  }
}
