package funkin.modding;

import funkin.data.song.SongData.SongChartData;
import funkin.data.song.SongData.SongEventData;
import funkin.data.song.SongData.SongMetadata;
import funkin.data.song.importer.FNFLegacyData;
import funkin.data.song.importer.FNFLegacyImporter;
import funkin.data.stage.StageData;
import funkin.data.character.CharacterData;
import funkin.data.character.CharacterData.CharacterRenderType;
import funkin.data.animation.AnimationData;
import funkin.play.song.Song;
import funkin.util.Constants;
import funkin.util.FileUtil;
import hxjsonast.Json;
import hxjsonast.Json.JObjectField;
import hxjsonast.Json.JsonValue;

using StringTools;

/**
 * Metadata describing a Psych Engine format mod discovered in the mods folder.
 *
 * Psych mods are plain folders WITHOUT a `_polymod_meta.json` (that manifest marks a
 * V-Slice mod, which Polymod already handles). Psych mods use `pack.json` for optional
 * metadata and ship content in Psych's folder layout:
 *
 * ```
 * mods/<id>/pack.json
 * mods/<id>/songs/<song>/Inst.ogg         (+ Voices.ogg)
 * mods/<id>/data/<song>/<song>-<diff>.json
 * mods/<id>/characters/<char>.json
 * mods/<id>/stages/<stage>.json
 * mods/<id>/scripts/*.lua|*.hx            (runs everywhere)
 * mods/<id>/songs/<song>/*.lua|*.hx       (runs for that song only)
 * ```
 */
typedef PsychModMetadata =
{
  var id:String;
  var title:String;
  var description:String;
  var runsGlobally:Bool;
  var rootPath:String;
  var songs:Array<String>;
  var characters:Array<String>;
  var stages:Array<String>;
  var scripts:Array<String>;
}

/**
 * One line of Psych's `mods/modsList.txt`: the mod folder name plus whether
 * it is enabled. Disabled entries are stored on disk with a `;` prefix.
 */
typedef ModsListEntry =
{
  var name:String;
  var enabled:Bool;
}

/**
 * Discovers and indexes Psych Engine 1.0.x mods living in the same mods folder as
 * V-Slice mods, so Psych content can be surfaced (Freeplay songs, characters, stages)
 * without going through Polymod, which cannot load folders that lack a manifest.
 *
 * Mirrors Psych's `backend/Mods.hx` folder rules.
 */
class PsychModHandler
{
  /**
   * Folders inside the mods ROOT that are shared content rather than mods.
   * Matches Psych's `Mods.ignoreModFolders`.
   */
  public static final IGNORED_FOLDERS:Array<String> = [
    'characters', 'custom_events', 'custom_notetypes', 'data', 'songs', 'music', 'sounds', 'shaders', 'videos',
    'images', 'stages', 'weeks', 'fonts', 'scripts', 'achievements'
  ];

  /** Content folders that mark a directory as containing Psych-style files. */
  static final PSYCH_CONTENT_MARKERS:Array<String> = [
    'songs', 'data', 'characters', 'stages', 'scripts', 'weeks', 'custom_events', 'custom_notetypes', 'images'
  ];

  static final AUDIO_EXTENSIONS:Array<String> = ['ogg', 'mp3', 'wav'];

  /** All successfully indexed Psych mods, in scan order. */
  public static var loadedMods:Array<PsychModMetadata> = [];

  /** Normalized song id -> folder containing `<song>-<diff>.json` charts. */
  public static var chartDirs:Map<String, String> = [];

  /** Normalized song id -> folder containing `Inst.*`/`Voices.*` audio. */
  public static var audioDirs:Map<String, String> = [];

  /** Normalized song id -> absolute path of the owning mod folder. */
  public static var songMods:Map<String, String> = [];

  /** Normalized song id -> script files inside `songs/<song>/`. */
  public static var songScripts:Map<String, Array<String>> = [];

  /** Normalized song ids in scan order (stable for list UIs). */
  public static var allSongIds:Array<String> = [];

  /**
   * Song ids actually inserted into `SongRegistry.entries`. A V-Slice registry
   * entry may shadow a Psych song with the same id; only these ids should get
   * lazy chart loading via `ensureChartData`.
   */
  public static var registeredSongIds:Map<String, Bool> = [];

  /** Per-session chart load tracking: song id -> difficulties parsed by `ensureChartData`. */
  static var loadedChartDiffs:Map<String, Array<String>> = [];

  /** Normalized character id -> absolute path of its `.json` definition. */
  public static var characterFiles:Map<String, String> = [];

  /** Normalized stage id -> absolute path of its `.json` definition. */
  public static var stageFiles:Map<String, String> = [];

  /** Scripts inside `scripts/` that run everywhere (Psych global scripts). */
  public static var globalScripts:Array<String> = [];

  /** Companion stage scripts: `stages/<stageId>.lua`, keyed by normalized stage id. */
  public static var stageScripts:Map<String, Array<String>> = [];

  /** Path of Psych's `modsList.txt` inside the primary mods root. */
  static function modsListPath():String
  {
    return '${PolymodHandler.getModFolder()}/modsList.txt';
  }

  /**
   * Read `mods/modsList.txt` in Psych's format: one folder name per line,
   * disabled mods prefixed with `;`. A missing file yields an empty list
   * (every installed mod counts as enabled).
   */
  public static function readModsList():Array<ModsListEntry>
  {
    #if sys
    try
    {
      var path:String = modsListPath();
      if (!safeFileExists(path)) return [];

      var result:Array<ModsListEntry> = [];
      for (rawLine in sys.io.File.getContent(path).split('\n'))
      {
        var line:String = rawLine.trim();
        if (line.length == 0) continue;
        if (line.startsWith(';'))
        {
          var disabledName:String = line.substr(1).trim();
          if (disabledName.length > 0) result.push({name: disabledName, enabled: false});
        }
        else
          result.push({name: line, enabled: true});
      }
      return result;
    }
    catch (e:Dynamic)
    {
      return [];
    }
    #else
    return [];
    #end
  }

