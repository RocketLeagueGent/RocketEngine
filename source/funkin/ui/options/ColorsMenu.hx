package funkin.ui.options;

import funkin.audio.FunkinSound;
import funkin.data.notestyle.NoteStyleRegistry;
import funkin.play.notes.NoteColorManager;
import funkin.play.notes.NoteSprite;
import funkin.save.Save;
import funkin.ui.Alphabet;
import funkin.ui.Page;
import funkin.util.ClipboardUtil;
import openfl.display.BitmapData;
import flixel.FlxSprite;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.util.FlxColor;

typedef NoteColorPreset =
{
  var name:String;
  var hsv:Array<Array<Int>>;
}

/**
 * Note colors editor with a color wheel.
 *
 * Colors are HSV offsets added on top of the base arrow art: hue 0-359
 * (degrees, wraps), saturation and value -255 to +255 (negative saturation
 * desaturates toward gray, negative value darkens). All-zero offsets leave
 * notes untouched and cost nothing in gameplay (no shader attached).
 *
 * Edit with the wheel (hue around, saturation out), the value slider,
 * the presets, or the keyboard: Left/Right switch direction, Up/Down hue,
 * Shift+Up/Down saturation, Ctrl+Up/Down value, R reset, X randomize,
 * C copy hex, ESC saves and exits.
 */
class ColorsMenu extends Page<OptionsState.OptionsMenuPageName>
{
  static final DIR_NAMES:Array<String> = ['LEFT', 'DOWN', 'UP', 'RIGHT'];
  static final BASE_COLORS:Array<Int> = [0xFFC24B99, 0xFF00FFFF, 0xFF12FA05, 0xFFF9393F];

  static final PRESETS:Array<NoteColorPreset> = [
    {name: 'DEFAULT', hsv: [[0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0]]},
    {name: 'NEON', hsv: [[20, 80, 40], [20, 80, 40], [20, 80, 40], [20, 80, 40]]},
    {name: 'PASTEL', hsv: [[0, -90, 50], [0, -90, 50], [0, -90, 50], [0, -90, 50]]},
    {name: 'RAINBOW', hsv: [[0, 40, 0], [90, 40, 0], [180, 40, 0], [270, 40, 0]]},
    {name: 'MONO', hsv: [[0, -170, 0], [0, -170, 0], [0, -170, 0], [0, -170, 0]]},
    {name: 'TOXIC', hsv: [[75, 60, 20], [75, 60, 20], [75, 60, 20], [75, 60, 20]]},
  ];

  static final HUE_RATE:Float = 120;
  static final SAT_VAL_RATE:Float = 170;
  static final WHEEL_R:Float = 150;

  var curSelected:Int = 0;
  var bobTime:Float = 0;

  var notes:Array<NoteSprite> = [];
  var baseScales:Array<Float> = [];
  var centers:Array<Float> = [];
  var centerY:Float = 150;
  var selPanel:FlxSprite;

  var wheelRing:FlxSprite;
  var wheel:FlxSprite;
  var wheelDark:FlxSprite;
  var wheelLight:FlxSprite;
  var cursor:FlxSprite;
  var sliderBar:FlxSprite;
  var sliderTick:FlxSprite;
  var sliderKnob:FlxSprite;
  var draggingWheel:Bool = false;
  var draggingSlider:Bool = false;

  var dirLabel:FlxText;
  var swatchFrame:FlxSprite;
  var swatch:FlxSprite;
  var hexText:FlxText;
  var offsetsText:FlxText;
  var copiedText:FlxText;
  var copiedTimer:Float = 0;

  var chipBgs:Array<FlxSprite> = [];
  var chipDots:Array<Array<FlxSprite>> = [];
  var chipLabels:Array<FlxText> = [];

  var prevMouseVisible:Bool = false;

