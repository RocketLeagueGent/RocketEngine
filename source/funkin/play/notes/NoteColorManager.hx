package funkin.play.notes;

import funkin.graphics.shaders.NoteColorShader;
import funkin.save.Save;

/**
 * Applies the player's saved note colors to notes, hold notes, and player
 * strumline receptors. Two layered systems:
 *
 * 1. Psych 1.0.4 `arrowRGB`/`arrowRGBPixel`: RGBPalette channel colors
 *    (`out = min(tex.r * R + tex.g * G + tex.b * B, 1)`), run when the saved
 *    colors differ from Psych's defaults. Psych's note art is RGB-mask art
 *    (red = body, green = highlight, blue = shade); our native art is
 *    classic-colored, so the default state skips this stage entirely
 *    (identity — no shader, preserves note batching).
 * 2. Engine HSV offsets (hue 0-359 degrees, sat/val -255..+255), applied on
 *    top of the result; all-zero by default (color wheel menu).
 *
 * A shader attaches only when at least one system is active for the direction.
 */
class NoteColorManager
{
  public static final DEFAULT_HSV:Array<Array<Int>> = [[0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0]];

  /**
   * Get the saved HSV offsets for a note direction.
   * @return `[hue, saturation, value]`, or all-zero if unset.
   */
  public static function getDirectionHsv(direction:Int):Array<Int>
  {
    var allHsv:Null<Array<Array<Int>>> = Save.instance?.options?.arrowHSV;
    if (allHsv == null || direction < 0 || direction >= DEFAULT_HSV.length) return [0, 0, 0];
    var result:Null<Array<Int>> = allHsv[direction];
    if (result == null || result.length < 3) return [0, 0, 0];
    return result;
  }

  /**
   * Write HSV offsets for a note direction. Caller is responsible for flushing the save.
   */
  public static function setDirectionHsv(direction:Int, hsv:Array<Int>):Void
  {
    if (direction < 0 || direction >= DEFAULT_HSV.length) return;
    var save = Save.instance;
    if (save.options.arrowHSV == null) save.options.arrowHSV = [for (_ in 0...4) [0, 0, 0]];
    save.options.arrowHSV[direction] = [hsv[0], hsv[1], hsv[2]];
  }

  /**
   * Get the saved Psych `arrowRGB` palette (the pixel palette when `pixel`),
   * materializing Psych defaults on first access. The returned array is the
   * live save value (Psych parity: `ClientPrefs.data.arrowRGB`).
   */
  public static function getRgbPref(pixel:Bool):Null<Array<Array<Int>>>
  {
    var save = Save.instance;
    if (save == null) return null;
    if (pixel)
    {
      if (save.options.arrowRGBPixel == null) save.options.arrowRGBPixel = [for (row in Save.DEFAULT_ARROW_RGB_PIXEL) row.copy()];
      return save.options.arrowRGBPixel;
    }
    if (save.options.arrowRGB == null) save.options.arrowRGB = [for (row in Save.DEFAULT_ARROW_RGB) row.copy()];
    return save.options.arrowRGB;
  }

  /**
   * Replace the saved Psych `arrowRGB` palette from an untyped (Lua) value.
   * Accepts a 4x3 array of arrays of numbers or `0xRRGGBB` strings.
   * @return true when the value had the right shape and was written.
   */
  public static function setRgbPref(pixel:Bool, value:Dynamic):Bool
  {
    var parsed:Null<Array<Array<Int>>> = parseRgbRows(value);
    if (parsed == null)
    {
      trace('[NoteColors] setRgbPref: expected a 4x3 array of colors, got ${Type.typeof(value)}');
      return false;
    }
    var save = Save.instance;
    if (save == null) return false;
    if (pixel) save.options.arrowRGBPixel = parsed;
    else save.options.arrowRGB = parsed;
    return true;
  }

  /**
   * Saved `arrowRGB` colors for a direction (pixel variant when `pixel`),
   * falling back to Psych's defaults when unset or malformed.
   * Never mutates the save (safe to call per-frame).
   */
  public static function getDirectionRgb(direction:Int, pixel:Bool = false):Array<Int>
  {
    var defaults = pixel ? Save.DEFAULT_ARROW_RGB_PIXEL : Save.DEFAULT_ARROW_RGB;
    if (direction < 0 || direction >= defaults.length) return [0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF];
    var allRgb:Null<Array<Array<Int>>> = pixel ? Save.instance?.options?.arrowRGBPixel : Save.instance?.options?.arrowRGB;
    if (allRgb == null) return defaults[direction];
    var result:Null<Array<Int>> = allRgb[direction];
    if (result == null || result.length < 3) return defaults[direction];
    return result;
  }

