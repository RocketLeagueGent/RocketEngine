package funkin.modding.psychlua;

#if cpp
import llua.Lua;
import llua.Lua.Lua_helper;
import llua.State;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.text.FlxText.FlxTextAlign;
import flixel.text.FlxText.FlxTextBorderStyle;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxAxes;
import funkin.Conductor;
import funkin.GameplayModifiers;
import funkin.Highscore;
import funkin.Paths;
import funkin.Preferences;
import funkin.audio.FunkinSound;
import funkin.graphics.FunkinSprite;
import funkin.play.PlayState;
import funkin.play.notes.NoteColorManager;
import funkin.play.notes.Strumline;
import funkin.play.notes.StrumlineNote;

using StringTools;

/**
 * Registers every Psych Engine 1.0.4 Lua API callback onto a `LuaScript`'s state.
 *
 * Signatures mirror Psych's `psychlua/` sources (FunkinLua, ReflectionFunctions, TextFunctions,
 * ExtraFunctions subset). Differences from Psych are deliberate engine adaptations:
 * - `MusicBeatState.getVariables()` doesn't exist here; object registry lives in
 *   `PsychLuaHandler.luaObjects` (static, cleared when PlayState scripts stop).
 * - No `addTextToDebug`; `debugPrint` routes to trace + FlxG.log.
 * - Health is 0-2 in BOTH engines (Psych `health` default 1, ours `Constants.HEALTH_STARTING`=1),
 *   so `health` passes through with no conversion. `score`/`misses`/`combo` map to
 *   `Highscore.tallies` (`missed` field is spelled differently than Psych's `misses`).
 * - No `camOther`; camera specials are `camGame`/`camHUD` only.
 *
 * API closures registered here are per-script (registerAll captures `script` where needed) and
 * routed by `CallbackHandler.call` via the shared `Lua_helper.callbacks` map + per-script
 * `localCallbacks`, exactly like Psych's FunkinLua.
 */
class PsychLuaCallbacks
{
  /**
   * Register the full Psych API surface onto one script's Lua state.
   * Called from `LuaScript`'s constructor right after base globals are set.
   */
  public static function registerAll(script:LuaScript):Void
  {
    var lua = script.lua;

    registerCore(script, lua);
    registerReflection(script, lua);
    registerSprites(script, lua);
    registerText(script, lua);
    registerTweens(script, lua);
    registerTimers(script, lua);
    registerSounds(script, lua);
    registerGameplaySettings(script, lua);
  }

  // ==========================================================================
  // Core: debug, callbacks, scripting glue
  // ==========================================================================

  static function registerCore(script:LuaScript, lua:State):Void
  {
    Lua_helper.add_callback(lua, 'debugPrint', function(text:Dynamic = '', color:String = 'WHITE'):Void
    {
      var msg:String = '[PsychLua] ${Std.string(text)}';
      trace(msg);
      FlxG.log.add(msg);
    });

    Lua_helper.add_callback(lua, 'print', function(text:Dynamic = ''):Void
    {
      var msg:String = '[PsychLua] ${Std.string(text)}';
      trace(msg);
      FlxG.log.add(msg);
    });

    Lua_helper.add_callback(lua, 'getRunningScripts', function():Array<String>
    {
      return [for (s in LuaScript.allScripts) s.scriptName];
    });

    Lua_helper.add_callback(lua, 'callOnLuas', function(callback:String, args:Dynamic, ignoreStops:Bool = false,
        ignoreNotRunning:Bool = false, ?ignoreNull:Bool = false):Bool
    {
      var argArray:Array<Dynamic> = Std.isOfType(args, Array) ? cast args : [];
      return PsychLuaHandler.callOnLuas(callback, argArray, ignoreStops);
    });

    Lua_helper.add_callback(lua, 'setOnLuas', function(variable:String, value:Dynamic):Void
    {
      variable = variable.replace('.', '');
      for (s in LuaScript.allScripts)
      {
        s.setGlobal(variable, value);
      }
    });

    // Register a Lua function under a name routable via the shared C trampoline.
    // `func` arrives as whatever Convert.fromLua produced for LUA_TFUNCTION; storing it into
    // the calling script's localCallbacks lets CallbackHandler find it for this state.
    Lua_helper.add_callback(lua, 'addCallback', function(name:String, func:Dynamic):Void
    {
      if (name == null || name.length < 1 || func == null) return;
      script.localCallbacks.set(name, func);
    });

    Lua_helper.add_callback(lua, 'removeCallback', function(name:String):Void
    {
      if (name == null || name.length < 1) return;
      script.localCallbacks.remove(name);
    });
  }

  // ==========================================================================
  // Reflection: getProperty/setProperty family (Psych ReflectionFunctions.hx)
  // ==========================================================================

