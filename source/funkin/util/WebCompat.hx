package funkin.util;

using funkin.util.AnsiUtil;

/**
 * HTML5 console/TV browser compatibility detection.
 *
 * Detects PlayStation browsers (PS3/PS4/PS5), smart TV browsers, and whether
 * the browser can actually provide a WebGL rendering context. The results gate
 * "console-compat safe mode": when safe mode is on, the game is allowed to boot
 * with lime's Canvas renderer fallback instead of aborting with an error screen
 * (see `Main`), and platform-specific input quirks can consult these flags.
 *
 * Call `WebCompat.init()` once, early in boot (before the renderer gate in
 * `Main.init()`). On non-HTML5 targets this is a no-op stub so native code can
 * call it unconditionally.
 */
@:nullSafety
class WebCompat
{
  /**
   * Whether the game should boot in console-compat safe mode
   * (Canvas renderer allowed instead of a hard error).
   * True when running in a PlayStation browser, when the WebGL probe fails,
   * or when the build forces canvas (`-Dcanvas`).
   */
  public static var safeMode(default, null):Bool = false;

  /**
   * True when running inside a PlayStation browser (PS3, PS4 or PS5).
   */
  public static var isPlayStation(default, null):Bool = false;

  /**
   * Detected PlayStation generation (3, 4 or 5).
   * `0` when not running on a PlayStation browser.
   */
  public static var playStationVersion(default, null):Int = 0;

  /**
   * True when running inside a smart TV browser (webOS, Tizen, Android TV,
   * HbbTV, Roku, etc.). Mirrors the TV sniff in `Preferences`, extended.
   */
  public static var isTV(default, null):Bool = false;

  /**
   * Result of the boot-time WebGL capability probe.
   * `true` on native targets (no probing needed) and on web when a
   * WebGL (or experimental-WebGL) context could be created.
   */
  public static var webglAvailable(default, null):Bool = true;

  /**
   * Coarse platform id: `"native"`, `"web"`, `"ps3"`, `"ps4"`, `"ps5"` or `"tv"`.
   */
  public static var platform(default, null):String = #if html5 "web" #else "native" #end;

  static var initialized:Bool = false;

  /**
   * Probes the environment once. Safe to call multiple times (subsequent calls
   * are ignored). Results are exposed through the static fields above.
   */
  public static function init():Void
  {
    if (initialized) return;
    initialized = true;

    #if html5
    var ua:String = js.Browser.window.navigator.userAgent;

    if (~/PlayStation 3/i.match(ua))
    {
      isPlayStation = true;
      playStationVersion = 3;
    }
    else if (~/PlayStation 4/i.match(ua))
    {
      isPlayStation = true;
      playStationVersion = 4;
    }
    else if (~/PlayStation 5/i.match(ua))
    {
      isPlayStation = true;
      playStationVersion = 5;
    }

    if (~/SmartTV|Web0S|webOS|Tizen|NetCast|HbbTV|GoogleTV|Vidaa|FirefoxTV|SMART-TV|AndroidTV|AppleTV|FireTV|Roku|CrKey|NetTV|Opera TV|Vizio/i.match(ua))
    {
      isTV = true;
    }

    webglAvailable = probeWebGL();

    // Console-compat safe mode: PlayStation browsers (known canvas-only
    // runtimes, e.g. PS4's WebKit), machines without WebGL, and builds that
    // explicitly force the canvas renderer for PS emulation/testing.
    safeMode = isPlayStation || !webglAvailable #if canvas || true #end;

    if (isPlayStation)
      platform = 'ps$playStationVersion';
    else if (isTV)
      platform = 'tv';

    trace('WEBCOMPAT '.bold() + 'platform=$platform safeMode=$safeMode webgl=$webglAvailable');
    #end
  }

  #if html5
  /**
   * Tries to create a WebGL rendering context on a throwaway canvas.
   * Returns false when the browser cannot provide WebGL (e.g. PS4's WebKit),
   * which forces lime's canvas renderer fallback.
   */
  static function probeWebGL():Bool
  {
    try
    {
      var canvas:js.html.CanvasElement = js.Browser.document.createCanvasElement();
      if (canvas.getContext("webgl") != null) return true;
      if (canvas.getContext("experimental-webgl") != null) return true;
      return false;
    }
    catch (e:Dynamic)
    {
      trace('WEBCOMPAT '.bold() + 'WebGL probe threw: $e');
      return false;
    }
  }
  #end
}
