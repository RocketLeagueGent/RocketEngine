package funkin.data.song.importer; // import is a reserved word dumbass

import funkin.data.song.SongData.SongMetadata;
import funkin.data.song.SongData.SongChartData;
import funkin.data.song.SongData.SongCharacterData;
import funkin.data.song.SongData.SongEventData;
import funkin.data.song.SongData.SongNoteData;
import funkin.data.song.SongData.SongTimeChange;
import funkin.data.song.importer.FNFLegacyData;
import funkin.data.song.importer.FNFLegacyData.LegacyNoteSection;

@:nullSafety
class FNFLegacyImporter
{
  /**
   * Note kind stamped onto Psych `gfSection` notes so GF sings them instead of the opponent.
   * Unknown to NoteKindManager, so visuals and hit behavior fall back to defaults.
   */
  public static final PSYCH_GF_SECTION_KIND:String = 'psych-gf';

  public static function parseLegacyDataRaw(input:String, fileName:String = 'raw'):Null<FNFLegacyData>
  {
    var parser = new json2object.JsonParser<FNFLegacyData>();
    parser.ignoreUnknownVariables = true; // Set to true to ignore extra variables that might be included in the JSON.
    parser.fromJson(input, fileName);

    if (parser.errors.length > 0)
    {
      trace('[FNFLegacyImporter] Error parsing JSON data from ' + fileName + ':');
      for (error in parser.errors) DataError.printError(error);
      return null;
    }
    return parser.value;
  }

  /**
   * Build typed Legacy data from an already-parsed JSON AST, skipping the string parse
   * that `parseLegacyDataRaw` performs. Callers that parsed the source for format
   * detection reuse that parse here instead of round-tripping the chart through
   * `Json.stringify` (a full re-serialize + re-parse of multi-megabyte charts).
   * @param ast The parsed JSON AST.
   * @param sourceText The original JSON text (only used to locate error positions).
   * @param fileName The file name to report in errors.
   * @return Parsed data, or null when the JSON contains errors.
   */
  public static function parseLegacyDataAst(ast:hxjsonast.Json, sourceText:String, fileName:String = 'raw'):Null<FNFLegacyData>
  {
    var parser = new json2object.JsonParser<FNFLegacyData>([], new json2object.PositionUtils(sourceText), json2object.Error.ErrorType.NONE, true);
    parser.loadJson(ast);

    if (parser.errors.length > 0)
    {
      trace('[FNFLegacyImporter] Error parsing JSON data from ' + fileName + ':');
      for (error in parser.errors) DataError.printError(error);
      return null;
    }
    return parser.value;
  }

  /**
   * @param data The raw parsed JSON data to migrate, as a Dynamic.
   * @param difficulty
   * @return SongMetadata
   */
  public static function migrateMetadata(songData:FNFLegacyData, difficulty:String = 'normal'):SongMetadata
  {
    trace('Migrating song metadata from FNF Legacy.');

    var songMetadata:SongMetadata = new SongMetadata('Import', Constants.DEFAULT_ARTIST, Constants.DEFAULT_CHARTER, Constants.DEFAULT_VARIATION);

    // Set generatedBy string for debugging.
    songMetadata.generatedBy = 'Chart Editor Import (FNF Legacy)';

    songMetadata.playData.stage = songData.song?.stageDefault ?? 'mainStage';
    songMetadata.songName = songData.song?.song ?? 'Import';
    songMetadata.playData.difficulties = [];

    if (songData.song?.notes != null)
    {
      switch (songData.song.notes)
      {
        case Left(notes):
          // One difficulty of notes.
          songMetadata.playData.difficulties.push(difficulty);
        case Right(difficulties):
          if (difficulties.easy != null) songMetadata.playData.difficulties.push('easy');
          if (difficulties.normal != null) songMetadata.playData.difficulties.push('normal');
          if (difficulties.hard != null) songMetadata.playData.difficulties.push('hard');
      }
    }

    songMetadata.playData.songVariations = [];

    songMetadata.timeChanges = rebuildTimeChanges(songData);

    songMetadata.playData.characters = new SongCharacterData(songData.song?.player1 ?? 'bf', songData.song?.gfVersion ?? 'gf', songData.song?.player2 ?? 'dad');

    return songMetadata;
  }

  public static function migrateChartData(songData:FNFLegacyData, difficulty:String = 'normal'):SongChartData
  {
    trace('Migrating song chart data from FNF Legacy.');

    var songChartData:SongChartData = new SongChartData([difficulty => 1.0], [], [difficulty => []]);

    // Psych 1.0.4 ("psych_v1", "psych_v1_convert") charts bake the side into the note data value
    // (0-3 = player, 4-7 = opponent) and ignore mustHitSection for note sides; older charts flip
    // per section.
    var format:Null<String> = songData.song?.format;
    var absoluteNoteSides:Bool = format != null && format.startsWith('psych_v1');

    if (songData.song?.notes != null)
    {
      switch (songData.song.notes)
      {
        case Left(notes):
          // One difficulty of notes.
          songChartData.notes.set(difficulty, migrateNoteSections(notes, absoluteNoteSides));
        case Right(difficulties):
          if (difficulties.easy != null) songChartData.notes.set('easy', migrateNoteSections(difficulties.easy, absoluteNoteSides));
          if (difficulties.normal != null) songChartData.notes.set('normal', migrateNoteSections(difficulties.normal, absoluteNoteSides));
          if (difficulties.hard != null) songChartData.notes.set('hard', migrateNoteSections(difficulties.hard, absoluteNoteSides));
      }
    }

    // Import event data.
    songChartData.events = rebuildEventData(songData);

    // Psych 1.0.4 chart flag: opt out of note color tinting (pre-colored art).
    songChartData.disableNoteRGB = songData.song?.disableNoteRGB;

    switch (songData.song.speed)
    {
      case Left(speed):
        // Sets the scroll speed for the difficulty.
        songChartData.scrollSpeed.set(difficulty, speed);
      case Right(speeds):
        if (speeds.easy != null) songChartData.scrollSpeed.set('easy', speeds.easy);
        if (speeds.normal != null) songChartData.scrollSpeed.set('normal', speeds.normal);
        if (speeds.hard != null) songChartData.scrollSpeed.set('hard', speeds.hard);
    }

    return songChartData;
  }