  public function new()
  {
    super();

    prevMouseVisible = FlxG.mouse.visible;
    FlxG.mouse.visible = true;
    FlxG.mouse.useSystemCursor = true;

    var title = new Alphabet(0, 10, 'Note Colors', true);
    title.screenCenter(X);
    add(title);

    selPanel = new FlxSprite(0, 0).makeGraphic(190, 140, 0x44FFFFFF);
    add(selPanel);

    for (i in 0...4)
    {
      var note:NoteSprite = new NoteSprite(NoteStyleRegistry.instance.fetchDefault(), i);
      note.direction = i;
      add(note);
      notes.push(note);
      baseScales.push(note.scale.x);
      centers.push((FlxG.width / 2) + ((i - 1.5) * 170));
    }

    wheelRing = new FlxSprite(134, 206);
    wheelRing.pixels = makeRingPixels();
    wheelRing.updateHitbox();
    add(wheelRing);

    wheel = new FlxSprite(140, 212);
    wheel.pixels = makeWheelPixels();
    wheel.updateHitbox();
    add(wheel);

    wheelDark = new FlxSprite(140, 212);
    wheelDark.pixels = makeCirclePixels(0xFF000000);
    wheelDark.updateHitbox();
    wheelDark.alpha = 0;
    add(wheelDark);

    wheelLight = new FlxSprite(140, 212);
    wheelLight.pixels = makeCirclePixels(0xFFFFFFFF);
    wheelLight.updateHitbox();
    wheelLight.alpha = 0;
    add(wheelLight);

    cursor = new FlxSprite(0, 0);
    cursor.pixels = makeCursorPixels();
    cursor.updateHitbox();
    add(cursor);

    sliderBar = new FlxSprite(458, 212);
    sliderBar.pixels = makeSliderPixels();
    sliderBar.updateHitbox();
    add(sliderBar);

    sliderTick = new FlxSprite(458, 361).makeGraphic(34, 2, 0xFF303030);
    add(sliderTick);

    sliderKnob = new FlxSprite(448, 220).makeGraphic(54, 16, 0xFFE0E0E0);
    add(sliderKnob);

    var brightCap = new FlxText(441, 184, 68, 'VALUE', 16);
    brightCap.font = Paths.font('vcr.ttf');
    brightCap.size = 16;
    brightCap.alignment = CENTER;
    brightCap.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    add(brightCap);

    var wheelCap = new FlxText(140, 518, 301, 'HUE AROUND  -  SATURATION OUT', 16);
    wheelCap.font = Paths.font('vcr.ttf');
    wheelCap.size = 16;
    wheelCap.alignment = CENTER;
    wheelCap.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    add(wheelCap);

    dirLabel = new FlxText(560, 215, 700, 'LEFT NOTE', 40);
    dirLabel.font = Paths.font('vcr.ttf');
    dirLabel.size = 40;
    dirLabel.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    add(dirLabel);

    swatchFrame = new FlxSprite(556, 266).makeGraphic(158, 118, 0xFF000000);
    add(swatchFrame);

    swatch = new FlxSprite(560, 270).makeGraphic(150, 110, 0xFFFFFFFF);
    add(swatch);

    hexText = new FlxText(730, 277, 500, '#FFFFFF', 36);
    hexText.font = Paths.font('vcr.ttf');
    hexText.size = 36;
    hexText.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    add(hexText);

    offsetsText = new FlxText(730, 330, 500, 'H 0  S 0  V 0', 26);
    offsetsText.font = Paths.font('vcr.ttf');
    offsetsText.size = 26;
    offsetsText.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    add(offsetsText);

    var rangeHint = new FlxText(730, 368, 500, 'HUE 0-359  SAT/VAL -255 TO +255', 16);
    rangeHint.font = Paths.font('vcr.ttf');
    rangeHint.size = 16;
    rangeHint.color = 0xFFCCCCCC;
    rangeHint.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    add(rangeHint);

    var explain = new FlxText(560, 400, 660, 'COLOR = BASE ARROW + YOUR OFFSETS', 18);
    explain.font = Paths.font('vcr.ttf');
    explain.size = 18;
    explain.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    add(explain);

    copiedText = new FlxText(560, 432, 660, 'COPIED TO CLIPBOARD!', 26);
    copiedText.font = Paths.font('vcr.ttf');
    copiedText.size = 26;
    copiedText.color = FlxColor.LIME;
    copiedText.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    copiedText.alpha = 0;
    add(copiedText);

    var presetHeader = new FlxText(140, 544, 600, 'PRESETS (APPLY TO ALL 4):', 18);
    presetHeader.font = Paths.font('vcr.ttf');
    presetHeader.size = 18;
    presetHeader.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    add(presetHeader);

    for (i in 0...PRESETS.length)
    {
      var chipX:Float = 140 + (i * 178);
      var chipY:Float = 570;

      var bg = new FlxSprite(chipX, chipY).makeGraphic(170, 44, 0xCC111111);
      bg.alpha = 0.8;
      add(bg);
      chipBgs.push(bg);

      var dots:Array<FlxSprite> = [];
      for (d in 0...4)
      {
        var dot = new FlxSprite(chipX + 16 + (d * 36), chipY + 24).makeGraphic(30, 13, 0xFFFFFFFF);
        dot.color = finalColor(d, PRESETS[i].hsv[d]);
        add(dot);
        dots.push(dot);
      }
      chipDots.push(dots);

      var label = new FlxText(chipX, chipY + 3, 170, PRESETS[i].name, 15);
      label.font = Paths.font('vcr.ttf');
      label.size = 15;
      label.alignment = CENTER;
      label.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
      add(label);
      chipLabels.push(label);
    }

    var hints1 = new FlxText(0, 622, FlxG.width, 'CLICK WHEEL: HUE + SATURATION  |  DRAG SLIDER: VALUE  |  CLICK AN ARROW: SWITCH NOTE', 17);
    hints1.font = Paths.font('vcr.ttf');
    hints1.size = 17;
    hints1.alignment = CENTER;
    hints1.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    add(hints1);

    var hints2 = new FlxText(0, 648, FlxG.width,
      'LEFT/RIGHT SWITCH  -  UP/DOWN HUE  -  SHIFT SAT  -  CTRL VALUE  -  R RESET  -  X RANDOM  -  C COPY HEX  -  ESC SAVE', 16);
    hints2.font = Paths.font('vcr.ttf');
    hints2.size = 16;
    hints2.alignment = CENTER;
    hints2.setBorderStyle(OUTLINE, FlxColor.BLACK, 2);
    add(hints2);

    refreshAll();
  }