  /**
   * Rewrite `mods/modsList.txt` from the given entries (Psych's on-disk format).
   */
  public static function writeModsList(entries:Array<ModsListEntry>):Void
  {
    #if sys
    try
    {
      FileUtil.createDirIfNotExists(PolymodHandler.getModFolder());
      var lines:Array<String> = [for (entry in entries) entry.enabled ? entry.name : ';${entry.name}'];
      sys.io.File.saveContent(modsListPath(), lines.join('\n') + '\n');
    }
    catch (e:Dynamic)
    {
      trace('PsychModHandler: failed to write modsList.txt: $e');
    }
    #end
  }

  /**
   * Enable or disable a Psych mod by folder name, persisting `modsList.txt`.
   * Unknown folders are appended so newly imported mods become explicit entries.
   */
  public static function setModEnabled(folderName:String, enabled:Bool):Void
  {
    var entries:Array<ModsListEntry> = readModsList();
    var found:Bool = false;
    for (entry in entries)
    {
      if (entry.name == folderName)
      {
        entry.enabled = enabled;
        found = true;
      }
    }
    if (!found) entries.push({name: folderName, enabled: enabled});
    writeModsList(entries);
  }

  /**
   * Scan the mods folder(s) for Psych Engine format mods.
   * Safe to call multiple times (e.g. on hot reload); replaces the previous index.
   */
  public static function scanMods():Void
  {
    // Psych mod folders change loose/FS-visible assets — drop memoized lists.
    funkin.Assets.invalidateListCache();

    loadedMods = [];
    chartDirs = [];
    audioDirs = [];
    songMods = [];
    songScripts = [];
    allSongIds = [];
    characterFiles = [];
    stageFiles = [];
    globalScripts = [];
    stageScripts = [];

    // Psych's modsList.txt: disabled mods are skipped; enabled order = precedence.
    var listPos:Map<String, Int> = [];
    var disabled:Map<String, Bool> = [];
    var modsList:Array<ModsListEntry> = readModsList();
    for (i in 0...modsList.length)
    {
      var listEntry:ModsListEntry = modsList[i];
      if (!listEntry.enabled) disabled.set(listEntry.name, true);
      else if (!listPos.exists(listEntry.name)) listPos.set(listEntry.name, i);
    }

    var candidates:Array<{name:String, path:String, order:Int}> = [];
    for (root in getModRoots())
    {
      for (entry in safeReadDir(root))
      {
        var modPath:String = '$root/$entry';
        if (!safeIsDirectory(modPath)) continue;
        if (IGNORED_FOLDERS.contains(entry.toLowerCase())) continue;
        if (disabled.exists(entry)) continue;

        // V-Slice mods carry a Polymod manifest; those belong to Polymod, not us.
        if (safeFileExists('$modPath/_polymod_meta.json')) continue;
        if (!looksLikePsychMod(modPath)) continue;

        candidates.push({name: entry, path: modPath, order: listPos.exists(entry) ? listPos.get(entry) : 0x3FFFFFFF});
      }
    }

    candidates.sort(function(a:{name:String, path:String, order:Int}, b:{name:String, path:String, order:Int}):Int
    {
      if (a.order != b.order) return a.order - b.order;
      return a.name < b.name ? -1 : 1;
    });

    for (candidate in candidates)
    {
      var meta:Null<PsychModMetadata> = indexMod(candidate.name, candidate.path);
      if (meta != null) loadedMods.push(meta);
    }

    trace('PsychModHandler: indexed ${loadedMods.length} Psych mod(s) with ${allSongIds.length} song(s), '
      + '${countKeys(characterFiles)} character(s), ${countKeys(stageFiles)} stage(s), ${globalScripts.length} script(s).');
  }

  /**
   * Every Psych-style folder on disk, INCLUDING disabled mods, for menu UIs.
   * Unlike `scanMods` this indexes no content (disabled mods must stay
   * unindexed); name/description come from `pack.json` when present.
   */
  public static function listInstalledMods():Array<PsychModMetadata>
  {
    var result:Array<PsychModMetadata> = [];
    #if sys
    for (root in getModRoots())
    {
      for (entry in safeReadDir(root))
      {
        var modPath:String = '$root/$entry';
        if (!safeIsDirectory(modPath)) continue;
        if (IGNORED_FOLDERS.contains(entry.toLowerCase())) continue;
        if (safeFileExists('$modPath/_polymod_meta.json')) continue;
        if (!looksLikePsychMod(modPath)) continue;

        var title:String = entry;
        var description:String = '';
        var runsGlobally:Bool = false;
        var packPath:String = '$modPath/pack.json';
        if (safeFileExists(packPath))
        {
          var pack:Null<Dynamic> = safeReadJson(packPath);
          if (pack != null)
          {
            if (pack.name != null) title = Std.string(pack.name);
            if (pack.description != null) description = Std.string(pack.description);
            if (pack.runsGlobally != null) runsGlobally = pack.runsGlobally == true;
          }
        }

        result.push({
          id: entry,
          title: title,
          description: description,
          runsGlobally: runsGlobally,
          rootPath: modPath,
          songs: [],
          characters: [],
          stages: [],
          scripts: []
        });
      }
    }
    result.sort(function(a:PsychModMetadata, b:PsychModMetadata):Int
    {
      if (a.id == b.id) return 0;
      return a.id < b.id ? -1 : 1;
    });
    #end
    return result;
  }

  public static function hasMods():Bool
  {
    return loadedMods.length > 0;
  }

