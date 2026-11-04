package funkin.ui.credits;

import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import funkin.audio.FunkinSound;
import funkin.ui.Alphabet;
import funkin.ui.Alphabet.Alignment;
import funkin.ui.mainmenu.MainMenuState;
import flixel.FlxSprite;

using StringTools;

/**
 * The credits screen, presented like Psych Engine's credits menu.
 * Selectable names with icons, per-entry background colors,
 * a description bar at the bottom, and links that open on accept.
 *
 * Ported from Psych Engine 1.0.4's `CreditsState`.
 */
class CreditsState extends MusicBeatState
{
  var curSelected:Int = -1;

  var grpOptions:FlxTypedGroup<Alphabet>;
  var iconArray:Array<FlxSprite> = [];
  var rows:Array<CreditsMenuRow> = [];
  var optionForRow:Array<Null<Alphabet>> = [];

  var bg:FlxSprite;
  var descText:FlxText;
  var descBox:FlxSprite;
  var intendedColor:FlxColor = FlxColor.BLACK;
  var moveTween:FlxTween = null;

  /**
   * The vertical offset used to position the description bar.
   * Same value Psych Engine uses.
   */
  static final OFFSET_THING:Float = -75;

  var quitting:Bool = false;
  var holdTime:Float = 0;

  override public function create():Void
  {
    super.create();

    buildRows();
    trace('[CREDITS] create: ${rows.length} rows');

    bg = new FlxSprite(Paths.image('menuDesat'));
    bg.antialiasing = true;
    bg.screenCenter();
    add(bg);
    trace('[CREDITS] bg loaded');

    grpOptions = new FlxTypedGroup<Alphabet>();
    add(grpOptions);

    refreshWindow();
    var builtCount:Int = 0;
    for (opt in optionForRow) if (opt != null) builtCount++;
    trace('[CREDITS] rows done: built $builtCount of ${rows.length}');

    trace('[CREDITS] building hud');

    descBox = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
    descBox.alpha = 0.36;
    add(descBox);

    descText = new FlxText(50, FlxG.height + OFFSET_THING - 25, 1180, "", 32);
    descText.setFormat(Paths.font("vcr.ttf"), 32, FlxColor.WHITE, CENTER);
    descText.scrollFactor.set();
    add(descText);

    if (curSelected == -1) curSelected = 0;
    bg.color = colorFromString(rows[curSelected].color);
    intendedColor = bg.color;
    changeSelection(0);
    trace('[CREDITS] selection ready');

    FunkinSound.playMusic('freeplayRandom', {
      startingVolume: 0.0,
      overrideExisting: true,
      restartTrack: true,
      loop: true
    });
    FlxG.sound.music.fadeIn(6, 0, 0.8);
    trace('[CREDITS] create done');

    #if mobile
    addBackButton(FlxG.width - 230, FlxG.height - 200, FlxColor.WHITE, exit, 0.7);
    #end
  }

  var creditsUpdateLogged:Bool = false;

