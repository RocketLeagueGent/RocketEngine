package funkin.play.event;

import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
// Data from the chart
import funkin.data.song.SongData.SongEventData;
// Data from the event schema
import funkin.data.event.SongEventSchema;
import funkin.data.event.SongEventSchema.SongEventFieldType;
import funkin.play.notes.NoteDirection;
import funkin.play.notes.Strumline;

/**
 * This class handles song events which tween a single note column (receptor
 * plus its lane) by a pixel offset, with easing over a duration in steps.
 *
 * This is the storage format of the modchart editor's X/Y keyframes and the
 * event-side equivalent of Psych's `noteTweenX`/`noteTweenY` primitives.
 * Semantics match Psych: the value is a delta applied FROM the column's
 * current offset, so repeated tweens compose.
 *
 * Example: slide the player's left lane 40px right over 8 steps:
 * ```
 * {
 *   'e': 'NoteTween',
 *   "v": {
 *      "side": "player",
 *      "dir": "0",
 *      "prop": "x",
 *      "value": "40",
 *      "duration": "8",
 *      "ease": "quad",
 *      "easeDir": "InOut"
 *    }
 * }
 * ```
 */
class NoteTweenEvent extends SongEvent
{
  public function new()
  {
    super('NoteTween', {
      processOldEvents: true
    });
  }

  static final DEFAULT_SIDE:String = 'player';
  static final DEFAULT_DIR:String = 'all';
  static final DEFAULT_PROP:String = 'x';
  static final DEFAULT_VALUE:Float = 0.0;
  static final DEFAULT_DURATION:Float = 4.0;

  override public function handleEvent(data:SongEventData):Void
  {
    // Does nothing if there is no PlayState.
    if (PlayState.instance == null) return;

    var side:String = data.getString('side') ?? DEFAULT_SIDE;
    var dir:String = data.getString('dir') ?? DEFAULT_DIR;
    var prop:String = data.getString('prop') ?? DEFAULT_PROP;
    var value:Float = data.getFloat('value') ?? DEFAULT_VALUE;
    var duration:Float = data.getFloat('duration') ?? DEFAULT_DURATION;

    var ease:String = data.getString('ease') ?? SongEvent.DEFAULT_EASE;
    var easeDir:String = data.getString('easeDir') ?? SongEvent.DEFAULT_EASE_DIR;

    if (SongEvent.EASE_TYPE_DIR_REGEX.match(ease) || ease == 'linear') easeDir = '';

    var strumlines:Array<Strumline> = switch (side)
    {
      case 'both':
        [PlayState.instance.playerStrumline, PlayState.instance.opponentStrumline];
      case 'opponent':
        [PlayState.instance.opponentStrumline];
      default:
        [PlayState.instance.playerStrumline];
    };

    var dirIndexes:Array<Int> = [];
    if (dir == 'all')
      dirIndexes = [0, 1, 2, 3];
    else
    {
      var single:Null<Int> = Std.parseInt(dir);
      dirIndexes = (single == null || single < 0 || single > 3) ? [0, 1, 2, 3] : [single];
    }

    var easeFunctionName = '$ease$easeDir';
    var easeFunction:Null<Float->Float> = (ease == 'INSTANT') ? null : Reflect.field(FlxEase, easeFunctionName);
    if (ease != 'INSTANT' && easeFunction == null)
    {
      trace('Invalid ease function: $easeFunctionName');
      return;
    }

    var durationSeconds:Float = Conductor.instance.stepLengthMs * duration / Constants.MS_PER_SEC;

    for (strumline in strumlines)
    {
      if (strumline == null) continue;

      for (dirIndex in dirIndexes)
      {
        var noteDir:NoteDirection = dirIndex;
        var start:Float = (prop == 'y') ? strumline.getColumnYOffset(noteDir) : strumline.getColumnXOffset(noteDir);
        var target:Float = start + value;

        startOffsetTween(strumline, noteDir, prop, start, target, durationSeconds, ease, easeFunction);
      }
    }
  }