  /**
   * Build registry entries for every indexed Psych Engine song.
   *
   * BOOT COST MUST STAY METADATA-ONLY: only ONE chart file per song (the
   * smallest on disk) is parsed, and only to migrate `SongMetadata`. Chart
   * notes are parsed lazily by `ensureChartData()` the first time the song is
   * played or opened in an editor — parsing every difficulty eagerly at boot
   * cost 63s for an 8-song modpack containing a 42MB joke chart.
   * Songs whose metadata can't be read from any chart file are skipped
   * (with a trace) so one bad chart can't block the rest.
   * @return Songs ready to insert into `SongRegistry.entries`.
   */
  public static function buildSongEntries():Array<Song>
  {
    loadedChartDiffs.clear();
    var result:Array<Song> = [];

    for (songId in allSongIds)
    {
      try
      {
        var diffs:Array<String> = listChartDifficulties(songId);
        if (diffs.length == 0) continue;

        // Default difficulties first, then custom ones alphabetically.
        diffs.sort(function(a:String, b:String):Int
        {
          var ia:Int = Constants.DEFAULT_DIFFICULTY_LIST.indexOf(a);
          var ib:Int = Constants.DEFAULT_DIFFICULTY_LIST.indexOf(b);
          if (ia == -1) ia = Constants.DEFAULT_DIFFICULTY_LIST.length * 10;
          if (ib == -1) ib = Constants.DEFAULT_DIFFICULTY_LIST.length * 10;
          if (ia != ib) return ia - ib;
          return a < b ? -1 : 1;
        });

        // Every chart file carries the metadata; parse the SMALLEST one so boot
        // cost tracks metadata size, not the full chart set. Candidates fall
        // back to the next smallest only when a file fails to parse.
        var candidates:Array<{path:String, size:Int}> = [];
        for (diff in diffs)
        {
          var chartPath:Null<String> = getChartPath(songId, diff);
          if (chartPath != null) candidates.push({path: chartPath, size: safeFileSize(chartPath)});
        }
        if (candidates.length == 0) continue;
        candidates.sort(function(a:{path:String, size:Int}, b:{path:String, size:Int}):Int
        {
          if (a.size < 0) return 1;
          if (b.size < 0) return -1;
          return a.size - b.size;
        });

        var metadata:Null<SongMetadata> = null;
        for (candidate in candidates)
        {
          try
          {
            var raw:Null<String> = FileUtil.readStringFromPath(candidate.path);
            if (raw == null || raw.length == 0) continue;

            var legacy:Null<FNFLegacyData> = parseChartRaw(raw, candidate.path);
            if (legacy == null)
            {
              trace('PsychModHandler: failed to parse chart "${candidate.path}" (not Legacy-wrapped and not Psych-flat).');
              continue;
            }

            metadata = FNFLegacyImporter.migrateMetadata(legacy, diffs[0]);
            break;
          }
          catch (e:Dynamic)
          {
            trace('PsychModHandler: failed to read metadata from "${candidate.path}": $e');
            continue;
          }
        }
        if (metadata == null) continue;

        metadata.playData.difficulties = diffs;

        // No chart data here: notes load lazily via ensureChartData().
        result.push(Song.buildRaw(songId, [metadata], Constants.DEFAULT_VARIATION, [], false, false));
      }
      catch (e:Dynamic)
      {
        trace('PsychModHandler: failed to register song ($songId): $e');
        continue;
      }
    }

    return result;
  }

  /**
   * Whether a song id was registered from a Psych mod (and not shadowed by a
   * V-Slice registry entry carrying the same id).
   */
  public static function hasSong(songId:String):Bool
  {
    return registeredSongIds.exists(normalizeId(songId));
  }

  /**
   * Forget per-session registration and chart-load state (called on registry reload).
   */
  public static function resetSongLoadState():Void
  {
    registeredSongIds.clear();
    loadedChartDiffs.clear();
  }

  /**
   * Parse Psych chart files on demand and attach them to a Song.
   *
   * `buildSongEntries` registers only metadata at boot; this performs the full
   * difficulty/chart merge the first time a song is played or opened in an
   * editor, mirroring the V-Slice lazy `parseEntryChartData` design. Already
   * parsed difficulties are tracked, so repeat calls are free.
   * @param song Registry song to attach chart data to.
   * @param onlyDiff Load only this difficulty (the play path: a 42MB chart
   *                 costs only what the selected difficulty costs); null loads
   *                 every difficulty (the editor path, which needs them all).
   * @return True when new chart data was attached.
   */
  public static function ensureChartData(song:Song, ?onlyDiff:String):Bool
  {
    var songId:String = normalizeId(song.id);
    if (!registeredSongIds.exists(songId)) return false;

    var loaded:Null<Array<String>> = loadedChartDiffs.get(songId);
    if (loaded == null)
    {
      loaded = [];
      loadedChartDiffs.set(songId, loaded);
    }

    var diffs:Array<String> = listChartDifficulties(songId);
    if (diffs.length == 0) return false;

    var wanted:Array<String> = [];
    if (onlyDiff != null)
    {
      // Fabricated difficulties (e.g. story-mode "erect") still resolve to the
      // base `<song>.json` through getChartPath's fallback.
      var lc:String = onlyDiff.toLowerCase().trim();
      if (!loaded.contains(lc)) wanted.push(lc);
    }
    else
    {
      for (diff in diffs)
      {
        if (!loaded.contains(diff)) wanted.push(diff);
      }
    }
    if (wanted.length == 0) return false;

    var chart:Null<SongChartData> = null;
    var loadedAny:Bool = false;

    for (diff in wanted)
    {
      var chartPath:Null<String> = getChartPath(songId, diff);
      if (chartPath == null) continue;

      var raw:Null<String> = FileUtil.readStringFromPath(chartPath);
      if (raw == null || raw.length == 0) continue;

      var legacy:Null<FNFLegacyData> = parseChartRaw(raw, chartPath);
      if (legacy == null)
      {
        trace('PsychModHandler: failed to parse chart "$chartPath" (not Legacy-wrapped and not Psych-flat).');
        continue;
      }

      var parsedChart:SongChartData = FNFLegacyImporter.migrateChartData(legacy, diff);

      if (chart == null)
      {
        chart = parsedChart;
      }
      else
      {
        // Merge additional difficulty files into the shared chart data.
        for (k => v in parsedChart.notes) chart.notes.set(k, v);
        for (k => v in parsedChart.scrollSpeed) chart.scrollSpeed.set(k, v);
        if (chart.events.length == 0) chart.events = parsedChart.events;
      }

      loaded.push(diff);
      loadedAny = true;
    }

    if (!loadedAny || chart == null) return false;

    // Merge Psych events.json (separate file, nested format) into the chart's events.
    var psychEvents:Array<SongEventData> = loadChartEvents(songId);
    if (psychEvents.length > 0)
    {
      chart.events = chart.events.concat(psychEvents);
    }

    @:privateAccess song.applyChartData(chart, Constants.DEFAULT_VARIATION);
    return true;
  }

