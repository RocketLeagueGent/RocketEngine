package funkin.modding;

import polymod.fs.ZipFileSystem;
import polymod.fs.PolymodFileSystem;
import funkin.data.dialogue.ConversationRegistry;
import funkin.data.dialogue.DialogueBoxRegistry;
import funkin.data.dialogue.SpeakerRegistry;
import funkin.data.event.SongEventRegistry;
import funkin.data.story.level.LevelRegistry;
import funkin.data.notestyle.NoteStyleRegistry;
import funkin.play.notes.notekind.NoteKindManager;
import funkin.data.song.SongRegistry;
import funkin.data.freeplay.player.PlayerRegistry;
import funkin.data.freeplay.style.FreeplayStyleRegistry;
import funkin.data.stage.StageRegistry;
import funkin.data.stickers.StickerRegistry;
import funkin.data.freeplay.album.AlbumRegistry;
import funkin.modding.module.ModuleHandler;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.save.Save;
import funkin.util.FileUtil;
import funkin.util.macro.ClassMacro;
import polymod.backends.PolymodAssets.PolymodAssetType;
import polymod.format.ParseRules.TextFileFormat;
import polymod.Polymod;

using StringTools;

#if html5
import haxe.io.Bytes;
import openfl.events.Event;
import openfl.events.IOErrorEvent;
import openfl.events.SecurityErrorEvent;
import openfl.net.URLLoader;
import openfl.net.URLLoaderDataFormat;
import openfl.net.URLRequest;
import openfl.utils.ByteArray;
import polymod.fs.MemoryZipFileSystem;
#end

/**
 * A class for interacting with Polymod, the atomic modding framework for Haxe.
 */
@:nullSafety
class PolymodHandler
{
  /**
   * The API version for the current version of the game. Since 0.5.0, we've just made this the game version!
   * Minor updates rarely impact mods but major versions sometimes do.
   */
  public static var API_VERSION(get, never):String;

  static function get_API_VERSION():String
  {
    return Constants.VERSION;
  }

  /**
   * The Semantic Versioning rule
   * Indicates which mods are compatible with this version of the game.
   * Using more complex rules allows mods from older compatible versions to stay functioning,
   * while preventing mods made for future versions from being installed.
   */
  public static final API_VERSION_RULE:String = '>=0.8.0 <0.9.0';

  /**
   * Where relative to the executable that mods are located.
   */
  static final MOD_FOLDER:String =
    #if (REDIRECT_ASSETS_FOLDER && mac)
    '../../../../../../../example_mods'
    #elseif REDIRECT_ASSETS_FOLDER
    '../../../../example_mods'
    #else
    'mods'
    #end;

  static final CORE_FOLDER:Null<String> =
    #if (REDIRECT_ASSETS_FOLDER && mac)
    '../../../../../../../assets'
    #elseif REDIRECT_ASSETS_FOLDER
    '../../../../assets'
    #else
    null
    #end;

  /**
   * Populated with the directories of mods once they're successfully loaded.
   */
  public static var loadedModDirs:Array<String> = [];

  /**
   * Populated with the IDs of mods once they're successfully loaded.
   */
  public static var loadedModIds:Array<String> = [];

  // Use SysZipFileSystem on native and MemoryZipFilesystem on web.
  // May be a MultiRootZipFileSystem when both mod roots exist.
  static var modFileSystem:Null<IFileSystem> = null;

  /**
   * All root folders that may contain mods.
   * Includes the primary Polymod folder plus the `mods` folder next to the executable,
   * so both V-Slice and Psych players' expected locations are scanned.
   */
  public static function getModRoots():Array<String>
  {
    var roots:Array<String> = [];
    #if sys
    if (FileUtil.directoryExists(MOD_FOLDER)) roots.push(MOD_FOLDER);
    if (MOD_FOLDER != 'mods' && FileUtil.directoryExists('mods')) roots.push('mods');
    if (roots.length == 0) roots.push(MOD_FOLDER);
    #else
    roots.push(MOD_FOLDER);
    #end
    return roots;
  }

