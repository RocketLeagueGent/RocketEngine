package funkin.ui.mods;

import funkin.audio.FunkinSound;
import funkin.modding.ModImporter;
import funkin.modding.PolymodHandler;
import funkin.modding.PsychModHandler;
import funkin.save.Save;
import funkin.ui.Alphabet;
import funkin.ui.MusicBeatState;
import funkin.ui.mainmenu.MainMenuState;
import flixel.addons.transition.FlxTransitionableState;
import flixel.FlxSprite;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.group.FlxSpriteGroup;
import flixel.text.FlxText;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxSpriteUtil;
import openfl.display.BitmapData;
import polymod.Polymod.ModMetadata;
#if desktop
import lime.ui.FileDialog;
import lime.ui.FileDialogFilter;
#end

/**
 * One row in the mods list: display metadata for an installed mod from
 * either mod system (V-Slice via Polymod, Psych via PsychModHandler).
 */
typedef ModsMenuEntry =
{
  var title:String;
  var description:String;
  var dirName:String;
  var isPsych:Bool;
  var enabled:Bool;
}

/**
 * Psych Engine 1.0.4's `states/ModsMenuState.hx`, ported: a card list with
 * `pack.png` icons, per-mod description panel, enable/disable and reorder
 * buttons, plus the mod importer (L / drag-and-drop) from our old Options
 * mods page.
 *
 * Unlike Psych, changes persist immediately (V-Slice via `Save.enabledModDirs`,
 * Psych via `mods/modsList.txt`) and apply LIVE on menu exit — a single
 * `PolymodHandler.forceReloadAssets()` rebuilds song/character/stage registries
 * and scripts without restarting the game. The RELOAD button and mod import
 * still apply instantly.
 */
class ModsMenuState extends MusicBeatState
{
  var bg:FlxSprite;
  var bgList:FlxSprite;
  var bgTitle:FlxSprite;
  var bgDescription:FlxSprite;
  var bgButtons:FlxSprite;

  var titleIcon:FlxSprite;
  var modName:Alphabet;
  var modNameInitialY:Float = 0;
  var modDesc:FlxText;
  var statusText:FlxText;

  var modsGroup:FlxTypedGroup<ModItem>;
  var entries:Array<ModsMenuEntry> = [];

  var curSelectedMod:Int = 0;
  var centerMod:Int = 2;
  var hoveringOnMods:Bool = true;
  var curSelectedButton:Int = 0; // -1 = Enable/Disable All, -2 = Reload

  var buttonReload:MenuButton;
  var buttonEnableAll:MenuButton;
  var buttonDisableAll:MenuButton;
  var buttons:Array<MenuButton> = [];

  var noModsSine:Float = 0;
  var noModsTxt:FlxText;
  var nextAttempt:Float = 1;
  var holdTime:Float = 0;

  var startMod:String;
  var initialMouseVisible:Bool = true;
  var pendingApply:Bool = false;

  #if desktop
  var importDialogOpen:Bool = false;
  #end

  static var pendingStatus:String = null;
  static var pendingStatusColor:FlxColor = FlxColor.WHITE;

  public function new(?startMod:String)
  {
    this.startMod = startMod;
    super();
  }