  /** Size of a file in bytes, or -1 when unavailable (e.g. non-sys targets). */
  static function safeFileSize(path:String):Int
  {
    #if sys
    try
    {
      return sys.FileSystem.stat(path).size;
    }
    catch (e:Dynamic)
    {
      return -1;
    }
    #else
    return -1;
    #end
  }

  /**
   * Resolve a relative Psych-style key (`songs/x/Inst.ogg`, `characters/bf.json`, ...)
   * against the Psych mods folder, mirroring `Paths.modFolders()` lookup order:
   * current mod, then global mods, then every mod, then the mods root itself.
   * @return An absolute path, or null if no mod provides the key.
   */
  public static function resolve(key:String):Null<String>
  {
    #if sys
    var roots:Array<String> = [];
    if (currentModDirectory != null && currentModDirectory != '') roots.push(currentModDirectory);
    for (mod in loadedMods)
    {
      if (mod.runsGlobally && !roots.contains(mod.id)) roots.push(mod.id);
    }
    for (mod in loadedMods)
    {
      if (!roots.contains(mod.id)) roots.push(mod.id);
    }

    for (root in getModRoots())
    {
      for (modId in roots)
      {
        var candidate:String = '$root/$modId/$key';
        if (safeFileExists(candidate) || safeIsDirectory(candidate)) return candidate;
      }
      var loose:String = '$root/$key';
      if (safeFileExists(loose)) return loose;
    }
    #end

    return null;
  }

  /** The mod whose content should resolve first (mirrors Psych's `Mods.currentModDirectory`). */
  public static var currentModDirectory:String = '';

  public static function getModForSong(songId:String):Null<String>
  {
    return songMods.get(normalizeId(songId));
  }

  /**
   * The mod ID (folder name) owning a song, suitable for `currentModDirectory`.
   * @return Mod id, or null when the song isn't from a Psych mod.
   */
  public static function getModIdForSong(songId:String):Null<String>
  {
    var modRoot:Null<String> = getModForSong(songId);
    if (modRoot == null) return null;
    return haxe.io.Path.withoutDirectory(modRoot);
  }

  /**
   * Locate a chart file for a song, e.g. `data/bopeebo/bopeebo-hard.json`.
   * Falls back to `<song>.json` (Psych's default-difficulty naming) when no
   * difficulty-suffixed file exists.
   * @return An absolute path, or null if this engine has no chart for the song.
   */
  public static function getChartPath(songId:String, difficulty:String):Null<String>
  {
    var dir:Null<String> = chartDirs.get(normalizeId(songId));
    if (dir == null) return null;

    var lcId:String = normalizeId(songId);
    var lcDiff:String = difficulty.toLowerCase().trim();
    for (file in safeReadDir(dir))
    {
      var lc:String = file.toLowerCase();
      if (lc == '$lcId-$lcDiff.json') return '$dir/$file';
    }
    for (file in safeReadDir(dir))
    {
      var lc:String = file.toLowerCase();
      if (lc == '$lcId.json') return '$dir/$file';
    }
    return null;
  }

  /** List the difficulty suffixes found on disk for a song (e.g. easy, normal, hard). */
  public static function listChartDifficulties(songId:String):Array<String>
  {
    var result:Array<String> = [];
    var dir:Null<String> = chartDirs.get(normalizeId(songId));
    if (dir == null) return result;

    var lcId:String = normalizeId(songId);
    for (file in safeReadDir(dir))
    {
      var lc:String = file.toLowerCase();
      if (!lc.endsWith('.json') || !lc.startsWith(lcId)) continue;
      var diff:String = lc.substr(lcId.length, lc.length - lcId.length - 5);
      if (diff.startsWith('-')) diff = diff.substr(1);
      if (diff == '') diff = 'normal';
      if (!result.contains(diff)) result.push(diff);
    }
    return result;
  }

  /** Locate `Inst.*` audio for a song inside `songs/<song>/`. Null if absent. */
  public static function getInstPath(songId:String):Null<String>
  {
    return findAudio(songId, 'inst');
  }

  /** Locate `Voices.*` audio for a song inside `songs/<song>/`. Null if absent. */
  public static function getVoicesPath(songId:String):Null<String>
  {
    return findAudio(songId, 'voices');
  }

