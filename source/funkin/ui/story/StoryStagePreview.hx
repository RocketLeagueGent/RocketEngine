package funkin.ui.story;

import funkin.data.character.CharacterData.CharacterDataParser;
import flixel.FlxG;
import funkin.data.story.level.LevelRegistry;
import funkin.data.song.SongRegistry;
import funkin.modding.events.ScriptEvent;
import funkin.modding.events.ScriptEventDispatcher;
import funkin.play.character.BaseCharacter;
import funkin.play.song.Song.SongDifficulty;
import funkin.play.stage.Stage;
import funkin.Paths;
import funkin.util.Constants;
import flixel.math.FlxPoint;
import flixel.math.FlxRect;
import storypreview.StoryPreviewBuildState;

/**
 * A lightweight stage-plus-characters instance rendered behind the Story Mode week menu.
 *
 * Mirrors PlayState's stage/character construction (`loadStage`/`initCharacterBind`) but
 * never touches PlayState.instance and never reuses the shared StageRegistry instances
 * (gameplay revives those; destroying one from the menu would break the next PlayState).
 *
 * Previews are cached per level (LRU) while the story menu is open, so scrolling back
 * to a visited week is instant. Call `disposeAll()` when leaving the menu.
 */
class StoryStagePreview
{
  static final MAX_CACHED:Int = 12;

  static var cache:Map<String, StoryStagePreview> = [];
  static var cacheOrder:Array<String> = [];
  static var buildState:StoryPreviewBuildState = new StoryPreviewBuildState();

  public var levelId(default, null):String;
  public var stage(default, null):Null<Stage>;

  var girlfriend:Null<BaseCharacter> = null;
  var boyfriend:Null<BaseCharacter> = null;
  var opponent:Null<BaseCharacter> = null;

  function new(levelId:String, stage:Stage)
  {
    this.levelId = levelId;
    this.stage = stage;
  }

  /**
   * Whether a preview for this week is already built (or was evicted).
   */
  public static function isCached(levelId:String):Bool
  {
    return cache.exists(levelId);
  }

  /** Number of previews currently alive in the LRU cache. */
  public static function cachedCount():Int
  {
    return cacheOrder.length;
  }

  /**
   * Whether the preview was successfully built or already failed for this
   * level/difficulty pair during the current Story Mode session.
   */
  public static function isAttempted(levelId:String, difficulty:String):Bool
  {
    return buildState.isAttempted(levelId, difficulty, cache.exists(levelId));
  }

  /**
   * Get (or build) the live stage preview for a week.
   * Returns null when the week has no resolvable stage data; the caller should
   * keep its static background in that case.
   */
  public static function fetchForLevel(levelId:String, difficulty:String):Null<StoryStagePreview>
  {
    var existing = cache.get(levelId);
    if (existing != null)
    {
      cacheOrder.remove(levelId);
      cacheOrder.push(levelId);
      return existing;
    }

    if (buildState.hasFailed(levelId, difficulty)) return null;

    var built = build(levelId, difficulty);
    if (built == null)
    {
      buildState.markFailed(levelId, difficulty);
      return null;
    }

    cache.set(levelId, built);
    cacheOrder.push(levelId);

    while (cacheOrder.length > MAX_CACHED)
    {
      var evictedId = cacheOrder.shift();
      var evicted = cache.get(evictedId);
      cache.remove(evictedId);
      evicted?.dispose();
    }

    return built;
  }

  static function build(levelId:String, difficulty:String):Null<StoryStagePreview>
  {
    // Stage and character scripts resolve bare asset paths (Paths.image('bg')) through
    // the current level's asset redirect. PlayState gets this from selectLevel() before
    // gameplay; the menu browses weeks without selecting them, so set it just for the
    // build window and restore afterwards so later lookups are unaffected.
    return StoryPreviewBuildState.withLevelContext(levelId, function() return Paths.getCurrentLevel(), function(name) Paths.setCurrentLevel(name),
      function() return buildForLevel(levelId, difficulty));
  }