  function wheelCenterX():Float
  {
    return wheel.x + (WHEEL_R + 0.5);
  }

  function wheelCenterY():Float
  {
    return wheel.y + (WHEEL_R + 0.5);
  }

  function changeSelection(change:Int):Void
  {
    curSelected = FlxMath.wrap(curSelected + change, 0, DIR_NAMES.length - 1);
    refreshAll();
    FunkinSound.playOnce(Paths.sound('scrollMenu'));
  }

  function selectDirection(index:Int):Void
  {
    if (index == curSelected || index < 0 || index >= 4) return;
    curSelected = index;
    refreshAll();
    FunkinSound.playOnce(Paths.sound('scrollMenu'));
  }

  function applyHsv(dir:Int, hsv:Array<Int>):Void
  {
    NoteColorManager.setDirectionHsv(dir, hsv);
    NoteColorManager.applyToNote(notes[dir], dir);
    updateColorVisuals();
  }

  function adjustSelected(channel:Int, amount:Int):Void
  {
    var hsv = NoteColorManager.getDirectionHsv(curSelected);
    switch (channel)
    {
      case 0:
        hsv[0] = FlxMath.wrap(hsv[0] + amount, 0, 359);
      case 1:
        hsv[1] = Std.int(FlxMath.bound(hsv[1] + amount, -255, 255));
      case 2:
        hsv[2] = Std.int(FlxMath.bound(hsv[2] + amount, -255, 255));
    }
    applyHsv(curSelected, hsv);
  }

  function resetSelected():Void
  {
    applyHsv(curSelected, [0, 0, 0]);
    FunkinSound.playOnce(Paths.sound('scrollMenu'));
  }

  function randomizeSelected():Void
  {
    applyHsv(curSelected, [FlxG.random.int(0, 359), FlxG.random.int(120, 255), FlxG.random.int(-20, 140)]);
    FunkinSound.playOnce(Paths.sound('scrollMenu'));
  }

  function applyPreset(index:Int):Void
  {
    var preset = PRESETS[index];
    for (i in 0...4)
    {
      NoteColorManager.setDirectionHsv(i, [preset.hsv[i][0], preset.hsv[i][1], preset.hsv[i][2]]);
      NoteColorManager.applyToNote(notes[i], i);
    }
    refreshAll();
    FunkinSound.playOnce(Paths.sound('confirmMenu'));
  }

  function copyHex():Void
  {
    ClipboardUtil.setClipboard(hexText.text);
    copiedTimer = 1.4;
    FunkinSound.playOnce(Paths.sound('scrollMenu'));
  }

