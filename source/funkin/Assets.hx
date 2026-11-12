package funkin;

import openfl.utils.Future;
import funkin.util.macro.ConsoleMacro;

/**
 * A wrapper around `openfl.utils.Assets` which disallows access to the harmful functions.
 * Later we'll add Funkin-specific caching to this.
 */
@:nullSafety
class Assets implements ConsoleClass
{
  /**
   * The assets cache.
   */
  public static var cache:openfl.utils.IAssetCache = openfl.utils.Assets.cache;

  /**
   * Get the file system path for an asset
   * @param path The asset path to load from, relative to the assets folder
   * @return The path to the asset on the file system
   */
  public static function getPath(path:String):String
  {
    return openfl.utils.Assets.getPath(path);
  }

  /**
   * Load bytes from an asset
   * May cause stutters or throw an error if the asset is not cached
   * @param path The asset path to load from
   * @return The byte contents of the file
   */
  public static function getBytes(path:String):haxe.io.Bytes
  {
    #if sys
    var loose = resolveLooseOverride(path);
    if (loose != null)
    {
      try
      {
        return sys.io.File.getBytes(loose);
      }
      catch (e:Dynamic)
      {
        trace('funkin.Assets.getBytes: failed to read "$loose": $e');
      }
    }
    #end

    return openfl.utils.Assets.getBytes(path);
  }

  /**
   * Load bytes from an asset asynchronously
   * @param path The asset path to load from
   * @return A future which promises to return the byte contents of the file
   */
  public static function loadBytes(path:String):Future<openfl.utils.ByteArray>
  {
    return openfl.utils.Assets.loadBytes(path);
  }

  /**
   * Load text from an asset.
   * May cause stutters or throw an error if the asset is not cached
   * @param path The asset path to load from
   * @return The text contents of the file
   */
  public static function getText(path:String):String
  {
    #if sys
    var loose = resolveLooseOverride(path);
    if (loose != null)
    {
      try
      {
        return sys.io.File.getContent(loose);
      }
      catch (e:Dynamic)
      {
        trace('funkin.Assets.getText: failed to read "$loose": $e');
      }
    }
    #end

    return openfl.utils.Assets.getText(path);
  }

  /**
   * Load text from an asset asynchronously
   * @param path The asset path to load from
   * @return A future which promises to return the text contents of the file
   */
  public static function loadText(path:String):Future<String>
  {
    return openfl.utils.Assets.loadText(path);
  }

  /**
   * Load a Sound file from an asset
   * May cause stutters or throw an error if the asset is not cached
   * @param path The asset path to load from
   * @return The loaded sound
   */
  public static function getSound(path:String):openfl.media.Sound
  {
    var sound:Null<openfl.media.Sound> = openfl.utils.Assets.getSound(path);
    if (sound != null) return sound;

    #if sys
    // Loose filesystem audio (e.g. Psych mods) isn't in the asset manifest;
    // openfl returns null for it, so read it from disk directly.
    if (funkin.util.FileUtil.fileExists(path))
    {
      try
      {
        var fromDisk:Null<openfl.media.Sound> = openfl.media.Sound.fromFile(path);
        if (fromDisk != null) return fromDisk;
      }
      catch (e:Dynamic)
      {
        trace('funkin.Assets.getSound: failed to read "$path": $e');
      }
    }
    #end

    // Unreadable assets historically return null at runtime despite the non-null type.
    return openfl.utils.Assets.getSound(path);
  }

  /**
   * Load a Sound file from an asset asynchronously
   * @param path The asset path to load from
   * @return A future which promises to return the loaded sound
   */
  public static function loadSound(path:String):Future<openfl.media.Sound>
  {
    return openfl.utils.Assets.loadSound(path);
  }

  /**
   * Load a Sound file from an asset, with optimizations specific to long-duration music
   * May cause stutters or throw an error if the asset is not cached
   * @param path The asset path to load from
   * @return The loaded sound
   */
  public static function getMusic(path:String):openfl.media.Sound
  {
    var music:Null<openfl.media.Sound> = openfl.utils.Assets.getMusic(path);
    if (music != null) return music;

    #if sys
    if (funkin.util.FileUtil.fileExists(path))
    {
      try
      {
        var fromDisk:Null<openfl.media.Sound> = openfl.media.Sound.fromFile(path);
        if (fromDisk != null) return fromDisk;
      }
      catch (e:Dynamic)
      {
        trace('funkin.Assets.getMusic: failed to read "$path": $e');
      }
    }
    #end

    return openfl.utils.Assets.getMusic(path);
  }