  override public function update(elapsed:Float):Void
  {
    if (!creditsUpdateLogged)
    {
      creditsUpdateLogged = true;
      trace('[CREDITS] first update');
    }

    if (FlxG.sound.music != null && FlxG.sound.music.volume < 0.7)
    {
      FlxG.sound.music.volume += 0.5 * elapsed;
    }

    if (!quitting)
    {
      if (rows.length > 1)
      {
        var shiftMult:Int = 1;
        if (FlxG.keys.pressed.SHIFT) shiftMult = 3;

        if (controls.UI_UP_P)
        {
          changeSelection(-shiftMult);
          holdTime = 0;
        }
        if (controls.UI_DOWN_P)
        {
          changeSelection(shiftMult);
          holdTime = 0;
        }

        if (controls.UI_DOWN || controls.UI_UP)
        {
          var checkLastHold:Int = Math.floor((holdTime - 0.5) * 10);
          holdTime += elapsed;
          var checkNewHold:Int = Math.floor((holdTime - 0.5) * 10);

          if (holdTime > 0.5 && checkNewHold - checkLastHold > 0)
          {
            changeSelection((checkNewHold - checkLastHold) * (controls.UI_UP ? -shiftMult : shiftMult));
          }
        }
      }

      var selectedRow:CreditsMenuRow = rows[curSelected];
      if (controls.ACCEPT && selectedRow.link != null && selectedRow.link.length > 4)
      {
        FlxG.openURL(selectedRow.link);
      }
      if (controls.BACK_P)
      {
        FunkinSound.playOnce(Paths.sound('cancelMenu'));
        exit();
        quitting = true;
      }
    }

    for (item in grpOptions.members)
    {
      if (item == null) continue;
      if (!item.bold)
      {
        var lerpVal:Float = Math.exp(-elapsed * 12);
        if (item.targetY == 0)
        {
          var lastX:Float = item.x;
          item.screenCenter(X);
          item.x = FlxMath.lerp(item.x - 70, lastX, lerpVal);
        }
        else
        {
          item.x = FlxMath.lerp(200 + -40 * Math.abs(item.targetY), item.x, lerpVal);
        }
      }
    }

    for (icon in iconArray)
    {
      var item:Alphabet = optionForRow[icon.ID];
      if (item == null) continue;
      if (item.text == null || item.text.length == 0)
      {
        icon.x = item.x - icon.width / 2;
      }
      else
      {
        icon.x = item.x + item.width + 10;
      }
      icon.y = item.y;
    }

    if (descBox.visible)
    {
      descBox.x = descText.x - 10;
      descBox.y = descText.y - 10;
    }

    super.update(elapsed);
  }

  function changeSelection(change:Int = 0):Void
  {
    var changeStamp:Float = haxe.Timer.stamp();
    FunkinSound.playOnce(Paths.sound('scrollMenu'));

    var attempts:Int = 0;
    do
    {
      curSelected = FlxMath.wrap(curSelected + change, 0, rows.length - 1);
      attempts++;
    }
    while (!rows[curSelected].selectable && attempts <= rows.length);

    var newColor:FlxColor = colorFromString(rows[curSelected].color);
    if (newColor != intendedColor)
    {
      intendedColor = newColor;
      FlxTween.cancelTweensOf(bg);
      FlxTween.color(bg, 1.0, bg.color, intendedColor);
    }

    refreshWindow();

    for (num in 0...rows.length)
    {
      var item:Alphabet = optionForRow[num];
      if (item == null) continue;
      item.targetY = num - curSelected;
      if (rows[num].selectable)
      {
        item.alpha = 0.6;
        if (item.targetY == 0) item.alpha = 1;
      }
    }

    descText.text = rows[curSelected].description ?? '';
    if (descText.text.trim().length > 0)
    {
      descText.visible = descBox.visible = true;
      descText.y = FlxG.height - descText.height + OFFSET_THING - 60;

      if (moveTween != null) moveTween.cancel();
      moveTween = FlxTween.tween(descText, {y: descText.y + 75}, 0.25, {ease: FlxEase.sineOut});

      descBox.setGraphicSize(Std.int(descText.width + 20), Std.int(descText.height + 25));
      descBox.updateHitbox();
    }
    else
    {
      descText.visible = descBox.visible = false;
    }

    var changeMs:Int = Std.int((haxe.Timer.stamp() - changeStamp) * 1000);
    if (changeMs > 50) trace('[CREDITS] changeSelection took ${changeMs}ms');
  }

  /**
   * Rows kept built on each side of the selection.
   * Eagerly building all 301 rows inside `create()` made the screen take minutes to open;
   * only the neighborhood of the selection exists as sprites at any time.
   */
  static final WINDOW:Int = 12;