  static function registerReflection(script:LuaScript, lua:State):Void
  {
    // Psych 1.0.4 uses a SINGLE dotted-string argument: getProperty('boyfriend.x').
    Lua_helper.add_callback(lua, 'getProperty', function(variable:String, ?allowMaps:Bool = false):Dynamic
    {
      if (variable == null) return null;
      var split:Array<String> = variable.split('.');
      if (split.length > 1)
      {
        var parent:Dynamic = resolvePath(script, split.slice(0, -1));
        if (parent == null) return null;
        return Reflect.getProperty(parent, split[split.length - 1]);
      }
      return getSpecialOrInstance(script, variable);
    });

    Lua_helper.add_callback(lua, 'setProperty', function(variable:String, value:Dynamic, ?allowMaps:Bool = false,
        ?allowInstances:Bool = false):Dynamic
    {
      if (variable == null) return value;
      var split:Array<String> = variable.split('.');
      if (split.length > 1)
      {
        var parent:Dynamic = resolvePath(script, split.slice(0, -1));
        if (parent != null) Reflect.setProperty(parent, split[split.length - 1], value);
        return value;
      }
      setSpecialOrInstance(script, variable, value);
      return value;
    });

    Lua_helper.add_callback(lua, 'getPropertyFromClass', function(classVar:String, variable:String,
        ?allowMaps:Bool = false):Dynamic
    {
      if (classVar == 'ClientPrefs') return getClientPref(variable);
      var cl:Dynamic = Type.resolveClass(classVar);
      if (cl == null)
      {
        trace('[PsychLua] getPropertyFromClass: Class $classVar not found');
        return null;
      }
      var split:Array<String> = variable.split('.');
      var target:Dynamic = cl;
      for (i in 0...split.length)
      {
        if (target == null) return null;
        target = Reflect.getProperty(target, split[i]);
      }
      return target;
    });

    Lua_helper.add_callback(lua, 'setPropertyFromClass', function(classVar:String, variable:String, value:Dynamic,
        ?allowMaps:Bool = false, ?allowInstances:Bool = false):Dynamic
    {
      if (classVar == 'ClientPrefs')
      {
        setClientPref(variable, value);
        return value;
      }
      var cl:Dynamic = Type.resolveClass(classVar);
      if (cl == null)
      {
        trace('[PsychLua] setPropertyFromClass: Class $classVar not found');
        return null;
      }
      var split:Array<String> = variable.split('.');
      var target:Dynamic = cl;
      for (i in 0...split.length - 1)
      {
        if (target == null) return null;
        target = Reflect.getProperty(target, split[i]);
      }
      if (target != null) Reflect.setProperty(target, split[split.length - 1], value);
      return value;
    });

    // Group accessors: 'playerStrumline.notes', 'opponentStrumline.notes', luaObjects arrays.
    Lua_helper.add_callback(lua, 'getPropertyFromGroup', function(group:String, index:Int, variable:Dynamic,
        ?allowMaps:Bool = false):Dynamic
    {
      var groupObj:Dynamic = resolvePath(script, group.split('.'));
      if (groupObj == null)
      {
        trace('[PsychLua] getPropertyFromGroup: Group $group doesn\'t exist!');
        return null;
      }
      var item:Dynamic = null;
      if (Std.isOfType(groupObj, Array))
      {
        item = cast(groupObj, Array<Dynamic>)[index];
      }
      else
      {
        item = Reflect.getProperty(groupObj, 'members');
        if (item != null) item = item[index];
      }
      if (item == null) return null;
      if (Std.isOfType(variable, Int)) return Reflect.getProperty(item, Std.string(variable));
      return Reflect.getProperty(item, Std.string(variable));
    });

    Lua_helper.add_callback(lua, 'setPropertyFromGroup', function(group:String, index:Int, variable:Dynamic,
        value:Dynamic, ?allowMaps:Bool = false, ?allowInstances:Bool = false):Dynamic
    {
      var groupObj:Dynamic = resolvePath(script, group.split('.'));
      if (groupObj == null)
      {
        trace('[PsychLua] setPropertyFromGroup: Group $group doesn\'t exist!');
        return value;
      }
      var item:Dynamic = null;
      if (Std.isOfType(groupObj, Array))
      {
        item = cast(groupObj, Array<Dynamic>)[index];
      }
      else
      {
        var members:Dynamic = Reflect.getProperty(groupObj, 'members');
        if (members != null) item = members[index];
      }
      if (item != null)
      {
        // Psych mods reposition strums directly (e.g. `playerStrums[i].x = ...`);
        // route x sets through the strumline so falling notes follow the column.
        if (Std.isOfType(item, StrumlineNote) && Std.string(variable) == 'x')
        {
          var playState:PlayState = PlayState.instance;
          var strumline:Strumline = null;
          if (playState != null)
          {
            if (playState.playerStrumline != null && groupObj == playState.playerStrumline.strumlineNotes) strumline = playState.playerStrumline;
            else if (playState.opponentStrumline != null && groupObj == playState.opponentStrumline.strumlineNotes) strumline = playState.opponentStrumline;
          }
          if (strumline != null)
          {
            strumline.setColumnX(cast(item, StrumlineNote).direction, value);
            return value;
          }
        }
        Reflect.setProperty(item, Std.string(variable), value);
      }
      return value;
    });

    Lua_helper.add_callback(lua, 'callMethod', function(funcToRun:String, ?args:Array<Dynamic>):Dynamic
    {
      var split:Array<String> = funcToRun.split('.');
      var parent:Dynamic = PlayState.instance;
      // Allow calling methods on registered lua objects: callMethod('mySprite.updateHitbox').
      if (split.length > 1 && PsychLuaHandler.luaObjects.exists(split[0]))
      {
        parent = PsychLuaHandler.luaObjects.get(split[0]);
        split.shift();
      }
      var func:Dynamic = parent;
      for (seg in split)
      {
        if (func == null) return null;
        func = Reflect.getProperty(func, seg);
      }
      if (func == null) return null;
      return Reflect.callMethod(parent, func, args != null ? args : []);
    });

    Lua_helper.add_callback(lua, 'callMethodFromClass', function(className:String, funcToRun:String,
        ?args:Array<Dynamic>):Dynamic
    {
      var cl:Dynamic = Type.resolveClass(className);
      if (cl == null) return null;
      var func:Dynamic = cl;
      for (seg in funcToRun.split('.'))
      {
        if (func == null) return null;
        func = Reflect.getProperty(func, seg);
      }
      if (func == null) return null;
      return Reflect.callMethod(cl, func, args != null ? args : []);
    });
  }

