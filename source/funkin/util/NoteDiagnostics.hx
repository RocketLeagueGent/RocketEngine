package funkin.util;

import haxe.Timer;

/**
 * Running gameplay counters for the note spawn/kill pipeline, flushed to
 * note_diag.log next to the executable every few seconds during gameplay.
 * Each flush reports which path consumed notes (sampling, past-skip, budget
 * deferral), how long a spawn actually took (build vs incoming dispatch),
 * the live strumline cursor and song clock, plus every kill fired before the
 * note's strum window, so a single playtest shows exactly where notes are
 * being lost without a console attached. All counters are O(1) and
 * unconditional.
 */
class NoteDiagnostics
{
  static final FLUSH_INTERVAL_SECONDS:Float = 5.0;

  static var spawned:Int = 0;
  static var sampledSkipped:Int = 0;
  static var pastSkipped:Int = 0;
  static var budgetBreaks:Int = 0;
  static var kills:Int = 0;
  static var earlyKills:Int = 0;
  static var playerChartNotes:Int = 0;
  static var opponentChartNotes:Int = 0;
  static var buildMicrosSum:Float = 0.0;
  static var dispatchMicrosSum:Float = 0.0;
  static var constructMicrosSum:Float = 0.0;
  static var setupMicrosSum:Float = 0.0;
  static var postMicrosSum:Float = 0.0;
  static var holdMicrosSum:Float = 0.0;
  static var frameMsSum:Float = 0.0;
  static var frameMsMax:Float = 0.0;
  static var frameCount:Int = 0;
  static var lastCallAt:Float = 0.0;
  static var nextFlushAt:Float = 0.0;
  static var windowStartedAt:Float = 0.0;

  /**
   * A note sprite was constructed, configured, and dispatched for rendering.
   * @param buildMicros Wall time spent building the sprite(s), in microseconds.
   * @param dispatchMicros Wall time spent dispatching the incoming event, in microseconds.
   */
  public static function onNoteSpawned(buildMicros:Float, dispatchMicros:Float):Void
  {
    spawned++;
    buildMicrosSum += buildMicros;
    dispatchMicrosSum += dispatchMicros;
  }

  /**
   * Sub-phase wall time for one note sprite build, split into pooled-sprite
   * construction, style/graphic setup, and final color/position configuration.
   * Lets a log line attribute the spawn cost without a profiler attached.
   * @param constructMicros Time to pop or allocate the note sprite.
   * @param setupMicros Time to resolve the note kind/style and apply frames and geometry.
   * @param postMicros Time to apply color, scale, and screen position.
   */
  public static function onNoteBuildPhases(constructMicros:Float, setupMicros:Float, postMicros:Float):Void
  {
    constructMicrosSum += constructMicros;
    setupMicrosSum += setupMicros;
    postMicrosSum += postMicros;
  }

  /**
   * Sub-phase wall time for the sustain trail built alongside one note.
   * Near zero for notes without holds.
   * @param holdMicros Time to construct the hold note sprite.
   */
  public static function onHoldBuilt(holdMicros:Float):Void
  {
    holdMicrosSum += holdMicros;
  }

  /**
   * A note was skipped by the visual-pitch sampler (closer than the minimum
   * pixel pitch to the previous spawned note on the same column).
   */
  public static function onSampledSkip():Void
  {
    sampledSkipped++;
  }

  /**
   * A note was skipped as already past the hit window (spawn backlog).
   */
  public static function onPastSkip():Void
  {
    pastSkipped++;
  }

  /**
   * The spawn loop deferred remaining in-window notes to the next frame.
   */
  public static function onBudgetBreak():Void
  {
    budgetBreaks++;
  }

  /**
   * A note sprite was killed. `early` marks kills fired before the note's
   * strum window even opened, which should never happen in normal play.
   */
  public static function onNoteKill(early:Bool):Void
  {
    kills++;
    if (early) earlyKills++;
  }

  /**
   * Record the note totals a strumline applied, keeping the latest count per
   * side so the log can be compared against the chart file's own totals.
   */
  public static function onChartApplied(isPlayer:Bool, count:Int):Void
  {
    if (isPlayer)
      playerChartNotes = count;
    else
      opponentChartNotes = count;
  }