  function refreshAll():Void
  {
    updateSelectionVisuals();
    updateColorVisuals();
  }

  function updateSelectionVisuals():Void
  {
    for (i in 0...notes.length)
    {
      var note = notes[i];
      var isSelected:Bool = (i == curSelected);
      var factor:Float = isSelected ? 1.0 : 0.6;
      note.scale.set(baseScales[i] * factor, baseScales[i] * factor);
      note.alpha = isSelected ? 1.0 : 0.5;
      note.updateHitbox();
      note.x = centers[i] - (note.width / 2);
      note.y = centerY - (note.height / 2);
      if (isSelected) note.y += Math.sin(bobTime * 5) * 5;
    }
    selPanel.x = centers[curSelected] - (selPanel.width / 2);
    selPanel.y = centerY - (selPanel.height / 2);
    dirLabel.text = '${DIR_NAMES[curSelected]} NOTE';
  }

  function updateColorVisuals():Void
  {
    var hsv = NoteColorManager.getDirectionHsv(curSelected);

    var ang:Float = hsv[0] * Math.PI / 180;
    var sat:Float = Math.max(hsv[1], 0) / 255;
    cursor.x = wheelCenterX() + Math.cos(ang) * sat * WHEEL_R - (cursor.width / 2);
    cursor.y = wheelCenterY() + Math.sin(ang) * sat * WHEEL_R - (cursor.height / 2);

    wheelDark.alpha = FlxMath.bound(-hsv[2] / 255, 0, 1);
    wheelLight.alpha = FlxMath.bound(hsv[2] / 255, 0, 1);

    sliderKnob.y = sliderBar.y + ((0.5 - (hsv[2] / 510)) * sliderBar.height) - (sliderKnob.height / 2);

    var col:FlxColor = finalColor(curSelected, hsv);
    swatch.color = col;
    var rgb:Int = col;
    hexText.text = '#' + StringTools.hex(rgb & 0xFFFFFF, 6);
    offsetsText.text = 'H ${hsv[0]}  S ${hsv[1]}  V ${hsv[2]}';

    for (i in 0...PRESETS.length)
    {
      chipLabels[i].color = isPresetActive(i) ? FlxColor.YELLOW : FlxColor.WHITE;
    }
  }

  function isPresetActive(index:Int):Bool
  {
    var preset = PRESETS[index];
    for (d in 0...4)
    {
      var cur = NoteColorManager.getDirectionHsv(d);
      if (cur[0] != preset.hsv[d][0] || cur[1] != preset.hsv[d][1] || cur[2] != preset.hsv[d][2]) return false;
    }
    return true;
  }

  function handleMouse():Void
  {
    var mx:Float = FlxG.mouse.x;
    var my:Float = FlxG.mouse.y;

    var dx:Float = mx - wheelCenterX();
    var dy:Float = my - wheelCenterY();
    var dist:Float = Math.sqrt((dx * dx) + (dy * dy));

    if (FlxG.mouse.justPressed && dist <= WHEEL_R) draggingWheel = true;
    if (!FlxG.mouse.pressed) draggingWheel = false;

    if (draggingWheel && dist <= WHEEL_R && dist >= 2)
    {
      var ang:Float = Math.atan2(dy, dx) * 180 / Math.PI;
      if (ang < 0) ang += 360;
      var hue:Int = Std.int(Math.round(ang)) % 360;
      var sat:Int = Std.int(Math.round(Math.min(dist / WHEEL_R, 1) * 255));
      var hsv = NoteColorManager.getDirectionHsv(curSelected);
      if (hsv[0] != hue || hsv[1] != sat)
      {
        hsv[0] = hue;
        hsv[1] = sat;
        applyHsv(curSelected, hsv);
      }
    }

    var sliderZone:Bool = mx >= (sliderBar.x - 14)
      && mx <= (sliderBar.x + sliderBar.width + 14)
      && my >= (sliderBar.y - 10)
      && my <= (sliderBar.y + sliderBar.height + 10);

    if (FlxG.mouse.justPressed && sliderZone) draggingSlider = true;
    if (!FlxG.mouse.pressed) draggingSlider = false;

    if (draggingSlider)
    {
      var frac:Float = FlxMath.bound((my - sliderBar.y) / sliderBar.height, 0, 1);
      var value:Int = Std.int(Math.round((0.5 - frac) * 510));
      var hsv = NoteColorManager.getDirectionHsv(curSelected);
      if (hsv[2] != value)
      {
        hsv[2] = value;
        applyHsv(curSelected, hsv);
      }
    }

    for (i in 0...PRESETS.length)
    {
      var bg = chipBgs[i];
      var over:Bool = mx >= bg.x && mx <= (bg.x + bg.width) && my >= bg.y && my <= (bg.y + bg.height);
      bg.alpha = over ? 1.0 : 0.8;
      if (over && FlxG.mouse.justPressed) applyPreset(i);
    }

    if (FlxG.mouse.justPressed)
    {
      for (i in 0...notes.length)
      {
        var mid = notes[i].getGraphicMidpoint();
        var ndx:Float = mx - mid.x;
        var ndy:Float = my - mid.y;
        var noteDist:Float = Math.sqrt((ndx * ndx) + (ndy * ndy));
        mid.put();
        if (noteDist <= 75)
        {
          selectDirection(i);
          break;
        }
      }
    }
  }

