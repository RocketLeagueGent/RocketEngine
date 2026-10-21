package source; // Yeah, I know...

import sys.FileSystem;
import sys.io.File;

using StringTools;
using tools.AnsiUtil;

/**
 * A script which executes after the game is built.
 */
class Postbuild
{
  static inline final BUILD_TIME_FILE:String = '.build_time';
  static inline final MODS_README_SOURCE:String = 'templates/mods/README.txt';

  static function main():Void
  {
    printBuildTime();
    ensureModsFolders();
  }

  /**
   * Ensure every built target has a `mods` folder with a README,
   * so players (and web hosts) immediately see where to drop mods.
   */
  static function ensureModsFolders():Void
  {
    if (!FileSystem.exists(MODS_README_SOURCE) || !FileSystem.isDirectory("export")) return;

    for (config in FileSystem.readDirectory("export"))
    {
      var configPath = 'export/$config';
      if (!FileSystem.isDirectory(configPath)) continue;

      for (platform in FileSystem.readDirectory(configPath))
      {
        var binPath = '$configPath/$platform/bin';
        if (!FileSystem.exists(binPath) || !FileSystem.isDirectory(binPath)) continue;

        var modsPath = '$binPath/mods';
        if (!FileSystem.exists(modsPath)) FileSystem.createDirectory(modsPath);

        var readmePath = '$modsPath/README.txt';
        if (!FileSystem.exists(readmePath)) File.copy(MODS_README_SOURCE, readmePath);
      }
    }
  }

  static function printBuildTime():Void
  {
    // get buildEnd before fs operations since they are blocking
    var end:Float = Sys.time();
    if (FileSystem.exists(BUILD_TIME_FILE))
    {
      var fi:sys.io.FileInput = File.read(BUILD_TIME_FILE);
      var start:Float = fi.readDouble();
      fi.close();

      sys.FileSystem.deleteFile(BUILD_TIME_FILE);

      Sys.println(' INFO '.info() + ' Build took: ${format(end - start)}');
    }
  }

  static function format(time:Float, decimals:Int = 1):String
  {
    var units = [{name: 'day', secs: 86400}, {name: 'hour', secs: 3600}, {name: 'minute', secs: 60}, {name: 'second', secs: 1}];

    var parts:Array<String> = [];
    var remaining:Float = time;
    var factor = Math.pow(10, decimals); // compute once because the old code was computing it twice.

    for (u in units)
    {
      var value:Float = (u.name == 'second') ? Math.round(remaining * factor) / factor : Math.floor(remaining / u.secs);

      if (u.name != 'second') remaining %= u.secs;

      if (value > 0 || (u.name == 'second' && parts.length == 0)) parts.push('${value} ${u.name}${value == 1 ? "" : "s"}');
    }

    return parts.join(' ');
  }
}