  static function startOffsetTween(strumline:Strumline, noteDir:NoteDirection, prop:String, start:Float, target:Float,
      durationSeconds:Float, ease:String, easeFunction:Null<Float->Float>):Void
  {
    if (durationSeconds <= 0 || ease == 'INSTANT')
    {
      applyOffset(strumline, noteDir, prop, target);
      return;
    }

    var holder = {v: start};
    FlxTween.tween(holder, {v: target}, durationSeconds, {
      ease: easeFunction,
      onUpdate: (_) -> applyOffset(strumline, noteDir, prop, holder.v),
      onComplete: (_) -> applyOffset(strumline, noteDir, prop, target)
    });
  }

  static function applyOffset(strumline:Strumline, direction:NoteDirection, prop:String, value:Float):Void
  {
    if (prop == 'y') strumline.setColumnYOffset(direction, value);
    else strumline.setColumnXOffset(direction, value);
  }

  override public function getTitle():String
  {
    return 'Note Tween';
  }

  /**
   * ```
   * {
   *   'side': ENUM, // Which strumline(s) to move.
   *   'dir': ENUM, // Which lane: 0=Left, 1=Down, 2=Up, 3=Right, or all lanes.
   *   'prop': ENUM, // Which property: x or y pixel offset.
   *   'value': FLOAT, // Pixel offset applied FROM the column's current position.
   *   'duration': FLOAT, // Duration in steps.
   *   'ease': ENUM, // Easing function.
   *   'easeDir': ENUM, // Easing function direction (In, Out, InOut).
   * }
   * @return SongEventSchema
   */
  override public function getEventSchema():SongEventSchema
  {
    return new SongEventSchema([
      {
        name: 'side',
        title: 'Target Strumline',
        defaultValue: DEFAULT_SIDE,
        type: SongEventFieldType.ENUM,
        keys: ['Player' => 'player', 'Opponent' => 'opponent', 'Both' => 'both']
      },
      {
        name: 'dir',
        title: 'Target Lane',
        defaultValue: DEFAULT_DIR,
        type: SongEventFieldType.ENUM,
        keys: ['All Lanes' => 'all', 'Left' => '0', 'Down' => '1', 'Up' => '2', 'Right' => '3']
      },
      {
        name: 'prop',
        title: 'Property',
        defaultValue: DEFAULT_PROP,
        type: SongEventFieldType.ENUM,
        keys: ['X (horizontal)' => 'x', 'Y (vertical)' => 'y']
      },
      {
        name: 'value',
        title: 'Offset',
        defaultValue: DEFAULT_VALUE,
        type: SongEventFieldType.FLOAT,
        units: 'px'
      },
      {
        name: 'duration',
        title: 'Duration',
        defaultValue: DEFAULT_DURATION,
        min: 0,
        step: 0.5,
        type: SongEventFieldType.FLOAT,
        units: 'steps'
      },
      {
        name: 'ease',
        title: 'Easing Type',
        defaultValue: SongEvent.DEFAULT_EASE,
        type: SongEventFieldType.ENUM,
        keys: [
          'Linear' => 'linear',
          'Instant (Ignores duration)' => 'INSTANT',
          'Sine' => 'sine',
          'Quad' => 'quad',
          'Cube' => 'cube',
          'Quart' => 'quart',
          'Quint' => 'quint',
          'Expo' => 'expo',
          'Smooth Step' => 'smoothStep',
          'Smoother Step' => 'smootherStep',
          'Elastic' => 'elastic',
          'Back' => 'back',
          'Bounce' => 'bounce',
          'Circ ' => 'circ',
        ]
      },
      {
        name: 'easeDir',
        title: 'Easing Direction',
        defaultValue: SongEvent.DEFAULT_EASE_DIR,
        type: SongEventFieldType.ENUM,
        keys: ['In' => 'In', 'Out' => 'Out', 'In/Out' => 'InOut']
      }
    ]);
  }
}
