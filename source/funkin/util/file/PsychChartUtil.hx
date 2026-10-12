package funkin.util.file;

#if sys
import funkin.Conductor;
import funkin.audio.FunkinSound;
import funkin.data.song.SongData.SongChartData;
import funkin.data.song.SongData.SongEventData;
import funkin.data.song.SongData.SongMetadata;
import funkin.data.song.SongData.SongNoteData;
import funkin.data.song.importer.FNFLegacyData;
import funkin.data.song.importer.FNFLegacyImporter;
import funkin.modding.PsychModHandler;
import funkin.play.song.Song;
import funkin.util.Constants;
import funkin.util.FileUtil;
import funkin.util.assets.SoundUtil;
import haxe.io.Bytes;
import haxe.zip.Entry;

using StringTools;

/**
 * Utility functions for interacting with `.psychchart` files.
 *
 * A `.psychchart` is a zip archive mirroring Psych Engine's folder layout:
 * ```
 * <songId>.psychchart
 *   data/<songId>/<songId>-<diff>.json   (Psych chart files)
 *   data/<songId>/events.json             (optional nested events)
 *   songs/<songId>/Inst.ogg               (optional instrumental)
 *   songs/<songId>/Voices.ogg             (optional vocals)
 * ```
 */
@:nullSafety
class PsychChartUtil
{
  static final AUDIO_EXTENSIONS:Array<String> = ['ogg', 'mp3', 'wav'];

  /**
   * Load a song from a `.psychchart` file path.
   * @param path Absolute file path to the `.psychchart`.
   */
  public static function loadSongFromPsychChartPath(path:String):Song
  {
    var fileBytes = sys.io.File.getBytes(path);
    return loadSongFromPsychChartBytes(fileBytes);
  }

  /**
   * Load a song from `.psychchart` zip bytes.
   * Chart files are parsed via the shared Psych→Legacy pipeline and merged
   * into a single-variation Song. Audio is NOT loaded here (use the returned
   * Song's difficulties + the zip entries separately for playback).
   */
  public static function loadSongFromPsychChartBytes(bytes:Bytes):Song
  {
    var maps = loadSongMapsFromPsychChartBytes(bytes);
    return Song.buildRaw(maps.songId, [maps.metadata], Constants.DEFAULT_VARIATION, [Constants.DEFAULT_VARIATION => maps.chartData], false, false);
  }

  /**
   * Parse `.psychchart` zip bytes into metadata + chart data maps.
   * Used by both the engine Song builder and the chart editor.
   */
  public static function loadSongMapsFromPsychChartBytes(bytes:Bytes):{songId:String, metadata:SongMetadata, chartData:SongChartData}
  {
    var fileEntries:Array<Entry> = FileUtil.readZIPFromBytes(bytes);
    var mapped:Map<String, Entry> = FileUtil.mapZIPEntriesByName(fileEntries);

    var chartPaths:Array<String> = listPsychChartPaths(mapped);
    if (chartPaths.length == 0) throw 'Could not locate any Psych chart JSON in archive.';

    var songId:String = extractSongIdFromChartPath(chartPaths[0]);
    var difficulties:Array<String> = [];
    var metadata:Null<SongMetadata> = null;
    var chart:Null<SongChartData> = null;

    for (chartPath in chartPaths)
    {
      var diff:String = extractDifficultyFromChartPath(chartPath, songId);
      var raw:String = mapped.get(chartPath)?.data?.toString() ?? '';
      if (raw.length == 0) continue;

      var legacy:Null<FNFLegacyData> = PsychModHandler.parseChartRaw(raw, chartPath);
      if (legacy == null)
      {
        trace('PsychChartUtil: failed to parse chart "$chartPath".');
        continue;
      }

      var parsedChart:SongChartData = FNFLegacyImporter.migrateChartData(legacy, diff);

      if (metadata == null || chart == null)
      {
        metadata = FNFLegacyImporter.migrateMetadata(legacy, diff);
        chart = parsedChart;
      }
      else
      {
        for (k => v in parsedChart.notes) chart.notes.set(k, v);
        for (k => v in parsedChart.scrollSpeed) chart.scrollSpeed.set(k, v);
        if (chart.events.length == 0) chart.events = parsedChart.events;
      }
      if (!difficulties.contains(diff)) difficulties.push(diff);
    }

    if (metadata == null || chart == null) throw 'Could not parse any Psych chart in archive.';

    // Merge events.json (nested format) if present.
    var eventsEntry:Null<Entry> = findEventsEntry(mapped, songId);
    if (eventsEntry != null && eventsEntry.data != null)
    {
      var psychEvents:Array<SongEventData> = parsePsychEventsJson(eventsEntry.data.toString());
      if (psychEvents.length > 0) chart.events = chart.events.concat(psychEvents);
    }

    metadata.playData.difficulties = difficulties;

    return {songId: songId, metadata: metadata, chartData: chart};
  }