  /**
   * Build rows that entered the window and dispose rows that left it.
   * Called from `changeSelection`; a no-op while the window is stable.
   */
  function refreshWindow():Void
  {
    var built:Int = 0;
    var disposed:Int = 0;
    var stamp:Float = haxe.Timer.stamp();
    for (i in 0...rows.length)
    {
      var near:Bool = Math.abs(i - curSelected) <= WINDOW;
      if (near && optionForRow[i] == null)
      {
        buildRow(i);
        built++;
      }
      else if (!near && optionForRow[i] != null)
      {
        disposeRow(i);
        disposed++;
      }
    }
    if (built > 0 || disposed > 0)
      trace('[CREDITS] window built $built disposed $disposed in ${Std.int((haxe.Timer.stamp() - stamp) * 1000)}ms');
  }

  /**
   * Instantiate the menu sprites for a single row.
   */
  function buildRow(i:Int):Void
  {
    var row:CreditsMenuRow = rows[i];
    var isSelectable:Bool = row.selectable;

    var optionText:Alphabet = new Alphabet(FlxG.width / 2, 300, row.label, !isSelectable);
    optionText.isMenuItem = true;
    optionText.targetY = i - curSelected;
    optionText.changeX = false;
    optionText.snapToPosition();
    grpOptions.add(optionText);
    optionForRow[i] = optionText;

    if (!isSelectable) optionText.alignment = CENTERED;

    if (isSelectable || row.icon != null)
    {
      var iconPath:String = (row.icon != null && row.icon.length > 0) ? row.icon : 'missing_icon';
      var icon:FlxSprite = new FlxSprite().loadGraphic(Paths.image('credits/$iconPath'));
      icon.ID = i;
      iconArray.push(icon);
      add(icon);
    }
  }

  /**
   * Destroy the sprites of a row that scrolled out of the window.
   */
  function disposeRow(i:Int):Void
  {
    var optionText:Null<Alphabet> = optionForRow[i];
    if (optionText != null)
    {
      grpOptions.remove(optionText, true);
      optionText.destroy();
      optionForRow[i] = null;
    }

    for (icon in iconArray)
    {
      if (icon.ID == i)
      {
        iconArray.remove(icon);
        remove(icon, true);
        icon.destroy();
        break;
      }
    }
  }

  /**
   * Flatten the credit entries into menu rows,
   * inserting a spacer between sections like Psych's blank separators.
   */
  function buildRows():Void
  {
    rows = [];

    for (entry in CreditsDataHandler.CREDITS_DATA.entries)
    {
      rows.push({label: entry.header ?? '', description: '', link: null, icon: null, color: '', selectable: false});

      if (entry.body != null)
      {
        for (member in entry.body)
        {
          rows.push({
            label: member.line,
            description: (member.description != null && member.description.length > 0) ? member.description : (entry.header ?? ''),
            link: member.link,
            icon: member.icon,
            color: member.color ?? '',
            selectable: member.selectable
          });
        }
      }

      rows.push({label: '', description: '', link: null, icon: null, color: '', selectable: false});
    }

    curSelected = -1;
    for (i in 0...rows.length)
    {
      if (rows[i].selectable)
      {
        curSelected = i;
        break;
      }
    }
    if (curSelected == -1) curSelected = 0;
  }

  /**
   * Parse a hex color string like Psych's `CoolUtil.colorFromString`.
   * Returns black when the string is missing or invalid.
   */
  static function colorFromString(colorString:String):FlxColor
  {
    if (colorString == null || colorString.trim().length == 0) return FlxColor.BLACK;

    var colorHex:String = colorString.trim();
    if (colorHex.startsWith('#')) colorHex = '0xFF' + colorHex.substr(1);
    else if (!colorHex.startsWith('0x')) colorHex = '0xFF$colorHex';

    var parsed:Null<Int> = Std.parseInt(colorHex);
    return FlxColor.fromInt(parsed ?? 0);
  }

  function exit():Void
  {
    FlxG.keys.enabled = false;
    FlxG.switchState(() -> new MainMenuState());
  }
}

typedef CreditsMenuRow =
{
  var label:String;
  var description:String;
  var link:Null<String>;
  var icon:Null<String>;
  var color:String;
  var selectable:Bool;
}
