package funkin.ui.story;

import funkin.util.SortUtil;
import flixel.FlxSprite;
import flixel.util.FlxColor;
import funkin.play.song.Song;
import funkin.data.IRegistryEntry;
import funkin.data.song.SongRegistry;
import funkin.data.story.level.LevelRegistry;
import funkin.data.story.level.LevelData;

/**
 * An object used to retrieve data about a story mode level (also known as "weeks").
 * Can be scripted to override each function, for custom behavior.
 */
class Level implements IRegistryEntry<LevelData>
{
  /**
   * @param id The ID of the JSON file to parse.
   */
  public function new(id:String, ?params:Dynamic)
  {
    this.id = id;
    _data = _fetchData(id);

    if (_data == null)
    {
      throw 'Could not parse level data for id: $id';
    }
  }

  /**
   * Get the list of songs in this level, as an array of IDs.
   * @return Array<String>
   */
  public function getSongs():Array<String>
  {
    // Copy the array so that it can't be modified on accident
    return _data.songs.copy();
  }

  /**
   * Retrieve the title of the level for display on the menu.
   * @return Title of the level as a string
   */
  public function getTitle():String
  {
    // TODO: Maybe add localization support?
    return _data.name;
  }

  /**
   * Retrieve the title of the level for display on a capsule.
   * @return Title of the capsule as a string
   */
  public function getCapsuleTitle():String
  {
    return _data.capsule?.name ?? null;
  }

  public function getCapsuleTitleOffsets():Array<Float>
  {
    return _data.capsule?.offsets ?? [0.0, 0.0];
  }

  /**
   * Construct the title graphic for the level.
   * @return The constructed graphic as a sprite.
   */
  public function buildTitleGraphic():FlxSprite
  {
    var result:FlxSprite = new FlxSprite().loadGraphic(Paths.image(_data.titleAsset));

    return result;
  }

  /**
   * Get the list of songs in this level, as an array of names, for display on the menu.
   * @param difficulty The difficulty of the level being displayed
   * @return The display names of the songs in this level
   */
  public function getSongDisplayNames(difficulty:String):Array<String>
  {
    var songList:Array<String> = getSongs() ?? [];
    var songNameList:Array<String> = songList.map(function(songId:String)
    {
      return getSongDisplayName(songId, difficulty);
    });
    return songNameList;
  }

  static function getSongDisplayName(songId:String, difficulty:String):String
  {
    var song:Null<Song> = SongRegistry.instance.fetchEntry(songId, {variation: Constants.DEFAULT_VARIATION});
    if (song == null) return 'Unknown';

    return song.songName;
  }

  /**
   * Whether this level is unlocked. If not, it will be greyed out on the menu and have a lock icon.
   * Override this in a script.
   * @default `true`
   * @return Whether this level is unlocked
   */
  public function isUnlocked():Bool
  {
    return true;
  }

  /**
   * Whether this level is visible. If not, it will not be shown on the menu at all.
   * Override this in a script.
   * @default `true`
   * @return Whether this level is visible in the menu
   */
  public function isVisible():Bool
  {
    return _data.visible;
  }

  /**
   * Build a sprite for the background of the level.
   * Can be overriden by ScriptedLevel. Not used if `isBackgroundSimple` returns true.
   * @return The constructed sprite
   */
  public function buildBackground():FlxSprite
  {
    if (!_data.background.startsWith('#'))
    {
      // Image specified
      return new FlxSprite().loadGraphic(Paths.image(_data.background));
    }

    // Color specified
    var result:FlxSprite = new FlxSprite().makeGraphic(FlxG.width, 400, FlxColor.WHITE);
    result.color = getBackgroundColor();
    return result;
  }

  /**
   * Returns true if the background is a solid color.
   * If you have a ScriptedLevel with a fancy background, you may want to override this to false.
   * @return Whether the background is a simple color
   */
  public function isBackgroundSimple():Bool
  {
    return _data.background.startsWith('#');
  }

  /**
   * Returns true if the background is a solid color.
   * If you have a ScriptedLevel with a fancy background, you may want to override this to false.
   * @return The background as a simple color. May not be valid if `isBackgroundSimple` returns false.
   */
  public function getBackgroundColor():FlxColor
  {
    return FlxColor.fromString(_data.background);
  }

