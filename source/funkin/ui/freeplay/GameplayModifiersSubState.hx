package funkin.ui.freeplay;

import flixel.FlxSubState;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import funkin.GameplayModifiers;

/**
 * One row of the modifiers list, bound to `GameplayModifiers` through `read`/`write`.
 * `kind` is one of 'float', 'bool' or 'enum'.
 */
typedef ModifierOption =
{
  var name:String;
  var kind:String;
  var step:Float;
  var decimals:Int;
  var suffix:String;
  var values:Array<String>;
  var desc:String;
  var read:() -> Dynamic;
  var write:(Dynamic) -> Void;
}

/**
 * Gameplay modifiers menu (Psych 1.0.4 `GameplayChangersSubstate` parity),
 * opened from Freeplay with CTRL.
 *
 * Keys:
 * - UP/DOWN: select an option
 * - LEFT/RIGHT: adjust the selected option (hold to repeat; ENTER/SPACE toggles booleans, cycles enums)
 * - R: reset every modifier to the defaults
 * - CTRL or ESC: close (every change saves immediately)
 */
class GameplayModifiersSubState extends FlxSubState
{
  static final ROW_Y_START:Int = 118;
  static final ROW_HEIGHT:Int = 46;
  static final INPUT_LOCKOUT:Float = 0.25;
  static final HOLD_DELAY:Float = 0.4;
  static final HOLD_INTERVAL:Float = 0.05;
  static final HINT_TEXT:String = 'UP/DOWN: select   LEFT/RIGHT: hold to adjust   R: reset   CTRL/ESC: close';
  static final RESET_TEXT:String = 'All modifiers reset to defaults.';

  var options:Array<ModifierOption> = [];
  var rows:Array<FlxText> = [];
  var descText:FlxText;
  var hintText:FlxText;
  var curSelected:Int = 0;
  var closing:Bool = false;
  var inputLockout:Float = INPUT_LOCKOUT;
  var holdDir:Int = 0;
  var holdTimer:Float = 0;
  var resetFlash:Float = 0;

  public function new()
  {
    super(0xE6000000);
    options = buildOptions();
  }

  override function create():Void
  {
    super.create();

    final title:FlxText = new FlxText(0, 36, FlxG.width, 'GAMEPLAY MODIFIERS');
    title.setFormat(Paths.font(), 40, FlxColor.WHITE, CENTER);
    add(title);

    for (i in 0...options.length)
    {
      final row:FlxText = new FlxText(140, ROW_Y_START + i * ROW_HEIGHT, FlxG.width - 280, '');
      row.setFormat(Paths.font(), 30, FlxColor.WHITE, LEFT);
      add(row);
      rows.push(row);
    }

    descText = new FlxText(0, FlxG.height - 96, FlxG.width, '');
    descText.setFormat(Paths.font(), 22, 0xCCCCCC, CENTER);
    add(descText);

    hintText = new FlxText(0, FlxG.height - 56, FlxG.width, HINT_TEXT);
    hintText.setFormat(Paths.font(), 22, 0xAAAAAA, CENTER);
    add(hintText);

    refreshRows();
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);
    if (closing) return;

    if (inputLockout > 0) inputLockout -= elapsed;

    if (resetFlash > 0)
    {
      resetFlash -= elapsed;
      if (resetFlash <= 0) hintText.text = HINT_TEXT;
    }

    if (FlxG.keys.justPressed.ESCAPE || (inputLockout <= 0 && FlxG.keys.justPressed.CONTROL))
    {
      close();
      return;
    }

    if (FlxG.keys.justPressed.R)
    {
      GameplayModifiers.resetToDefaults();
      resetFlash = 1.5;
      hintText.text = RESET_TEXT;
      refreshRows();
      return;
    }

    if (FlxG.keys.justPressed.UP)
    {
      curSelected = (curSelected + options.length - 1) % options.length;
      refreshRows();
    }
    else if (FlxG.keys.justPressed.DOWN)
    {
      curSelected = (curSelected + 1) % options.length;
      refreshRows();
    }

    var dir:Int = 0;
    var isRepeat:Bool = false;
    if (FlxG.keys.justPressed.LEFT)
    {
      dir = -1;
      holdDir = -1;
      holdTimer = 0;
    }
    else if (FlxG.keys.justPressed.RIGHT)
    {
      dir = 1;
      holdDir = 1;
      holdTimer = 0;
    }
    else if (holdDir != 0)
    {
      final held:Bool = holdDir < 0 ? FlxG.keys.pressed.LEFT : FlxG.keys.pressed.RIGHT;
      if (!held)
      {
        holdDir = 0;
      }
      else
      {
        holdTimer += elapsed;
        if (holdTimer >= HOLD_DELAY)
        {
          holdTimer -= HOLD_INTERVAL;
          dir = holdDir;
          isRepeat = true;
        }
      }
    }

