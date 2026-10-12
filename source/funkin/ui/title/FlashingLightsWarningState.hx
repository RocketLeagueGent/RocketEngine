package funkin.ui.title;

import flixel.FlxSubState;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import funkin.Preferences;
import funkin.save.Save;

/**
 * First-launch warning about flashing lights, shown over the title screen once.
 *
 * Styled after `LeaderboardState`: dark overlay, large header, amber subheader,
 * gray hint line at the bottom. The title intro waits for this to close.
 *
 * Keys:
 * - F: toggle the flashing lights preference (applies immediately)
 * - ENTER or ESC (or click): acknowledge and close
 */
class FlashingLightsWarningState extends FlxSubState
{
  var headerText:FlxText;
  var subHeaderText:FlxText;
  var bodyText:FlxText;
  var statusText:FlxText;
  var hintText:FlxText;

  var closing:Bool = false;

  public function new()
  {
    super(0xE6000000);
  }

  override function create():Void
  {
    super.create();

    headerText = new FlxText(0, 44, FlxG.width, 'WARNING');
    headerText.setFormat(Paths.font(), 40, FlxColor.WHITE, CENTER);
    headerText.scrollFactor.set();
    add(headerText);

    subHeaderText = new FlxText(0, 96, FlxG.width, 'FLASHING LIGHTS');
    subHeaderText.setFormat(Paths.font(), 24, 0xFFFFBB33, CENTER);
    subHeaderText.scrollFactor.set();
    add(subHeaderText);

    bodyText = new FlxText(140, 200, FlxG.width - 280,
      'This game contains flashing lights and strobing effects that may not be suitable for photosensitive individuals.\n\n'
      + 'You can turn flashing lights off at any time in Options > Preferences.');
    bodyText.setFormat(Paths.font(), 26, FlxColor.WHITE, CENTER);
    bodyText.scrollFactor.set();
    add(bodyText);

    statusText = new FlxText(0, 420, FlxG.width, '');
    statusText.setFormat(Paths.font(), 28, 0xAAAAAA, CENTER);
    statusText.scrollFactor.set();
    add(statusText);

    hintText = new FlxText(0, FlxG.height - 56, FlxG.width, 'F: toggle flashing lights   ENTER/ESC: continue');
    hintText.setFormat(Paths.font(), 22, 0xAAAAAA, CENTER);
    hintText.scrollFactor.set();
    add(hintText);

    refreshStatus();
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);
    if (closing) return;

    if (FlxG.keys.justPressed.F)
    {
      Preferences.flashingLights = !Preferences.flashingLights;
      refreshStatus();
    }

    if (FlxG.keys.justPressed.ENTER || FlxG.keys.justPressed.ESCAPE || FlxG.mouse.justPressed)
    {
      acknowledge();
    }
  }

  function refreshStatus():Void
  {
    final on:Bool = Preferences.flashingLights;
    statusText.text = 'Flashing lights: ${on ? 'ON' : 'OFF'}';
    statusText.color = on ? 0xFFFFBB33 : 0x55FF55;
  }

  function acknowledge():Void
  {
    closing = true;
    Save.instance.hasSeenFlashingLightsWarning.value = true;
    Save.instance.flush();
    close();
  }
}