  override function create():Void
  {
    initialMouseVisible = FlxG.mouse.visible;
    FlxG.mouse.visible = true;

    #if sys
    FlxG.stage.window.onDropFile.add(onFileDropped);
    #end

    entries = buildModEntries();
    if (startMod != null)
    {
      for (i => entry in entries)
      {
        if (entry.dirName == startMod)
        {
          curSelectedMod = i;
          break;
        }
      }
    }
    if (curSelectedMod >= entries.length) curSelectedMod = 0;

    // --- Psych layout: tinted background that follows the selected mod's color.
    bg = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
    bg.setGraphicSize(Std.int(Math.max(bg.width, FlxG.width)), Std.int(Math.max(bg.height, FlxG.height)));
    bg.updateHitbox();
    bg.screenCenter();
    bg.antialiasing = true;
    add(bg);

    bgList = FlxSpriteUtil.drawRoundRect(new FlxSprite(40, 40).makeGraphic(340, 440, FlxColor.TRANSPARENT), 0, 0, 340, 440, 15,
      15, FlxColor.BLACK);
    bgList.alpha = 0.6;

    modsGroup = new FlxTypedGroup<ModItem>();
    for (entry in entries)
    {
      modsGroup.add(new ModItem(entry));
    }

    var current:Null<ModItem> = modsGroup.members[curSelectedMod];
    if (current != null) bg.color = current.bgColor;

    // --- Left column buttons.
    buttonReload = new MenuButton(40, 500, 340, 80, 'RELOAD', reloadMenu);
    add(buttonReload);

    buttonEnableAll = new MenuButton(40, 600, 340, 80, 'ENABLE ALL', function() setAllEnabled(true));
    buttonEnableAll.bg.color = FlxColor.GREEN;
    buttonEnableAll.focusChangeCallback = function(focus:Bool) if (!focus) buttonEnableAll.bg.color = FlxColor.GREEN;
    add(buttonEnableAll);

    buttonDisableAll = new MenuButton(40, 600, 340, 80, 'DISABLE ALL', function() setAllEnabled(false));
    buttonDisableAll.bg.color = 0xFFFF6666;
    buttonDisableAll.focusChangeCallback = function(focus:Bool) if (!focus) buttonDisableAll.bg.color = 0xFFFF6666;
    add(buttonDisableAll);

    if (entries.length == 0)
    {
      buttonEnableAll.visible = buttonEnableAll.enabled = false;
      buttonDisableAll.visible = buttonDisableAll.enabled = false;

      noModsTxt = new FlxText(400, 0, FlxG.width - 420,
        'NO MODS INSTALLED\nDROP A MOD .ZIP ON THE WINDOW\nOR PRESS L TO IMPORT', 48);
      noModsTxt.setFormat(Paths.font('vcr.ttf'), 32, FlxColor.WHITE, CENTER, OUTLINE, FlxColor.BLACK);
      noModsTxt.borderSize = 2;
      add(noModsTxt);
      noModsTxt.screenCenter(Y);

      var txt = new FlxText(55, 55, 310, 'No Mods found.', 16);
      txt.setFormat(Paths.font('vcr.ttf'), 16, FlxColor.WHITE);
      add(txt);

      statusText = new FlxText(40, 692, 660, defaultHint(), 16);
      statusText.setFormat(Paths.font('vcr.ttf'), 16, FlxColor.WHITE, LEFT, OUTLINE, FlxColor.BLACK);
      add(statusText);
      applyPendingStatus();

      changeSelectedMod();
      super.create();
      return;
    }

    // --- Right side: title panel, description panel, button strip.
    bgTitle = FlxSpriteUtil.drawRoundRectComplex(new FlxSprite(400, 40).makeGraphic(840, 180, FlxColor.TRANSPARENT), 0, 0, 840,
      180, 15, 15, 0, 0, FlxColor.BLACK);
    bgTitle.alpha = 0.6;
    add(bgTitle);

    titleIcon = new FlxSprite(415, 55);
    add(titleIcon);

    modNameInitialY = 135;
    modName = new Alphabet(580, modNameInitialY, '', true);
    modName.setScale(0.8);
    add(modName);

    bgDescription = FlxSpriteUtil.drawRoundRectComplex(new FlxSprite(400, 240).makeGraphic(840, 450, FlxColor.TRANSPARENT),
      0, 0, 840, 450, 0, 0, 15, 15, FlxColor.BLACK);
    bgDescription.alpha = 0.6;
    add(bgDescription);

    modDesc = new FlxText(415, 255, 810, '', 24);
    modDesc.setFormat(Paths.font('vcr.ttf'), 24, FlxColor.WHITE, LEFT);
    add(modDesc);

    bgButtons = FlxSpriteUtil.drawRoundRectComplex(new FlxSprite(400, 590).makeGraphic(840, 100, FlxColor.TRANSPARENT), 0, 0,
      840, 100, 0, 0, 15, 15, FlxColor.WHITE);
    bgButtons.color = FlxColor.BLACK;
    bgButtons.alpha = 0.2;
    add(bgButtons);

    statusText = new FlxText(410, 600, 300, defaultHint(), 16);
    statusText.setFormat(Paths.font('vcr.ttf'), 16, FlxColor.WHITE, LEFT, OUTLINE, FlxColor.BLACK);
    add(statusText);
    applyPendingStatus();

    var rowY:Int = 600;
    buttons.push(new MenuButton(720, rowY, 80, 80, 'TOP', function() moveModToPosition(0)));
    buttons.push(new MenuButton(820, rowY, 80, 80, 'UP', function() moveModToPosition(curSelectedMod - 1)));
    buttons.push(new MenuButton(920, rowY, 80, 80, 'DOWN', function() moveModToPosition(curSelectedMod + 1)));
    var toggleButton = new MenuButton(1020, rowY, 160, 80, 'ON/OFF', toggleCurrent);
    toggleButton.focusChangeCallback = function(focus:Bool)
    {
      if (!focus)
        toggleButton.bg.color = entries[curSelectedMod] != null && entries[curSelectedMod].enabled ? FlxColor.GREEN : 0xFFFF6666;
    };
    buttons.push(toggleButton);

    if (entries.length < 2)
    {
      for (btn in buttons)
      {
        if (btn != toggleButton) btn.enabled = false;
      }
    }

    add(bgList);
    add(modsGroup);
    checkToggleButtons();

    changeSelectedMod();

    super.create();
  }