    if (dir != 0)
    {
      adjust(dir, isRepeat);
    }
    else if (FlxG.keys.justPressed.ENTER || FlxG.keys.justPressed.SPACE)
    {
      final opt:ModifierOption = options[curSelected];
      if (opt.kind == 'bool')
      {
        opt.write(opt.read() != true);
        refreshRows();
      }
      else if (opt.kind == 'enum')
      {
        cycleEnum(opt, 1);
        refreshRows();
      }
    }
  }

  override function close():Void
  {
    closing = true;
    // Restoring the parent's persistentUpdate is handled by the opener via closeCallback.
    super.close();
  }

  function adjust(dir:Int, isRepeat:Bool):Void
  {
    final opt:ModifierOption = options[curSelected];
    switch (opt.kind)
    {
      case 'bool':
        if (!isRepeat) opt.write(opt.read() != true);
      case 'enum':
        if (!isRepeat) cycleEnum(opt, dir);
      default:
        final cur:Float = opt.read();
        opt.write(cur + dir * opt.step);
    }
    refreshRows();
  }

  function cycleEnum(opt:ModifierOption, dir:Int):Void
  {
    final current:String = Std.string(opt.read());
    var index:Int = opt.values.indexOf(current);
    if (index < 0) index = 0;
    index = (index + dir + opt.values.length) % opt.values.length;
    opt.write(opt.values[index]);
  }

  function refreshRows():Void
  {
    for (i in 0...options.length)
    {
      final opt:ModifierOption = options[i];
      final row:FlxText = rows[i];
      final selected:Bool = i == curSelected;
      row.text = (selected ? '> ' : '  ') + opt.name + ': ' + displayValue(opt);
      row.color = selected ? 0xFFFFD700 : 0xFFAAAAAA;
    }
    descText.text = options[curSelected].desc;
  }

  function displayValue(opt:ModifierOption):String
  {
    switch (opt.kind)
    {
      case 'bool':
        return opt.read() == true ? 'ON' : 'OFF';
      case 'enum':
        return Std.string(opt.read());
      default:
        final value:Float = opt.read();
        // Psych shows the scroll speed as a plain value when the scroll type is constant.
        if (opt.name == 'Scroll Speed' && GameplayModifiers.scrollType == 'constant')
          return formatFloat(value, opt.decimals);
        return formatFloat(value, opt.decimals) + opt.suffix;
    }
  }

  static function formatFloat(value:Float, decimals:Int):String
  {
    if (decimals <= 0) return Std.string(Math.round(value));
    final factor:Float = Math.pow(10, decimals);
    final rounded:Float = Math.round(value * factor) / factor;
    var text:String = Std.string(rounded);
    final dotIndex:Int = text.indexOf('.');
    if (dotIndex == -1)
    {
      text += '.';
      for (_ in 0...decimals) text += '0';
    }
    else
    {
      for (_ in 0...(decimals - (text.length - dotIndex - 1))) text += '0';
    }
    return text;
  }

  static function buildOptions():Array<ModifierOption>
  {
    return [
      {
        name: 'Scroll Type',
        kind: 'enum',
        step: 0,
        decimals: 0,
        suffix: '',
        values: ['multiplicative', 'constant'],
        desc: 'Multiplicative scales the chart speed; Constant overrides it outright.',
        read: () -> GameplayModifiers.scrollType,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.scrollType = value;
        },
      },
      {
        name: 'Scroll Speed',
        kind: 'float',
        step: 0.05,
        decimals: 2,
        suffix: 'X',
        values: [],
        desc: 'Note scroll speed. 1X = chart default (or an absolute speed when Scroll Type is Constant).',
        read: () -> GameplayModifiers.scrollSpeed,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.scrollSpeed = value;
        },
      },
      {
        name: 'Playback Rate',
        kind: 'float',
        step: 0.05,
        decimals: 2,
        suffix: 'X',
        values: [],
        desc: 'Song speed and pitch. 1X = normal.',
        read: () -> GameplayModifiers.playbackRate,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.playbackRate = value;
        },
      },
      {
        name: 'Health Gain',
        kind: 'float',
        step: 0.1,
        decimals: 1,
        suffix: 'X',
        values: [],
        desc: 'Health recovered per hit note. 1X = normal, 0 = no healing.',
        read: () -> GameplayModifiers.healthGain,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.healthGain = value;
        },
      },
      {
        name: 'Health Loss',
        kind: 'float',
        step: 0.1,
        decimals: 1,
        suffix: 'X',
        values: [],
        desc: 'Health lost on misses and dropped holds. 1X = normal, 0 = no penalty.',
        read: () -> GameplayModifiers.healthLoss,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.healthLoss = value;
        },
      },
      {
        name: 'Instakill on Miss',
        kind: 'bool',
        step: 0,
        decimals: 0,
        suffix: '',
        values: [],
        desc: 'Missing a note ends the run instantly. Practice Mode prevents death.',
        read: () -> GameplayModifiers.instakill,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.instakill = value == true;
        },
      },
      {
        name: 'Play Both Sides',
        kind: 'bool',
        step: 0,
        decimals: 0,
        suffix: '',
        values: [],
        desc: 'You control both strumlines with the same keys. Opponent notes are judged as yours: hitting them scores, missing them hurts.',
        read: () -> GameplayModifiers.playBothSides,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.playBothSides = value == true;
        },
      },
      {
        name: 'Practice Mode',
        kind: 'bool',
        step: 0,
        decimals: 0,
        suffix: '',
        values: [],
        desc: 'You cannot die. Scores are not saved.',
        read: () -> GameplayModifiers.practice,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.practice = value == true;
        },
      },
      {
        name: 'Botplay',
        kind: 'bool',
        step: 0,
        decimals: 0,
        suffix: '',
        values: [],
        desc: 'The CPU plays for you. Scores are not saved.',
        read: () -> GameplayModifiers.botplay,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.botplay = value == true;
        },
      },
    ];
  }
}