  // ==========================================================================
  // Sprites: makeLuaSprite family (Psych FunkinLua.hx sprite section)
  // ==========================================================================

  static function registerSprites(script:LuaScript, lua:State):Void
  {
    Lua_helper.add_callback(lua, 'makeLuaSprite', function(tag:String, ?path:String = '', ?x:Float = 0,
        ?y:Float = 0):Void
    {
      if (tag == null || tag.length < 1) return;
      tag = tag.replace('.', '');
      PsychLuaHandler.destroyRegisteredObject(tag);

      var spr:FunkinSprite = new FunkinSprite(x, y);
      if (path != null && path.length > 0) spr.loadTexture(path);
      PsychLuaHandler.luaObjects.set(tag, spr);
    });

    Lua_helper.add_callback(lua, 'makeAnimatedLuaSprite', function(tag:String, ?path:String = '', ?x:Float = 0,
        ?y:Float = 0):Void
    {
      if (tag == null || tag.length < 1) return;
      tag = tag.replace('.', '');
      PsychLuaHandler.destroyRegisteredObject(tag);

      var spr:FunkinSprite = new FunkinSprite(x, y);
      if (path != null && path.length > 0) spr.loadSparrow(path);
      PsychLuaHandler.luaObjects.set(tag, spr);
    });

    Lua_helper.add_callback(lua, 'addLuaSprite', function(tag:String, ?front:Bool = false):Void
    {
      var obj:Dynamic = PsychLuaHandler.luaObjects.get(tag != null ? tag.replace('.', '') : '');
      if (obj == null) return;
      var state:PlayState = PlayState.instance;
      if (state == null) return;

      if (front)
      {
        state.add(cast obj);
      }
      else
      {
        // Psych parity (getLowestCharacterGroup): insert below whichever character group renders first.
        var stage = state.currentStage;
        if (stage != null)
        {
          var idx:Int = stage.members.length;
          for (anchor in [stage.getGirlfriend(), stage.getBoyfriend(), stage.getDad()])
          {
            if (anchor == null) continue;
            var pos:Int = stage.members.indexOf(anchor);
            if (pos >= 0 && pos < idx) idx = pos;
          }
          stage.insert(idx, cast obj);
        }
        else
        {
          state.add(cast obj);
        }
      }
    });

    Lua_helper.add_callback(lua, 'addLuaText', function(tag:String):Void
    {
      var obj:Dynamic = PsychLuaHandler.luaObjects.get(tag != null ? tag.replace('.', '') : '');
      if (obj == null) return;
      var state:PlayState = PlayState.instance;
      if (state != null) state.add(cast obj);
    });

    Lua_helper.add_callback(lua, 'destroyLuaSprite', function(tag:String, ?destroy:Bool = true):Void
    {
      PsychLuaHandler.destroyRegisteredObject(tag != null ? tag.replace('.', '') : '', destroy);
    });

    // Psych alias.
    Lua_helper.add_callback(lua, 'removeLuaSprite', function(tag:String, ?destroy:Bool = true):Void
    {
      PsychLuaHandler.destroyRegisteredObject(tag != null ? tag.replace('.', '') : '', destroy);
    });

    Lua_helper.add_callback(lua, 'makeGraphic', function(tag:String, width:Int, height:Int,
        color:String = 'FFFFFF'):Void
    {
      var obj:Dynamic = PsychLuaHandler.luaObjects.get(tag != null ? tag.replace('.', '') : '');
      if (obj != null) cast(obj, FunkinSprite).makeGraphic(width, height, parseColor(color));
    });

    Lua_helper.add_callback(lua, 'loadGraphic', function(tag:String, path:String, ?gridX:Int = 0,
        ?gridY:Int = 0):Void
    {
      var obj:Dynamic = PsychLuaHandler.luaObjects.get(tag != null ? tag.replace('.', '') : '');
      if (obj == null) return;
      var spr:FlxSprite = cast obj;
      var graphicPath:String = Paths.image(path);
      if (gridX != null && gridY != null && gridX > 0 && gridY > 0)
        spr.loadGraphic(graphicPath, true, gridX, gridY);
      else
        spr.loadGraphic(graphicPath);
    });

    Lua_helper.add_callback(lua, 'loadFrames', function(tag:String, image:String, ?sprite:String = '',
        ?sparrow:Bool = true):Void
    {
      var obj:Dynamic = PsychLuaHandler.luaObjects.get(tag != null ? tag.replace('.', '') : '');
      if (obj == null) return;
      var spr:FunkinSprite = cast obj;
      if (sparrow != false)
        spr.loadSparrow(image);
      else
        spr.loadPacker(image);
    });

    Lua_helper.add_callback(lua, 'scaleObject', function(tag:String, x:Float, y:Float):Void
    {
      var obj:Dynamic = PsychLuaHandler.luaObjects.get(tag != null ? tag.replace('.', '') : '');
      if (obj == null) return;
      var spr:FlxSprite = cast obj;
      spr.scale.set(x, y);
      spr.updateHitbox();
    });

    Lua_helper.add_callback(lua, 'updateHitbox', function(tag:String):Void
    {
      var obj:Dynamic = PsychLuaHandler.luaObjects.get(tag != null ? tag.replace('.', '') : '');
      if (obj != null) cast(obj, FlxSprite).updateHitbox();
    });

    Lua_helper.add_callback(lua, 'setScrollFactor', function(tag:String, x:Float, y:Float):Void
    {
      var obj:Dynamic = PsychLuaHandler.luaObjects.get(tag != null ? tag.replace('.', '') : '');
      if (obj != null) cast(obj, FlxSprite).scrollFactor.set(x, y);
    });

    Lua_helper.add_callback(lua, 'screenCenter', function(tag:String, ?axes:String = 'xy'):Void
    {
      var obj:Dynamic = PsychLuaHandler.luaObjects.get(tag != null ? tag.replace('.', '') : '');
      if (obj == null) return;
      var wantX:Bool = axes == null || axes.contains('x');
      var wantY:Bool = axes == null || axes.contains('y');
      var flxAxes:FlxAxes = cast((wantX ? 1 : 0) | (wantY ? 2 : 0));
      cast(obj, FlxSprite).screenCenter(flxAxes);
    });

    // zIndex is injected onto every FlxBasic by funkin.util.macro.FlxMacro.
    Lua_helper.add_callback(lua, 'getObjectOrder', function(tag:String):Int
    {
      var obj:Dynamic = PsychLuaHandler.luaObjects.get(tag != null ? tag.replace('.', '') : '');
      return obj != null ? Reflect.getProperty(obj, 'zIndex') : -1;
    });

    Lua_helper.add_callback(lua, 'setObjectOrder', function(tag:String, order:Int):Void
    {
      var obj:Dynamic = PsychLuaHandler.luaObjects.get(tag != null ? tag.replace('.', '') : '');
      if (obj != null) Reflect.setProperty(obj, 'zIndex', order);
    });

    Lua_helper.add_callback(lua, 'addAnimationByPrefix', function(tag:String, name:String, prefix:String,
        ?fps:Int = 24, ?looped:Bool = true, ?offsetX:Float = 0, ?offsetY:Float = 0):Void
    {
      var obj:Dynamic = PsychLuaHandler.luaObjects.get(tag != null ? tag.replace('.', '') : '');
      if (obj == null) return;
      var spr:FunkinSprite = cast obj;
      spr.animation.addByPrefix(name, prefix, fps, looped, false, false);
      spr.offset.set(offsetX, offsetY);
    });

    Lua_helper.add_callback(lua, 'addAnimationByIndices', function(tag:String, name:String, prefix:String,
        indices:String, ?fps:Int = 24, ?looped:Bool = true):Void
    {
      var obj:Dynamic = PsychLuaHandler.luaObjects.get(tag != null ? tag.replace('.', '') : '');
      if (obj == null) return;
      var idxArray:Array<Int> = [];
      if (indices != null)
      {
        for (piece in indices.split(','))
        {
          var trimmed:String = piece.trim();
          if (trimmed.length > 0) idxArray.push(Std.parseInt(trimmed));
        }
      }
      cast(obj, FunkinSprite).animation.addByIndices(name, prefix, idxArray, '', fps, looped);
    });

    Lua_helper.add_callback(lua, 'objectPlayAnimation', function(tag:String, name:String, ?forced:Bool = false,
        ?reversed:Bool = false, ?startFrame:Int = 0):Void
    {
      var obj:Dynamic = resolveCallableObject(script, tag);
      if (obj == null) return;
      if (Std.isOfType(obj, FunkinSprite))
      {
        cast(obj, FunkinSprite).animation.play(name, forced, reversed, startFrame);
      }
    });

    // Psych alias used by many mods.
    Lua_helper.add_callback(lua, 'playAnim', function(tag:String, name:String, ?forced:Bool = false,
        ?reversed:Bool = false, ?startFrame:Int = 0):Void
    {
      var obj:Dynamic = resolveCallableObject(script, tag);
      if (obj == null) return;
      if (Std.isOfType(obj, FunkinSprite))
      {
        cast(obj, FunkinSprite).animation.play(name, forced, reversed, startFrame);
      }
    });

    Lua_helper.add_callback(lua, 'objectExists', function(tag:String):Bool
    {
      return PsychLuaHandler.luaObjects.exists(tag != null ? tag.replace('.', '') : '');
    });
  }