  override function update(elapsed:Float):Void
  {
    if (controls.BACK_P && hoveringOnMods)
    {
      exitMenu();
      return;
    }

    if (entries.length > 0)
    {
      if (controls.UI_DOWN_R || controls.UI_UP_R) holdTime = 0;

      if (FlxG.keys.justPressed.SPACE) toggleCurrent();

      var shiftMult:Int = FlxG.keys.pressed.SHIFT ? 4 : 1;

      if (hoveringOnMods)
      {
        if (FlxG.mouse.justPressed)
        {
          for (i in (centerMod - 2)...(centerMod + 3))
          {
            var mod:Null<ModItem> = modsGroup.members[i];
            if (mod != null && mod.visible && FlxG.mouse.overlaps(mod))
            {
              curSelectedMod = i;
              changeSelectedMod();
              break;
            }
          }
          hoveringOnMods = true;
          var button = getButton();
          button.ignoreCheck = button.onFocus = false;
        }

        if (controls.UI_DOWN_P)
          changeSelectedMod(shiftMult);
        else if (controls.UI_UP_P)
          changeSelectedMod(-shiftMult);
        else if (FlxG.mouse.wheel != 0)
          changeSelectedMod(-FlxG.mouse.wheel * shiftMult, true);
        else if (FlxG.keys.justPressed.HOME || FlxG.keys.justPressed.END)
        {
          curSelectedMod = FlxG.keys.justPressed.END ? entries.length - 1 : 0;
          changeSelectedMod();
        }
        else if (controls.UI_UP || controls.UI_DOWN)
        {
          var lastHoldTime:Float = holdTime;
          holdTime += elapsed;
          if (holdTime > 0.5 && Math.floor(lastHoldTime * 8) != Math.floor(holdTime * 8))
            changeSelectedMod(shiftMult * (controls.UI_UP ? -1 : 1));
        }

        if (FlxG.keys.justPressed.I && curSelectedMod > 0) moveModToPosition(curSelectedMod - 1);
        if (FlxG.keys.justPressed.K && curSelectedMod < entries.length - 1) moveModToPosition(curSelectedMod + 1);

        if (controls.UI_RIGHT_P)
        {
          hoveringOnMods = false;
          var button = getButton();
          button.ignoreCheck = button.onFocus = false;
          curSelectedButton = 0;
          changeSelectedButton();
        }
      }
      else
      {
        // Button strip mode (Psych's hoveringOnMods flow).
        if (controls.BACK_P)
        {
          hoveringOnMods = true;
          var button = getButton();
          button.ignoreCheck = button.onFocus = false;
          changeSelectedMod();
        }
        else if (controls.ACCEPT_P && !FlxG.keys.justPressed.SPACE)
        {
          var button = getButton();
          if (button.enabled && button.onClick != null) button.onClick();
        }
        else if (curSelectedButton < 0)
        {
          if (controls.UI_UP_P)
          {
            switch (curSelectedButton)
            {
              case -2:
                curSelectedMod = 0;
                hoveringOnMods = true;
                var button = getButton();
                button.ignoreCheck = button.onFocus = false;
                changeSelectedMod();
              case -1:
                changeSelectedButton(-1);
            }
          }
          else if (controls.UI_DOWN_P)
          {
            switch (curSelectedButton)
            {
              case -2:
                changeSelectedButton(1);
              case -1:
                curSelectedMod = 0;
                hoveringOnMods = true;
                var button = getButton();
                button.ignoreCheck = button.onFocus = false;
                changeSelectedMod();
            }
          }
          else if (controls.UI_RIGHT_P)
          {
            var button = getButton();
            button.ignoreCheck = button.onFocus = false;
            curSelectedButton = 0;
            changeSelectedButton();
          }
        }
        else if (controls.UI_LEFT_P)
          changeSelectedButton(-1);
        else if (controls.UI_RIGHT_P)
          changeSelectedButton(1);
      }
    }
    else
    {
      // No mods installed: pulse the notice and rescan every second so a
      // freshly dropped mod folder (or import) appears without restarting.
      noModsSine += 180 * elapsed;
      if (noModsTxt != null) noModsTxt.alpha = 1 - Math.sin((Math.PI * noModsSine) / 180);

      nextAttempt -= elapsed;
      if (nextAttempt < 0)
      {
        nextAttempt = 1;
        if (buildModEntries().length > 0)
        {
          applyLiveChanges();
          restartToFresh();
          return;
        }
      }
    }

    if (FlxG.keys.justPressed.R) reloadMenu();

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
    FlxG.mouse.visible = initialMouseVisible;
    super.destroy();
  }

