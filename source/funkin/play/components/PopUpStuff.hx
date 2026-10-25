package funkin.play.components;

import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.tweens.FlxTween;
import funkin.graphics.FunkinSprite;
import funkin.util.EaseUtil;
import funkin.util.NoteDiagnostics;
import funkin.play.notes.notestyle.NoteStyle;

@:nullSafety
class PopUpStuff extends FlxTypedGroup<FunkinSprite>
{
  /**
   * The current note style to use. This determines which graphics to display.
   * For example, Week 6 uses the `pixel` note style, and mods can create their own.
   */
  var noteStyle:NoteStyle;

  /**
   * Offsets that are applied to all elements, independent of the note style.
   * Used to allow scripts to reposition the elements.
   */
  var offsets:Array<Int> = [0, 0];

  /**
   * Minimum song time between popup sequences, in milliseconds. All popups
   * land on the same screen position, so near-simultaneous duplicates are
   * visually indistinguishable, while spam charts would otherwise build
   * thousands of live sprites and tweens per second.
   */
  static final POPUP_INTERVAL_MS:Float = 60;

  /**
   * Hard cap on live popup sprites. Insurance for spam charts and for scripts
   * that call the display methods directly; once reached, new popups are
   * skipped until retiring tweens free room.
   */
  static final MAX_ALIVE_POPUPS:Int = 64;

  /**
   * Song position of the last popup sequence shown, in milliseconds.
   */
  var lastPopupAt:Float = Math.NEGATIVE_INFINITY;

  override public function new(noteStyle:NoteStyle)
  {
    super();

    this.noteStyle = noteStyle;
  }

  /**
   * Gate for one hit's rating/combo popup sequence. Returns true at most once
   * per `POPUP_INTERVAL_MS` of song time; rewinding the song reopens the gate.
   * Call once per hit, then invoke the display methods freely.
   * @return Whether this hit should display its popups.
   */
  public function beginPopupSequence():Bool
  {
    final now:Float = Conductor.instance.songPosition;
    final elapsed:Float = now - lastPopupAt;
    if (elapsed >= 0 && elapsed < POPUP_INTERVAL_MS) return false;
    lastPopupAt = now;
    return true;
  }

  public function displayRating(daRating:Null<String>)
  {
    if (daRating == null) daRating = "good";
    if (this.length >= MAX_ALIVE_POPUPS) return;

    var rating:Null<FunkinSprite> = noteStyle.buildJudgementSprite(daRating);
    if (rating == null) return;

    rating.zIndex = 1000;

    rating.x = (FlxG.width * 0.474);
    rating.x -= rating.width / 2;
    rating.y = (FlxG.camera.height * 0.45 - 60);
    rating.y -= rating.height / 2;

    rating.x += offsets[0];
    rating.y += offsets[1];
    var styleOffsets = noteStyle.getJudgementSpriteOffsets(daRating);
    rating.x += styleOffsets[0];
    rating.y += styleOffsets[1];

    rating.acceleration.y = 550;
    rating.velocity.y -= FlxG.random.int(140, 175);
    rating.velocity.x -= FlxG.random.int(0, 10);

    rating.graphic.destroyOnNoUse = false;

    add(rating);
    NoteDiagnostics.onPopupCreated();

    var fadeEase = noteStyle.isJudgementSpritePixel(daRating) ? EaseUtil.stepped(2) : null;

    FlxTween.tween(rating, {alpha: 0}, 0.2, {
      onComplete: function(tween:FlxTween)
      {
        remove(rating, true);
        rating.destroy();
      },
      startDelay: Conductor.instance.beatLengthMs * 0.001,
      ease: fadeEase
    });
  }

  public function displayCombo(combo:Int = 0):Void
  {
    if (this.length >= MAX_ALIVE_POPUPS) return;

    var seperatedScore:Array<Int> = [];
    var tempCombo:Int = combo;

    while (tempCombo != 0)
    {
      seperatedScore.push(tempCombo % 10);
      tempCombo = Std.int(tempCombo / 10);
    }
    while (seperatedScore.length < 3)
      seperatedScore.push(0);

    // seperatedScore.reverse();

    var daLoop:Int = 1;
    for (digit in seperatedScore)
    {
      var numScore:Null<FunkinSprite> = noteStyle.buildComboNumSprite(digit);
      if (numScore == null) continue;

      numScore.x = (FlxG.width * 0.507) - (36 * daLoop) - 65;
      numScore.y = (FlxG.camera.height * 0.44);

      numScore.x += offsets[0];
      numScore.y += offsets[1];
      var styleOffsets = noteStyle.getComboNumSpriteOffsets(digit);
      numScore.x += styleOffsets[0];
      numScore.y += styleOffsets[1];

      numScore.acceleration.y = FlxG.random.int(250, 300);
      numScore.velocity.y -= FlxG.random.int(130, 150);
      numScore.velocity.x = FlxG.random.float(-5, 5);

      numScore.graphic.destroyOnNoUse = false;

      add(numScore);
      NoteDiagnostics.onPopupCreated();

      var fadeEase = noteStyle.isComboNumSpritePixel(digit) ? EaseUtil.stepped(2) : null;

      FlxTween.tween(numScore, {alpha: 0}, 0.2, {
        onComplete: function(tween:FlxTween)
        {
          remove(numScore, true);
          numScore.destroy();
        },
        startDelay: Conductor.instance.beatLengthMs * 0.002,
        ease: fadeEase
      });

      daLoop++;
    }
  }
}
