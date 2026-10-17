package funkin.ui.options;

import funkin.audio.FunkinSound;
import funkin.modding.ModImporter;
import funkin.modding.PolymodHandler;
import flixel.FlxCamera;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import polymod.Polymod.ModMetadata;
import funkin.ui.Page;
#if desktop
import lime.ui.FileDialog;
import lime.ui.FileDialogFilter;
#end

class ModMenu extends Page<OptionsState.OptionsMenuPageName>
{
  var grpMods:FlxTypedGroup<ModMenuItem>;
  var detectedMods:Array<ModMetadata> = [];
  var curSelected:Int = 0;
  var headerText:FlxText;
  var statusText:FlxText;
  var menuCamera:FlxCamera;
  #if desktop
  var importDialogOpen:Bool = false;
  #end

  public function new():Void
  {
    super();

    // Own camera so the options list's follow/deadzone doesn't offset this page.
    menuCamera = new FlxCamera();
    FlxG.cameras.add(menuCamera, false);
    menuCamera.bgColor = 0x0;
    camera = menuCamera;

    grpMods = new FlxTypedGroup<ModMenuItem>();
    add(grpMods);

    headerText = new FlxText(10, FlxG.height - 58, FlxG.width - 20,
      'SPACE: toggle   R: refresh   I/K: move   L: import .zip   (or drop a mod .zip onto the game window)');
    headerText.setFormat(Paths.font('vcr.ttf'), 16, FlxColor.WHITE, LEFT, OUTLINE, FlxColor.BLACK);
    headerText.scrollFactor.set();
    add(headerText);

    statusText = new FlxText(10, FlxG.height - 34, FlxG.width - 20, '');
    statusText.setFormat(Paths.font('vcr.ttf'), 18, FlxColor.WHITE, LEFT, OUTLINE, FlxColor.BLACK);
    statusText.scrollFactor.set();
    add(statusText);

    refreshModList();

    #if sys
    FlxG.stage.window.onDropFile.add(onFileDropped);
    #end
  }

  override function update(elapsed:Float)
  {
    if (FlxG.keys.justPressed.R) refreshModList();

    selections();

    if (controls.UI_UP_P) selections(-1);
    if (controls.UI_DOWN_P) selections(1);

    if (FlxG.keys.justPressed.SPACE && grpMods.members[curSelected] != null)
    {
      grpMods.members[curSelected].modEnabled = !grpMods.members[curSelected].modEnabled;
    }

    if (FlxG.keys.justPressed.I && curSelected > 0 && grpMods.members.length > 1)
    {
      var oldOne = grpMods.members[curSelected - 1];
      grpMods.members[curSelected - 1] = grpMods.members[curSelected];
      grpMods.members[curSelected] = oldOne;
      selections(-1);
    }

    if (FlxG.keys.justPressed.K && curSelected < grpMods.members.length - 1 && grpMods.members.length > 1)
    {
      var oldOne = grpMods.members[curSelected + 1];
      grpMods.members[curSelected + 1] = grpMods.members[curSelected];
      grpMods.members[curSelected] = oldOne;
      selections(1);
    }

    #if desktop
    if (FlxG.keys.justPressed.L) promptImportZip();
    #end

    super.update(elapsed);
  }

  override function destroy():Void
  {
    #if sys
    FlxG.stage.window.onDropFile.remove(onFileDropped);
    #end
    if (FlxG.cameras.list.contains(menuCamera)) FlxG.cameras.remove(menuCamera);
    super.destroy();
  }

  function selections(change:Int = 0):Void
  {
    curSelected += change;

    if (detectedMods.length == 0)
    {
      curSelected = 0;
      return;
    }

    if (curSelected >= detectedMods.length) curSelected = 0;
    if (curSelected < 0) curSelected = detectedMods.length - 1;

    for (txt in 0...grpMods.length)
    {
      if (txt == curSelected)
      {
        grpMods.members[txt].color = FlxColor.YELLOW;
      }
      else
        grpMods.members[txt].color = FlxColor.WHITE;
    }

    organizeByY();
  }

  function refreshModList():Void
  {
    while (grpMods.members.length > 0)
    {
      grpMods.remove(grpMods.members[0], true);
    }

    #if sys
    detectedMods = PolymodHandler.getAllMods();

    trace('ModMenu: Detected ${detectedMods.length} mods');

    for (index in 0...detectedMods.length)
    {
      var modMetadata:ModMetadata = detectedMods[index];
      var modName:String = modMetadata.title;
      var txt:ModMenuItem = new ModMenuItem(0, 10 + (40 * index), 0, modName, 32);
      txt.text = modName;
      grpMods.add(txt);
    }
    #end

    if (curSelected >= grpMods.length) curSelected = 0;
    if (statusText.text.length == 0 && grpMods.length == 0)
    {
      statusText.text = 'No mods installed. Press L to import a mod .zip.';
    }

    selections();
  }

  function organizeByY():Void
  {
    for (i in 0...grpMods.length)
    {
      grpMods.members[i].y = 10 + (40 * i);
    }
  }

  #if desktop
  function promptImportZip():Void
  {
    if (importDialogOpen) return;
    importDialogOpen = true;

    FileDialog.openFile(FlxG.stage.window, 'Select a mod zip file', function(files:Array<String>, filter:FileDialogFilter):Void
    {
      importDialogOpen = false;
      if (files != null && files.length > 0 && files[0] != null) importModZip(files[0]);
    }, [new FileDialogFilter('Mod zip files', 'zip')]);
  }
  #end

  #if sys
  function onFileDropped(path:String, state:String, x:Float, y:Float):Void
  {
    if (path != null && path.toLowerCase().endsWith('.zip')) importModZip(path);
  }
  #end

  function importModZip(path:String):Void
  {
    var result:ModImportResult = ModImporter.importFromZip(path);
    if (result.success)
    {
      FunkinSound.playOnce(Paths.sound('confirmMenu'));
      statusText.text = 'Imported: ${result.modNames.join(', ')} - restart the game to activate.';
      statusText.color = FlxColor.LIME;
    }
    else
    {
      FunkinSound.playOnce(Paths.sound('cancelMenu'));
      statusText.text = 'Import failed: ${result.error}';
      statusText.color = FlxColor.RED;
    }

    refreshModList();
  }
}

class ModMenuItem extends FlxText
{
  public var modEnabled:Bool = false;
  public var daMod:String;

  public function new(x:Float, y:Float, w:Float, str:String, size:Int)
  {
    super(x, y, w, str, size);
  }

  override function update(elapsed:Float)
  {
    if (modEnabled) alpha = 1;
    else
      alpha = 0.5;

    super.update(elapsed);
  }
}