  /**
   * If the mods folder doesn't exist, create it.
   * Also creates the secondary `mods` folder
   * when it is missing, so players always see where to drop mods.
   */
  public static function createModRoot():Void
  {
    FileUtil.createDirIfNotExists(MOD_FOLDER);
    #if sys
    if (MOD_FOLDER != 'mods') FileUtil.createDirIfNotExists('mods');
    #end
  }

  /**
   * The root folder Polymod loads V-Slice mods from.
   * Also used by `PsychModHandler` so both mod formats share one mods folder.
   */
  public static function getModFolder():String
  {
    return MOD_FOLDER;
  }

  /**
   * Loads the game with ALL mods enabled with Polymod.
   */
  public static function loadAllMods():Void
  {
    #if sys
    // Create the mod root if it doesn't exist.
    createModRoot();
    #end
    trace('Initializing Polymod (using all mods)...');
    loadModsByDir(getAllModDirs());
  }

  /**
   * Loads the game with configured mods enabled with Polymod.
   */
  public static function loadEnabledMods():Void
  {
    #if sys
    // Create the mod root if it doesn't exist.
    createModRoot();
    #end
    trace('Initializing Polymod (using configured mods)...');
    var configured:Array<String> = Save.instance.enabledModDirs.value;
    if (configured.length == 0)
    {
      // No list configured yet (fresh save): enable every installed mod and
      // persist that snapshot so the mods menu starts from reality.
      configured = getAllModDirs();
      Save.instance.enabledModDirs.value = configured;
      Save.instance.flush();
      trace('Seeded enabledModDirs with ${configured.length} mod(s).');
    }
    else
    {
      // Drop mods that are no longer installed so startup doesn't spam missing-mod errors.
      var installed:Array<String> = getAllModDirs();
      var filtered:Array<String> = configured.filter(function(dir:String):Bool {
        return installed.contains(dir);
      });
      if (filtered.length != configured.length)
      {
        var missing:Array<String> = configured.filter(function(dir:String):Bool {
          return !installed.contains(dir);
        });
        trace('[PolymodHandler] Skipping missing enabled mod(s): ${missing.join(", ")}');
        configured = filtered;
        Save.instance.enabledModDirs.value = configured;
        Save.instance.flush();
      }
    }
    loadModsByDir(configured);
  }

  /**
   * Loads the game without any mods enabled with Polymod.
   */
  public static function loadNoMods():Void
  {
    #if sys
    // Create the mod root if it doesn't exist.
    createModRoot();
    #end
    // We still need to configure the debug print calls etc.
    trace('Initializing Polymod (using no mods)...');
    loadModsByDir([]);
  }

  #if html5
  static final WEB_MOD_FOLDER:String = 'mods';
  static final WEB_MOD_TIMEOUT_MILLISECONDS:Int = 8000;

  /**
   * Web builds have no file system, so mods are served from the `mods` folder
   * of the web server as `.zip` files, listed one per line in `mods/modsList.txt`.
   * Fetches every listed mod zip over HTTP before the game boots,
   * then loads the enabled mods as usual.
   * @param onComplete Called when fetching finishes (or fails), so boot always continues.
   */
  public static function loadEnabledModsAsync(onComplete:Void->Void):Void
  {
    trace('Scanning for web mods in "$WEB_MOD_FOLDER"...');

    if (modFileSystem == null) modFileSystem = buildFileSystem();
    var zipFileSystem:Null<MemoryZipFileSystem> = Std.downcast(modFileSystem, MemoryZipFileSystem);
    if (zipFileSystem == null)
    {
      trace('Web mods unavailable: unexpected mod file system.');
      loadEnabledMods();
      onComplete();
      return;
    }

    var pendingFetches:Int = 1;
    var finished:Bool = false;

    function finish():Void
    {
      if (finished) return;
      finished = true;
      loadEnabledMods();
      onComplete();
    }

    fetchText('$WEB_MOD_FOLDER/modsList.txt', function(listText:Null<String>):Void
    {
      if (listText != null)
      {
        for (rawLine in listText.split('\n'))
        {
          var zipName:String = rawLine.trim();
          // Blank lines and disabled mods are skipped, like Psych's modsList.txt.
          if (zipName.length == 0 || zipName.startsWith(';') || zipName.startsWith('#')) continue;
          if (!zipName.endsWith('.zip')) zipName += '.zip';

          pendingFetches++;
          fetchBytes('$WEB_MOD_FOLDER/$zipName', function(bytes:Null<Bytes>):Void
          {
            if (bytes != null)
            {
              trace('Loaded web mod "$zipName" (${bytes.length} bytes).');
              zipFileSystem.addZipFile(zipName, bytes);
            }
            else
            {
              trace('Web mod "$zipName" was not found on the server, skipping.');
            }
            pendingFetches--;
            if (pendingFetches == 0) finish();
          });
        }
      }
      else
      {
        trace('No "$WEB_MOD_FOLDER/modsList.txt" on the server, web mods disabled.');
      }

      pendingFetches--;
      if (pendingFetches == 0) finish();
    });

    // Never block boot for more than a few seconds, even if the server stalls.
    haxe.Timer.delay(finish, WEB_MOD_TIMEOUT_MILLISECONDS);
  }