  function getButton():MenuButton
  {
    switch (curSelectedButton)
    {
      case -2:
        return buttonReload;
      case -1:
        return buttonEnableAll.enabled ? buttonEnableAll : buttonDisableAll;
    }

    if (entries.length < 1) return buttonReload;
    return buttons[Std.int(Math.max(0, Math.min(buttons.length - 1, curSelectedButton)))];
  }

  function changeSelectedButton(add:Int = 0):Void
  {
    var max:Int = buttons.length - 1;

    var button = getButton();
    button.ignoreCheck = button.onFocus = false;

    curSelectedButton += add;
    if (curSelectedButton < -2)
      curSelectedButton = -2;
    else if (curSelectedButton > max)
      curSelectedButton = max;

    button = getButton();
    button.ignoreCheck = button.onFocus = true;

    var curMod:Null<ModItem> = modsGroup.members[curSelectedMod];
    if (curMod != null) curMod.selectBg.visible = false;
    if (curSelectedButton < 0)
    {
      bgButtons.color = FlxColor.BLACK;
      bgButtons.alpha = 0.2;
    }
    else
    {
      bgButtons.color = FlxColor.WHITE;
      bgButtons.alpha = 0.8;
    }

    FunkinSound.playOnce(Paths.sound('scrollMenu'));
  }

  function changeSelectedMod(add:Int = 0, isMouseWheel:Bool = false):Void
  {
    var max:Int = entries.length - 1;
    if (max < 0) return;

    if (hoveringOnMods)
    {
      var button = getButton();
      button.ignoreCheck = button.onFocus = false;
    }

    var lastSelected:Int = curSelectedMod;
    curSelectedMod += add;

    var limited:Bool = false;
    if (curSelectedMod < 0)
    {
      curSelectedMod = 0;
      limited = true;
    }
    else if (curSelectedMod > max)
    {
      curSelectedMod = max;
      limited = true;
    }

    if (!isMouseWheel && limited && Math.abs(add) == 1)
    {
      if (add < 0) // pressed up on first mod -> button strip
      {
        curSelectedMod = lastSelected;
        hoveringOnMods = false;
        curSelectedButton = -1;
        changeSelectedButton();
        return;
      }
      else // pressed down on last mod -> button strip
      {
        curSelectedMod = lastSelected;
        hoveringOnMods = false;
        curSelectedButton = -2;
        changeSelectedButton();
        return;
      }
    }

    updateModDisplayData();
    FunkinSound.playOnce(Paths.sound('scrollMenu'));

    if (hoveringOnMods)
    {
      var curMod:Null<ModItem> = modsGroup.members[curSelectedMod];
      if (curMod != null) curMod.selectBg.visible = true;
      bgButtons.color = FlxColor.BLACK;
      bgButtons.alpha = 0.2;
    }
  }

  function updateModDisplayData():Void
  {
    var curMod:Null<ModItem> = modsGroup.members[curSelectedMod];
    if (curMod == null) return;

    FlxTween.cancelTweensOf(bg);
    FlxTween.color(bg, 1, bg.color, curMod.bgColor);

    if (Math.abs(centerMod - curSelectedMod) > 2)
    {
      if (centerMod < curSelectedMod)
        centerMod = curSelectedMod - 2;
      else
        centerMod = curSelectedMod + 2;
    }
    updateItemPositions();

    if (curMod.totalFrames > 0)
    {
      titleIcon.loadGraphic(curMod.icon.graphic, true, 150, 150);
      titleIcon.antialiasing = curMod.icon.antialiasing;
      titleIcon.animation.add('icon', [for (i in 0...curMod.totalFrames) i], curMod.iconFps, true);
      titleIcon.animation.play('icon');
      titleIcon.scale.set(1, 1);
      titleIcon.updateHitbox();
    }
    else
    {
      titleIcon.loadGraphic(curMod.icon.graphic);
      titleIcon.antialiasing = curMod.icon.antialiasing;
      var fit:Float = Math.min(150 / titleIcon.width, 150 / titleIcon.height);
      titleIcon.scale.set(fit, fit);
      titleIcon.updateHitbox();
    }
    titleIcon.x = bgTitle.x + 15 + (150 - titleIcon.width) / 2;
    titleIcon.y = bgTitle.y + 15 + (150 - titleIcon.height) / 2;

    if (modName.scaleX != 0.8) modName.setScale(0.8);
    modName.text = curMod.name;
    var newScale:Float = Math.min(620 / (modName.width / 0.8), 0.8);
    modName.setScale(newScale, Math.min(newScale * 1.35, 0.8));
    modName.y = modNameInitialY - (modName.height / 2);

    modDesc.text = curMod.desc;

    for (button in buttons)
      if (button.focusChangeCallback != null) button.focusChangeCallback(button.onFocus);
  }