  /**
   * Locate raw audio bytes for a named track (inst/voices) inside a `.psychchart` archive.
   * @return The raw bytes, or null when the track is not present.
   */
  public static function findAudioBytes(bytes:Bytes, prefix:String):Null<Bytes>
  {
    var mapped:Map<String, Entry> = FileUtil.mapZIPEntriesByName(FileUtil.readZIPFromBytes(bytes));
    var entry:Null<Entry> = findAudioEntry(mapped, prefix);
    return entry?.data;
  }

  /**
   * Load an instrumental `FunkinSound` from a `.psychchart` archive, if present.
   * @return The loaded sound, or null when the archive has no Inst file.
   */
  public static function loadInstFromPsychChartBytes(bytes:Bytes):Null<FunkinSound>
  {
    var mapped:Map<String, Entry> = FileUtil.mapZIPEntriesByName(FileUtil.readZIPFromBytes(bytes));
    var entry:Null<Entry> = findAudioEntry(mapped, 'inst');
    if (entry == null) return null;
    return SoundUtil.buildSoundFromBytes(entry.data);
  }

  /**
   * Load vocals from a `.psychchart` archive, if present.
   * @return The loaded sound, or null when the archive has no Voices file.
   */
  public static function loadVoicesFromPsychChartBytes(bytes:Bytes):Null<FunkinSound>
  {
    var mapped:Map<String, Entry> = FileUtil.mapZIPEntriesByName(FileUtil.readZIPFromBytes(bytes));
    var entry:Null<Entry> = findAudioEntry(mapped, 'voices');
    if (entry == null) return null;
    return SoundUtil.buildSoundFromBytes(entry.data);
  }

  /**
   * Build `.psychchart` zip entries from V-Slice song data.
   * Converts flat SongNoteData lists back into Psych section format.
   * @param songId The song ID (used for file naming inside the zip).
   * @param metadata Song metadata (for name, BPM, characters, stage).
   * @param chartData Chart data to convert.
   * @param difficulties List of difficulty IDs to export.
   * @return Zip entries ready for createZIPFromEntries.
   */
  public static function buildPsychChartZipEntries(songId:String, metadata:SongMetadata, chartData:SongChartData,
      difficulties:Array<String>):Array<Entry>
  {
    var result:Array<Entry> = [];
    var dataFolder:String = 'data/$songId';
    var baseBpm:Float = metadata.timeChanges != null && metadata.timeChanges.length > 0 ? metadata.timeChanges[0].bpm : Constants.DEFAULT_BPM;
    var player1:String = metadata.playData?.characters?.player ?? 'bf';
    var player2:String = metadata.playData?.characters?.opponent ?? 'dad';
    var gfVersion:String = metadata.playData?.characters?.girlfriend ?? 'gf';
    var stage:String = metadata.playData?.stage ?? 'mainStage';

    for (diff in difficulties)
    {
      var notes:Null<Array<SongNoteData>> = chartData.notes.get(diff);
      if (notes == null) continue;

      var sections:Array<Dynamic> = packNotesIntoPsychSections(notes, chartData.events);
      var scrollSpeed:Float = chartData.getScrollSpeed(diff);

      var psychChart:Dynamic = {
        song: metadata.songName,
        bpm: baseBpm,
        speed: scrollSpeed,
        needsVoices: true,
        player1: player1,
        player2: player2,
        gfVersion: gfVersion,
        stage: stage,
        notes: sections,
        events: exportEventsFlat(chartData.events)
      };

      var fileName:String = (diff == 'normal') ? '$dataFolder/$songId.json' : '$dataFolder/$songId-$diff.json';
      result.push(FileUtil.makeZIPEntry(fileName, haxe.Json.stringify(psychChart, ' ')));
    }

    // Bundle events.json in Psych's nested format for tools that prefer it.
    if (chartData.events != null && chartData.events.length > 0)
    {
      result.push(FileUtil.makeZIPEntry('$dataFolder/events.json', haxe.Json.stringify({events: exportEventsNested(chartData.events)}, ' ')));
    }

    return result;
  }