  /**
   * Record both strumline note-array lengths directly from PlayState's split,
   * bypassing the per-strumline `isPlayer` flag (which is false on the player
   * strumline during botplay and would otherwise route the count to the
   * opponent bucket). This keeps the logged totals unambiguous.
   * @param playerLen Note entries routed to the player strumline.
   * @param opponentLen Note entries routed to the opponent strumline.
   */
  public static function onChartSplit(playerLen:Int, opponentLen:Int):Void
  {
    playerChartNotes = playerLen;
    opponentChartNotes = opponentLen;
  }

  /**
   * Append one interval line to note_diag.log if the flush interval elapsed.
   * Called from both strumlines every frame with that strumline's live cursor
   * state; the timestamp guard makes every call after the first within an
   * interval a no-op.
   * @param dataLen Note data entries currently applied to the calling strumline.
   * @param nextIdx Cursor into that note data (entries below are consumed).
   * @param songPos Conductor song position in milliseconds.
   * @param startTs PlayState start timestamp in milliseconds.
   * @param speed Scroll speed the strumline renders with.
   * @param frontMs Song-time distance to the next unconsumed note, or -1 when none.
   */
  public static function maybeFlush(dataLen:Int, nextIdx:Int, songPos:Float, startTs:Float, speed:Float, frontMs:Float):Void
  {
    final now:Float = Timer.stamp();
    if (lastCallAt > 0.0 && now - lastCallAt > 0.0005)
    {
      final frameMs:Float = (now - lastCallAt) * 1000.0;
      frameMsSum += frameMs;
      if (frameMs > frameMsMax) frameMsMax = frameMs;
      frameCount++;
    }
    lastCallAt = now;

    if (nextFlushAt == 0.0)
    {
      nextFlushAt = now + FLUSH_INTERVAL_SECONDS;
      windowStartedAt = now;
      return;
    }
    if (now < nextFlushAt) return;
    nextFlushAt = now + FLUSH_INTERVAL_SECONDS;

    final elapsedS:Float = Math.round((now - windowStartedAt) * 10) / 10;
    final avgFrameMs:Float = frameCount > 0 ? Math.round(frameMsSum / frameCount * 10) / 10 : -1.0;
    final maxFrameMs:Float = Math.round(frameMsMax * 10) / 10;
    final avgBuildUs:Float = spawned > 0 ? Math.round(buildMicrosSum / spawned) : -1.0;
    final avgDispatchUs:Float = spawned > 0 ? Math.round(dispatchMicrosSum / spawned) : -1.0;
    final avgConstructUs:Float = spawned > 0 ? Math.round(constructMicrosSum / spawned) : -1.0;
    final avgSetupUs:Float = spawned > 0 ? Math.round(setupMicrosSum / spawned) : -1.0;
    final avgPostUs:Float = spawned > 0 ? Math.round(postMicrosSum / spawned) : -1.0;
    final avgHoldUs:Float = spawned > 0 ? Math.round(holdMicrosSum / spawned) : -1.0;
    final line:String = 't=+${elapsedS}s spawned=$spawned sampled=$sampledSkipped past=$pastSkipped '
      + 'budgetBreaks=$budgetBreaks kills=$kills earlyKills=$earlyKills chart=player:$playerChartNotes/opp:$opponentChartNotes '
      + 'dataLen=$dataLen nextIdx=$nextIdx songPos=${Math.round(songPos)} startTs=${Math.round(startTs)} speed=$speed front=${Math.round(frontMs)} '
      + 'frameMs=$avgFrameMs maxFrameMs=$maxFrameMs buildUs=$avgBuildUs dispatchUs=$avgDispatchUs '
      + 'constructUs=$avgConstructUs setupUs=$avgSetupUs posUs=$avgPostUs holdUs=$avgHoldUs\n';
    windowStartedAt = now;

    spawned = 0;
    sampledSkipped = 0;
    pastSkipped = 0;
    budgetBreaks = 0;
    kills = 0;
    earlyKills = 0;
    buildMicrosSum = 0.0;
    dispatchMicrosSum = 0.0;
    constructMicrosSum = 0.0;
    setupMicrosSum = 0.0;
    postMicrosSum = 0.0;
    holdMicrosSum = 0.0;
    frameMsSum = 0.0;
    frameMsMax = 0.0;
    frameCount = 0;

    #if sys
    try
    {
      var target:String = haxe.io.Path.directory(Sys.executablePath()) + '/note_diag.log';
      var handle = sys.io.File.append(target, true);
      handle.writeString(line);
      handle.close();
    }
    catch (e:Dynamic)
    {
      trace('NoteDiagnostics: failed to write note_diag.log: $e');
    }
    #end
  }
}
