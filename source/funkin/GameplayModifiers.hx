package funkin;

import funkin.save.Save;

/**
 * Psych Engine 1.0.4 gameplay modifiers (Psych's `ClientPrefs.gameplaySettings` map).
 *
 * Persisted in the save file, edited from Freeplay via `GameplayModifiersSubState` (M key),
 * and applied by PlayState (scroll speed, health multipliers, instakill) as well as the
 * song launch parameters (practice, botplay, playback rate).
 *
 * Psych Lua parity: these back the `getGameplaySetting`/`setGameplaySetting` callbacks.
 */
class GameplayModifiers
{
  /**
   * Minimum note scroll speed allowed (Psych: `minValue` of scrollspeed).
   */
  public static final MIN_SCROLL_SPEED:Float = 0.35;

  /**
   * Maximum scroll speed when the scroll type is `multiplicative`.
   */
  public static final MAX_SCROLL_SPEED_MULT:Float = 3.0;

  /**
   * Maximum scroll speed when the scroll type is `constant`.
   */
  public static final MAX_SCROLL_SPEED_CONSTANT:Float = 6.0;

  /**
   * Minimum song playback rate (Psych: `minValue` of songspeed).
   */
  public static final MIN_PLAYBACK_RATE:Float = 0.5;

  /**
   * Maximum song playback rate.
   */
  public static final MAX_PLAYBACK_RATE:Float = 3.0;

  /**
   * Minimum health gain multiplier (Psych: `minValue` of healthgain).
   */
  public static final MIN_HEALTH_GAIN:Float = 0.0;

  /**
   * Maximum health gain multiplier.
   */
  public static final MAX_HEALTH_GAIN:Float = 5.0;

  /**
   * Minimum health loss multiplier (Psych: `minValue` of healthloss).
   */
  public static final MIN_HEALTH_LOSS:Float = 0.5;

  /**
   * Maximum health loss multiplier.
   */
  public static final MAX_HEALTH_LOSS:Float = 5.0;

  /**
   * How the scroll speed modifier applies to the chart's scroll speed.
   * Psych key: `scrolltype`. Either 'multiplicative' or 'constant'.
   * @default `multiplicative`
   */
  public static var scrollType(get, set):String;

  static function get_scrollType():String
  {
    return Save?.instance?.options?.gameplayScrollType ?? 'multiplicative';
  }

  static function set_scrollType(value:String):String
  {
    if (value != 'constant') value = 'multiplicative';
    var save:Save = Save.instance;
    save.options.gameplayScrollType = value;
    Save.system.flush();
    return value;
  }

  /**
   * Psych key: `scrollspeed`. Multiplier over the chart's speed (or the absolute
   * speed when the scroll type is 'constant').
   * @default `1`
   */
  public static var scrollSpeed(get, set):Float;

  static function get_scrollSpeed():Float
  {
    return Save?.instance?.options?.gameplayScrollSpeed ?? 1.0;
  }

  static function set_scrollSpeed(value:Float):Float
  {
    value = clamp(value, MIN_SCROLL_SPEED, maxScrollSpeed());
    var save:Save = Save.instance;
    save.options.gameplayScrollSpeed = value;
    Save.system.flush();
    return value;
  }

  /**
   * Psych key: `songspeed`. Song playback rate (pitch + tempo).
   * @default `1`
   */
  public static var playbackRate(get, set):Float;

  static function get_playbackRate():Float
  {
    return Save?.instance?.options?.gameplayPlaybackRate ?? 1.0;
  }

  static function set_playbackRate(value:Float):Float
  {
    value = clamp(value, MIN_PLAYBACK_RATE, MAX_PLAYBACK_RATE);
    var save:Save = Save.instance;
    save.options.gameplayPlaybackRate = value;
    Save.system.flush();
    return value;
  }

  /**
   * Psych key: `healthgain`. Multiplier applied to health gained from hitting notes.
   * @default `1`
   */
  public static var healthGain(get, set):Float;

  static function get_healthGain():Float
  {
    return Save?.instance?.options?.gameplayHealthGain ?? 1.0;
  }

  static function set_healthGain(value:Float):Float
  {
    value = clamp(value, MIN_HEALTH_GAIN, MAX_HEALTH_GAIN);
    var save:Save = Save.instance;
    save.options.gameplayHealthGain = value;
    Save.system.flush();
    return value;
  }

  /**
   * Psych key: `healthloss`. Multiplier applied to health lost from misses.
   * @default `1`
   */
  public static var healthLoss(get, set):Float;

  static function get_healthLoss():Float
  {
    return Save?.instance?.options?.gameplayHealthLoss ?? 1.0;
  }

  static function set_healthLoss(value:Float):Float
  {
    value = clamp(value, MIN_HEALTH_LOSS, MAX_HEALTH_LOSS);
    var save:Save = Save.instance;
    save.options.gameplayHealthLoss = value;
    Save.system.flush();
    return value;
  }

  /**
   * Psych key: `instakill`. Die instantly when a note is missed.
   * @default `false`
   */
  public static var instakill(get, set):Bool;

  static function get_instakill():Bool
  {
    return Save?.instance?.options?.gameplayInstakill ?? false;
  }

  static function set_instakill(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.gameplayInstakill = value;
    Save.system.flush();
    return value;
  }

  /**
   * Psych key: `practice`. Prevents death; scores are not saved.
   * @default `false`
   */
  public static var practice(get, set):Bool;

  static function get_practice():Bool
  {
    return Save?.instance?.options?.gameplayPractice ?? false;
  }

  static function set_practice(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.gameplayPractice = value;
    Save.system.flush();
    return value;
  }

  /**
   * Psych key: `botplay`. The CPU auto-hits player notes; scores are not saved.
   * @default `false`
   */
  public static var botplay(get, set):Bool;

  static function get_botplay():Bool
  {
    return Save?.instance?.options?.gameplayBotplay ?? false;
  }

  static function set_botplay(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.gameplayBotplay = value;
    Save.system.flush();
    return value;
  }

  /**
   * The scroll speed allowed by the current scroll type (3x multiplicative, 6 absolute).
   */
  public static function maxScrollSpeed():Float
  {
    return scrollType == 'constant' ? MAX_SCROLL_SPEED_CONSTANT : MAX_SCROLL_SPEED_MULT;
  }

  /**
   * Resolve the scroll speed strumlines should use, honoring the scroll type.
   * Psych: `songSpeed = chart.speed * scrollspeed`, or `songSpeed = scrollspeed` when constant.
   */
  public static function effectiveScrollSpeed(chartScrollSpeed:Float):Float
  {
    if (scrollType == 'constant') return scrollSpeed;
    return chartScrollSpeed * scrollSpeed;
  }

  static function clamp(value:Float, min:Float, max:Float):Float
  {
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }
}
