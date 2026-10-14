package funkin.util;

/**
 * Shared real-time throttle for beat-driven visual effects.
 *
 * Beats are measured in song time, so a chart playing at high playback rates
 * (e.g. 10x) fires beats far faster than real time. Visuals that respond to every
 * beat (health icons, characters, stage props, camera zoom, Lua `onBeatHit`) would
 * then stack and jitter. Each consumer keeps its own last-pass timestamp and calls
 * `allow()` so its channel bops at most once per `MIN_INTERVAL_MS` of real time,
 * no matter how fast the song plays. Step events are never throttled, so mods that
 * key logic off exact step numbers keep working.
 */
class BopThrottle
{
  /**
   * Minimum real time between bops of the same visual channel, in milliseconds.
   * 250ms caps any single channel at 4 bops per second.
   */
  public static final MIN_INTERVAL_MS:Int = 250;

  /**
   * Whether a channel whose last bop happened at `lastMs` may bop again.
   * @param lastMs The `FlxG.game.ticks` value from the channel's previous allowed bop.
   * @return True when enough real time has passed to bop again.
   */
  public static function allow(lastMs:Float):Bool
  {
    return FlxG.game.ticks - lastMs >= MIN_INTERVAL_MS;
  }
}
