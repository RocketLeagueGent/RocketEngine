package funkin.ui.options;

import funkin.audio.FunkinSound;
import funkin.modding.ModImporter;
import funkin.modding.PolymodHandler;
import funkin.modding.PsychModHandler;
import funkin.save.Save;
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

/**
 * A mod row in the mods menu: display name, folder name, which engine
 * loads it (V-Slice via Polymod, Psych via PsychModHandler), and whether
 * it is enabled.
 */
typedef ModMenuEntry =
{
  var title:String;
  var dirName:String;
  var isPsych:Bool;
  var enabled:Bool;
}

class ModMenu extends Page<OptionsState.OptionsMenuPageName>
{
  var grpMods:FlxTypedGroup<ModMenuItem>;
  var modEntries:Array<ModMenuEntry> = [];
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
      'SPACE: enable/disable (restart to apply)   R: refresh   I/K: move   L: import .zip   (or drop a mod .zip onto the game window)');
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

    if (FlxG.keys.justPressed.SPACE && modEntries[curSelected] != null)
    {
      toggleModEnabled(modEntries[curSelected], grpMods.members[curSelected]);
    }

    if (FlxG.keys.justPressed.I && curSelected > 0 && grpMods.members.length > 1)
    {
      var oldEntry = modEntries[curSelected - 1];
      modEntries[curSelected - 1] = modEntries[curSelected];
      modEntries[curSelected] = oldEntry;

      var oldOne = grpMods.members[curSelected - 1];
      grpMods.members[curSelected - 1] = grpMods.members[curSelected];
      grpMods.members[curSelected] = oldOne;
      selections(-1);
    }

    if (FlxG.keys.justPressed.K && curSelected < grpMods.members.length - 1 && grpMods.members.length > 1)
    {
      var oldEntry = modEntries[curSelected + 1];
      modEntries[curSelected + 1] = modEntries[curSelected];
      modEntries[curSelected] = oldEntry;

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

    if (modEntries.length == 0)
    {
      curSelected = 0;
      return;
    }

    if (curSelected >= modEntries.length) curSelected = 0;
    if (curSelected < 0) curSelected = modEntries.length - 1;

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

    modEntries = buildModEntries();

    for (index in 0...modEntries.length)
    {
      var entry:ModMenuEntry = modEntries[index];
      var txt:ModMenuItem = new ModMenuItem(0, 10 + (40 * index), 0, itemLabel(entry), 32);
      txt.modEnabled = entry.enabled;
      grpMods.add(txt);
    }

    if (curSelected >= grpMods.length) curSelected = 0;
    if (statusText.text.length == 0 && grpMods.length == 0)
    {
      statusText.text = 'No mods installed. Press L to import a mod .zip.';
    }

    selections();
  }

  /**
   * Unified list of every installed mod: V-Slice mods via Polymod plus
   * Psych mods, with their enabled state from the save / modsList.txt.
   */
  function buildModEntries():Array<ModMenuEntry>
  {
    var result:Array<ModMenuEntry> = [];

    #if sys
    var vsliceEnabled:Array<String> = Save.instance.enabledModDirs.value;
    var vsliceMods:Array<ModMetadata> = PolymodHandler.getAllMods();
    for (mod in vsliceMods)
    {
      result.push({
        title: (mod.title != null && mod.title.length > 0) ? mod.title : mod.dirName,
        dirName: mod.dirName,
        isPsych: false,
        enabled: vsliceEnabled.contains(mod.dirName)
      });
    }

    var psychEnabled:Map<String, Bool> = [];
    for (listEntry in PsychModHandler.readModsList()) psychEnabled.set(listEntry.name, listEntry.enabled);
    for (mod in PsychModHandler.loadedMods)
    {
      result.push({
        title: (mod.title != null && mod.title.length > 0) ? mod.title : mod.id,
        dirName: mod.id,
        isPsych: true,
        enabled: psychEnabled.exists(mod.id) ? psychEnabled.get(mod.id) : true
      });
    }
    #end

    return result;
  }

  static function itemLabel(entry:ModMenuEntry):String
  {
    return '${entry.title}  [${entry.isPsych ? "Psych" : "V-Slice"}]';
  }

  function toggleModEnabled(entry:ModMenuEntry, item:ModMenuItem):Void
  {
    entry.enabled = !entry.enabled;
    item.modEnabled = entry.enabled;

    if (entry.isPsych)
    {
      PsychModHandler.setModEnabled(entry.dirName, entry.enabled);
    }
    else
    {
      var dirs:Array<String> = Save.instance.enabledModDirs.value.copy();
      if (entry.enabled)
      {
        if (!dirs.contains(entry.dirName)) dirs.push(entry.dirName);
      }
      else
        dirs.remove(entry.dirName);
      Save.instance.enabledModDirs.value = dirs;
      Save.instance.flush();
    }

    statusText.text = '"${entry.title}" ${entry.enabled ? "enabled" : "disabled"}. Restart the game to apply.';
    statusText.color = FlxColor.WHITE;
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