  /**
   * Load and parse a Psych chart's `events.json` (sibling of the chart files).
   *
   * Psych stores song events separately from the chart in `data/<song>/events.json`,
   * using a nested format: `[[time, [[name, value1, value2], ...]], ...]`.
   * @return Converted SongEventData list, or empty when the file is absent/invalid.
   */
  static function loadChartEvents(songId:String):Array<SongEventData>
  {
    var result:Array<SongEventData> = [];

    var dir:Null<String> = chartDirs.get(normalizeId(songId));
    if (dir == null) return result;

    var eventsPath:String = '$dir/events.json';
    if (!safeFileExists(eventsPath)) return result;

    var json:Null<Dynamic> = safeReadJson(eventsPath);
    if (json == null) return result;

    try
    {
      var eventsArr:Null<Array<Dynamic>> = Reflect.field(json, 'events');
      if (eventsArr == null) return result;

      for (entry in eventsArr)
      {
        var pair:Array<Dynamic> = cast entry;
        if (pair == null || pair.length < 2) continue;

        var time:Float = pair[0];
        var eventList:Array<Dynamic> = cast pair[1];
        if (eventList == null) continue;

        for (ev in eventList)
        {
          var evArr:Array<Dynamic> = cast ev;
          if (evArr == null || evArr.length < 1) continue;

          var name:String = Std.string(evArr[0]);
          var v1:String = evArr.length > 1 && evArr[1] != null ? Std.string(evArr[1]) : '';
          var v2:String = evArr.length > 2 && evArr[2] != null ? Std.string(evArr[2]) : '';
          result.push(new SongEventData(time, name, {value1: v1, value2: v2}));
        }
      }
    }
    catch (e:Dynamic)
    {
      trace('PsychModHandler: failed to parse events.json for "$songId": $e');
    }

    if (result.length > 0) trace('PsychModHandler: merged ${result.length} event(s) from events.json for "$songId".');

    return result;
  }

  /**
   * Resolve an engine-style audio request (`Inst`, `Voices`, `Voices-bf`, `Inst-erect`, ...)
   * against a Psych mod's `songs/<song>/` folder.
   *
   * Only an EXACT (case-insensitive) filename-stem match counts. Deliberately no fallback
   * to the unsuffixed file: `Song.buildPlayerVoiceList()` probes `Assets.exists(Paths.voices(id, '-bf'))`
   * and strips suffixes while the probe fails. If a missing `-bf` resolved to `Voices.ogg`,
   * both the player and opponent voice lists would resolve to the same file and it would
   * play twice.
   *
   * @param songId   Song id (normalized like Psych's `formatToSongPath`).
   * @param baseName Requested file stem without extension, e.g. `Inst`, `Voices-bf`.
   * @return The full filesystem path, or null when this mod has no exact match (callers
   *         then fall through to the manifest path, preserving vanilla behavior).
   */
  public static function getAudioPath(songId:String, baseName:String):Null<String>
  {
    var dir:Null<String> = audioDirs.get(normalizeId(songId));
    if (dir == null) return null;

    var lcTarget:String = baseName.toLowerCase();
    for (file in safeReadDir(dir))
    {
      var lc:String = file.toLowerCase();
      var dot:Int = lc.lastIndexOf('.');
      if (dot == -1) continue;
      if (!AUDIO_EXTENSIONS.contains(lc.substr(dot + 1))) continue;
      if (lc.substr(0, dot) == lcTarget) return '$dir/$file';
    }
    return null;
  }

  public static function getCharacterPath(charId:String):Null<String>
  {
    return characterFiles.get(normalizeId(charId));
  }

  public static function getStagePath(stageId:String):Null<String>
  {
    return stageFiles.get(normalizeId(stageId));
  }

  /**
   * Convert a Psych Engine stage JSON file into a V-Slice `StageData`.
   * Psych stages store character positions and camera offsets at the root;
   * props (from `objects`) are not supported yet.
   * @return Converted StageData, or null when the file is missing/invalid.
   */
  public static function getStageData(stageId:String):Null<StageData>
  {
    var path:Null<String> = getStagePath(stageId);
    if (path == null)
    {
      trace('PsychModHandler: no stage file indexed for "$stageId" (${countKeys(stageFiles)} stage(s) indexed).');
      return null;
    }

    var json:Null<Dynamic> = safeReadJson(path);
    if (json == null)
    {
      trace('PsychModHandler: stage JSON unreadable at "$path".');
      return null;
    }

    try
    {
      var data:StageData = new StageData();
      data.name = stageId;
      data.psychCoordinates = true;
      data.cameraZoom = readFloatField(json, 'defaultZoom', 1.0);

      var bfPos:Null<Array<Dynamic>> = readPosField(json, 'boyfriend');
      if (bfPos != null) data.characters.bf.position = [bfPos[0], bfPos[1]];

      var dadPos:Null<Array<Dynamic>> = readPosField(json, 'opponent');
      if (dadPos != null) data.characters.dad.position = [dadPos[0], dadPos[1]];

      var gfPos:Null<Array<Dynamic>> = readPosField(json, 'girlfriend');
      if (gfPos != null) data.characters.gf.position = [gfPos[0], gfPos[1]];

      var bfCam:Null<Array<Dynamic>> = readPosField(json, 'camera_boyfriend');
      if (bfCam != null) data.characters.bf.cameraOffsets = [bfCam[0], bfCam[1]];

      var dadCam:Null<Array<Dynamic>> = readPosField(json, 'camera_opponent');
      if (dadCam != null) data.characters.dad.cameraOffsets = [dadCam[0], dadCam[1]];

      var gfCam:Null<Array<Dynamic>> = readPosField(json, 'camera_girlfriend');
      if (gfCam != null) data.characters.gf.cameraOffsets = [gfCam[0], gfCam[1]];

      for (charData in [data.characters.bf, data.characters.dad, data.characters.gf])
      {
        if (charData.scroll == null) charData.scroll = [1, 1];
        if (charData.alpha == null) charData.alpha = 1.0;
        if (charData.angle == null) charData.angle = 0.0;
      }

      return data;
    }
    catch (e:Dynamic)
    {
      trace('PsychModHandler: failed to convert stage "$stageId": $e');
      return null;
    }
  }

