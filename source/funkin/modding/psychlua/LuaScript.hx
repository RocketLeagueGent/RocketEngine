package funkin.modding.psychlua;

#if cpp
import llua.Lua;
import llua.LuaL;
import llua.State;
import llua.Convert;
import funkin.util.FileUtil;
import haxe.io.Path;

using StringTools;

/**
 * One Lua state executing one Psych-style script file.
 *
 * Mirrors Psych's `FunkinLua`:
 * - The file body runs at construction; `onCreate` fires right after a successful load.
 * - `call()` invokes a global Lua function via `pcall`; any error is traced, never fatal.
 * - Scripts can be `stop()`ed (state closed) at any time; double-stop is a no-op.
 *
 * Only compiled on C++ targets — web builds (HTML5: browsers/TVs/consoles) skip Lua entirely.
 */
class LuaScript
{
  /** Psych Engine callback return conventions (string constants). */
  public static inline final Function_Stop:String = 'Function_Stop';
  public static inline final Function_Continue:String = 'Function_Continue';
  public static inline final Function_StopLua:String = 'Function_StopLua';
  public static inline final Function_StopHScript:String = 'Function_StopHScript';
  public static inline final Function_StopAll:String = 'Function_StopAll';

  /** Every live script state (song + global). Cleared as scripts stop. */
  public static var allScripts:Array<LuaScript> = [];

  /** The Lua state backing this script. */
  public var lua(default, null):State;

  /** Absolute filesystem path of the script file. */
  public var scriptPath(default, null):String;

  /** File name only (used for logging and `getRunningScripts`). */
  public var scriptName(default, null):String;

  /** Per-script functions reachable from the C trampoline (local callbacks). */
  public var localCallbacks:Map<String, Dynamic> = new Map();

  /** True until `stop()` closes the state. */
  public var isAlive:Bool = true;

  /**
   * Set when the file failed to read/parse. Broken scripts stay constructed (so their state
   * can be closed later) but never receive events — matches Psych's error containment.
   */
  public var isBroken:Bool = false;

  public function new(scriptPath:String)
  {
    this.scriptPath = scriptPath;
    this.scriptName = Path.withoutDirectory(scriptPath);

    this.lua = LuaL.newstate();
    LuaL.openlibs(lua);

    // Route Lua->Haxe callbacks through our handler (global, idempotent).
    Lua.set_callbacks_function(cpp.Callable.fromStaticFunction(CallbackHandler.call));

    setBaseGlobals();
    PsychLuaCallbacks.registerAll(this);
    allScripts.push(this);
    // game/boyfriend/camHUD/etc must exist before the file body and onCreate run.
    PsychLuaHandler.refreshDynamicGlobals(this);

    loadFile();
  }

  /**
   * Run the script file. On success, fire `onCreate` (Psych parity: FunkinLua's constructor
   * ends with `call('onCreate')`).
   */
  function loadFile():Void
  {
    var content:Null<String> = null;
    try
    {
      content = FileUtil.readStringFromPath(scriptPath);
    }
    catch (e:Dynamic)
    {
      content = null;
    }

    if (content == null || content.length == 0)
    {
      trace('[PSYCH LUA] Could not read script "$scriptPath".');
      isBroken = true;
      return;
    }

    var status:Int = LuaL.dostring(lua, content);
    if (status != 0)
    {
      var err:String = Lua.tostring(lua, -1);
      Lua.pop(lua, 1);
      trace('[PSYCH LUA] Error loading "$scriptName": $err');
      isBroken = true;
      return;
    }

    call('onCreate', []);
  }

  /**
   * Invoke a global Lua function on this script.
   * @param name Global function name (e.g. `onUpdate`).
   * @param args Arguments converted Haxe -> Lua.
   * @return The Lua return value, or `Function_Continue` when the function is absent,
   *         the script is broken/stopped, or the call errored (never throws).
   */
  /**
   * Whether a global function with this name exists in this script
   * (used to detect Lua-only custom event handlers like `onEvent`).
   */
  public function has(name:String):Bool
  {
    if (!isAlive || isBroken) return false;
    Lua.getglobal(lua, name);
    var isFn:Bool = Lua.isfunction(lua, -1);
    Lua.pop(lua, 1);
    return isFn;
  }

  public function call(name:String, ?args:Array<Dynamic>):Dynamic
  {
    if (!isAlive || isBroken) return Function_Continue;
    if (args == null) args = [];

    try
    {
      Lua.getglobal(lua, name);
      if (!Lua.isfunction(lua, -1))
      {
        Lua.pop(lua, 1);
        return Function_Continue;
      }

      for (arg in args)
      {
        if (!Convert.toLua(lua, arg)) Lua.pushnil(lua);
      }

      var status:Int = Lua.pcall(lua, args.length, 1, 0);
      if (status != 0)
      {
        var err:String = Lua.tostring(lua, -1);
        Lua.pop(lua, 1);
        trace('[PSYCH LUA] Error calling "$name" in "$scriptName": $err');
        return Function_Continue;
      }

      var result:Dynamic = Convert.fromLua(lua, -1);
      Lua.pop(lua, 1);
      return result;
    }
    catch (e:Dynamic)
    {
      trace('[PSYCH LUA] Exception calling "$name" in "$scriptName": $e');
      return Function_Continue;
    }
  }

  /**
   * Set a global variable inside this script's state.
   * Values with no Lua representation (class instances, Haxe functions) are pushed as nil so the
   * stack stays balanced — `lua_setglobal` always pops exactly one value, and popping below base
   * corrupts the state's `cframe`, which panics on the next caught Lua error.
   */
  public function setGlobal(name:String, value:Dynamic):Void
  {
    if (!isAlive || isBroken) return;
    try
    {
      if (!Convert.toLua(lua, value)) Lua.pushnil(lua);
      Lua.setglobal(lua, name);
    }
    catch (e:Dynamic)
    {
      trace('[PSYCH LUA] Error setting "$name" in "$scriptName": $e');
    }
  }

  /** Read a global variable from this script's state (null when absent). */
  public function getGlobal(name:String):Dynamic
  {
    if (!isAlive || isBroken) return null;
    try
    {
      Lua.getglobal(lua, name);
      var value:Dynamic = Convert.fromLua(lua, -1);
      Lua.pop(lua, 1);
      return value;
    }
    catch (e:Dynamic)
    {
      return null;
    }
  }

  /**
   * Close the Lua state and deregister the script. Idempotent.
   * Callers should invoke `onDestroy` on the script *before* this if they want it notified.
   */
  public function stop():Void
  {
    if (!isAlive) return;
    isAlive = false;

    allScripts.remove(this);
    localCallbacks.clear();

    try
    {
      Lua.close(lua);
    }
    catch (e:Dynamic)
    {
      trace('[PSYCH LUA] Error closing "$scriptName": $e');
    }
  }

  /** Base globals every Psych script expects (Psych's FunkinLua `set(...)` preamble). */
  function setBaseGlobals():Void
  {
    setGlobal('version', '1.0.4'); // Psych version mods expect to see.
    setGlobal('rocketEngine', true); // Distinguish this engine for feature checks.
    setGlobal('psychEngine', true); // Psych-parity feature flag (asset/mod parity IS available).
    setGlobal('luaVersion', Lua.version());
  }

  public function toString():String
  {
    return 'LuaScript($scriptName${isBroken ? ', broken' : ''}${isAlive ? '' : ', stopped'})';
  }
}
#end