  function updateItemPositions():Void
  {
    var maxVisible = Math.max(4, centerMod + 2);
    var minVisible = Math.max(0, centerMod - 2);
    for (i => mod in modsGroup.members)
    {
      if (mod == null) continue;

      mod.visible = (i >= minVisible && i <= maxVisible);
      mod.x = bgList.x + 5;
      mod.y = bgList.y + (86 * (i - centerMod + 2)) + 5;

      mod.alpha = 0.6;
      if (i == curSelectedMod) mod.alpha = 1;
      mod.selectBg.visible = (i == curSelectedMod && hoveringOnMods);
    }
  }

  function moveModToPosition(position:Int, ?mod:String):Void
  {
    if (entries.length < 2) return;
    if (mod == null) mod = entries[curSelectedMod].dirName;
    if (position >= entries.length) position = 0;
    else if (position < 0) position = entries.length - 1;

    var id:Int = -1;
    for (i => entry in entries)
    {
      if (entry.dirName == mod)
      {
        id = i;
        break;
      }
    }
    if (id < 0 || position == id) return;

    var curMod:Null<ModItem> = modsGroup.members[id];
    var targetMod:Null<ModItem> = modsGroup.members[position];
    if (curMod == null || targetMod == null) return;

    modsGroup.remove(curMod, true);
    var entry:ModsMenuEntry = entries[id];
    entries.splice(id, 1);
    modsGroup.insert(position, curMod);
    entries.insert(position, entry);

    curSelectedMod = position;
    persistOrder();
    pendingApply = true;
    updateModDisplayData();
    updateItemPositions();

    if (!hoveringOnMods)
    {
      var selected:Null<ModItem> = modsGroup.members[curSelectedMod];
      if (selected != null) selected.selectBg.visible = false;
    }
    FunkinSound.playOnce(Paths.sound('scrollMenu'));
  }

  function checkToggleButtons():Void
  {
    var anyDisabled:Bool = false;
    var anyEnabled:Bool = false;
    for (entry in entries)
    {
      if (entry.enabled) anyEnabled = true;
      else anyDisabled = true;
    }
    buttonEnableAll.visible = buttonEnableAll.enabled = anyDisabled;
    buttonDisableAll.visible = buttonDisableAll.enabled = anyEnabled && !anyDisabled;
  }

  /**
   * Flip the selected mod's enabled state and apply it immediately.
   */
  function toggleCurrent():Void
  {
    if (entries.length == 0) return;
    var entry:ModsMenuEntry = entries[curSelectedMod];
    if (entry == null) return;

    setEntryEnabled(entry, curSelectedMod, !entry.enabled);
    statusText.text = '"${entry.title}" ${entry.enabled ? "enabled" : "disabled"} - saved, applies on exit.';
    statusText.color = entry.enabled ? FlxColor.LIME : FlxColor.YELLOW;
    FunkinSound.playOnce(Paths.sound('scrollMenu'));
  }

  function setAllEnabled(enabled:Bool):Void
  {
    for (i in 0...entries.length)
    {
      var entry:ModsMenuEntry = entries[i];
      if (entry.enabled != enabled) setEntryEnabled(entry, i, enabled);
    }
    statusText.text = enabled ? 'All mods enabled - saved, applies on exit.' : 'All mods disabled - saved, applies on exit.';
    statusText.color = enabled ? FlxColor.LIME : FlxColor.YELLOW;
    FunkinSound.playOnce(Paths.sound('scrollMenu'));
  }