  /**
   * Convert a Psych Engine character JSON file into a V-Slice `CharacterData`.
   * Psych characters are always Sparrow atlas; `anim` becomes the V-Slice
   * animation name and `name` becomes the atlas frame prefix.
   * @return Converted CharacterData, or null when the file is missing/invalid.
   */
  public static function getCharacterData(charId:String):Null<CharacterData>
  {
    var path:Null<String> = getCharacterPath(charId);
    if (path == null) return null;

    var json:Null<Dynamic> = safeReadJson(path);
    if (json == null) return null;

    try
    {
      var data:CharacterData = {
        version: '1.0.0',
        name: charId,
        renderType: CharacterRenderType.Sparrow,
        assetPath: readStringField(json, 'image', ''),
        scale: readFloatField(json, 'scale', 1.0),
        healthIcon: null,
        death: null,
        offsets: null,
        cameraOffsets: [0, 0],
        isPixel: readBoolField(json, 'no_antialiasing', false),
        danceEvery: 1.0,
        singTime: readFloatField(json, 'sing_duration', 4.0),
        animations: [],
        startingAnimation: 'idle',
        flipX: readBoolField(json, 'flip_x', false),
        applyStageMatrix: false,
        atlasSettings: null
      };

      var pos:Null<Array<Dynamic>> = readPosField(json, 'position');
      if (pos != null) data.offsets = [pos[0], pos[1]];

      var camPos:Null<Array<Dynamic>> = readPosField(json, 'camera_position');
      if (camPos != null) data.cameraOffsets = [camPos[0], camPos[1]];

      var anims:Null<Array<Dynamic>> = Reflect.field(json, 'animations');
      if (anims != null)
      {
        for (a in anims)
        {
          var animName:String = readStringField(a, 'anim', '');
          if (animName == '') continue;

          var offsets:Null<Array<Dynamic>> = readPosField(a, 'offsets');
          var anim:AnimationData = {
            name: animName,
            prefix: readStringField(a, 'name', animName),
            offsets: offsets != null ? [offsets[0], offsets[1]] : [0, 0],
            looped: readBoolField(a, 'loop', false),
            frameRate: Std.int(readFloatField(a, 'fps', 24)),
            animType: 'framelabel',
            renderType: ''
          };
          data.animations.push(anim);
        }
      }

      return data;
    }
    catch (e:Dynamic)
    {
      trace('PsychModHandler: failed to convert character "$charId": $e');
      return null;
    }
  }

  static function readStringField(obj:Dynamic, field:String, fallback:String):String
  {
    var v:Dynamic = Reflect.field(obj, field);
    return v != null ? Std.string(v) : fallback;
  }

  static function readFloatField(obj:Dynamic, field:String, fallback:Float):Float
  {
    var v:Dynamic = Reflect.field(obj, field);
    return v != null ? Std.parseFloat(Std.string(v)) : fallback;
  }

  static function readBoolField(obj:Dynamic, field:String, fallback:Bool):Bool
  {
    var v:Dynamic = Reflect.field(obj, field);
    return v != null ? v == true : fallback;
  }

  static function readPosField(obj:Dynamic, field:String):Null<Array<Dynamic>>
  {
    var v:Dynamic = Reflect.field(obj, field);
    if (v == null) return null;
    var arr:Array<Dynamic> = cast v;
    if (arr == null || arr.length < 2) return null;
    return arr;
  }

  public static function getSongScripts(songId:String):Array<String>
  {
    var scripts:Null<Array<String>> = songScripts.get(normalizeId(songId));
    return scripts == null ? [] : scripts;
  }

  /** Normalize an id the way Psych's `Paths.formatToSongPath()` does. */
  public static function normalizeId(id:String):String
  {
    if (id == null) return '';
    return id.trim().toLowerCase().replace(' ', '-');
  }

  // ------------------------------------------------------------------ internals

  /**
   * Parse a chart file into the Legacy shape the importer expects.
   *
   * Psych 0.6+/1.0 charts are FLAT: `song` is the display-name string and
   * player/notes/bpm/speed/stage live at the JSON root. The FNF Legacy importer
   * requires a nested `{ "song": { ... } }` object, so flat Psych charts are
   * detected up front and re-wrapped in memory before parsing (a direct legacy
   * attempt would just print parse errors before failing). Legacy-wrapped
   * charts parse directly.
   *
   * The chart is string-parsed exactly ONCE into a JSON AST; the flat-chart
   * rewrap reuses the parsed nodes instead of re-serializing the whole chart,
   * which halves boot-time parsing for giant modpacks.
   * @return Parsed data, or null when the JSON matches neither format.
   */
  public static function parseChartRaw(raw:String, chartPath:String):Null<FNFLegacyData>
  {
    var ast:Json;
    try
    {
      ast = hxjsonast.Parser.parse(raw, chartPath);
    }
    catch (e:hxjsonast.Error)
    {
      // Malformed JSON: let the string parser produce the standard error report.
      return FNFLegacyImporter.parseLegacyDataRaw(raw, chartPath);
    }

    var wrapped:Null<Json> = wrapFlatPsychChartAst(ast);
    return FNFLegacyImporter.parseLegacyDataAst(wrapped ?? ast, raw, chartPath);
  }

  /**
   * Re-wrap a flat Psych chart in the nested `song` object the Legacy importer needs,
   * reusing the already-parsed AST nodes (no re-serialize).
   * @return The wrapped chart, or null when the AST is not a flat Psych chart.
   */
  static function wrapFlatPsychChartAst(ast:Json):Null<Json>
  {
    switch (ast.value)
    {
      case JObject(fields):
        var songNameValue:Null<Json> = null;
        var hasNotes:Bool = false;
        for (field in fields)
        {
          if (field.name == 'notes')
          {
            hasNotes = true;
          }
          else if (field.name == 'song')
          {
            switch (field.value.value)
            {
              case JString(_): songNameValue = field.value;
              default:
            }
          }
        }

        // Flat Psych chart: "song" is the song-name string, notes live at root.
        if (songNameValue == null || !hasNotes) return null;

        var songFields:Array<JObjectField> = [new JObjectField('song', songNameValue.pos, songNameValue)];
        appendChartField(fields, songFields, 'player1', null, new Json(JString('bf'), ast.pos));
        appendChartField(fields, songFields, 'player2', null, new Json(JString('dad'), ast.pos));
        appendChartField(fields, songFields, 'bpm', null, new Json(JNumber(Std.string(Constants.DEFAULT_BPM)), ast.pos));
        appendChartField(fields, songFields, 'speed', null, new Json(JNumber('1'), ast.pos));
        appendChartField(fields, songFields, 'stage', 'stageDefault');
        appendChartField(fields, songFields, 'gfVersion');
        appendChartField(fields, songFields, 'needsVoices');
        appendChartField(fields, songFields, 'notes');
        appendChartField(fields, songFields, 'events');
        appendChartField(fields, songFields, 'format');
        appendChartField(fields, songFields, 'disableNoteRGB');

        var wrappedSong:Json = new Json(JObject(songFields), ast.pos);
        return new Json(JObject([new JObjectField('song', ast.pos, wrappedSong)]), ast.pos);
      default:
        return null;
    }
  }