  override function update(elapsed:Float)
  {
    super.update(elapsed);

    bobTime += elapsed;

    if (!enabled)
    {
      if (copiedTimer > 0)
      {
        copiedTimer -= elapsed;
        copiedText.alpha = FlxMath.bound(copiedTimer / 1.4, 0, 1);
      }
      return;
    }

    if (controls.UI_LEFT_P) changeSelection(-1);
    if (controls.UI_RIGHT_P) changeSelection(1);

    var up:Bool = controls.UI_UP;
    var down:Bool = controls.UI_DOWN;
    if (up != down)
    {
      var isModifier:Bool = FlxG.keys.pressed.SHIFT || FlxG.keys.pressed.CONTROL;
      var rate:Float = isModifier ? SAT_VAL_RATE : HUE_RATE;
      var amount:Int = Std.int((up ? 1 : -1) * elapsed * rate);
      if (amount == 0) amount = (up ? 1 : -1);
      if (FlxG.keys.pressed.SHIFT) adjustSelected(1, amount);
      else if (FlxG.keys.pressed.CONTROL) adjustSelected(2, amount);
      else adjustSelected(0, amount);
    }

    if (FlxG.keys.justPressed.R) resetSelected();
    if (FlxG.keys.justPressed.X) randomizeSelected();
    if (FlxG.keys.justPressed.C) copyHex();

    handleMouse();

    updateSelectionVisuals();
    selPanel.alpha = 0.3 + ((Math.sin(bobTime * 5) + 1) * 0.08);

    if (copiedTimer > 0)
    {
      copiedTimer -= elapsed;
      copiedText.alpha = FlxMath.bound(copiedTimer / 1.4, 0, 1);
    }
  }

  override function exit()
  {
    FlxG.mouse.visible = prevMouseVisible;
    FlxG.mouse.useSystemCursor = false;
    Save.system.flush();
    super.exit();
  }

  static function finalColor(dir:Int, offsets:Array<Int>):FlxColor
  {
    var base:Int = BASE_COLORS[dir];
    var r:Float = ((base >> 16) & 0xFF) / 255;
    var g:Float = ((base >> 8) & 0xFF) / 255;
    var b:Float = (base & 0xFF) / 255;

    var hsv = rgbToHsv(r, g, b);
    hsv[0] += offsets[0] / 360.0;
    if (hsv[0] >= 1) hsv[0] -= 1;
    hsv[1] = FlxMath.bound(hsv[1] + (offsets[1] / 255.0), 0, 1);
    hsv[2] = FlxMath.bound(hsv[2] + (offsets[2] / 255.0), 0, 1);

    return hsvToRgbInt(hsv[0], hsv[1], hsv[2]);
  }

  static function rgbToHsv(r:Float, g:Float, b:Float):Array<Float>
  {
    var max:Float = Math.max(r, Math.max(g, b));
    var min:Float = Math.min(r, Math.min(g, b));
    var delta:Float = max - min;
    var h:Float = 0;
    if (delta != 0)
    {
      if (max == r) h = (((g - b) / delta) % 6 + 6) % 6;
      else if (max == g) h = ((b - r) / delta) + 2;
      else h = ((r - g) / delta) + 4;
      h /= 6;
    }
    var s:Float = (max == 0) ? 0 : (delta / max);
    return [h, s, max];
  }