  /**
   * Persist + queue a live-apply for a single mod's new enabled state.
   * The heavy registry rebuild runs once on menu exit (`pendingApply`).
   */
  function setEntryEnabled(entry:ModsMenuEntry, index:Int, enabled:Bool):Void
  {
    entry.enabled = enabled;

    var item:Null<ModItem> = modsGroup.members[index];
    if (item != null)
    {
      item.enabled = enabled;
      item.icon.color = enabled ? FlxColor.WHITE : 0xFFFF6666;
      item.text.color = enabled ? FlxColor.WHITE : FlxColor.GRAY;
    }

    persistOrder();
    pendingApply = true;
    checkToggleButtons();
    updateModDisplayData();
  }

  /**
   * Write the current list (order + enabled state) to both mod systems:
   * V-Slice mods to `Save.enabledModDirs`, Psych mods to `mods/modsList.txt`.
   * Saved entries for folders we can't see (transient scan misses) are kept.
   */
  function persistOrder():Void
  {
    #if sys
    var psychList:Array<{name:String, enabled:Bool}> = [];
    var vsliceDirs:Array<String> = [];
    var knownVSlice:Array<String> = [];

    for (entry in entries)
    {
      if (entry.isPsych)
      {
        psychList.push({name: entry.dirName, enabled: entry.enabled});
      }
      else
      {
        knownVSlice.push(entry.dirName);
        if (entry.enabled) vsliceDirs.push(entry.dirName);
      }
    }

    for (saved in Save.instance.enabledModDirs.value)
    {
      if (!knownVSlice.contains(saved)) vsliceDirs.push(saved);
    }

    PsychModHandler.writeModsList(psychList);
    Save.instance.enabledModDirs.value = vsliceDirs;
    Save.instance.flush();
    #end
  }

  /**
   * Hot-apply the current enabled/order configuration without a restart:
   * re-inits Polymod, re-scans Psych folders and rebuilds every registry.
   * Graphics refresh naturally on the next state switch.
   */
  function applyLiveChanges():Void
  {
    PolymodHandler.forceReloadAssets();
  }

  function reloadMenu():Void
  {
    persistOrder();
    applyLiveChanges();
    restartToFresh();
  }

  /**
   * Recreate this menu from disk (new/removed folders, after import, ...),
   * keeping the selected mod and skipping the transition like Psych's RELOAD.
   */
  function restartToFresh():Void
  {
    FlxTransitionableState.skipNextTransIn = true;
    FlxTransitionableState.skipNextTransOut = true;
    var keep:String = entries.length > 0 ? entries[Std.int(Math.min(curSelectedMod, entries.length - 1))].dirName : null;
    FlxG.switchState(() -> new ModsMenuState(keep));
  }

  function exitMenu():Void
  {
    persistOrder();
    if (pendingApply)
    {
      pendingApply = false;
      applyLiveChanges();
    }
    FunkinSound.playOnce(Paths.sound('cancelMenu'));
    FlxG.switchState(() -> new MainMenuState());
  }

  /**
   * Unified list of every installed mod: V-Slice mods (enabled ones first,
   * in save order) plus Psych mods (modsList.txt order first), with their
   * enabled state from the save / modsList.txt.
   */
  function buildModEntries():Array<ModsMenuEntry>
  {
    var result:Array<ModsMenuEntry> = [];

    #if sys
    var vsliceEnabled:Array<String> = Save.instance.enabledModDirs.value;
    var vsliceMods:Array<ModMetadata> = PolymodHandler.getAllMods();

    var seenDirs:Array<String> = [];
    for (dir in vsliceEnabled)
    {
      var match:Null<ModMetadata> = null;
      for (meta in vsliceMods)
      {
        if (meta.dirName == dir)
        {
          match = meta;
          break;
        }
      }
      if (match == null) continue;
      seenDirs.push(dir);
      result.push({
        title: (match.title != null && match.title.length > 0) ? match.title : match.dirName,
        description: match.description ?? '',
        dirName: match.dirName,
        isPsych: false,
        enabled: true
      });
    }
    for (meta in vsliceMods)
    {
      if (seenDirs.contains(meta.dirName)) continue;
      result.push({
        title: (meta.title != null && meta.title.length > 0) ? meta.title : meta.dirName,
        description: meta.description ?? '',
        dirName: meta.dirName,
        isPsych: false,
        enabled: false
      });
    }

    var psychInstalled = PsychModHandler.listInstalledMods();
    var psychList = PsychModHandler.readModsList();
    var installedIds:Map<String, Bool> = [];
    for (mod in psychInstalled) installedIds.set(mod.id, true);

    var listedIds:Map<String, Bool> = [];
    for (listEntry in psychList)
    {
      listedIds.set(listEntry.name, true);
      if (!installedIds.exists(listEntry.name)) continue;
      var match:Null<{id:String, title:String, description:String}> = null;
      for (mod in psychInstalled)
      {
        if (mod.id == listEntry.name)
        {
          match = mod;
          break;
        }
      }
      if (match == null) continue;
      result.push({
        title: (match.title != null && match.title.length > 0) ? match.title : match.id,
        description: match.description ?? '',
        dirName: listEntry.name,
        isPsych: true,
        enabled: listEntry.enabled
      });
    }
    for (mod in psychInstalled)
    {
      if (listedIds.exists(mod.id)) continue;
      result.push({
        title: (mod.title != null && mod.title.length > 0) ? mod.title : mod.id,
        description: mod.description ?? '',
        dirName: mod.id,
        isPsych: true,
        enabled: true
      });
    }
    #end

    return result;
  }