  static function appendChartField(rootFields:Array<JObjectField>, songFields:Array<JObjectField>, name:String, ?rename:String, ?fallback:Json):Void
  {
    for (field in rootFields)
    {
      if (field.name != name) continue;
      songFields.push(new JObjectField(rename ?? name, field.namePos, field.value));
      return;
    }
    if (fallback != null) songFields.push(new JObjectField(rename ?? name, fallback.pos, fallback));
  }

  static function looksLikePsychMod(modPath:String):Bool
  {
    if (safeFileExists('$modPath/pack.json')) return true;
    for (folder in PSYCH_CONTENT_MARKERS)
    {
      if (safeIsDirectory('$modPath/$folder')) return true;
    }
    return false;
  }

  static function indexMod(id:String, modPath:String):Null<PsychModMetadata>
  {
    var title:String = id;
    var description:String = '';
    var runsGlobally:Bool = false;

    var packPath:String = '$modPath/pack.json';
    if (safeFileExists(packPath))
    {
      var pack:Null<Dynamic> = safeReadJson(packPath);
      if (pack != null)
      {
        if (pack.name != null) title = Std.string(pack.name);
        if (pack.description != null) description = Std.string(pack.description);
        if (pack.runsGlobally != null) runsGlobally = pack.runsGlobally == true;
      }
    }

    var meta:PsychModMetadata = {
      id: id,
      title: title,
      description: description,
      runsGlobally: runsGlobally,
      rootPath: modPath,
      songs: [],
      characters: [],
      stages: [],
      scripts: []
    };

    // Audio-bearing song folders: songs/<song>/Inst.*
    for (songFolder in safeReadDir('$modPath/songs'))
    {
      var songPath:String = '$modPath/songs/$songFolder';
      if (!safeIsDirectory(songPath)) continue;
      var songId:String = normalizeId(songFolder);
      if (songId == '') continue;
      if (!hasAudioWithPrefix(songPath, 'inst')) continue;

      if (!meta.songs.contains(songId)) meta.songs.push(songId);
      if (!audioDirs.exists(songId)) audioDirs.set(songId, songPath);
      registerSong(songId, modPath);

      var scripts:Array<String> = [];
      for (file in safeReadDir(songPath))
      {
        var lc:String = file.toLowerCase();
        if (lc.endsWith('.lua') || lc.endsWith('.hx')) scripts.push('$songPath/$file');
      }
      if (scripts.length > 0 && !songScripts.exists(songId)) songScripts.set(songId, scripts);
    }

    // Chart-bearing song folders: data/<song>/<song>[-diff].json
    for (chartFolder in safeReadDir('$modPath/data'))
    {
      var chartPath:String = '$modPath/data/$chartFolder';
      if (!safeIsDirectory(chartPath)) continue;
      var songId:String = normalizeId(chartFolder);
      if (songId == '') continue;
      if (!hasChartFiles(chartPath, songId)) continue;

      if (!meta.songs.contains(songId)) meta.songs.push(songId);
      if (!chartDirs.exists(songId)) chartDirs.set(songId, chartPath);
      registerSong(songId, modPath);
      if (!audioDirs.exists(songId)) aliasAudioFromChart(songId, chartPath);

      var dataScripts:Array<String> = songScripts.exists(songId) ? songScripts.get(songId) : [];
      for (file in safeReadDir(chartPath))
      {
        var lc:String = file.toLowerCase();
        if (!lc.endsWith('.lua') && !lc.endsWith('.hx')) continue;
        var scriptPath:String = '$chartPath/$file';
        if (!dataScripts.contains(scriptPath)) dataScripts.push(scriptPath);
      }
      if (dataScripts.length > 0) songScripts.set(songId, dataScripts);
    }

    // Characters: characters/*.json
    for (file in safeReadDir('$modPath/characters'))
    {
      if (!file.toLowerCase().endsWith('.json')) continue;
      var charId:String = normalizeId(file.substr(0, file.length - 5));
      if (charId == '') continue;
      if (!characterFiles.exists(charId)) characterFiles.set(charId, '$modPath/characters/$file');
      if (!meta.characters.contains(charId)) meta.characters.push(charId);
    }

    // Stages: stages/*.json plus their companion scripts stages/*.lua
    for (file in safeReadDir('$modPath/stages'))
    {
      var lc:String = file.toLowerCase();
      if (lc.endsWith('.lua') || lc.endsWith('.hx'))
      {
        var scriptStageId:String = normalizeId(file.substr(0, file.length - 4));
        if (scriptStageId == '') continue;
        var scripts:Null<Array<String>> = stageScripts.get(scriptStageId);
        if (scripts == null)
        {
          scripts = [];
          stageScripts.set(scriptStageId, scripts);
        }
        var scriptPath:String = '$modPath/stages/$file';
        if (!scripts.contains(scriptPath)) scripts.push(scriptPath);
        continue;
      }
      if (!lc.endsWith('.json')) continue;
      var stageId:String = normalizeId(file.substr(0, file.length - 5));
      if (stageId == '') continue;
      if (!stageFiles.exists(stageId)) stageFiles.set(stageId, '$modPath/stages/$file');
      if (!meta.stages.contains(stageId)) meta.stages.push(stageId);
    }

    // Custom events: custom_events/*.lua (run globally in Psych)
    for (file in safeReadDir('$modPath/custom_events'))
    {
      var lc:String = file.toLowerCase();
      if (lc.endsWith('.lua') || lc.endsWith('.hx')) meta.scripts.push('$modPath/custom_events/$file');
    }

    // Global scripts: scripts/*.lua|*.hx
    for (file in safeReadDir('$modPath/scripts'))
    {
      var lc:String = file.toLowerCase();
      if (lc.endsWith('.lua') || lc.endsWith('.hx')) meta.scripts.push('$modPath/scripts/$file');
    }
    globalScripts = globalScripts.concat(meta.scripts);

    return meta;
  }