  static function hsvToRgbInt(h:Float, s:Float, v:Float):Int
  {
    var scaled:Float = h * 6;
    var i:Int = Math.floor(scaled) % 6;
    var f:Float = scaled - Math.floor(scaled);
    var p:Float = v * (1 - s);
    var q:Float = v * (1 - (f * s));
    var t:Float = v * (1 - ((1 - f) * s));
    var r:Float = v;
    var g:Float = p;
    var b:Float = p;
    switch (i)
    {
      case 0:
        r = v; g = t; b = p;
      case 1:
        r = q; g = v; b = p;
      case 2:
        r = p; g = v; b = t;
      case 3:
        r = p; g = q; b = v;
      case 4:
        r = t; g = p; b = v;
      default:
        r = v; g = p; b = q;
    }
    return 0xFF000000 | (Std.int(r * 255) << 16) | (Std.int(g * 255) << 8) | Std.int(b * 255);
  }

  static function makeWheelPixels():BitmapData
  {
    var size:Int = Std.int(WHEEL_R * 2) + 1;
    var bmd = new BitmapData(size, size, true, 0x00000000);
    for (y in 0...size)
    {
      for (x in 0...size)
      {
        var dx:Float = x - WHEEL_R;
        var dy:Float = y - WHEEL_R;
        var dist:Float = Math.sqrt((dx * dx) + (dy * dy));
        if (dist > WHEEL_R) continue;
        var ang:Float = Math.atan2(dy, dx) * 180 / Math.PI;
        if (ang < 0) ang += 360;
        bmd.setPixel32(x, y, hsvToRgbInt(ang / 360, Math.min(dist / WHEEL_R, 1), 1));
      }
    }
    return bmd;
  }

  static function makeRingPixels():BitmapData
  {
    var margin:Int = 6;
    var size:Int = Std.int(WHEEL_R * 2) + 1 + (margin * 2);
    var mid:Float = size / 2;
    var bmd = new BitmapData(size, size, true, 0x00000000);
    for (y in 0...size)
    {
      for (x in 0...size)
      {
        var dx:Float = x - mid + 0.5;
        var dy:Float = y - mid + 0.5;
        var dist:Float = Math.sqrt((dx * dx) + (dy * dy));
        if (dist <= WHEEL_R + 5.5 && dist >= WHEEL_R + 2.5) bmd.setPixel32(x, y, 0xFFFFFFFF);
        else if (dist <= WHEEL_R + 8 && dist >= WHEEL_R + 6.5) bmd.setPixel32(x, y, 0xE0000000);
      }
    }
    return bmd;
  }

  static function makeCirclePixels(color:Int):BitmapData
  {
    var size:Int = Std.int(WHEEL_R * 2) + 1;
    var bmd = new BitmapData(size, size, true, 0x00000000);
    for (y in 0...size)
    {
      for (x in 0...size)
      {
        var dx:Float = x - WHEEL_R;
        var dy:Float = y - WHEEL_R;
        if ((dx * dx) + (dy * dy) <= WHEEL_R * WHEEL_R) bmd.setPixel32(x, y, color);
      }
    }
    return bmd;
  }

  static function makeCursorPixels():BitmapData
  {
    var size:Int = 21;
    var mid:Float = size / 2;
    var bmd = new BitmapData(size, size, true, 0x00000000);
    for (y in 0...size)
    {
      for (x in 0...size)
      {
        var dx:Float = x - mid + 0.5;
        var dy:Float = y - mid + 0.5;
        var dist:Float = Math.sqrt((dx * dx) + (dy * dy));
        if (dist <= 10.4 && dist >= 8.4) bmd.setPixel32(x, y, 0xFF000000);
        else if (dist < 8.4 && dist >= 5.4) bmd.setPixel32(x, y, 0xFFFFFFFF);
      }
    }
    return bmd;
  }

  static function makeSliderPixels():BitmapData
  {
    var w:Int = 34;
    var h:Int = 301;
    var bmd = new BitmapData(w, h, true, 0xFF000000);
    for (y in 0...h)
    {
      var gray:Int = Std.int(Math.round((1 - (y / (h - 1))) * 255));
      bmd.fillRect(new openfl.geom.Rectangle(0, y, w, 1), 0xFF000000 | (gray << 16) | (gray << 8) | gray);
    }
    return bmd;
  }
}
