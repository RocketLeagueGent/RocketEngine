package funkin.modding;

#if sys
import haxe.io.Path;
import haxe.zip.Entry;
import sys.FileSystem;
import sys.io.File;
import funkin.save.Save;
import funkin.util.FileUtil;
#end

/**
 * Outcome of a mod import attempt.
 */
typedef ModImportResult =
{
  /** Whether at least one mod was imported without errors. */
  var success:Bool;
  /** Folder names of the imported mods inside the mods root. */
  var modNames:Array<String>;
  /** Human-readable failure reason when `success` is false. */
  var error:Null<String>;
}

#if sys
private typedef ZipEntryRef =
{
  var entry:Entry;
  var name:String;
}
#end

/**
 * Imports mods packaged as `.zip` archives into the shared mods folder,
 * supporting both V-Slice (Polymod manifest) and Psych 1.0.x layouts.
 *
 * Recognized archive shapes:
 * - a single mod rooted at the zip top level,
 * - a single mod wrapped in one folder (GitHub "Download ZIP" style),
 * - several mods side by side (a zipped mods folder).
 */
class ModImporter
{
  /** Files that mark a folder as a mod root on their own. */
  static final ROOT_MARKERS:Array<String> = ['_polymod_meta.json', 'pack.json', 'description.json', 'mod.json', 'mod.xml'];

  /** Folders that mark a folder as a Psych-style mod root on their own. */
  static final PSYCH_MARKERS:Array<String> = ['songs', 'scripts', 'custom_events', 'custom_notetypes', 'stages', 'characters'];

  /** Generic content folders; two or more together mark a mod root. */
  static final CONTENT_FOLDERS:Array<String> = ['data', 'images', 'sounds', 'music', 'animators', 'weeks'];

  /**
   * Import every mod found inside a `.zip` archive into the mods folder.
   * Existing mod folders are never overwritten; new names get a `-2`, `-3`, ... suffix.
   * @param zipPath Absolute or relative path of the archive.
   * @return Result describing the imported mod folder names, or the failure reason.
   */
  public static function importFromZip(zipPath:String):ModImportResult
  {
    #if !sys
    return {success: false, modNames: [], error: 'Importing mods is not supported on this platform.'};
    #else
    if (!FileSystem.exists(zipPath) || FileSystem.isDirectory(zipPath))
    {
      return {success: false, modNames: [], error: 'File not found: $zipPath'};
    }

    var rawEntries:Array<Entry> = null;
    try
    {
      rawEntries = FileUtil.readZIPFromBytes(File.getBytes(zipPath));
    }
    catch (e:Dynamic)
    {
      return {success: false, modNames: [], error: 'Could not read zip: $e'};
    }

    // Pair each entry with a sanitized name; unsafe (zip-slip) entries are dropped.
    var entries:Array<ZipEntryRef> = [];
    for (entry in rawEntries)
    {
      var name:Null<String> = normalizeEntryName(entry.fileName);
      if (name == null || name.length == 0) continue;
      entries.push({entry: entry, name: name});
    }

    if (entries.length == 0)
    {
      return {success: false, modNames: [], error: 'Zip contains no usable files.'};
    }

    // Strip a single wrapping folder (e.g. GitHub "Download ZIP" layouts).
    var wrapper:Null<String> = detectCommonWrapper(entries);
    if (wrapper != null)
    {
      for (ref in entries) ref.name = ref.name.substr(wrapper.length + 1);
    }

    var modRoots:Array<String> = findModRoots(entries);
    if (modRoots.length == 0)
    {
      return {
        success: false,
        modNames: [],
        error: 'No mod found inside this zip (no pack.json, _polymod_meta.json, or content folders).'
      };
    }

    var modFolder:String = PolymodHandler.getModFolder();
    var imported:Array<String> = [];

    for (root in modRoots)
    {
      var suggestedName:String = (root != '') ? Path.withoutDirectory(root)
        : ((wrapper != null) ? wrapper : Path.withoutDirectory(Path.withoutExtension(zipPath)));
      var target:String = uniqueTargetPath(modFolder, sanitizeFolderName(suggestedName));
      try
      {
        var folderName:String = Path.withoutDirectory(target);
        extractEntries(entries, root, target);
        enableImportedMod(folderName);
        imported.push(folderName);
      }
      catch (e:Dynamic)
      {
        return {success: false, modNames: imported, error: 'Failed while extracting "$suggestedName": $e'};
      }
    }

    trace('ModImporter: imported ${imported.length} mod(s) from $zipPath into $modFolder: $imported');
    return {success: true, modNames: imported, error: null};
    #end
  }