  /**
   * Append optional audio entries (Inst/Voices) to a `.psychchart` entry list.
   * @param entries Zip entries to append to (modified in place).
   * @param songId Song ID for the songs/ folder path.
   * @param instBytes Raw instrumental bytes, or null to skip.
   * @param voicesBytes Raw vocals bytes, or null to skip.
   */
  public static function appendAudioEntries(entries:Array<Entry>, songId:String, ?instBytes:Bytes, ?voicesBytes:Bytes):Void
  {
    if (instBytes != null) entries.push(FileUtil.makeZIPEntryFromBytes('songs/$songId/Inst.ogg', instBytes));
    if (voicesBytes != null) entries.push(FileUtil.makeZIPEntryFromBytes('songs/$songId/Voices.ogg', voicesBytes));
  }

  /**
   * Pack flat V-Slice notes into Psych section arrays (16 steps per section).
   * mustHitSection is true when the section's first FocusCamera targets char 0,
   * or when the first note is on the player strumline (data 0-3).
   */
  static function packNotesIntoPsychSections(notes:Array<SongNoteData>, events:Array<SongEventData>):Array<Dynamic>
  {
    if (notes.length == 0) return [];

    // Determine section count from the last note.
    var lastStep:Float = 0;
    for (note in notes)
    {
      var step:Float = Conductor.instance.getTimeInSteps(note.time);
      if (step > lastStep) lastStep = step;
    }
    var sectionCount:Int = Math.floor(lastStep / 16) + 1;
    if (sectionCount < 1) sectionCount = 1;

    // Precompute mustHit per section from FocusCamera events.
    var mustHit:Array<Bool> = [];
    for (i in 0...sectionCount) mustHit.push(true);
    if (events != null)
    {
      for (ev in events)
      {
        if (ev.eventKind != 'FocusCamera') continue;
        var step:Float = Conductor.instance.getTimeInSteps(ev.time);
        var section:Int = Math.floor(step / 16);
        if (section < 0) continue;
        if (section >= sectionCount) continue;
        var charVal:Dynamic = ev.value != null ? Reflect.field(ev.value, 'char') : null;
        mustHit[section] = (charVal == null) ? true : (Std.string(charVal) != '1');
      }
    }

    // Group notes into sections.
    var sectionsOut:Array<Array<Array<Dynamic>>> = [];
    for (i in 0...sectionCount) sectionsOut.push([]);

    for (note in notes)
    {
      var step:Float = Conductor.instance.getTimeInSteps(note.time);
      var section:Int = Math.floor(step / 16);
      if (section < 0) section = 0;
      if (section >= sectionCount) section = sectionCount - 1;

      // V-Slice data: 0-3 player, 4-7 opponent.
      // Psych: if mustHit=true, 0-3 player / 4-7 opponent (no flip).
      //        if mustHit=false, flip so 0-3 = opponent side.
      var psychData:Int = note.data;
      if (!mustHit[section])
      {
        if (psychData >= 4) psychData -= 4;
        else psychData += 4;
      }

      sectionsOut[section].push([note.time, psychData, note.length]);
    }

    // Build section objects.
    var result:Array<Dynamic> = [];
    for (i in 0...sectionCount)
    {
      result.push({
        sectionNotes: sectionsOut[i],
        lengthInSteps: 16,
        mustHitSection: mustHit[i],
        typeOfSection: 0,
        changeBPM: false
      });
    }
    return result;
  }

  /**
   * Export events as Psych flat format: [[time, name, value1, value2], ...].
   */
  static function exportEventsFlat(events:Array<SongEventData>):Array<Dynamic>
  {
    var result:Array<Dynamic> = [];
    if (events == null) return result;
    for (ev in events)
    {
      var v1:String = ev.getString('value1') ?? '';
      var v2:String = ev.getString('value2') ?? '';
      result.push([ev.time, ev.eventKind, v1, v2]);
    }
    return result;
  }

