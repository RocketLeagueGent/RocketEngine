package funkin.graphics.shaders;

import flixel.addons.display.FlxRuntimeShader;

/**
 * Note color shader with two layered stages:
 *
 * 1. Psych 1.0.4 RGBPalette: `out = min(tex.r * R + tex.g * G + tex.b * B, 1)`,
 *    skipped entirely when disabled (identity on classic-colored note art).
 * 2. HSV offsets (ColorSwap-style math): hue, saturation, and value are ADDED
 *    to the result, so all-zero shifts leave the note untouched.
 *
 * Engine HSV semantics: hue 0-359 degrees (normalized by /360 here),
 * saturation and value -255 to +255 (normalized by /255 here).
 */
@:nullSafety
class NoteColorShader extends FlxRuntimeShader
{
  public var hueShift(default, set):Float = 0;
  public var satShift(default, set):Float = 0;
  public var valShift(default, set):Float = 0;

  /**
   * Whether the RGBPalette stage (Psych `arrowRGB` channel colors) is active.
   */
  public var rgbEnabled(default, set):Bool = false;

  public function new(h:Float = 0, s:Float = 0, v:Float = 0)
  {
    super(Assets.getText(Paths.frag('noteColor')));
    hueShift = h;
    satShift = s;
    valShift = v;
  }

  /**
   * Apply stored HSV offsets for a direction.
   * @param hue Degrees, 0-359
   * @param saturation -255 to +255
   * @param value -255 to +255
   */
  public function setHsvOffsets(hue:Int, saturation:Int, value:Int):Void
  {
    hueShift = hue / 360.0;
    satShift = saturation / 255.0;
    valShift = value / 255.0;
  }

  /**
   * Set Psych's RGBPalette channel colors. Applied as
   * `out = min(tex.r * R + tex.g * G + tex.b * B, 1)` before the HSV stage;
   * when `apply` is false the stage is skipped (classic note art renders raw).
   */
  public function setRgbColors(r:Int, g:Int, b:Int, apply:Bool):Void
  {
    setFloatArray('R_COLOR', apply ? channelToVec(r) : [1.0, 0.0, 0.0]);
    setFloatArray('G_COLOR', apply ? channelToVec(g) : [0.0, 1.0, 0.0]);
    setFloatArray('B_COLOR', apply ? channelToVec(b) : [0.0, 0.0, 1.0]);
    rgbEnabled = apply;
  }

  static function channelToVec(color:Int):Array<Float>
  {
    return [((color >> 16) & 0xFF) / 255.0, ((color >> 8) & 0xFF) / 255.0, (color & 0xFF) / 255.0];
  }

  function set_hueShift(value:Float):Float
  {
    this.setFloat('HUE_SHIFT', value);
    this.hueShift = value;

    return this.hueShift;
  }

  function set_satShift(value:Float):Float
  {
    this.setFloat('SAT_SHIFT', value);
    this.satShift = value;

    return this.satShift;
  }

  function set_valShift(value:Float):Float
  {
    this.setFloat('VAL_SHIFT', value);
    this.valShift = value;

    return this.valShift;
  }

  function set_rgbEnabled(value:Bool):Bool
  {
    this.setFloat('RGB_ENABLED', value ? 1.0 : 0.0);
    this.rgbEnabled = value;

    return this.rgbEnabled;
  }
}