  /**
   * Make an imported mod active on the next launch: V-Slice mods join the
   * saved enabled list, Psych mods get an explicit enabled entry in modsList.txt.
   */
  static function enableImportedMod(folderName:String):Void
  {
    #if sys
    if (FileSystem.exists('${PolymodHandler.getModFolder()}/$folderName/_polymod_meta.json'))
    {
      var dirs:Array<String> = Save.instance.enabledModDirs.value.copy();
      if (!dirs.contains(folderName))
      {
        dirs.push(folderName);
        Save.instance.enabledModDirs.value = dirs;
        Save.instance.flush();
      }
    }
    else
      PsychModHandler.setModEnabled(folderName, true);
    #end
  }

  #if sys
  /**
   * Normalize an archive entry name to forward slashes, rejecting absolute
   * paths, drive letters and `..` traversal (zip-slip protection).
   * @return The safe relative name, or null if the entry must be skipped.
   */
  static function normalizeEntryName(name:String):Null<String>
  {
    name = name.replace('\\', '/');
    while (name.startsWith('./')) name = name.substr(2);
    if (name.startsWith('/') || name.contains('..') || (name.length >= 2 && name.charAt(1) == ':')) return null;
    return name;
  }

  /**
   * Detect a single folder wrapping the whole archive (GitHub download style).
   * @return The wrapper folder name, or null when entries sit at the zip root.
   */
  static function detectCommonWrapper(entries:Array<ZipEntryRef>):Null<String>
  {
    var firstSeg:Null<String> = null;
    for (ref in entries)
    {
      var idx:Int = ref.name.indexOf('/');
      if (idx <= 0) return null; // A root-level file means there is no wrapper.
      var seg:String = ref.name.substr(0, idx);
      if (firstSeg == null) firstSeg = seg;
      else if (seg != firstSeg) return null;
    }
    return firstSeg;
  }

  /**
   * Find every mod root inside the (wrapper-stripped) archive.
   * @return Root prefixes ('' for the zip top level, otherwise a folder name).
   */
  static function findModRoots(entries:Array<ZipEntryRef>):Array<String>
  {
    if (isModRoot(entries, '')) return [''];

    var result:Array<String> = [];
    for (ref in entries)
    {
      var idx:Int = ref.name.indexOf('/');
      if (idx <= 0) continue;
      var top:String = ref.name.substr(0, idx);
      if (!result.contains(top) && isModRoot(entries, top)) result.push(top);
    }
    return result;
  }

  /**
   * Whether entries under `prefix` look like a single mod
   * (manifest file, Psych content folder, or two generic content folders).
   */
  static function isModRoot(entries:Array<ZipEntryRef>, prefix:String):Bool
  {
    var root:String = (prefix == '') ? '' : prefix + '/';
    var contentCount:Int = 0;
    for (ref in entries)
    {
      if (root != '' && !ref.name.startsWith(root)) continue;
      var rest:String = ref.name.substr(root.length);
      if (rest.length == 0) continue;
      if (ROOT_MARKERS.contains(rest)) return true;

      var slash:Int = rest.indexOf('/');
      if (slash <= 0) continue;
      var child:String = rest.substr(0, slash);
      if (PSYCH_MARKERS.contains(child)) return true;
      if (CONTENT_FOLDERS.contains(child)) contentCount++;
    }
    return contentCount >= 2;
  }

  /**
   * Build a target folder that does not collide with an existing mod.
   */
  static function uniqueTargetPath(modFolder:String, baseName:String):String
  {
    var candidate:String = '$modFolder/$baseName';
    var suffix:Int = 2;
    while (FileSystem.exists(candidate))
    {
      candidate = '$modFolder/$baseName-$suffix';
      suffix++;
    }
    return candidate;
  }

  /**
   * Make a folder name safe for Windows filesystems.
   */
  static function sanitizeFolderName(name:String):String
  {
    var sanitized:String = ~/[^a-zA-Z0-9 ._-]/g.replace(name, '_');
    sanitized = StringTools.trim(sanitized);
    while (sanitized.endsWith('.')) sanitized = sanitized.substr(0, sanitized.length - 1); // No trailing dots on Windows.
    if (sanitized.length == 0) sanitized = 'imported-mod';
    return sanitized;
  }

  /**
   * Extract all entries under `rootPrefix` into `target`.
   * @throws When the prefix selects no files.
   */
  static function extractEntries(entries:Array<ZipEntryRef>, rootPrefix:String, target:String):Void
  {
    var root:String = (rootPrefix == '') ? '' : rootPrefix + '/';
    FileSystem.createDirectory(target);
    var count:Int = 0;
    for (ref in entries)
    {
      if (root != '' && !ref.name.startsWith(root)) continue;
      var relative:String = ref.name.substr(root.length);
      if (relative.length == 0) continue;

      var outPath:String = '$target/$relative';
      if (relative.endsWith('/'))
      {
        FileSystem.createDirectory(outPath);
        continue;
      }

      var dir:String = Path.directory(outPath);
      if (dir != '') FileSystem.createDirectory(dir); // Recursive.

      File.saveBytes(outPath, ref.entry.data);
      count++;
    }
    if (count == 0) throw 'archive contained no files for "$rootPrefix"';
  }
  #end
}