  static function defaultHint():String
  {
    return 'SPACE: toggle (applies now)   L: import .zip   I/K: move   R: reload';
  }

  function applyPendingStatus():Void
  {
    if (pendingStatus != null)
    {
      statusText.text = pendingStatus;
      statusText.color = pendingStatusColor;
      pendingStatus = null;
      pendingStatusColor = FlxColor.WHITE;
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
      pendingStatus = 'Imported: ${result.modNames.join(', ')} - activated.';
      pendingStatusColor = FlxColor.LIME;
      applyLiveChanges();
    }
    else
    {
      FunkinSound.playOnce(Paths.sound('cancelMenu'));
      pendingStatus = 'Import failed: ${result.error}';
      pendingStatusColor = FlxColor.RED;
    }

    restartToFresh();
  }
}

/**
 * One mod card in the list: icon (`pack.png`/`pack-pixel.png`/`icon.png`
 * sprite sheet or a plain image), name and enabled tint. Metadata comes from
 * `pack.json` (Psych) or the engine's mod metadata (V-Slice).
 */
class ModItem extends FlxSpriteGroup
{
  public var selectBg:FlxSprite;
  public var icon:FlxSprite;
  public var text:FlxText;
  public var totalFrames:Int = 0;
  public var iconFps:Int = 10;

  public var name:String = 'Unknown Mod';
  public var desc:String = 'No description provided.';
  public var bgColor:FlxColor = 0xFF665AFF;
  public var folder:String = 'unknownMod';
  public var enabled:Bool = true;

  public function new(entry:ModsMenuEntry)
  {
    super();

    folder = entry.dirName;
    enabled = entry.enabled;
    name = entry.title;
    desc = (entry.description != null && entry.description.length > 0) ? entry.description : 'No description provided.';

    var pack:Null<Dynamic> = readJson('${PolymodHandler.getModFolder()}/$folder/pack.json');
    if (pack != null)
    {
      if (pack.name != null) name = Std.string(pack.name);
      if (pack.description != null) desc = Std.string(pack.description);
      if (pack.iconFramerate != null) iconFps = Std.int(pack.iconFramerate);
      if (pack.color != null)
      {
        bgColor = FlxColor.fromRGB(pack.color[0] != null ? pack.color[0] : 170, pack.color[1] != null ? pack.color[1] : 0,
          pack.color[2] != null ? pack.color[2] : 255);
      }
    }

    selectBg = new FlxSprite().makeGraphic(1, 1, FlxColor.WHITE);
    selectBg.alpha = 0.8;
    selectBg.visible = false;
    add(selectBg);

    icon = new FlxSprite(5, 5);
    icon.antialiasing = true;
    add(icon);

    text = new FlxText(95, 38, 230, name, 16);
    text.setFormat(Paths.font('vcr.ttf'), 16, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
    text.borderSize = 2;
    text.y -= Std.int(text.height / 2);
    add(text);

    loadIcon();

    if (!enabled)
    {
      icon.color = 0xFFFF6666;
      text.color = FlxColor.GRAY;
    }

    selectBg.scale.set(width + 5, height + 5);
    selectBg.updateHitbox();
  }

  function loadIcon():Void
  {
    #if sys
    var root:String = PolymodHandler.getModFolder();
    for (candidate in ['$folder/pack.png', '$folder/pack-pixel.png', '$folder/icon.png'])
    {
      var path:String = '$root/$candidate';
      if (!sys.FileSystem.exists(path)) continue;

      var bmp:Null<BitmapData> = null;
      try
      {
        bmp = BitmapData.fromFile(path);
      }
      catch (e:Dynamic)
      {
        bmp = null;
      }
      if (bmp == null) continue;

      var isGrid:Bool = bmp.width >= 150 && bmp.height >= 150 && bmp.width % 150 == 0 && bmp.height % 150 == 0;
      if (isGrid)
      {
        icon.loadGraphic(bmp, true, 150, 150);
        totalFrames = Std.int(bmp.width / 150) * Std.int(bmp.height / 150);
        icon.animation.add('icon', [for (i in 0...totalFrames) i], iconFps, true);
        icon.animation.play('icon');
        icon.scale.set(0.5, 0.5);
        icon.updateHitbox();
      }
      else
      {
        icon.loadGraphic(bmp);
        var fit:Float = Math.min(75 / icon.width, 75 / icon.height);
        icon.scale.set(fit, fit);
        icon.updateHitbox();
      }
      if (candidate.indexOf('pixel') != -1) icon.antialiasing = false;
      icon.x = 5;
      icon.y = 5;
      return;
    }
    #end

    icon.makeGraphic(75, 75, 0xFF333333);
    icon.updateHitbox();
    icon.x = 5;
    icon.y = 5;
  }

  static function readJson(path:String):Null<Dynamic>
  {
    #if sys
    try
    {
      if (!sys.FileSystem.exists(path)) return null;
      return haxe.Json.parse(sys.io.File.getContent(path));
    }
    catch (e:Dynamic)
    {
      return null;
    }
    #else
    return null;
    #end
  }
}

/**
 * A rounded-rect button with an Alphabet label that swaps styling on focus
 * (ported from Psych's `objects/MenuButton.hx`, text variant).
 */
class MenuButton extends FlxSpriteGroup
{
  public var bg:FlxSprite;
  public var textOn:Alphabet;
  public var textOff:Alphabet;
  public var onClick:Void->Void = null;
  public var focusChangeCallback:Bool->Void = null;
  public var enabled(default, set):Bool = true;
  public var onFocus(default, set):Bool = false;
  public var ignoreCheck:Bool = false;
  var _needACheck:Bool = false;