  // ==========================================================================
  // Text: TextFunctions.hx parity
  // ==========================================================================

  static function registerText(script:LuaScript, lua:State):Void
  {
    Lua_helper.add_callback(lua, 'makeLuaText', function(tag:String, ?text:String = '', ?width:Int = 0, ?x:Float = 0,
        ?y:Float = 0):Void
    {
      if (tag == null || tag.length < 1) return;
      tag = tag.replace('.', '');
      PsychLuaHandler.destroyRegisteredObject(tag);

      var leText:FlxText = new FlxText(x, y, width, text, 16);
      leText.setFormat(Paths.font('vcr.ttf'), 16, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
      var state:PlayState = PlayState.instance;
      if (state != null) leText.cameras = [state.camHUD];
      leText.scrollFactor.set();
      leText.borderSize = 2;
      PsychLuaHandler.luaObjects.set(tag, leText);
    });

    Lua_helper.add_callback(lua, 'removeLuaText', function(tag:String, ?destroy:Bool = true):Void
    {
      PsychLuaHandler.destroyRegisteredObject(tag != null ? tag.replace('.', '') : '', destroy);
    });

    Lua_helper.add_callback(lua, 'setTextString', function(tag:String, text:String):Bool
    {
      var obj:FlxText = resolveText(script, tag);
      if (obj == null) return false;
      obj.text = text;
      return true;
    });

    Lua_helper.add_callback(lua, 'setTextSize', function(tag:String, size:Int):Bool
    {
      var obj:FlxText = resolveText(script, tag);
      if (obj == null) return false;
      obj.size = size;
      return true;
    });

    Lua_helper.add_callback(lua, 'setTextWidth', function(tag:String, width:Float):Bool
    {
      var obj:FlxText = resolveText(script, tag);
      if (obj == null) return false;
      obj.fieldWidth = width;
      return true;
    });

    Lua_helper.add_callback(lua, 'setTextHeight', function(tag:String, height:Float):Bool
    {
      var obj:FlxText = resolveText(script, tag);
      if (obj == null) return false;
      obj.fieldHeight = height;
      return true;
    });

    Lua_helper.add_callback(lua, 'setTextAutoSize', function(tag:String, value:Bool):Bool
    {
      var obj:FlxText = resolveText(script, tag);
      if (obj == null) return false;
      obj.autoSize = value;
      return true;
    });

    Lua_helper.add_callback(lua, 'setTextBorder', function(tag:String, size:Float, color:String,
        ?style:String = 'outline'):Bool
    {
      var obj:FlxText = resolveText(script, tag);
      if (obj == null) return false;
      if (size <= 0)
      {
        obj.setBorderStyle(NONE);
      }
      else
      {
        var border:FlxTextBorderStyle = OUTLINE;
        switch (style != null ? style.trim().toLowerCase() : 'outline')
        {
          case 'shadow': border = SHADOW;
          case 'outline_fast': border = OUTLINE_FAST;
          default: border = OUTLINE;
        }
        obj.setBorderStyle(border, parseColor(color), size);
      }
      return true;
    });

    Lua_helper.add_callback(lua, 'setTextColor', function(tag:String, color:String):Bool
    {
      var obj:FlxText = resolveText(script, tag);
      if (obj == null) return false;
      obj.color = parseColor(color);
      return true;
    });

    Lua_helper.add_callback(lua, 'setTextFont', function(tag:String, newFont:String):Bool
    {
      var obj:FlxText = resolveText(script, tag);
      if (obj == null) return false;
      obj.font = Paths.font(newFont);
      return true;
    });

    Lua_helper.add_callback(lua, 'setTextItalic', function(tag:String, italic:Bool):Bool
    {
      var obj:FlxText = resolveText(script, tag);
      if (obj == null) return false;
      obj.italic = italic;
      return true;
    });

    Lua_helper.add_callback(lua, 'setTextAlignment', function(tag:String, ?alignment:String = 'left'):Bool
    {
      var obj:FlxText = resolveText(script, tag);
      if (obj == null) return false;
      obj.alignment = LEFT;
      if (alignment != null)
      {
        switch (alignment.trim().toLowerCase())
        {
          case 'right': obj.alignment = RIGHT;
          case 'center': obj.alignment = CENTER;
          case 'justify': obj.alignment = JUSTIFY;
        }
      }
      return true;
    });

    Lua_helper.add_callback(lua, 'getTextString', function(tag:String):String
    {
      var obj:FlxText = resolveText(script, tag);
      return obj != null ? obj.text : null;
    });

    Lua_helper.add_callback(lua, 'getTextSize', function(tag:String):Int
    {
      var obj:FlxText = resolveText(script, tag);
      return obj != null ? obj.size : -1;
    });

    Lua_helper.add_callback(lua, 'getTextFont', function(tag:String):String
    {
      var obj:FlxText = resolveText(script, tag);
      return obj != null ? obj.font : null;
    });

    Lua_helper.add_callback(lua, 'getTextWidth', function(tag:String):Float
    {
      var obj:FlxText = resolveText(script, tag);
      return obj != null ? obj.fieldWidth : 0;
    });
  }

  // ==========================================================================
  // Tweens (Psych FunkinLua.hx doTween* + LuaUtils.getTweenEaseByString)
  // ==========================================================================

  static function registerTweens(script:LuaScript, lua:State):Void
  {
    Lua_helper.add_callback(lua, 'doTweenX', function(tag:String, object:String, value:Float, duration:Float,
        ?ease:String = 'linear'):Void
    {
      startTween(script, tag, object, {x: value}, duration, ease);
    });

    Lua_helper.add_callback(lua, 'doTweenY', function(tag:String, object:String, value:Float, duration:Float,
        ?ease:String = 'linear'):Void
    {
      startTween(script, tag, object, {y: value}, duration, ease);
    });

    Lua_helper.add_callback(lua, 'doTweenAngle', function(tag:String, object:String, value:Float, duration:Float,
        ?ease:String = 'linear'):Void
    {
      startTween(script, tag, object, {angle: value}, duration, ease);
    });

    Lua_helper.add_callback(lua, 'doTweenAlpha', function(tag:String, object:String, value:Float, duration:Float,
        ?ease:String = 'linear'):Void
    {
      startTween(script, tag, object, {alpha: value}, duration, ease);
    });

    Lua_helper.add_callback(lua, 'doTweenZoom', function(tag:String, object:String, value:Float, duration:Float,
        ?ease:String = 'linear'):Void
    {
      startTween(script, tag, object, {zoom: value}, duration, ease);
    });

    Lua_helper.add_callback(lua, 'doTweenColor', function(tag:String, object:String, color:String, duration:Float,
        ?ease:String = 'linear'):Void
    {
      startTween(script, tag, object, {color: parseColor(color)}, duration, ease);
    });

    Lua_helper.add_callback(lua, 'cancelTween', function(tag:String):Void
    {
      PsychLuaHandler.cancelTween(tag != null ? tag.replace('.', '') : '');
    });

    registerNoteTweens(lua);
  }

  /**
   * Psych `noteTweenX/Y/Angle/Alpha`: tween a receptor strum by flat index —
   * opponent strums 0-3, player strums 4-7, wrapped (Psych's `strumLineNotes` order).
   */
  static function registerNoteTweens(lua:State):Void
  {
    Lua_helper.add_callback(lua, 'noteTweenX', function(tag:String, note:Int, value:Float, duration:Float,
        ?ease:String = 'linear'):String
    {
      return noteTween(tag, note, {x: value}, duration, ease);
    });

    Lua_helper.add_callback(lua, 'noteTweenY', function(tag:String, note:Int, value:Float, duration:Float,
        ?ease:String = 'linear'):String
    {
      return noteTween(tag, note, {y: value}, duration, ease);
    });

    Lua_helper.add_callback(lua, 'noteTweenAngle', function(tag:String, note:Int, value:Float, duration:Float,
        ?ease:String = 'linear'):String
    {
      return noteTween(tag, note, {angle: value}, duration, ease);
    });

    Lua_helper.add_callback(lua, 'noteTweenAlpha', function(tag:String, note:Int, value:Float, duration:Float,
        ?ease:String = 'linear'):String
    {
      return noteTween(tag, note, {alpha: value}, duration, ease);
    });
  }

  static function noteTween(tag:String, noteIndex:Int, values:Dynamic, duration:Float, ease:String):String
  {
    var target:Null<StrumlineNote> = resolveStrumNote(noteIndex);
    if (target == null)
    {
      trace('[PsychLua] noteTween: strum $noteIndex doesn\'t exist!');
      return '';
    }
    return startTweenOnTarget(tag, target, values, duration, ease);
  }

  /** Flat strum index -> receptor: opponent 0-3, player 4-7, wrapped mod 8 (Psych 1.0.4). */
  static function resolveStrumNote(index:Int):Null<StrumlineNote>
  {
    var instance:Null<PlayState> = PlayState.instance;
    if (instance == null) return null;
    var wrapped:Int = ((index % 8) + 8) % 8;
    var strumline = wrapped < 4 ? instance.opponentStrumline : instance.playerStrumline;
    if (strumline == null || strumline.strumlineNotes == null || strumline.strumlineNotes.members == null) return null;
    return strumline.strumlineNotes.members[wrapped % 4];
  }

  // ==========================================================================
  // Timers
  // ==========================================================================

  static function registerTimers(script:LuaScript, lua:State):Void
  {
    Lua_helper.add_callback(lua, 'runTimer', function(tag:String, ?time:Float = 1, ?loops:Int = 0):Void
    {
      PsychLuaHandler.runTimer(tag != null ? tag.replace('.', '') : '', time, loops);
    });

    Lua_helper.add_callback(lua, 'cancelTimer', function(tag:String):Void
    {
      PsychLuaHandler.cancelTimer(tag != null ? tag.replace('.', '') : '');
    });
  }

  // ==========================================================================
  // Sounds
  // ==========================================================================

  static function registerSounds(script:LuaScript, lua:State):Void
  {
    Lua_helper.add_callback(lua, 'playSound', function(tag:String, sound:String, ?volume:Float = 1,
        ?loop:Bool = false):Void
    {
      PsychLuaHandler.playTaggedSound(tag, sound, volume, loop);
    });

    Lua_helper.add_callback(lua, 'stopSound', function(tag:String):Void
    {
      PsychLuaHandler.stopTaggedSound(tag);
    });

    // Psych alias.
    Lua_helper.add_callback(lua, 'cancelSound', function(tag:String):Void
    {
      PsychLuaHandler.stopTaggedSound(tag);
    });
  }

  // ==========================================================================
  // Gameplay settings (Psych ClientPrefs.gameplaySettings)
  // ==========================================================================

  static function registerGameplaySettings(script:LuaScript, lua:State):Void
  {
    Lua_helper.add_callback(lua, 'getGameplaySetting', function(name:String, ?defaultValue:Dynamic = false):Dynamic
    {
      final value:Dynamic = readGameplaySetting(name);
      return value != null ? value : defaultValue;
    });

    Lua_helper.add_callback(lua, 'setGameplaySetting', function(name:String, value:Dynamic):Void
    {
      writeGameplaySetting(name, value);
    });
  }

  /**
   * Map a Psych `gameplaySettings` key onto `GameplayModifiers`.
   * Returns `null` for unknown keys so callers can fall back to their default.
   */
  static function readGameplaySetting(name:String):Dynamic
  {
    if (name == null) return null;
    return switch (name)
    {
      case 'scrollspeed': GameplayModifiers.scrollSpeed;
      case 'scrolltype': GameplayModifiers.scrollType;
      case 'songspeed': GameplayModifiers.playbackRate;
      case 'healthgain': GameplayModifiers.healthGain;
      case 'healthloss': GameplayModifiers.healthLoss;
      case 'instakill': GameplayModifiers.instakill;
      case 'practice': GameplayModifiers.practice;
      case 'botplay': GameplayModifiers.botplay;
      case 'opponentplay': false; // Psych defines this but never reads it.
      default: null;
    }
  }

  static function writeGameplaySetting(name:String, value:Dynamic):Void
  {
    if (name == null) return;
    switch (name)
    {
      case 'scrollspeed': GameplayModifiers.scrollSpeed = value;
      case 'scrolltype': GameplayModifiers.scrollType = value;
      case 'songspeed': GameplayModifiers.playbackRate = value;
      case 'healthgain': GameplayModifiers.healthGain = value;
      case 'healthloss': GameplayModifiers.healthLoss = value;
      case 'instakill': GameplayModifiers.instakill = value == true;
      case 'practice': GameplayModifiers.practice = value == true;
      case 'botplay': GameplayModifiers.botplay = value == true;
      default: // Unknown key ignored.
    }
  }

  // ==========================================================================
  // Shared helpers
  // ==========================================================================

  /** Start (or replace) a named tween on a resolved object; completes with onTweenCompleted(tag). */
  static function startTween(script:LuaScript, tag:String, object:String, values:Dynamic, duration:Float,
      ease:String):Void
  {
    var target:Dynamic = resolveCallableObject(script, object);
    if (target == null)
    {
      trace('[PsychLua] doTween: Object $object doesn\'t exist!');
      return;
    }

    startTweenOnTarget(tag, target, values, duration, ease);
  }

  /** Shared tween core: cancel any same-tag tween, start a new one, fire onTweenCompleted(tag). */
  static function startTweenOnTarget(tag:String, target:Dynamic, values:Dynamic, duration:Float, ease:String):String
  {
    tag = tag != null ? tag.replace('.', '') : '';
    PsychLuaHandler.cancelTween(tag);
    var tween:FlxTween = FlxTween.tween(target, values, duration,
      {
        ease: getTweenEaseByString(ease),
        onComplete: function(_twn:FlxTween)
        {
          PsychLuaHandler.tweenMap.remove(tag);
          PsychLuaHandler.callOnLuas('onTweenCompleted', [tag]);
        }
      });
    PsychLuaHandler.tweenMap.set(tag, tween);
    return tag;
  }

  /**
   * Backing store for Psych `ClientPrefs` fields with no engine equivalent, pre-filled with
   * Psych defaults so scripts that read before writing get sane values.
   */
  static final clientPrefsBacking:Map<String, Dynamic> = [
    'hideHud' => false,
    'ghostTapping' => true,
    'noteOffset' => 0,
    'lowQuality' => false,
    'antialiasing' => true,
    'controllerMode' => false,
    'botPlay' => false
  ];

  /**
   * Read a Psych `ClientPrefs` field. Mapped fields read `funkin.Preferences` live;
   * the rest come from the session backing map.
   */
  static function getClientPref(name:String):Dynamic
  {
    if (name == null) return null;
    if (name.startsWith('data.')) name = name.substr(5);
    return switch (name)
    {
      case 'downScroll': Preferences.downscroll;
      case 'middleScroll': Preferences.middlescroll;
      case 'flashingLights': Preferences.flashingLights;
      case 'framerate': Preferences.framerate;
      case 'arrowRGB': NoteColorManager.getRgbPref(false);
      case 'arrowRGBPixel': NoteColorManager.getRgbPref(true);
      default: clientPrefsBacking.exists(name) ? clientPrefsBacking.get(name) : null;
    }
  }

  /**
   * Write a Psych `ClientPrefs` field. Mapped fields write `funkin.Preferences` (persisted
   * to save); the rest go to the session backing map so writes round-trip on read.
   */
  static function setClientPref(name:String, value:Dynamic):Void
  {
    if (name == null) return;
    if (name.startsWith('data.')) name = name.substr(5);
    switch (name)
    {
      case 'downScroll': Preferences.downscroll = value;
      case 'middleScroll': Preferences.middlescroll = value;
      case 'flashingLights': Preferences.flashingLights = value;
      case 'framerate': Preferences.framerate = value;
      case 'arrowRGB': NoteColorManager.setRgbPref(false, value);
      case 'arrowRGBPixel': NoteColorManager.setRgbPref(true, value);
      default: clientPrefsBacking.set(name, value);
    }
  }

  /**
   * Resolve a possibly-dotted object path:
   * luaObjects tag -> special names (game/boyfriend/dad/gf/cameras/etc) -> PlayState fields.
   */
  static function resolvePath(script:LuaScript, split:Array<String>):Dynamic
  {
    if (split == null || split.length == 0) return null;
    var target:Dynamic = resolveRoot(script, split[0]);
    for (i in 1...split.length)
    {
      if (target == null) return null;
      target = Reflect.getProperty(target, split[i]);
    }
    return target;
  }

  static function resolveRoot(script:LuaScript, name:String):Dynamic
  {
    if (name == null) return null;
    var clean:String = name.replace('.', '').trim();
    if (PsychLuaHandler.luaObjects.exists(clean)) return PsychLuaHandler.luaObjects.get(clean);
    return PsychLuaHandler.resolveSpecial(clean);
  }

  /** Resolve an object for tween/animation ops: luaObjects first, then specials, then instance fields. */
  static function resolveCallableObject(script:LuaScript, object:String):Dynamic
  {
    if (object == null) return null;
    var split:Array<String> = object.split('.');
    if (split.length > 1)
    {
      var parent:Dynamic = resolvePath(script, split.slice(0, -1));
      if (parent == null) return null;
      return Reflect.getProperty(parent, split[split.length - 1]);
    }
    return resolveRoot(script, object);
  }

  /** Resolve an FlxText from a tag (registry or dotted special path). */
  static function resolveText(script:LuaScript, tag:String):FlxText
  {
    var obj:Dynamic = resolveCallableObject(script, tag);
    if (obj == null)
    {
      trace('[PsychLua] Object $tag doesn\'t exist!');
      return null;
    }
    if (!Std.isOfType(obj, FlxText))
    {
      trace('[PsychLua] Object $tag is not a text object!');
      return null;
    }
    return cast obj;
  }

  /** Single-segment get: specials (health/score/...) then PlayState.instance fields. */
  static function getSpecialOrInstance(script:LuaScript, name:String):Dynamic
  {
    var special:Dynamic = PsychLuaHandler.getSpecialProperty(name);
    if (special != PsychLuaHandler.NOT_SPECIAL) return special;

    var instance:Dynamic = PlayState.instance;
    if (instance == null) return null;
    return Reflect.getProperty(instance, name);
  }

  /** Single-segment set: specials then PlayState.instance fields. */
  static function setSpecialOrInstance(script:LuaScript, name:String, value:Dynamic):Void
  {
    if (PsychLuaHandler.setSpecialProperty(name, value)) return;

    var instance:Dynamic = PlayState.instance;
    if (instance == null) return;
    Reflect.setProperty(instance, name, value);
  }

  /** Map a Psych ease-name string to a FlxEase function (LuaUtils.getTweenEaseByString). */
  public static function getTweenEaseByString(?ease:String = 'linear'):EaseFunction
  {
    if (ease == null) return FlxEase.linear;
    switch (ease.toLowerCase().trim())
    {
      case 'backin': return FlxEase.backIn;
      case 'backout': return FlxEase.backOut;
      case 'backinout': return FlxEase.backInOut;
      case 'bouncein': return FlxEase.bounceIn;
      case 'bounceout': return FlxEase.bounceOut;
      case 'bounceinout': return FlxEase.bounceInOut;
      case 'circin': return FlxEase.circIn;
      case 'circout': return FlxEase.circOut;
      case 'circinout': return FlxEase.circInOut;
      case 'cubein': return FlxEase.cubeIn;
      case 'cubeout': return FlxEase.cubeOut;
      case 'cubeinout': return FlxEase.cubeInOut;
      case 'elasticin': return FlxEase.elasticIn;
      case 'elasticout': return FlxEase.elasticOut;
      case 'elasticinout': return FlxEase.elasticInOut;
      case 'expoin': return FlxEase.expoIn;
      case 'expoout': return FlxEase.expoOut;
      case 'expoinout': return FlxEase.expoInOut;
      case 'quadin': return FlxEase.quadIn;
      case 'quadout': return FlxEase.quadOut;
      case 'quadinout': return FlxEase.quadInOut;
      case 'quartin': return FlxEase.quartIn;
      case 'quartout': return FlxEase.quartOut;
      case 'quartinout': return FlxEase.quartInOut;
      case 'quintin': return FlxEase.quintIn;
      case 'quintout': return FlxEase.quintOut;
      case 'quintinout': return FlxEase.quintInOut;
      case 'sinein': return FlxEase.sineIn;
      case 'sineout': return FlxEase.sineOut;
      case 'sineinout': return FlxEase.sineInOut;
      default: return FlxEase.linear;
    }
  }

  /** CoolUtil.colorFromString equivalent: named colors + 0x/RRGGBB hex (bare hex allowed). */
  public static function parseColor(color:String):FlxColor
  {
    if (color == null || color.length < 1) return FlxColor.WHITE;
    var trimmed:String = StringTools.trim(color);
    var parsed:Null<FlxColor> = FlxColor.fromString(trimmed);
    if (parsed == null && ~/^([0-9a-fA-F]{2}){3,4}$/.match(trimmed))
    {
      // FlxColor.fromString requires an 0x/# prefix; Psych mods pass bare RRGGBB(A) hex.
      parsed = FlxColor.fromString('0x' + trimmed);
    }
    if (parsed == null)
    {
      trace('[PsychLua] Invalid color string: $color');
      return FlxColor.WHITE;
    }
    return parsed;
  }
}
#end
