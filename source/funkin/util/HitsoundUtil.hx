package funkin.util;

import funkin.Assets;
import funkin.Preferences;
import funkin.audio.FunkinSound;
import openfl.utils.AssetType;
using StringTools;

/**
 * Hitsound support ported from Solar Engine, plus custom hitsound discovery.
 *
 * A hitsound is any sound asset named `hitsound-<type>` living in the sounds
 * folder. Besides the built-in types shipped with the engine, any
 * `sounds/hitsound-<name>.ogg` file dropped into the mods folder (or a mod's
 * own `sounds/` subfolder) automatically appears in the options menu.
 */
class HitsoundUtil
{
  /** Hitsounds that always exist; also the fallback when a custom type goes missing. */
  static final BUILTIN_HITSOUNDS:Array<String> = ['Classic', 'Water', 'Waterboom', 'Heartbeat', 'Universe'];

  static final HITSound_PREFIX:String = 'hitsound-';

  static var cachedTypes:Null<Array<String>> = null;

  /**
   * Every hitsound type available right now: the built-ins first (stable
   * order), then any discovered custom hitsounds, alphabetically.
   */
  public static function listTypes():Array<String>
  {
    if (cachedTypes != null) return cachedTypes;

    var types:Array<String> = BUILTIN_HITSOUNDS.copy();
    var customs:Array<String> = scanCustomHitsounds();
    customs.sort(Reflect.compare);
    for (name in customs)
    {
      if (!types.contains(name)) types.push(name);
    }

    cachedTypes = types;
    return cachedTypes;
  }

  /**
   * Keep the selected hitsound hot in the audio cache so the first note of a
   * song doesn't hitch while it loads from disk.
   */
  public static function precache():Void
  {
    if (Preferences.hitsoundVolume <= 0) return;

    var path:Null<String> = resolvePath();
    if (path == null) return;

    Assets.getSound(path);
  }

  /**
   * Play the configured hitsound at the configured volume.
   * No-op when the hitsound volume is zero or no hitsound asset can be found.
   */
  public static function playHitsound():Void
  {
    if (Preferences.hitsoundVolume <= 0) return;

    var path:Null<String> = resolvePath();
    if (path == null) return;

    FunkinSound.playOnce(path, Preferences.hitsoundVolume / 100);
  }

  /**
   * Resolve the on-disk path of the configured hitsound, falling back to
   * `Classic` if it is missing. Returns null if neither exists.
   */
  static function resolvePath():Null<String>
  {
    for (name in [Preferences.hitsoundType, 'Classic'])
    {
      if (name == null || name == '') continue;

      var path:String = Paths.sound('$HITSound_PREFIX$name');
      if (Assets.exists(path, AssetType.SOUND)) return path;
    }

    return null;
  }

  #if sys
  /**
   * Desktop: scan the mods root and every mod folder for `hitsound-*.ogg`.
   */
  static function scanCustomHitsounds():Array<String>
  {
    var found:Array<String> = [];

    for (root in modRoots())
    {
      // Sounds dropped directly into the mods root.
      collectHitsounds(root, found);

      // Sounds inside each mod folder.
      for (entry in safeReadDirectory(root))
      {
        var modPath:String = '$root/$entry';
        if (!safeIsDirectory(modPath)) continue;

        collectHitsounds('$modPath/sounds', found);
      }
    }

    return found;
  }

  static function modRoots():Array<String>
  {
    var roots:Array<String> = [];

    var primary:String = funkin.modding.PolymodHandler.getModFolder();
    if (primary != null && primary != '' && primary != 'mods') roots.push(primary);
    if (!roots.contains('mods')) roots.push('mods');

    return roots;
  }

  static function collectHitsounds(dir:String, found:Array<String>):Void
  {
    final prefixLen:Int = HITSound_PREFIX.length;

    for (entry in safeReadDirectory(dir))
    {
      if (!entry.startsWith(HITSound_PREFIX)) continue;
      if (!entry.endsWith('.ogg')) continue;

      found.push(entry.substr(prefixLen, entry.length - prefixLen - '.ogg'.length));
    }
  }

  static function safeReadDirectory(dir:String):Array<String>
  {
    try
    {
      if (sys.FileSystem.isDirectory(dir)) return sys.FileSystem.readDirectory(dir);
    }
    catch (e:Dynamic) {}

    return [];
  }

  static function safeIsDirectory(path:String):Bool
  {
    try
    {
      return sys.FileSystem.isDirectory(path);
    }
    catch (e:Dynamic) {}

    return false;
  }
  #else
  /**
   * HTML5: mods are not on disk, so list hitsounds from the asset manifest.
   */
  static function scanCustomHitsounds():Array<String>
  {
    var found:Array<String> = [];

    for (id in openfl.utils.Assets.list(AssetType.SOUND))
    {
      var colonIndex:Int = id.indexOf(':');
      var path:String = colonIndex >= 0 ? id.substr(colonIndex + 1) : id;

      var slashIndex:Int = path.lastIndexOf('/');
      var fileName:String = slashIndex >= 0 ? path.substr(slashIndex + 1) : path;

      if (!fileName.startsWith(HITSound_PREFIX)) continue;

      var dotIndex:Int = fileName.lastIndexOf('.');
      if (dotIndex < 0) continue;

      found.push(fileName.substr(prefixLen(), dotIndex - prefixLen()));
    }

    return found;
  }

  static function prefixLen():Int
  {
    return HITSound_PREFIX.length;
  }
  #end
}