  static function fetchText(url:String, onComplete:Null<String>->Void):Void
  {
    var loader:URLLoader = new URLLoader();
    loader.dataFormat = URLLoaderDataFormat.TEXT;
    loader.addEventListener(Event.COMPLETE, (_) -> onComplete(Std.string(loader.data)));
    loader.addEventListener(IOErrorEvent.IO_ERROR, (_) -> onComplete(null));
    loader.addEventListener(SecurityErrorEvent.SECURITY_ERROR, (_) -> onComplete(null));
    try
    {
      loader.load(new URLRequest(url));
    }
    catch (e:Dynamic)
    {
      onComplete(null);
    }
  }

  static function fetchBytes(url:String, onComplete:Null<Bytes>->Void):Void
  {
    var loader:URLLoader = new URLLoader();
    loader.dataFormat = URLLoaderDataFormat.BINARY;
    loader.addEventListener(Event.COMPLETE, (_) ->
    {
      var bytes:Bytes = cast(loader.data, ByteArray);
      onComplete(bytes);
    });
    loader.addEventListener(IOErrorEvent.IO_ERROR, (_) -> onComplete(null));
    loader.addEventListener(SecurityErrorEvent.SECURITY_ERROR, (_) -> onComplete(null));
    try
    {
      loader.load(new URLRequest(url));
    }
    catch (e:Dynamic)
    {
      onComplete(null);
    }
  }
  #end