  static function buildForLevel(levelId:String, difficulty:String):Null<StoryStagePreview>
  {
    var level = LevelRegistry.instance.fetchEntry(levelId);
    var songIds = level?.getSongs() ?? [];
    if (songIds.length == 0) return null;

    var song = SongRegistry.instance.fetchEntry(songIds[0], {variation: Constants.DEFAULT_VARIATION});
    if (song == null) return null;
    song.ensureFallbackDifficulties();

    var diff:Null<SongDifficulty> = song.getDifficulty(difficulty, Constants.DEFAULT_VARIATION);
    if (diff == null) diff = song.getDifficulty(difficulty);
    if (diff == null) diff = song.getDifficulty(Constants.DEFAULT_DIFFICULTY);
    if (diff == null) return null;

    var stageId = (diff.stage != null && diff.stage != '') ? diff.stage : Constants.DEFAULT_STAGE;

    var tStage:Float = haxe.Timer.stamp();
    var stage:Null<Stage> = null;
    try
    {
      stage = new Stage(stageId);
    }
    catch (e:Dynamic)
    {
      trace('StoryStagePreview: failed to construct stage "$stageId" for level "$levelId": $e');
      return null;
    }
    if (stage == null) return null;

    ScriptEventDispatcher.callEvent(stage, new ScriptEvent(CREATE, false));
    final stageMs:Int = Math.round((haxe.Timer.stamp() - tStage) * 1000);

    var result = new StoryStagePreview(levelId, stage);

    var charIds = diff.characters;

    var tGf:Float = haxe.Timer.stamp();
    if (charIds?.girlfriend != null && charIds.girlfriend != '') result.girlfriend = CharacterDataParser.fetchCharacter(charIds.girlfriend, false, stage);
    final gfMs:Int = Math.round((haxe.Timer.stamp() - tGf) * 1000);

    var tBf:Float = haxe.Timer.stamp();
    if (charIds?.player != null && charIds.player != '') result.boyfriend = CharacterDataParser.fetchCharacter(charIds.player, false, stage);
    final bfMs:Int = Math.round((haxe.Timer.stamp() - tBf) * 1000);

    var tOpp:Float = haxe.Timer.stamp();
    if (charIds?.opponent != null && charIds.opponent != '') result.opponent = CharacterDataParser.fetchCharacter(charIds.opponent, false, stage);
    final oppMs:Int = Math.round((haxe.Timer.stamp() - tOpp) * 1000);

    if (result.girlfriend != null) stage.addCharacter(result.girlfriend, GF);
    if (result.boyfriend != null) stage.addCharacter(result.boyfriend, BF);
    if (result.opponent != null) stage.addCharacter(result.opponent, DAD);

    var tRefresh:Float = haxe.Timer.stamp();
    stage.refresh();
    final refreshMs:Int = Math.round((haxe.Timer.stamp() - tRefresh) * 1000);

    final totalMs:Int = stageMs + gfMs + bfMs + oppMs + refreshMs;
    lastBuildMs.set(levelId, totalMs);
    trace('[STORY-PREVIEW-BUILD] build level=$levelId stage="$stageId": stage=${stageMs}ms gf=${gfMs}ms bf=${bfMs}ms opp=${oppMs}ms refresh=${refreshMs}ms total=${totalMs}ms');

    return result;
  }

  /**
   * Wall time of the most recent successful build per level, ms.
   * Used to gate idle prewarm to levels that build cheaply.
   */
  public static function getLastBuildMs(levelId:String):Null<Int>
  {
    return lastBuildMs.get(levelId);
  }

  static final lastBuildMs:Map<String, Int> = new Map();

  /**
   * The world-space point a gameplay camera would focus on for this stage:
   * the opponent's focus point (character center + character and stage
   * cameraOffsets), matching PlayState's initial camera follow. Falls back
   * to the boyfriend, then the screen center.
   */
  public function getCameraFocusPoint():FlxPoint
  {
    var char = opponent ?? boyfriend ?? girlfriend;
    if (char == null) return new FlxPoint(FlxG.width / 2, FlxG.height / 2);
    return new FlxPoint(char.cameraFocusPoint.x, char.cameraFocusPoint.y);
  }

  /**
   * World-space center of the girlfriend's graphic, for floating UI over her.
   * @return The center point, or null if GF is not currently on screen.
   */
  public function getGirlfriendCenter():Null<FlxPoint>
  {
    if (girlfriend == null || !girlfriend.exists || !girlfriend.visible) return null;

    final bounds = girlfriend.getGraphicBounds();
    final center = new FlxPoint(bounds.x + bounds.width / 2, bounds.y + bounds.height / 2);
    bounds.put();
    return center;
  }