  /**
   * The list of difficulties the player can select from for this level.
   * @return The difficulty IDs.
   */
  public function getDifficulties():Array<String>
  {
    var difficulties:Array<String> = [];

    var songList:Array<String> = getSongs();

    var firstSongId:String = songList[0];
    var firstSong:Song = SongRegistry.instance.fetchEntry(firstSongId, {variation: Constants.DEFAULT_VARIATION});

    if (firstSong != null)
    {
      // Only show difficulties the week's songs actually have metadata for.
      // Don't display alternate characters in Story Mode. Only show `default` and `erect` variations.
      for (difficulty in firstSong.listDifficulties([Constants.DEFAULT_VARIATION, 'erect'], false, false))
      {
        difficulties.push(difficulty);
      }
    }

    // Sort in a specific order! Fall back to alphabetical.
    difficulties.sort(SortUtil.defaultsThenAlphabetically.bind(Constants.DEFAULT_DIFFICULTY_LIST));

    // Filter to only include difficulties that are present in all songs
    for (songIndex in 1...songList.length)
    {
      var songId:String = songList[songIndex];
      var song:Song = SongRegistry.instance.fetchEntry(songId, {variation: Constants.DEFAULT_VARIATION});

      if (song == null) continue;

      for (difficulty in difficulties.copy())
      {
        if (!song.hasDifficulty(difficulty, [Constants.DEFAULT_VARIATION, 'erect']))
        {
          difficulties.remove(difficulty);
        }
      }
    }

    // Erect/Nightmare are only shipped for some songs (`*-metadata-erect.json`),
    // so the strict intersection above would drop them for most weeks. If ANY song
    // in the week provides them, offer them; songs lacking the variation fall back
    // at play time via Song.ensureFallbackDifficulties.
    for (extraDifficulty in ['erect', 'nightmare'])
    {
      if (difficulties.contains(extraDifficulty)) continue;

      for (songId in songList)
      {
        var song:Song = SongRegistry.instance.fetchEntry(songId, {variation: Constants.DEFAULT_VARIATION});

        if (song != null && song.hasDifficulty(extraDifficulty, [Constants.DEFAULT_VARIATION, 'erect']))
        {
          difficulties.push(extraDifficulty);
          break;
        }
      }
    }

    // Union additions above were pushed out of sorted order.
    difficulties.sort(SortUtil.defaultsThenAlphabetically.bind(Constants.DEFAULT_DIFFICULTY_LIST));

    if (difficulties.length == 0) difficulties = ['normal'];

    return difficulties;
  }

  /**
   * Build the props for display over the colored background.
   * @param existingProps The existing prop sprites, if any.
   * @return The constructed prop sprites
   */
  public function buildProps(?existingProps:Array<LevelProp>):Array<LevelProp>
  {
    // Pool of reusable props, copied out of the group's live members array.
    var pool:Array<LevelProp> = existingProps == null ? [] : [for (x in existingProps) if (x != null) x];
    var claimed:Array<LevelProp> = [];
    var result:Array<LevelProp> = [];

    if (_data.props.length == 0)
    {
      // No props on this level: keep the pool hidden-but-present in the group
      // so scrolling back reuses it instead of rebuilding from scratch.
      for (prop in pool)
      {
        prop.visible = false;
        result.push(prop);
      }
      return result;
    }

    for (propIndex in 0..._data.props.length)
    {
      var propData:LevelPropData = _data.props[propIndex];
      if (propData == null) continue;

      // Reuse ANY pooled prop with the same spritesheet, regardless of slot.
      // Index-based reuse broke whenever levels shift slots (tutorial [gf, bf]
      // vs week1 [opponent, bf, gf]): the shifted prop got another character's
      // data, failed the assetPath check, and reloaded frames — resetting idle.
      var existingProp:Null<LevelProp> = null;
      for (candidate in pool)
      {
        if (candidate.propData == null || claimed.indexOf(candidate) != -1) continue;
        if (candidate.propData.assetPath != propData.assetPath) continue;
        existingProp = candidate;
        break;
      }

      if (existingProp != null)
      {
        claimed.push(existingProp);
        // Setter applies cosmetic-only changes when animations still match,
        // leaving the playing idle untouched (see LevelProp.applyDataInPlace).
        existingProp.propData = propData;
        existingProp.visible = true;
        existingProp.x = propData.offsets[0] + FlxG.width * 0.25 * propIndex;
        result.push(existingProp);
      }
      else
      {
        var propSprite:Null<LevelProp> = LevelProp.build(propData);
        if (propSprite == null) continue;

        propSprite.x = propData.offsets[0] + FlxG.width * 0.25 * propIndex;
        result.push(propSprite);
      }
    }

    // Unclaimed pool members stay in the result (hidden): they remain part of
    // the group so the next level scroll can claim them by assetPath again.
    for (candidate in pool)
    {
      if (claimed.indexOf(candidate) != -1) continue;
      candidate.visible = false;
      result.push(candidate);
    }

    return result;
  }
}