  /**
   * Load a Sound file from an asset asynchronously, with optimizations specific to long-duration music
   * @param path The asset path to load from
   * @return A future which promises to return the loaded sound
   */
  public static function loadMusic(path:String):Future<openfl.media.Sound>
  {
    return openfl.utils.Assets.loadMusic(path);
  }

  /**
   * Load a Bitmap from an asset
   * May cause stutters or throw an error if the asset is not cached
   * @param path The asset path to load from
   * @return The loaded Bitmap image
   */
  public static function getBitmapData(path:String, useCache:Bool = true):openfl.display.BitmapData
  {
    #if sys
    var loose = resolveLooseOverride(path);
    if (loose != null)
    {
      if (useCache && cache.hasBitmapData(path)) return cache.getBitmapData(path);

      try
      {
        var fromDisk:Null<openfl.display.BitmapData> = openfl.display.BitmapData.fromFile(loose);
        if (fromDisk != null)
        {
          if (useCache) cache.setBitmapData(path, fromDisk);
          return fromDisk;
        }
      }
      catch (e:Dynamic)
      {
        trace('funkin.Assets.getBitmapData: failed to read "$loose": $e');
      }
    }
    #end

    return openfl.utils.Assets.getBitmapData(path, useCache);
  }

  /**
   * Load a Bitmap from an asset asynchronously
   * @param path The asset path to load from
   * @return The future which promises to return the loaded Bitmap image
   */
  public static function loadBitmapData(path:String):Future<openfl.display.BitmapData>
  {
    return openfl.utils.Assets.loadBitmapData(path);
  }

  /**
   * Determines whether the given asset of the given type exists.
   * @param path The asset path to check
   * @param type The asset type to check
   * @return Whether the asset exists
   */
  public static function exists(path:String, ?type:openfl.utils.AssetType):Bool
  {
    if (openfl.utils.Assets.exists(path, type)) return true;

    #if sys
    if (path.startsWith('assets/') && funkin.util.FileUtil.fileExists(path))
    {
      if (type == null || looseAssetMatchesType(path, type)) return true;
    }

    // Loose filesystem audio (e.g. Psych mods) lives outside the asset manifest.
    // Restricted to SOUND/MUSIC (or untyped checks) so image/text lookups can't
    // false-positive against an arbitrary file on disk.
    if ((type == null || type == openfl.utils.AssetType.SOUND || type == openfl.utils.AssetType.MUSIC)
      && funkin.util.FileUtil.fileExists(path))
    {
      return true;
    }
    #end

    return false;
  }

  /**
   * Memoized results of {@link list}, keyed by asset type.
   * The underlying set only changes when a library registers/unloads or mods
   * reload — both funnel through {@link invalidateListCache}.
   */
  static var listCache:Map<String, Array<String>> = new Map();
  static var listChangeHooked:Bool = false;

  /**
   * Drop every cached list (manifest-derived and loose disk scan).
   * Called on mod reloads — disk contents may have changed, so the loose
   * walk must be redone too.
   */
  public static function invalidateListCache():Void
  {
    listCache = new Map();
    #if sys
    looseAssetListCache = new Map();
    #end
  }

  /**
   * Drop only the manifest-derived list cache, keeping the loose disk scan.
   * Bound to lime Assets.onChange (per-library register/unregister): loading
   * any asset can register a library, and re-walking the disk for every such
   * event cost ~2s per Assets.list during boot (boot_times: 'list sounds').
   * Loose disk contents cannot change from a library registration.
   */
  public static function invalidateManifestListCache():Void
  {
    listCache = new Map();
  }

  /**
   * Retrieve a list of all assets of the given type
   * @param type The asset type to check
   * @return A list of asset paths
   */
  public static function list(?type:openfl.utils.AssetType):Array<String>
  {
    // First call: invalidate whenever lime registers/unloads a library at runtime.
    if (!listChangeHooked)
    {
      listChangeHooked = true;
      lime.utils.Assets.onChange.add(invalidateManifestListCache);
    }

    var key = Std.string(type);
    var cached = listCache.get(key);
    if (cached != null) return cached.copy();

    var results = openfl.utils.Assets.list(type);

    #if sys
    var loosePaths = looseAssetsOfType(type);
    if (loosePaths.length > 0)
    {
      var existing = new Map<String, Bool>();
      for (assetPath in results) existing.set(assetPath, true);
      for (loosePath in loosePaths)
      {
        if (!existing.exists(loosePath)) results.push(loosePath);
      }
    }
    #end

    listCache.set(key, results);
    return results.copy();
  }