  /**
   * Camera frame for this preview: the whole stage, contained on screen with
   * no void beyond its edges. The frame is the largest backdrop member near
   * the characters, unioned with the characters themselves so nobody gets
   * cropped; staging/cutscene objects parked far off-stage never count.
   * Zoom is a pure contain-fit (no gameplay-zoom cap, no floor), so small
   * stages zoom in until they fill the screen instead of exposing the
   * surroundings, and large stages zoom out until they fit in full. Flixel
   * zooms about the view center, so scroll is center - size/2 at any zoom.
   */
  public function getStageFitFrame():{zoom:Float, scroll:FlxPoint}
  {
    final nativeZoom:Float = stage?.camZoom ?? 1.0;

    var minX:Float = Math.POSITIVE_INFINITY;
    var minY:Float = Math.POSITIVE_INFINITY;
    var maxX:Float = Math.NEGATIVE_INFINITY;
    var maxY:Float = Math.NEGATIVE_INFINITY;
    var found:Bool = false;

    for (char in [opponent, boyfriend, girlfriend])
    {
      if (char == null || !char.exists || !char.visible) continue;

      final bounds = char.getGraphicBounds();
      if (!isUsableBounds(bounds))
      {
        bounds.put();
        continue;
      }

      minX = Math.min(minX, bounds.x);
      minY = Math.min(minY, bounds.y);
      maxX = Math.max(maxX, bounds.x + bounds.width);
      maxY = Math.max(maxY, bounds.y + bounds.height);
      found = true;
      bounds.put();
    }

    if (!found)
    {
      final focus:FlxPoint = getCameraFocusPoint();
      return {
        zoom: nativeZoom,
        scroll: new FlxPoint(focus.x - (FlxG.width / 2), focus.y - (FlxG.height / 2))
      };
    }

    final charMinX:Float = minX;
    final charMinY:Float = minY;
    final charMaxX:Float = maxX;
    final charMaxY:Float = maxY;

    final zoneX:Float = minX - FlxG.width * 0.6;
    final zoneY:Float = minY - FlxG.height * 0.6;
    final zoneMaxX:Float = maxX + FlxG.width * 0.6;
    final zoneMaxY:Float = maxY + FlxG.height * 0.6;

    var backdropArea:Float = 0.0;
    var backdropMinX:Float = 0.0;
    var backdropMinY:Float = 0.0;
    var backdropMaxX:Float = 0.0;
    var backdropMaxY:Float = 0.0;
    var foundBackdrop:Bool = false;

    if (stage?.members != null)
    {
      for (member in stage.members)
      {
        if (member == null || !member.exists || !member.visible) continue;

        final bounds = member.getGraphicBounds();
        final intersectsZone:Bool = bounds.x <= zoneMaxX && bounds.x + bounds.width >= zoneX && bounds.y <= zoneMaxY
          && bounds.y + bounds.height >= zoneY;
        if (!isUsableBounds(bounds) || !intersectsZone)
        {
          bounds.put();
          continue;
        }

        final area:Float = bounds.width * bounds.height;
        if (area > backdropArea)
        {
          backdropArea = area;
          backdropMinX = bounds.x;
          backdropMinY = bounds.y;
          backdropMaxX = bounds.x + bounds.width;
          backdropMaxY = bounds.y + bounds.height;
          foundBackdrop = true;
        }
        bounds.put();
      }
    }

    if (foundBackdrop)
    {
      minX = Math.min(backdropMinX, charMinX);
      minY = Math.min(backdropMinY, charMinY);
      maxX = Math.max(backdropMaxX, charMaxX);
      maxY = Math.max(backdropMaxY, charMaxY);
    }

    final boxW:Float = Math.max(maxX - minX, 1);
    final boxH:Float = Math.max(maxY - minY, 1);

    final fitZoom:Float = Math.min(FlxG.width / boxW, FlxG.height / boxH);
    final zoom:Float = Math.max(Math.min(fitZoom, 6), 0.25);

    final center:FlxPoint = new FlxPoint((minX + maxX) / 2, (minY + maxY) / 2);
    return {
      zoom: zoom,
      scroll: new FlxPoint(center.x - (FlxG.width / 2), center.y - (FlxG.height / 2))
    };
  }

  static function isUsableBounds(bounds:FlxRect):Bool
  {
    return Math.isFinite(bounds.x) && Math.isFinite(bounds.y) && Math.isFinite(bounds.width) && Math.isFinite(bounds.height)
      && bounds.width > 0 && bounds.height > 0 && bounds.width <= 6000 && bounds.height <= 6000;
  }

  /**
   * Tear down the stage and its characters, freeing their sprites.
   * Dispatches DESTROY so stage/character scripts can clean up.
   */
  public function dispose():Void
  {
    if (stage != null)
    {
      ScriptEventDispatcher.callEvent(stage, new ScriptEvent(DESTROY, false));
      stage.destroy();
      stage = null;
    }
    girlfriend = null;
    boyfriend = null;
    opponent = null;
  }

  public static function disposeAll():Void
  {
    for (preview in cache) preview?.dispose();
    cache = [];
    cacheOrder = [];
    buildState.clearFailures();
  }
}
