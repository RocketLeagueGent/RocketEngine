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
   * Floor for the scroll speed modifier. Notes must keep moving, otherwise they can never
   * reach the strumline (the strumline scroll math divides by the scroll speed).
   */
  public static final MIN_SCROLL_SPEED:Float = 0.05;

  /**
   * Floor for the playback rate modifier. A rate of zero would freeze the audio pipeline.
   */
  public static final MIN_PLAYBACK_RATE:Float = 0.05;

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
    if (value < MIN_SCROLL_SPEED) value = MIN_SCROLL_SPEED;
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
    if (value < MIN_PLAYBACK_RATE) value = MIN_PLAYBACK_RATE;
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
   * Psych key: `pbs` (Solar "Play Both Sides"). The player controls BOTH
   * strumlines with the same keys: opponent notes are input-judged and count
   * for score, health and misses.
   * @default `false`
   */
  public static var playBothSides(get, set):Bool;

  static function get_playBothSides():Bool
  {
    return Save?.instance?.options?.gameplayPlayBothSides ?? false;
  }

  static function set_playBothSides(value:Bool):Bool
  {
    var save:Save = Save.instance;
    save.options.gameplayPlayBothSides = value;
    Save.system.flush();
    return value;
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

  /**
   * Reset every modifier to the Psych 1.0.4 defaults.
   */
  public static function resetToDefaults():Void
  {
    scrollType = 'multiplicative';
    scrollSpeed = 1.0;
    playbackRate = 1.0;
    healthGain = 1.0;
    healthLoss = 1.0;
    instakill = false;
    practice = false;
    botplay = false;
    playBothSides = false;
  }
}