  static function registerSong(songId:String, modRoot:String):Void
  {
    if (!songMods.exists(songId))
    {
      songMods.set(songId, modRoot);
      allSongIds.push(songId);
    }
    else if (songMods.get(songId) != modRoot)
    {
      trace('PsychModHandler: duplicate song id "$songId" in "$modRoot" '
        + 'conflicts with "${songMods.get(songId)}", keeping the first one.');
    }
  }

  static function hasChartFiles(dir:String, songId:String):Bool
  {
    var lcId:String = songId.toLowerCase();
    for (file in safeReadDir(dir))
    {
      var lc:String = file.toLowerCase();
      if (!lc.endsWith('.json')) continue;
      if (lc == '$lcId.json' || lc.startsWith('$lcId-')) return true;
    }
    return false;
  }

  /**
   * Point a chart's song id at its audio folder when that folder is named by the chart's
   * inner `song` display name instead of the chart folder name (Psych resolves audio via
   * `SONG.song`, so both names are in use across mods).
   */
  static function aliasAudioFromChart(songId:String, chartPath:String):Void
  {
    for (file in safeReadDir(chartPath))
    {
      if (!file.toLowerCase().endsWith('.json')) continue;
      var json:Null<Dynamic> = safeReadJson('$chartPath/$file');
      if (json == null) continue;
      var inner:Null<Dynamic> = Reflect.field(json, 'song');
      var name:Null<String> = null;
      if (Std.isOfType(inner, String)) name = inner;
      else if (inner != null) name = Reflect.field(inner, 'song');
      if (name == null) continue;
      var dir:Null<String> = audioDirs.get(normalizeId(name));
      if (dir != null)
      {
        audioDirs.set(songId, dir);
        return;
      }
    }
  }

  static function findAudio(songId:String, prefix:String):Null<String>
  {
    var dir:Null<String> = audioDirs.get(normalizeId(songId));
    if (dir == null) return null;

    for (ext in AUDIO_EXTENSIONS)
    {
      var candidate:String = '$dir/${prefix.charAt(0).toUpperCase()}${prefix.substr(1)}.$ext';
      if (safeFileExists(candidate)) return candidate;
    }

    // Fall back to a case-insensitive prefix scan (e.g. `inst-erect.ogg`).
    for (file in safeReadDir(dir))
    {
      var lc:String = file.toLowerCase();
      if (!lc.startsWith(prefix)) continue;
      var dot:Int = lc.lastIndexOf('.');
      if (dot == -1) continue;
      if (AUDIO_EXTENSIONS.contains(lc.substr(dot + 1))) return '$dir/$file';
    }
    return null;
  }

  static function hasAudioWithPrefix(dir:String, prefix:String):Bool
  {
    return findAudioInDir(dir, prefix) != null;
  }

  static function findAudioInDir(dir:String, prefix:String):Null<String>
  {
    for (file in safeReadDir(dir))
    {
      var lc:String = file.toLowerCase();
      if (!lc.startsWith(prefix)) continue;
      var dot:Int = lc.lastIndexOf('.');
      if (dot == -1) continue;
      if (AUDIO_EXTENSIONS.contains(lc.substr(dot + 1))) return '$dir/$file';
    }
    return null;
  }

  /**
   * The mods root(s) to scan. Uses the same folder as Polymod (so one mods folder
   * holds both formats) plus a plain `mods` folder next to the executable, which is
   * where Psych players expect to drop content.
   */
  static function getModRoots():Array<String>
  {
    var roots:Array<String> = [];
    var official:String = PolymodHandler.getModFolder();
    if (safeIsDirectory(official)) roots.push(official);
    if (official != 'mods' && safeIsDirectory('mods')) roots.push('mods');
    return roots;
  }

  static function countKeys(map:Map<String, String>):Int
  {
    var count:Int = 0;
    for (_ in map.keys()) count++;
    return count;
  }

  static function safeReadDir(path:String):Array<String>
  {
    #if sys
    try
    {
      return FileUtil.directoryExists(path) ? FileUtil.readDir(path) : [];
    }
    catch (e:Dynamic)
    {
      return [];
    }
    #else
    return [];
    #end
  }

  static function safeIsDirectory(path:String):Bool
  {
    #if sys
    try
    {
      return FileUtil.directoryExists(path);
    }
    catch (e:Dynamic)
    {
      return false;
    }
    #else
    return false;
    #end
  }

  static function safeFileExists(path:String):Bool
  {
    #if sys
    try
    {
      return FileUtil.fileExists(path);
    }
    catch (e:Dynamic)
    {
      return false;
    }
    #else
    return false;
    #end
  }

  static function safeReadJson(path:String):Null<Dynamic>
  {
    #if sys
    try
    {
      return FileUtil.readJSONFromPath(path);
    }
    catch (e:Dynamic)
    {
      trace('PsychModHandler: failed to parse "$path": $e');
      return null;
    }
    #else
    return null;
    #end
  }
}