  /**
   * Load all the mods with the directories they're in.
   * @param dirs The ORDERED list of mod ids to load.
   */
  public static function loadModsByDir(dirs:Array<String>):Void
  {
    if (dirs.length == 0)
    {
      trace('You attempted to load zero mods.');
    }
    else
    {
      trace('Attempting to load ${dirs.length} mods...');
    }

    buildImports();

    if (modFileSystem == null) modFileSystem = buildFileSystem();
    funkin.util.BootTimer.mark('[perf] polymod: imports+filesystem');

    var loadedModList:Array<ModMetadata> = polymod.Polymod.init({
      // Root directory for all mods.
      modRoot: MOD_FOLDER,
      // The directories for one or more mods to load.
      dirs: dirs,
      // Framework being used to load assets.
      framework: OPENFL,
      // The current version of our API.
      apiVersionRule: API_VERSION_RULE,
      // Call this function any time an error occurs.
      errorCallback: PolymodErrorHandler.onPolymodError,
      // Enforce semantic version patterns for each mod.
      // modVersions: null,
      // A map telling Polymod what the asset type is for unfamiliar file extensions.
      // extensionMap: [],

      customFilesystem: modFileSystem,

      frameworkParams: buildFrameworkParams(),

      // List of filenames to ignore in mods. Use the default list to ignore the metadata file, etc.
      ignoredFiles: buildIgnoreList(),

      // Parsing rules for various data formats.
      parseRules: buildParseRules(),

      skipDependencyErrors: true,

      // Parse hxc files and register the scripted classes in them.
      useScriptedClasses: true,
      loadScriptsAsync: #if html5 true #else false #end,
    });

    if (loadedModList == null)
    {
      trace('An error occurred! Failed when loading mods!');
    }
    else
    {
      if (loadedModList.length == 0)
      {
        trace('Mod loading complete. We loaded no mods / ${dirs.length} mods.');
      }
      else
      {
        trace('Mod loading complete. We loaded ${loadedModList.length} / ${dirs.length} mods.');
      }
    }
    funkin.util.BootTimer.mark('[perf] polymod: Polymod.init (${dirs.length} dirs)');

    loadedModIds = [];
    loadedModDirs = [];
    for (mod in loadedModList)
    {
      trace(' * ${mod.title} v${mod.modVersion} [${mod.id}]');
      loadedModDirs.push(mod.dirName);
      loadedModIds.push(mod.id);
    }
    funkin.util.BootTimer.mark('[perf] polymod: metadata (${loadedModList.length} mods)');

    #if FEATURE_DEBUG_FUNCTIONS
    var fileList:Array<String> = Polymod.listModFiles(PolymodAssetType.IMAGE);
    trace('Installed mods have replaced ${fileList.length} images.');
    for (item in fileList)
    {
      trace(' * $item');
    }

    fileList = Polymod.listModFiles(PolymodAssetType.TEXT);
    trace('Installed mods have added/replaced ${fileList.length} text files.');
    for (item in fileList)
    {
      trace(' * $item');
    }

    fileList = Polymod.listModFiles(PolymodAssetType.AUDIO_MUSIC);
    trace('Installed mods have replaced ${fileList.length} music files.');
    for (item in fileList)
    {
      trace(' * $item');
    }

    fileList = Polymod.listModFiles(PolymodAssetType.AUDIO_SOUND);
    trace('Installed mods have replaced ${fileList.length} sound files.');
    for (item in fileList)
    {
      trace(' * $item');
    }

    fileList = Polymod.listModFiles(PolymodAssetType.AUDIO_GENERIC);
    trace('Installed mods have replaced ${fileList.length} generic audio files.');
    for (item in fileList)
    {
      trace(' * $item');
    }
    #end
  }

  static function buildFileSystem():IFileSystem
  {
    polymod.Polymod.onError = PolymodErrorHandler.onPolymodError;
    #if sys
    var roots:Array<String> = getModRoots();
    if (roots.length > 1)
    {
      return new MultiRootZipFileSystem(roots[0], roots.slice(1));
    }
    #end
    return new ZipFileSystem({
      modRoot: MOD_FOLDER,
      autoScan: true
    });
  }