  /**
   * FNF Legacy doesn't have song events, but without them the song won't look right,
   * so we insert camera events when the character changes.
   * Psych charts carry an `events` array at the song root: [[time, name, value1, value2], ...].
   */
  static function rebuildEventData(songData:FNFLegacyData):Array<SongEventData>
  {
    var result:Array<SongEventData> = [];

    // Psych chart events take priority when present.
    var songEvents:Null<Array<Dynamic>> = songData.song != null ? songData.song.events : null;
    if (songEvents != null && songEvents.length > 0)
    {
      for (raw in songEvents)
      {
        var arr:Array<Dynamic> = cast raw;
        if (arr == null || arr.length < 2) continue;
        var time:Float = arr[0];
        var name:String = Std.string(arr[1]);
        var value1:String = arr.length > 2 && arr[2] != null ? Std.string(arr[2]) : '';
        var value2:String = arr.length > 3 && arr[3] != null ? Std.string(arr[3]) : '';
        result.push(new SongEventData(time, name, {value1: value1, value2: value2}));
      }
      return result;
    }

    var noteSections = [];
    switch (songData.song.notes)
    {
      case Left(notes):
        // All difficulties will use the one scroll speed.
        noteSections = notes;
      case Right(difficulties):
        if (difficulties.normal != null) noteSections = difficulties.normal;
        if (difficulties.hard != null) noteSections = difficulties.hard;
        if (difficulties.easy != null) noteSections = difficulties.easy;
    }

    if (noteSections == null || noteSections.length == 0) return result;

    // Add camera events.
    var lastSectionWasMustHit:Null<Bool> = null;
    for (section in noteSections)
    {
      // Skip empty sections.
      if (section.sectionNotes.length == 0) continue;

      if (section.mustHitSection != lastSectionWasMustHit)
      {
        lastSectionWasMustHit = section.mustHitSection;

        var firstNote:LegacyNote = section.sectionNotes[0];

        result.push(new SongEventData(firstNote.time, 'FocusCamera', {char: section.mustHitSection ? 0 : 1}));
      }
    }

    return result;
  }

  /**
   * Port over time changes from FNF Legacy.
   * If a section contains a BPM change, it will be applied at the timestamp of the first note in that section.
   */
  static function rebuildTimeChanges(songData:FNFLegacyData):Array<SongTimeChange>
  {
    var result:Array<SongTimeChange> = [];

    result.push(new SongTimeChange(0, songData.song?.bpm ?? Constants.DEFAULT_BPM));

    var noteSections = [];
    switch (songData.song.notes)
    {
      case Left(notes):
        // All difficulties will use the one scroll speed.
        noteSections = notes;
      case Right(difficulties):
        if (difficulties.normal != null) noteSections = difficulties.normal;
        if (difficulties.hard != null) noteSections = difficulties.hard;
        if (difficulties.easy != null) noteSections = difficulties.easy;
    }

    if (noteSections == null || noteSections.length == 0) return result;

    for (noteSection in noteSections)
    {
      if (noteSection.changeBPM ?? false)
      {
        var firstNote:LegacyNote = noteSection.sectionNotes[0];
        if (firstNote != null) result.push(new SongTimeChange(firstNote.time, noteSection.bpm ?? Constants.DEFAULT_BPM));
      }
    }

    return result;
  }

  static final STRUMLINE_SIZE = 4;

  /**
   * Convert legacy sections into flat V-Slice notes.
   * @param absoluteNoteSides When true (Psych `psych_v1` charts), the data value already encodes
   * the note side (0-3 = player, 4-7 = opponent) so `mustHitSection` must not flip it.
   */
  static function migrateNoteSections(input:Array<LegacyNoteSection>, absoluteNoteSides:Bool = false):Array<SongNoteData>
  {
    var result:Array<SongNoteData> = [];

    for (section in input)
    {
      var mustHitSection = section.mustHitSection ?? false;
      var gfSection:Bool = section.gfSection ?? false;
      for (note in section.sectionNotes)
      {
        // Handle the dumb logic for mustHitSection.
        var noteData = note.data;
        if (noteData < 0) continue; // Exclude Psych event notes.
        if (noteData > (STRUMLINE_SIZE * 2)) noteData = noteData % (2 * STRUMLINE_SIZE); // Handle other engine event notes.

        // Flip notes if mustHitSection is FALSE (not true lol).
        if (!mustHitSection && !absoluteNoteSides)
        {
          if (noteData >= STRUMLINE_SIZE)
          {
            noteData -= STRUMLINE_SIZE;
          }
          else
          {
            noteData += STRUMLINE_SIZE;
          }
        }

        var kind:String = note.getKind();
        if (gfSection && kind == '') kind = PSYCH_GF_SECTION_KIND;
        result.push(new SongNoteData(note.time, noteData, note.length, kind));
      }
    }

    return result;
  }
}