  public function new(x:Float, y:Float, width:Int, height:Int, ?text:String = null, ?onClick:Void->Void = null)
  {
    super(x, y);

    bg = FlxSpriteUtil.drawRoundRect(new FlxSprite().makeGraphic(width, height, FlxColor.TRANSPARENT), 0, 0, width, height, 15,
      15, FlxColor.WHITE);
    bg.color = FlxColor.BLACK;
    add(bg);

    if (text != null)
    {
      textOn = new Alphabet(0, 0, '', false);
      textOn.setScale(0.6);
      textOn.text = text;
      textOn.alpha = 0.6;
      textOn.visible = false;
      centerOnBg(textOn);
      textOn.y -= 30;
      add(textOn);

      textOff = new Alphabet(0, 0, '', true);
      textOff.setScale(0.52);
      textOff.text = text;
      textOff.alpha = 0.6;
      centerOnBg(textOff);
      add(textOff);
    }

    this.onClick = onClick;
    setButtonVisibility(false);
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (!enabled)
    {
      onFocus = false;
      return;
    }

    if (!ignoreCheck && FlxG.mouse.justMoved && FlxG.mouse.visible) onFocus = FlxG.mouse.overlaps(this);

    if (onFocus && onClick != null && FlxG.mouse.justPressed) onClick();

    if (_needACheck)
    {
      _needACheck = false;
      setButtonVisibility(FlxG.mouse.overlaps(this));
    }
  }

  function set_onFocus(newValue:Bool):Bool
  {
    var lastFocus:Bool = onFocus;
    onFocus = newValue;
    if (onFocus != lastFocus && enabled) setButtonVisibility(onFocus);
    return newValue;
  }

  function set_enabled(newValue:Bool):Bool
  {
    enabled = newValue;
    setButtonVisibility(false);
    alpha = enabled ? 1 : 0.4;

    _needACheck = enabled;
    return newValue;
  }

  public function setButtonVisibility(focusVal:Bool):Void
  {
    alpha = 1;
    bg.color = focusVal ? FlxColor.WHITE : FlxColor.BLACK;
    bg.alpha = focusVal ? 0.8 : 0.6;

    var focusAlpha:Float = focusVal ? 1 : 0.6;
    if (textOn != null && textOff != null)
    {
      textOn.alpha = textOff.alpha = focusAlpha;
      textOn.visible = focusVal;
      textOff.visible = !focusVal;
    }

    if (!enabled) alpha = 0.4;
    if (focusChangeCallback != null) focusChangeCallback(focusVal);
  }

  public function centerOnBg(spr:FlxSprite):Void
  {
    spr.x = bg.width / 2 - spr.width / 2;
    spr.y = bg.height / 2 - spr.height / 2;
  }
}
