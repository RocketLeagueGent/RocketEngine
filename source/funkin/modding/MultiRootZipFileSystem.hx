package funkin.modding;

import haxe.io.Bytes;
import polymod.Polymod.ModMetadata;
import polymod.Polymod.PolymodErrorOrigin;
import polymod.fs.PolymodFileSystem;
import polymod.fs.ZipFileSystem;
import thx.semver.VersionRule;

/**
 * A Polymod filesystem that searches multiple mod roots simultaneously.
 * Allows V-Slice mods to be discovered in both the primary mod folder
 * and secondary locations like the Psych-style `mods/` folder.
 */
class MultiRootZipFileSystem implements IFileSystem
{
  final fileSystems:Array<ZipFileSystem>;
  final modRoots:Array<String>;

  public function new(primaryRoot:String, extraRoots:Array<String>)
  {
    this.modRoots = [primaryRoot].concat(extraRoots);
    this.fileSystems = [for (root in modRoots) new ZipFileSystem({modRoot: root, autoScan: true})];
  }

  public function exists(path:String):Bool
  {
    for (fs in fileSystems)
    {
      if (fs.exists(path)) return true;
    }
    return false;
  }

  public function isDirectory(path:String):Bool
  {
    for (fs in fileSystems)
    {
      if (fs.isDirectory(path)) return true;
    }
    return false;
  }

  public function readDirectory(path:String):Array<String>
  {
    for (fs in fileSystems)
    {
      if (fs.exists(path))
      {
        var result = fs.readDirectory(path);
        if (result != null && result.length > 0) return result;
      }
    }
    return [];
  }

  public function readDirectoryRecursive(path:String):Array<String>
  {
    var result:Array<String> = [];
    for (fs in fileSystems)
    {
      if (fs.exists(path))
      {
        var sub = fs.readDirectoryRecursive(path);
        if (sub != null) result = result.concat(sub);
      }
    }
    return result;
  }

  public function getFileContent(path:String):Null<String>
  {
    for (fs in fileSystems)
    {
      if (fs.exists(path))
      {
        var content = fs.getFileContent(path);
        if (content != null) return content;
      }
    }
    return null;
  }

  public function getFileBytes(path:String):Null<Bytes>
  {
    for (fs in fileSystems)
    {
      if (fs.exists(path))
      {
        var bytes = fs.getFileBytes(path);
        if (bytes != null) return bytes;
      }
    }
    return null;
  }

  public function scanMods(?apiVersionRule:VersionRule):Array<ModMetadata>
  {
    var result:Array<ModMetadata> = [];
    var seenDirs:Map<String, Bool> = new Map();
    for (fs in fileSystems)
    {
      var mods = fs.scanMods(apiVersionRule);
      if (mods == null) continue;
      for (meta in mods)
      {
        if (meta.dirName != null && seenDirs.exists(meta.dirName)) continue;
        if (meta.dirName != null) seenDirs.set(meta.dirName, true);
        result.push(meta);
      }
    }
    return result;
  }

  public function getMetadataByDir(dir:String, ?origin:PolymodErrorOrigin):Null<ModMetadata>
  {
    for (i in 0...fileSystems.length)
    {
      var fs = fileSystems[i];
      var fullPath = '${modRoots[i]}/$dir';
      if (!fs.exists(fullPath)) continue;
      var meta = fs.getMetadataByDir(dir, origin);
      if (meta != null) return meta;
    }
    return null;
  }

  public function getMetadataById(modId:String, ?origin:PolymodErrorOrigin):Null<ModMetadata>
  {
    for (fs in fileSystems)
    {
      var meta = fs.getMetadataById(modId, origin);
      if (meta != null) return meta;
    }
    return null;
  }
}
