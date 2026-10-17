package funkin.util;

import funkin.play.notes.NoteSprite;
import funkin.play.notes.Strumline;
import funkin.Conductor;

/**
 * A structure to hold the hit window values.
 * @param start The start time of the hit window.
 * @param center The center time of the hit window.
 * @param end The end time of the hit window.
 */
typedef HitWindow =
{
  public var start:Float;
  public var center:Float;
  public var end:Float;
}

/**
 * A structure to hold the result of a hit window check for botplay.
 * @param botplayHit True if the note was hit by botplay.
 * @param cont True if the game should continue after the hit.
 */
typedef HitWindowRes =
{
  public var botplayHit:Bool;
  public var cont:Bool;
}

/**
 * GRhythmUtil
 * A utility class for processing hit windows, and calculating the y-position of notes.
 */
class GRhythmUtil
{
  /**
   * Mirror the note direction.
   * @param noteData The original note direction.
   * @return The mirrored note direction.
   */
  public static function mirrorNoteDirection(noteData:Int):Int
  {
    final MAX_KEY_VALUE:Int = (noteData < Strumline.KEY_COUNT ? Strumline.KEY_COUNT : Strumline.KEY_COUNT * 2);

    return (MAX_KEY_VALUE - 1) - (noteData % Strumline.KEY_COUNT);
  }

  /**
   * Get the current hit window for a note.
   * @param note The note to get the hit window for.
   * @return A HitWindow object containing the start, center, and end times of the hit window.
   */
  public static function getHitWindow(note:NoteSprite):HitWindow
  {
    return {
      start: note.strumTime - Constants.HIT_WINDOW_MS,
      center: note.strumTime,
      end: note.strumTime + Constants.HIT_WINDOW_MS
    };
  }

  /**
   * Reused result object for `processWindow`.
   * Zero-allocation on the hot path: this runs for every alive note every frame,
   * so per-call struct allocation shows up as GC stutter at high framerates.
   */
  static final _windowRes:HitWindowRes = {botplayHit: false, cont: false};

  /**
   * Process the hit window for a note.
   *
   * NOTE: The returned object is a reused static instance — read it immediately,
   * do not store a reference to it.
   *
   * @param note The note to process.
   * @param isControlled True if the note is controlled by the player, false otherwise.
   * @return A HitWindowRes object containing the result of the hit window check.
   */
  public static function processWindow(note:NoteSprite, isControlled:Bool = true, ?inUseConductor:Conductor):HitWindowRes
  {
    if (inUseConductor == null) inUseConductor = Conductor.instance;

    var windowStart:Float = note.strumTime - Constants.HIT_WINDOW_MS;
    var windowCenter:Float = note.strumTime;
    var windowEnd:Float = note.strumTime + Constants.HIT_WINDOW_MS;

    _windowRes.botplayHit = false;
    _windowRes.cont = false;

    if (note.hasMissed || note.hasBeenHit)
    {
      return _windowRes;
    }

    // Check if we're not being controlled (ie, botplay/opponent).
    // This MUST run before the miss check below: if songPosition jumps from before the note
    // to past the window end in a single frame (lag spike, high playback rate), the miss
    // branch would mark the note missed before the bot ever got the chance to hit it.
    // The bot and the opponent never miss.
    if (!isControlled && inUseConductor.songPosition >= windowCenter)
    {
      note.tooEarly = false;
      _windowRes.botplayHit = true;
      _windowRes.cont = true;
      return _windowRes;
    }

    // Treat notes as not in window if they are greater or less than the hit window
    if (inUseConductor.songPosition > windowEnd)
    {
      note.tooEarly = false;
      note.hasMissed = true;
      note.mayHit = false;
      if (note.holdNoteSprite != null) note.holdNoteSprite.missedNote = true;
      _windowRes.cont = true;
      return _windowRes;
    }

    if (note.holdNoteSprite != null) note.holdNoteSprite.missedNote = false;

    if (inUseConductor.songPosition >= windowStart)
    {
      note.tooEarly = false;
      note.hasMissed = false;
      note.mayHit = true;
      _windowRes.cont = true;
      return _windowRes;
    }

    note.tooEarly = true;
    note.mayHit = false;
    note.hasMissed = false;
    _windowRes.cont = true;

    return _windowRes;
  }

  /**
   * Get the y-position of a note based on its strum time.
   * @param strumTime The strum time of the note.
   * @param scrollSpeed The scroll speed of the strumline.
   * @param downscroll Whether the strumline is in downscroll mode.
   * @param conductorInUse The conductor to use for calculating the y-position.
   * @return The y-position of the note.
   */
  public static function getNoteY(strumTime:Float, scrollSpeed:Float, downscroll:Bool = false, ?conductorInUse:Conductor):Float
  {
    if (conductorInUse == null) conductorInUse = Conductor.instance;
    return Constants.PIXELS_PER_MS * (conductorInUse.getTimeWithDelta() - strumTime) * scrollSpeed * (downscroll ? 1 : -1);
  }
}
