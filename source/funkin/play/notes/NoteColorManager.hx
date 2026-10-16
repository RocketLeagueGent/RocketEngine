package funkin.play.notes;

import funkin.graphics.shaders.NoteColorShader;
import funkin.save.Save;

/**
 * Applies the player's saved per-direction note color offsets to notes,
 * hold notes, and player strumline receptors.
 *
 * Engine feature (ColorSwap-style math): hue 0-359 degrees, saturation and
 * value -255 to +255, all zero by default. Shifts are offsets, so default
 * (all-zero) colors leave notes untouched and no shader is attached
 * (preserves note batching for players who never touch this menu).
 *
 * Note: Psych 1.0.4 itself uses direct `arrowRGB` channel colors instead;
 * `arrowRGB` Lua parity is tracked separately in the backlog.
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
   * Whether the player has customized ANY direction (enables shader use in gameplay).
   */
  public static function isCustomized():Bool
  {
    for (i in 0...DEFAULT_HSV.length)
    {
      var hsv = getDirectionHsv(i);
      if (hsv[0] != 0 || hsv[1] != 0 || hsv[2] != 0) return true;
    }
    return false;
  }

  public static function applyToNote(note:NoteSprite, direction:Int):Void
  {
    var hsv = getDirectionHsv(direction);
    if (hsv[0] == 0 && hsv[1] == 0 && hsv[2] == 0)
    {
      note.shader = null;
      return;
    }
    if (note.noteColorShader == null) note.noteColorShader = new NoteColorShader();
    note.noteColorShader.setHsvOffsets(hsv[0], hsv[1], hsv[2]);
    note.shader = note.noteColorShader;
  }

  public static function applyToHoldNote(hold:SustainTrail, direction:Int):Void
  {
    var hsv = getDirectionHsv(direction);
    if (hsv[0] == 0 && hsv[1] == 0 && hsv[2] == 0)
    {
      hold.shader = null;
      return;
    }
    if (hold.noteColorShader == null) hold.noteColorShader = new NoteColorShader();
    hold.noteColorShader.setHsvOffsets(hsv[0], hsv[1], hsv[2]);
    hold.shader = hold.noteColorShader;
  }

  public static function applyToStrum(strum:StrumlineNote, direction:Int):Void
  {
    var hsv = getDirectionHsv(direction);
    if (hsv[0] == 0 && hsv[1] == 0 && hsv[2] == 0)
    {
      strum.shader = null;
      return;
    }
    if (strum.noteColorShader == null) strum.noteColorShader = new NoteColorShader();
    strum.noteColorShader.setHsvOffsets(hsv[0], hsv[1], hsv[2]);
    strum.shader = strum.noteColorShader;
  }
}
