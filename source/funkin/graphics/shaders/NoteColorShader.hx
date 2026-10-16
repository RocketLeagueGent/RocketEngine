package funkin.graphics.shaders;

import flixel.addons.display.FlxRuntimeShader;

/**
 * HSV offset tint for note colors (ColorSwap-style math).
 * Hue, saturation, and value are ADDED to the note's base colors,
 * so all-zero shifts leave the note untouched.
 *
 * Engine semantics: hue 0-359 degrees (normalized by /360 here),
 * saturation and value -255 to +255 (normalized by /255 here).
 */
@:nullSafety
class NoteColorShader extends FlxRuntimeShader
{
  public var hueShift(default, set):Float = 0;
  public var satShift(default, set):Float = 0;
  public var valShift(default, set):Float = 0;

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
}