  static function buildImports():Void
  {
    // Add default imports for common classes.
    static final DEFAULT_IMPORTS:Array<Class<Dynamic>> = [
      funkin.Assets,
      funkin.Paths,
      funkin.Preferences,
      funkin.util.Constants,
      flixel.FlxG
    ];

    for (cls in DEFAULT_IMPORTS)
    {
      Polymod.addDefaultImport(cls);
    }

    // `lime.utils.Assets` literally just has a private `resolveClass` function for some reason? so we replace it with our own.
    Polymod.addImportAlias('lime.utils.Assets', funkin.Assets);
    Polymod.addImportAlias('openfl.utils.Assets', funkin.Assets);

    // Backward compatibility for certain scripted classes outside `funkin.modding.base`.
    Polymod.addImportAlias('funkin.modding.base.ScriptedFunkinSprite', funkin.graphics.ScriptedFunkinSprite);
    Polymod.addImportAlias('funkin.modding.base.ScriptedMusicBeatState', funkin.ui.ScriptedMusicBeatState);
    Polymod.addImportAlias('funkin.modding.base.ScriptedMusicBeatSubState', funkin.ui.ScriptedMusicBeatSubState);

    // Backward compatibility for some classes that moved.
    Polymod.addImportAlias('funkin.data.dialogue.conversation.ConversationRegistry', funkin.data.dialogue.ConversationRegistry);
    Polymod.addImportAlias('funkin.data.dialogue.dialoguebox.DialogueBoxRegistry', funkin.data.dialogue.DialogueBoxRegistry);
    Polymod.addImportAlias('funkin.data.dialogue.speaker.SpeakerRegistry', funkin.data.dialogue.SpeakerRegistry);
    Polymod.addImportAlias('funkin.play.character.CharacterDataParser', funkin.data.character.CharacterData.CharacterDataParser);
    Polymod.addImportAlias('funkin.play.character.CharacterData.CharacterDataParser', funkin.data.character.CharacterData.CharacterDataParser);

    // `FlxAtlasSprite` was merged into `FunkinSprite` and then removed.
    // We add the import alias here so mods don't error out as much.
    Polymod.addImportAlias('funkin.graphics.adobeanimate.FlxAtlasSprite', funkin.graphics.FunkinSprite);
    Polymod.addImportAlias('funkin.modding.base.ScriptedFlxAtlasSprite', funkin.graphics.ScriptedFunkinSprite);

    // `funkin.util.FileUtil` has unrestricted access to the file system.
    Polymod.addImportAlias('funkin.util.FileUtil', funkin.util.FileUtilSandboxed);


    // Add blacklisting for prohibited classes and packages.

    // `Sys`
    // Sys.command() can run malicious processes
    Polymod.blacklistImport('Sys');

    // `Reflect`
    // Reflect.callMethod() can access blacklisted packages, but some functions are whitelisted
    Polymod.addImportAlias('Reflect', funkin.util.ReflectUtil);

    // `Type`
    // Type.createInstance(Type.resolveClass()) can access blacklisted packages, but some functions are whitelisted
    Polymod.addImportAlias('Type', funkin.util.ReflectUtil);

    // `cpp.Lib`
    // Lib.load() can load malicious DLLs
    Polymod.blacklistImport('cpp.Lib');

    // `haxe.Http`
    // An alias for `sys.Http`, which is also a blacklisted package.
    Polymod.blacklistImport('haxe.Http');
    
    // `haxe.Unserializer`
    // Unserializer.DEFAULT_RESOLVER.resolveClass() can access blacklisted packages
    Polymod.blacklistImport('haxe.Unserializer');

    // `lime.utils.AssetLibrary`
    // If you create your own library using a manifest, AssetLibrary.__fromManifest() can access blacklisted packages apparently.
    Polymod.blacklistImport('lime.utils.AssetLibrary');

    // Disable access to all Mobile Utils
    for (cls in ClassMacro.listClassesInPackage('funkin.mobile.util'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      Polymod.blacklistImport(className);
    }

    // Disable access to all Extension in the extension package
    for (cls in ClassMacro.listClassesInPackage('extension'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      Polymod.blacklistImport(className);
    }

    // `lime.system.CFFI`
    // Can load and execute compiled binaries.
    Polymod.blacklistImport('lime.system.CFFI');

    // `lime.system.JNI`
    // Can load and execute compiled binaries.
    Polymod.blacklistImport('lime.system.JNI');

    // `lime.system.System`
    // System.load() can load malicious DLLs
    Polymod.blacklistImport('lime.system.System');

    // `lime.utils.Assets`
    // Literally just has a private `resolveClass` function for some reason?
    Polymod.blacklistImport('lime.utils.Assets');
    Polymod.blacklistImport('openfl.utils.Assets');
    Polymod.blacklistImport('openfl.Lib');
    Polymod.blacklistImport('openfl.system.ApplicationDomain');
    Polymod.blacklistImport('openfl.net.SharedObject');

    // `openfl.desktop.NativeProcess`
    // Can load native processes on the host operating system.
    Polymod.blacklistImport('openfl.desktop.NativeProcess');

    // `flixel.util.FlxSave`
    // resolveFlixelClasses() can access blacklisted packages
    Polymod.blacklistStaticFields(flixel.util.FlxSave, ['resolveFlixelClasses']);
    // Disallow direct manipulation of save data.
    Polymod.blacklistStaticFields(flixel.FlxG, ['save']);

    // `haxe.Unserializer`
    // Just to be double-sure, lets blacklist some fields of the Unserializer to make it harder to use if you DO get one.
    Polymod.blacklistStaticFields(haxe.Unserializer, ['run']);
    Polymod.blacklistInstanceFields(haxe.Unserializer, ['unserialize']);

    // `funkin.save.Save`
    // Direct access to save data is important for scripts (like checking unlocks),
    // but we don't want scripts to be able to perform operations like writing scores.
    Polymod.blacklistInstanceFields(funkin.save.Save, [
      // No direct field access
      'data', // LMFAO definitely not
      'clearData', // No score manipulation please
      'setLevelScore',
      'setSongScore',
      'applySongRank'
    ]);

    // `openfl.filesystem.FileStream`, `openfl.net.Socket`, `openfl.utils.ByteArray.ByteArrayData`
    // Returns `Unseralizer.run` if encoded in HXSF format, though it does have to be seralized correctly for the exploit to work.
    #if !html5 Polymod.blacklistInstanceFields(openfl.filesystem.FileStream, ['readObject']); #end
    Polymod.blacklistInstanceFields(openfl.net.Socket, ['readObject']);
    Polymod.blacklistInstanceFields(openfl.utils.ByteArray.ByteArrayData, ['readObject']);

    // `funkin.api.*`
    // Contains functions which may allow for cheating and such.
    for (cls in ClassMacro.listClassesInPackage('funkin.api'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      if (polymod.hscript._internal.PolymodScriptClass.importOverrides.exists(className)) continue;
      Polymod.blacklistImport(className);
    }

    // `polymod.*`
    // Contains functions which may allow for un-blacklisting other modules.
    for (cls in ClassMacro.listClassesInPackage('polymod'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      Polymod.blacklistImport(className);
    }

    // `hscript.*
    // Contains functions which may allow for interpreting unsanitized strings.
    for (cls in ClassMacro.listClassesInPackage('hscript'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      Polymod.blacklistImport(className);
    }

    // `sys.*`
    // Access to system utilities such as the file system.
    for (cls in ClassMacro.listClassesInPackage('sys'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      Polymod.blacklistImport(className);
    }

    // `funkin.util.macro.*`
    // CompiledClassList's get function allows access to privileged classes
    // None of the classes are suitable for mods anyway
    for (cls in ClassMacro.listClassesInPackage('funkin.util.macro'))
    {
      if (cls == null) continue;
      var className:String = Type.getClassName(cls);
      Polymod.blacklistImport(className);
    }

    // External classes for android that bridge to private JNI methods & callbacks
    Polymod.blacklistImport('funkin.external.android.CallbackUtil');
    Polymod.blacklistImport('funkin.external.android.DataFolderUtil');
    Polymod.blacklistImport('funkin.external.android.JNIUtil');

    // Blacklists accessing the interp for polymod hscript
    Polymod.blacklistInstanceFields(polymod.hscript._internal.PolymodScriptClass.PolymodScriptClass, ['_interp']);
  }

  /**
   * Build a list of file paths that will be ignored in mods.
   */
  static function buildIgnoreList():Array<String>
  {
    var result = Polymod.getDefaultIgnoreList();

    result.push('.vscode');
    result.push('.idea');
    result.push('.git');
    result.push('.gitignore');
    result.push('.gitattributes');
    result.push('README.md');

    return result;
  }

  static function buildParseRules():polymod.format.ParseRules
  {
    var output:polymod.format.ParseRules = polymod.format.ParseRules.getDefault();
    // Ensure TXT files have merge support.
    output.addType('txt', TextFileFormat.LINES);

    // You can specify the format of a specific file, with file extension.
    // output.addFile("data/introText.txt", TextFileFormat.LINES)
    return output;
  }

  static inline function buildFrameworkParams():polymod.Polymod.FrameworkParams
  {
    return {
      assetLibraryPaths: [
        'default' => 'preload',
        'shared' => 'shared',
        'songs' => 'songs',
        'videos' => 'videos',
        'tutorial' => 'tutorial',
        'week1' => 'week1',
        'week2' => 'week2',
        'week3' => 'week3',
        'week4' => 'week4',
        'week5' => 'week5',
        'week6' => 'week6',
        'week7' => 'week7',
        'weekend1' => 'weekend1',
        'sserafim' => 'sserafim'
      ],
      coreAssetRedirect: CORE_FOLDER,
    }
  }

  /**
   * Retrieve a list of metadata for ALL installed mods, including disabled mods.
   * @return An array of mod metadata
   */
  public static function getAllMods():Array<ModMetadata>
  {
    trace('Scanning the mods folder...');

    if (modFileSystem == null) modFileSystem = buildFileSystem();

    var modMetadata:Array<ModMetadata> = Polymod.scan({
      modRoot: MOD_FOLDER,
      apiVersionRule: API_VERSION_RULE,
      fileSystem: modFileSystem,
      errorCallback: PolymodErrorHandler.onPolymodError
    });
    trace('Found ${modMetadata.length} mods when scanning.');
    return modMetadata;
  }

  /**
   * Retrieve a list of ALL mod IDs, including disabled mods.
   * @return An array of mod IDs
   */
  public static function getAllModIds():Array<String>
  {
    var modIds:Array<String> = [for (i in getAllMods()) i.id];
    return modIds;
  }

  /**
   * Retrieve a list of ALL mod directory names, including disabled mods.
   * @return An array of mod direcotry names
   */
  public static function getAllModDirs():Array<String>
  {
    var modDirs:Array<String> = [
      for (i in getAllMods()) i.dirName
    ];
    return modDirs;
  }

  /**
   * Retrieve a list of metadata for all enabled mods.
   * @return An array of mod metadata
   */
  public static function getEnabledMods():Array<ModMetadata>
  {
    var modDirs:Array<String> = Save.instance.enabledModDirs.value;
    var modMetadata:Array<ModMetadata> = getAllMods();
    var enabledMods:Array<ModMetadata> = [];
    for (item in modMetadata)
    {
      if (modDirs.indexOf(item.dirName) != -1)
      {
        enabledMods.push(item);
      }
    }
    return enabledMods;
  }

  /**
   * Clear and reload from disk all data assets.
   * Useful for "hot reloading" for fast iteration!
   */
  public static function forceReloadAssets():Void
  {
    // Drop memoized asset lists first — registry reloads below re-query list().
    funkin.Assets.invalidateListCache();

    // Forcibly clear scripts so that scripts can be edited.
    ModuleHandler.clearModuleCache();
    Polymod.clearScripts();

    // Forcibly reload Polymod so it finds any new files.
    // This will also register all scripts.
    funkin.modding.PolymodHandler.loadEnabledMods();

    // Re-scan Psych Engine mod folders so newly added/removed mods are indexed.
    funkin.modding.PsychModHandler.scanMods();

    // Reload everything that is cached.
    // Currently this freezes the game for a second but I guess that's tolerable?

    // TODO: Reload event callbacks

    // These MUST be imported at the top of the file and not referred to by fully qualified name,
    // to ensure build macros work properly.
    SongEventRegistry.loadEventCache();

    SongRegistry.instance.loadEntries();
    LevelRegistry.instance.loadEntries();
    NoteStyleRegistry.instance.loadEntries();
    PlayerRegistry.instance.loadEntries();
    ConversationRegistry.instance.loadEntries();
    DialogueBoxRegistry.instance.loadEntries();
    SpeakerRegistry.instance.loadEntries();
    AlbumRegistry.instance.loadEntries();
    StageRegistry.instance.loadEntries();
    StickerRegistry.instance.loadEntries();
    FreeplayStyleRegistry.instance.loadEntries();

    CharacterDataParser.loadCharacterCache(); // TODO: Migrate characters to BaseRegistry.
    NoteKindManager.initialize();
    ModuleHandler.loadModuleCache();
    ModuleHandler.callOnCreate();
  }
}
