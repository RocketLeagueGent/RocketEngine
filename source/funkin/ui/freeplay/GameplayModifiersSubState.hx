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
  var min:Float;
  var max:Float;
  var step:Float;
  var decimals:Int;
  var suffix:String;
  var values:Array<String>;
  var read:() -> Dynamic;
  var write:(Dynamic) -> Void;
}

/**
 * Gameplay modifiers menu (Psych 1.0.4 `GameplayChangersSubstate` parity),
 * opened from Freeplay with M.
 *
 * Keys:
 * - UP/DOWN: select an option
 * - LEFT/RIGHT: adjust the selected option (ENTER/SPACE toggles booleans, cycles enums)
 * - ESC: close (every change saves immediately)
 */
class GameplayModifiersSubState extends FlxSubState
{
  var options:Array<ModifierOption> = [];
  var rows:Array<FlxText> = [];
  var curSelected:Int = 0;
  var closing:Bool = false;

  static final ROW_Y_START:Int = 130;
  static final ROW_HEIGHT:Int = 52;

  public function new()
  {
    super(0xE6000000);
    options = buildOptions();
  }

  override function create():Void
  {
    super.create();

    final title:FlxText = new FlxText(0, 40, FlxG.width, 'GAMEPLAY MODIFIERS');
    title.setFormat(Paths.font(), 40, FlxColor.WHITE, CENTER);
    add(title);

    for (i in 0...options.length)
    {
      final row:FlxText = new FlxText(140, ROW_Y_START + i * ROW_HEIGHT, FlxG.width - 280, '');
      row.setFormat(Paths.font(), 32, FlxColor.WHITE, LEFT);
      add(row);
      rows.push(row);
    }

    final hintText:FlxText = new FlxText(0, FlxG.height - 56, FlxG.width,
      'UP/DOWN: select   LEFT/RIGHT: adjust   ESC: close');
    hintText.setFormat(Paths.font(), 22, 0xAAAAAA, CENTER);
    add(hintText);

    refreshRows();
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);
    if (closing) return;

    if (FlxG.keys.justPressed.ESCAPE)
    {
      close();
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

    if (FlxG.keys.justPressed.LEFT)
    {
      adjust(-1);
    }
    else if (FlxG.keys.justPressed.RIGHT)
    {
      adjust(1);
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

  function adjust(dir:Int):Void
  {
    final opt:ModifierOption = options[curSelected];
    switch (opt.kind)
    {
      case 'bool':
        opt.write(opt.read() != true);
      case 'enum':
        cycleEnum(opt, dir);
      default:
        final cur:Float = opt.read();
        var next:Float = Math.round((cur + dir * opt.step) / opt.step) * opt.step;
        final max:Float = (opt.name == 'Scroll Speed') ? GameplayModifiers.maxScrollSpeed() : opt.max;
        if (next < opt.min) next = opt.min;
        if (next > max) next = max;
        opt.write(next);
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
        min: 0,
        max: 0,
        step: 0,
        decimals: 0,
        suffix: '',
        values: ['multiplicative', 'constant'],
        read: () -> GameplayModifiers.scrollType,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.scrollType = value;
          // Keep the scroll speed valid when the allowed maximum changes.
          if (GameplayModifiers.scrollSpeed > GameplayModifiers.maxScrollSpeed())
            GameplayModifiers.scrollSpeed = GameplayModifiers.maxScrollSpeed();
        },
      },
      {
        name: 'Scroll Speed',
        kind: 'float',
        min: GameplayModifiers.MIN_SCROLL_SPEED,
        max: GameplayModifiers.MAX_SCROLL_SPEED_MULT,
        step: 0.05,
        decimals: 2,
        suffix: 'X',
        values: [],
        read: () -> GameplayModifiers.scrollSpeed,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.scrollSpeed = value;
        },
      },
      {
        name: 'Playback Rate',
        kind: 'float',
        min: GameplayModifiers.MIN_PLAYBACK_RATE,
        max: GameplayModifiers.MAX_PLAYBACK_RATE,
        step: 0.05,
        decimals: 2,
        suffix: 'X',
        values: [],
        read: () -> GameplayModifiers.playbackRate,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.playbackRate = value;
        },
      },
      {
        name: 'Health Gain Multiplier',
        kind: 'float',
        min: GameplayModifiers.MIN_HEALTH_GAIN,
        max: GameplayModifiers.MAX_HEALTH_GAIN,
        step: 0.1,
        decimals: 1,
        suffix: 'X',
        values: [],
        read: () -> GameplayModifiers.healthGain,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.healthGain = value;
        },
      },
      {
        name: 'Health Loss Multiplier',
        kind: 'float',
        min: GameplayModifiers.MIN_HEALTH_LOSS,
        max: GameplayModifiers.MAX_HEALTH_LOSS,
        step: 0.1,
        decimals: 1,
        suffix: 'X',
        values: [],
        read: () -> GameplayModifiers.healthLoss,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.healthLoss = value;
        },
      },
      {
        name: 'Instakill on Miss',
        kind: 'bool',
        min: 0,
        max: 0,
        step: 0,
        decimals: 0,
        suffix: '',
        values: [],
        read: () -> GameplayModifiers.instakill,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.instakill = value == true;
        },
      },
      {
        name: 'Practice Mode',
        kind: 'bool',
        min: 0,
        max: 0,
        step: 0,
        decimals: 0,
        suffix: '',
        values: [],
        read: () -> GameplayModifiers.practice,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.practice = value == true;
        },
      },
      {
        name: 'Botplay',
        kind: 'bool',
        min: 0,
        max: 0,
        step: 0,
        decimals: 0,
        suffix: '',
        values: [],
        read: () -> GameplayModifiers.botplay,
        write: (value:Dynamic) ->
        {
          GameplayModifiers.botplay = value == true;
        },
      },
    ];
  }
}
