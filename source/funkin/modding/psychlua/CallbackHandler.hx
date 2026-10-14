package funkin.modding.psychlua;

#if cpp
import llua.Lua;
import llua.LuaL;
import llua.State;
import llua.Convert;
import llua.Lua.Lua_helper;

/**
 * Global Lua callback router for Psych Engine Lua mods.
 *
 * This replaces linc_luajit's default router (exactly like Psych's `Main.hx` does with
 * `Lua.set_callbacks_function(...CallbackHandler.call)`), so a single C trampoline can serve
 * two kinds of callbacks:
 *
 * 1. API functions registered via `Lua_helper.add_callback` (static, engine-wide).
 * 2. Per-script callbacks (each script's own global Lua functions are looked up by state).
 *
 * IMPORTANT: API closures registered through `Lua_helper.add_callback` must NOT capture a
 * specific `LuaScript`/state — the static map is shared by every Lua state, so closures must
 * only touch engine-global state (mirrors how Psych's FunkinLua callbacks are written).
 */
class CallbackHandler
{
  /**
   * Signature required by `linc::callbacks::set_callbacks_function`.
   * @param l The Lua state that invoked the callback.
   * @param fname The global function name being invoked.
   * @return Number of return values pushed onto the stack.
   */
  public static function call(l:State, fname:String):Int
  {
    // 1) Engine API callbacks (static registration).
    var cbf:Dynamic = Lua_helper.callbacks.get(fname);
    if (cbf != null) return dispatch(cbf, l, fname);

    // 2) Per-script callbacks: find the script owning this state, then its local map.
    //    (Psych instead loops PlayState.instance.luaArray; we match by state handle, which is
    //    cheaper and works even when no PlayState exists.)
    var script:LuaScript = PsychLuaHandler.scriptForState(l);
    if (script != null)
    {
      var local:Dynamic = script.localCallbacks.get(fname);
      if (local != null) return dispatch(local, l, fname);
    }

    return 0;
  }

  static function dispatch(cbf:Dynamic, l:State, fname:String):Int
  {
    try
    {
      var nparams:Int = Lua.gettop(l);
      var args:Array<Dynamic> = [];
      for (i in 0...nparams)
      {
        args[i] = Convert.fromLua(l, i + 1);
      }

      var ret:Dynamic = Reflect.callMethod(null, cbf, args);
      if (ret != null)
      {
        if (!Convert.toLua(l, ret)) Lua.pushnil(l);
        return 1;
      }
    }
    catch (e:Dynamic)
    {
      var msg:String = (e != null && e.message != null) ? Std.string(e.message) : Std.string(e);
      trace('[PSYCH LUA] Callback error in "$fname": $msg');
      if (Lua_helper.sendErrorsToLua)
      {
        LuaL.error(l, 'CALLBACK ERROR! $msg');
        return 0;
      }
    }
    return 0;
  }
}
#end