  /**
   * Whether saved colors differ from Psych's defaults for this direction
   * (i.e. the RGBPalette stage must run).
   */
  public static function isRgbCustomized(direction:Int, pixel:Bool = false):Bool
  {
    var defaults = pixel ? Save.DEFAULT_ARROW_RGB_PIXEL : Save.DEFAULT_ARROW_RGB;
    if (direction < 0 || direction >= defaults.length) return false;
    var current = getDirectionRgb(direction, pixel);
    var base = defaults[direction];
    return current[0] != base[0] || current[1] != base[1] || current[2] != base[2];
  }

  /**
   * Whether ANY direction is customized (HSV offsets or Psych RGB colors).
   * Determines whether note color shaders are used at all in gameplay.
   */
  public static function isCustomized():Bool
  {
    for (i in 0...DEFAULT_HSV.length)
    {
      var hsv = getDirectionHsv(i);
      if (hsv[0] != 0 || hsv[1] != 0 || hsv[2] != 0) return true;
      if (isRgbCustomized(i)) return true;
    }
    return false;
  }

  public static function applyToNote(note:NoteSprite, direction:Int, pixel:Bool = false):Void
  {
    if (!needsShader(direction, pixel))
    {
      note.shader = null;
      return;
    }
    if (note.noteColorShader == null) note.noteColorShader = new NoteColorShader();
    configureShader(note.noteColorShader, direction, pixel);
    note.shader = note.noteColorShader;
  }

  public static function applyToHoldNote(hold:SustainTrail, direction:Int, pixel:Bool = false):Void
  {
    if (!needsShader(direction, pixel))
    {
      hold.shader = null;
      return;
    }
    if (hold.noteColorShader == null) hold.noteColorShader = new NoteColorShader();
    configureShader(hold.noteColorShader, direction, pixel);
    hold.shader = hold.noteColorShader;
  }

  public static function applyToStrum(strum:StrumlineNote, direction:Int, pixel:Bool = false):Void
  {
    if (!needsShader(direction, pixel))
    {
      strum.shader = null;
      return;
    }
    if (strum.noteColorShader == null) strum.noteColorShader = new NoteColorShader();
    configureShader(strum.noteColorShader, direction, pixel);
    strum.shader = strum.noteColorShader;
  }

  /** True when either color system is active for this direction. */
  static function needsShader(direction:Int, pixel:Bool):Bool
  {
    var hsv = getDirectionHsv(direction);
    return hsv[0] != 0 || hsv[1] != 0 || hsv[2] != 0 || isRgbCustomized(direction, pixel);
  }

  static function configureShader(shader:NoteColorShader, direction:Int, pixel:Bool):Void
  {
    var hsv = getDirectionHsv(direction);
    shader.setHsvOffsets(hsv[0], hsv[1], hsv[2]);

    var rgbActive = isRgbCustomized(direction, pixel);
    var rgb = getDirectionRgb(direction, pixel);
    shader.setRgbColors(rgb[0], rgb[1], rgb[2], rgbActive);
  }

  /**
   * Parse a 4x3 array of color values into `arrowRGB` shape.
   * Returns null when the value doesn't have the right shape.
   */
  static function parseRgbRows(value:Dynamic):Null<Array<Array<Int>>>
  {
    if (!Std.isOfType(value, Array)) return null;
    var rows:Array<Dynamic> = cast value;
    if (rows.length < 4) return null;
    var parsed:Array<Array<Int>> = [];
    for (i in 0...4)
    {
      if (!Std.isOfType(rows[i], Array)) return null;
      var row:Array<Dynamic> = cast rows[i];
      if (row.length < 3) return null;
      var colors:Array<Int> = [];
      for (j in 0...3)
      {
        var color:Null<Int> = coerceColor(row[j]);
        if (color == null) return null;
        colors.push(color);
      }
      parsed.push(colors);
    }
    return parsed;
  }

  /**
   * Coerce an untyped color (Lua number/string) to a signed 32-bit color int.
   * Floats outside the signed range wrap to the same bit pattern as a C int
   * cast (Lua numbers above 2^31 would overflow `Std.int` otherwise).
   */
  static function coerceColor(value:Dynamic):Null<Int>
  {
    if (value == null) return null;
    if (Std.isOfType(value, Int)) return cast value;
    if (Std.isOfType(value, String)) return Std.parseInt(StringTools.trim(cast value));
    if (!Std.isOfType(value, Float)) return null;
    var f:Float = cast value;
    if (f >= -2147483648.0 && f <= 2147483647.0) return Std.int(f);
    var u:Float = f % 4294967296.0;
    if (u < 0) u += 4294967296.0;
    return u >= 2147483648.0 ? Std.int(u - 4294967296.0) : Std.int(u);
  }
}