  /**
   * Export events as Psych nested events.json format:
   * [[time, [[name, value1, value2], ...]], ...].
   */
  static function exportEventsNested(events:Array<SongEventData>):Array<Dynamic>
  {
    if (events == null || events.length == 0) return [];

    // Group by time using a simple parallel-array approach (avoids Map<Float,_> issues).
    var times:Array<Float> = [];
    var buckets:Array<Array<Dynamic>> = [];

    for (ev in events)
    {
      var v1:String = ev.getString('value1') ?? '';
      var v2:String = ev.getString('value2') ?? '';
      var idx:Int = -1;
      for (i in 0...times.length)
      {
        if (times[i] == ev.time)
        {
          idx = i;
          break;
        }
      }
      if (idx == -1)
      {
        times.push(ev.time);
        buckets.push([[ev.eventKind, v1, v2]]);
      }
      else
      {
        buckets[idx].push([ev.eventKind, v1, v2]);
      }
    }

    // Sort by time.
    var order:Array<Int> = [for (i in 0...times.length) i];
    order.sort((a, b) -> Std.int(times[a] - times[b]));

    var result:Array<Dynamic> = [];
    for (i in order) result.push([times[i], buckets[i]]);
    return result;
  }

  /**
   * Parse Psych events.json nested format into SongEventData list.
   */
  public static function parsePsychEventsJson(raw:String):Array<SongEventData>
  {
    var result:Array<SongEventData> = [];
    try
    {
      var json:Dynamic = haxe.Json.parse(raw);
      if (json == null) return result;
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
      trace('PsychChartUtil: failed to parse events.json: $e');
    }
    return result;
  }

  static function listPsychChartPaths(mapped:Map<String, Entry>):Array<String>
  {
    var result:Array<String> = [];
    for (name in mapped.keys())
    {
      var lc:String = name.toLowerCase();
      if (!lc.endsWith('.json')) continue;
      if (lc.endsWith('events.json')) continue;
      // Expect data/<song>/<something>.json
      if (!lc.startsWith('data/')) continue;
      result.push(name);
    }
    result.sort((a, b) -> a < b ? -1 : 1);
    return result;
  }

  static function extractSongIdFromChartPath(chartPath:String):String
  {
    // data/<songId>/<file>.json → <songId>
    var parts:Array<String> = chartPath.split('/');
    if (parts.length >= 2) return PsychModHandler.normalizeId(parts[1]);
    return PsychModHandler.normalizeId(haxe.io.Path.withoutDirectory(chartPath));
  }

  static function extractDifficultyFromChartPath(chartPath:String, songId:String):String
  {
    var fileName:String = haxe.io.Path.withoutDirectory(chartPath);
    var base:String = haxe.io.Path.withoutExtension(fileName);
    var lcBase:String = base.toLowerCase();
    var lcId:String = songId.toLowerCase();
    if (lcBase == lcId) return 'normal';
    if (lcBase.startsWith('$lcId-')) return lcBase.substr(lcId.length + 1);
    return 'normal';
  }

  static function findEventsEntry(mapped:Map<String, Entry>, songId:String):Null<Entry>
  {
    for (name in mapped.keys())
    {
      var lc:String = name.toLowerCase();
      if (lc.endsWith('events.json') && lc.contains(songId.toLowerCase())) return mapped.get(name);
    }
    // Fallback: any events.json under data/.
    for (name in mapped.keys())
    {
      var lc:String = name.toLowerCase();
      if (lc.startsWith('data/') && lc.endsWith('events.json')) return mapped.get(name);
    }
    return null;
  }

  static function findAudioEntry(mapped:Map<String, Entry>, prefix:String):Null<Entry>
  {
    var lcPrefix:String = prefix.toLowerCase();
    for (name in mapped.keys())
    {
      var lc:String = name.toLowerCase();
      if (!lc.startsWith('songs/')) continue;
      var dot:Int = lc.lastIndexOf('.');
      if (dot == -1) continue;
      var ext:String = lc.substr(dot + 1);
      if (!AUDIO_EXTENSIONS.contains(ext)) continue;
      var stem:String = lc.substr(lc.lastIndexOf('/') + 1, dot - lc.lastIndexOf('/') - 1);
      if (stem == lcPrefix) return mapped.get(name);
    }
    return null;
  }
}
#end
