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
  static var frameMsSum:Float = 0.0;
  static var frameMsMax:Float = 0.0;
  static var frameCount:Int = 0;
  static var lastCallAt:Float = 0.0;
  static var nextFlushAt:Float = 0.0;
  static var windowStartedAt:Float = 0.0;
  static var popupsCreated:Int = 0;
  static var updateMicrosMax:Float = 0.0;
  static var drawMicrosMax:Float = 0.0;
  static var updateStartedAt:Float = 0.0;
  static var drawStartedAt:Float = 0.0;
  static var gapMicrosMax:Float = 0.0;
  static var lastFrameEndAt:Float = 0.0;
  static var focused:Bool = true;
  static var pauseOccurred:Bool = false;

  /**
   * Track whether the game window currently has focus, so a freeze can be
   * distinguished from flixel's focus-loss throttling and auto-pause.
   */
  public static function setFocused(value:Bool):Void
  {
    focused = value;
  }

  /**
   * Flag that the game paused during this window. A pause can stop the
   * update loop (and with it the flush), so a huge gap that follows is
   * attributable to the pause rather than the engine.
   */
  public static function onPause():Void
  {
    pauseOccurred = true;
  }

  /**
   * A judgement or combo popup sprite was created.
   */
  public static function onPopupCreated():Void
  {
    popupsCreated++;
  }

  /**
   * Mark the start of this frame's PlayState update span. The time since the
   * previous frame's render ended is the engine gap between frames, measured
   * directly so a freeze can be attributed to update, draw, or the gap.
   */
  public static function markUpdateBegin():Void
  {
    final now:Float = Timer.stamp();
    if (lastFrameEndAt > 0.0)
    {
      final gapMicros:Float = (now - lastFrameEndAt) * 1000000.0;
      if (gapMicros > gapMicrosMax) gapMicrosMax = gapMicros;
    }
    updateStartedAt = now;
  }

  /**
   * Record this frame's PlayState update span; the slowest span in the
   * window is reported so a multi-second freeze can be attributed to
   * game logic rather than rendering or the gap between frames.
   */
  public static function markUpdateEnd():Void
  {
    final micros:Float = (Timer.stamp() - updateStartedAt) * 1000000.0;
    if (micros > updateMicrosMax) updateMicrosMax = micros;
  }

  /**
   * Mark the start of this frame's render span.
   */
  public static function markDrawBegin():Void
  {
    drawStartedAt = Timer.stamp();
  }

  /**
   * Record this frame's render span; the slowest span in the window is
   * reported alongside the slowest update span. Also stamps the frame end
   * so the next update can measure the gap between frames.
   */
  public static function markDrawEnd():Void
  {
    final now:Float = Timer.stamp();
    final micros:Float = (now - drawStartedAt) * 1000000.0;
    if (micros > drawMicrosMax) drawMicrosMax = micros;
    lastFrameEndAt = now;
  }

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
    #if cpp
    final heapMB:Int = Math.round(cpp.vm.Gc.memInfo(cpp.vm.Gc.MEM_INFO_USAGE) / 1048576.0);
    #else
    final heapMB:Int = -1;
    #end
    final line:String = 't=+${elapsedS}s spawned=$spawned sampled=$sampledSkipped past=$pastSkipped '
      + 'budgetBreaks=$budgetBreaks kills=$kills earlyKills=$earlyKills chart=player:$playerChartNotes/opp:$opponentChartNotes '
      + 'dataLen=$dataLen nextIdx=$nextIdx songPos=${Math.round(songPos)} startTs=${Math.round(startTs)} speed=$speed front=${Math.round(frontMs)} '
      + 'frameMs=$avgFrameMs maxFrameMs=$maxFrameMs buildUs=$avgBuildUs dispatchUs=$avgDispatchUs popups=$popupsCreated '
      + 'slowUpd=${Math.round(updateMicrosMax / 1000)} slowDraw=${Math.round(drawMicrosMax / 1000)} memMB=$heapMB '
      + 'slowGap=${Math.round(gapMicrosMax / 1000)} focus=${focused ? 1 : 0} pauseOcc=${pauseOccurred ? 1 : 0}\n';
    windowStartedAt = now;

    spawned = 0;
    sampledSkipped = 0;
    pastSkipped = 0;
    budgetBreaks = 0;
    kills = 0;
    earlyKills = 0;
    buildMicrosSum = 0.0;
    dispatchMicrosSum = 0.0;
    frameMsSum = 0.0;
    frameMsMax = 0.0;
    frameCount = 0;
    popupsCreated = 0;
    updateMicrosMax = 0.0;
    drawMicrosMax = 0.0;
    gapMicrosMax = 0.0;
    pauseOccurred = false;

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
