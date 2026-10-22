package funkin.util;

import haxe.Timer;

/**
 * Lightweight boot phase timer. Each mark() records the milliseconds since
 * the previous mark; finish() (called once, at the end of TitleState.create)
 * writes the full breakdown to boot_times.log next to the executable, so boot
 * regressions can be measured from a single launch with no console attached.
 */
class BootTimer
{
  static var startedAt:Float = 0.0;
  static var lastMarkAt:Float = 0.0;
  static var entries:Array<String> = [];
  static var finished:Bool = false;

  /**
   * Start timing from the Main constructor. Window creation happens before
   * this and is not covered.
   */
  public static function begin():Void
  {
    startedAt = Timer.stamp();
    lastMarkAt = startedAt;
    entries = [];
    finished = false;
  }

  /**
   * Record the time elapsed since the previous mark under the given phase name.
   */
  public static function mark(phase:String):Void
  {
    if (startedAt == 0.0) return;

    var now:Float = Timer.stamp();
    entries.push('${Math.round((now - lastMarkAt) * 1000)}ms  $phase');
    lastMarkAt = now;
  }

  /**
   * Record the final phase and write the breakdown to boot_times.log next to
   * the executable. Only the first call per process writes; the title state
   * can be re-entered later and must not overwrite the boot measurement.
   */
  public static function finish():Void
  {
    if (startedAt == 0.0 || finished) return;
    finished = true;

    var now:Float = Timer.stamp();
    var lines:Array<String> = ['${Math.round((now - startedAt) * 1000)}ms  TOTAL (Main constructor -> title ready)'];
    for (entry in entries)
    {
      lines.push(entry);
    }
    lines.push('${Math.round((now - lastMarkAt) * 1000)}ms  title screen ready');

    #if sys
    try
    {
      var target:String = haxe.io.Path.directory(Sys.executablePath()) + '/boot_times.log';
      sys.io.File.saveContent(target, lines.join('\n') + '\n');
      trace(' BOOT TIMINGS '.bold().bg_green() + ' Wrote ${lines.length} phases to $target');
    }
    catch (e:Dynamic)
    {
      trace('BootTimer: failed to write boot_times.log: $e');
    }
    #end
  }
}