  /**
   * Checks if a library with the given name exists.
   * @param name The name to check.
   * @return Whether or not the library exists.
   */
  public static function hasLibrary(name:String):Bool
  {
    return openfl.utils.Assets.hasLibrary(name);
  }

  /**
   * Retrieves a library with the given name.
   * @param name The name of the library to get.
   * @return The library with the given name.
   */
  public static function getLibrary(name:String):lime.utils.AssetLibrary
  {
    return openfl.utils.Assets.getLibrary(name);
  }

  /**
   * Loads a library with the given name.
   * @param name The name of the library to load.
   * @return An `AssetLibary` object.
   */
  public static function loadLibrary(name:String):Future<openfl.utils.AssetLibrary>
  {
    return openfl.utils.Assets.loadLibrary(name);
  }

  #if sys
  /**
   * Resolve a loose filesystem override for an asset path.
   * Loose files live directly in the build's `assets` folder and take priority
   * over the packed asset manifest.
   * @param path The asset path to resolve
   * @return The disk path of the loose file, or null to use the manifest asset
   */
  static function resolveLooseOverride(path:String):Null<String>
  {
    if (!path.startsWith('assets/')) return null;
    return funkin.util.FileUtil.fileExists(path) ? path : null;
  }

  /**
   * The file extensions that count as loose assets of the given type.
   * @param type The asset type to match, or null for every file
   * @return The lowercase extensions (with dot), or null when the type has no extension set
   */
  static function looseAssetExtensions(type:Null<openfl.utils.AssetType>):Null<Array<String>>
  {
    if (type == null) return null;

    return switch (type)
    {
      case IMAGE: ['.png', '.jpg', '.jpeg', '.gif', '.bmp', '.webp', '.svg'];
      case TEXT: ['.txt', '.json', '.xml', '.csv', '.ini', '.cfg', '.hscript', '.md'];
      case SOUND, MUSIC: ['.ogg', '.mp3', '.wav'];
      case FONT: ['.ttf', '.otf'];
      case BINARY: ['.bin', '.zip', '.dat', '.bytes'];
      default: null;
    }
  }

  /**
   * Whether a path ends with one of the given extensions.
   */
  static function endsWithAny(path:String, extensions:Array<String>):Bool
  {
    var lower = path.toLowerCase();
    for (extension in extensions)
    {
      if (lower.endsWith(extension)) return true;
    }
    return false;
  }

  /**
   * Whether a loose file on disk matches the given asset type.
   */
  static function looseAssetMatchesType(path:String, type:openfl.utils.AssetType):Bool
  {
    var extensions = looseAssetExtensions(type);
    if (extensions == null) return false;
    return endsWithAny(path, extensions);
  }

  /**
   * Loose asset paths scanned from disk, cached per asset type.
   */
  static var looseAssetListCache:Map<String, Array<String>> = new Map();

  /**
   * All loose asset paths of the given type, scanned from disk once per type.
   */
  static function looseAssetsOfType(type:Null<openfl.utils.AssetType>):Array<String>
  {
    var key = Std.string(type);
    var cached = looseAssetListCache.get(key);
    if (cached != null) return cached;

    var allPaths = looseAssetListCache.get('all');
    if (allPaths == null)
    {
      allPaths = [];
      collectLooseAssets('assets', allPaths);
      looseAssetListCache.set('all', allPaths);
    }

    var extensions = looseAssetExtensions(type);
    var results:Array<String> = [];
    for (assetPath in allPaths)
    {
      if (extensions == null || endsWithAny(assetPath, extensions)) results.push(assetPath);
    }

    looseAssetListCache.set(key, results);
    return results;
  }

  /**
   * Recursively collect every file under the given directory.
   */
  static function collectLooseAssets(dir:String, results:Array<String>):Void
  {
    if (!funkin.util.FileUtil.directoryExists(dir)) return;

    for (entry in funkin.util.FileUtil.readDir(dir))
    {
      var full = '$dir/$entry';
      if (full == 'assets/mods') continue;
      if (funkin.util.FileUtil.directoryExists(full))
      {
        collectLooseAssets(full, results);
      }
      else
      {
        results.push(full);
      }
    }
  }
  #end
}
