package funkin.ui.transition;

import funkin.data.character.CharacterData;
import funkin.data.character.CharacterData.CharacterDataParser;
import funkin.data.character.CharacterData.CharacterRenderType;
import funkin.data.notestyle.NoteStyleRegistry;
import flixel.FlxSprite;
import flixel.math.FlxMath;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxTimer;
import flixel.util.typeLimit.NextState;
import funkin.graphics.FunkinSprite;
import funkin.graphics.shaders.ScreenWipeShader;
import funkin.play.PlayState;
import funkin.play.PlayStatePlaylist;
import funkin.play.song.Song.SongDifficulty;
import funkin.play.stage.Stage;
import haxe.io.Path;
import lime.app.Future;
import lime.app.Promise;
import lime.utils.AssetLibrary;
import lime.utils.AssetManifest;
import lime.utils.Assets as LimeAssets;
import openfl.filters.ShaderFilter;
import openfl.utils.Assets as OpenFLAssets;

@:nullSafety
class LoadingState extends MusicBeatSubState
{
  inline static var MIN_TIME = 1.0;

  var asSubState:Bool = false;
  var target:NextState;
  var playParams:Null<PlayStateParams>;
  var stopMusic:Bool = false;
  var callbacks:Null<MultiCallback>;
  var danceLeft:Bool = false;
  var loadBar:FlxSprite;
  var funkay:FlxSprite;

  function new(target:NextState, stopMusic:Bool, ?playParams:PlayStateParams)
  {
    super();
    this.target = target;
    this.playParams = playParams;
    this.stopMusic = stopMusic;

    this.loadBar = new FunkinSprite(0, FlxG.height - 20).makeSolidColor(0, 10, 0xFFff16d2);
    this.funkay = FunkinSprite.create('funkay');
  }

  override function create():Void
  {
    var bg:FunkinSprite = new FunkinSprite().makeSolidColor(FlxG.width, FlxG.height, 0xFFcaff4d);
    add(bg);

    funkay.setGraphicSize(0, FlxG.height);
    funkay.updateHitbox();
    add(funkay);
    funkay.scrollFactor.set();
    funkay.screenCenter();

    add(loadBar);

    initSongsManifest().onComplete(function(lib)
    {
      callbacks = new MultiCallback(onLoad);
      var introComplete = callbacks.add('introComplete');

      if (playParams != null)
      {
        // Load and cache the song's charts.
        if (playParams.targetSong == null)
        {
          throw 'Invalid parameter: Target song should not be null';
        }

        var chartStamp:Float = haxe.Timer.stamp();
        playParams.targetSong.cacheCharts(true, playParams.targetDifficulty ?? Constants.DEFAULT_DIFFICULTY);
        trace('[PERF] LoadingState cacheCharts: ${Std.int((haxe.Timer.stamp() - chartStamp) * 1000)}ms');

        // Preload the song for the play state.
        var difficulty:String = playParams.targetDifficulty ?? Constants.DEFAULT_DIFFICULTY;
        var variation:String = playParams.targetVariation ?? Constants.DEFAULT_VARIATION;
        var targetChart:Null<SongDifficulty> = playParams.targetSong.getDifficulty(difficulty, variation);
        if (targetChart == null)
        {
          throw 'Couldn\'t retrieve chart data for song "${playParams.targetSong.songName}" on difficulty "$difficulty" and variation "$variation"';
        }
        var instPath:String = targetChart.getInstPath(playParams.targetInstrumental);
        var voicesPaths:Array<String> = targetChart.buildVoiceList();

        checkLoadSong(instPath);
        for (voicePath in voicesPaths)
        {
          checkLoadSong(voicePath);
        }

        for (texturePath in collectLevelTexturePaths(playParams))
        {
          checkLoadTexture(texturePath);
        }
      }

      checkLibrary('shared');
      checkLibrary('videos');
      checkLibrary(stageDirectory);
      checkLibrary('tutorial');

      var fadeTime:Float = 0.5;
      FlxG.camera.fade(FlxG.camera.bgColor, fadeTime, true);
      new FlxTimer().start(fadeTime + MIN_TIME, function(_) introComplete());
    });
  }

  function checkLoadSong(path:String):Void
  {
    if (!OpenFLAssets.cache.hasSound(path))
    {
      var library = Assets.getLibrary('songs');
      var symbolPath = path.split(':').pop();
      // @:privateAccess
      // library.types.set(symbolPath, SOUND);
      // @:privateAccess
      // library.pathGroups.set(symbolPath, [library.__cacheBreak(symbolPath)]);
      var callback = callbacks?.add('song:' + path);
      Assets.loadSound(path).onComplete(function(_)
      {
        if (callback != null) callback();
      });
    }
  }

  function checkLibrary(library:String):Void
  {
    trace(Assets.hasLibrary(library));
    if (Assets.getLibrary(library) == null)
    {
      @:privateAccess
      if (!LimeAssets.libraryPaths.exists(library)) throw 'Missing library: ' + library;

      var callback = callbacks?.add('library:' + library);
      Assets.loadLibrary(library).onComplete(function(_)
      {
        if (callback != null) callback();
      });
    }
  }

  function checkLoadTexture(path:String):Void
  {
    if (FunkinMemory.isTextureCached(path)) return;

    var callback = callbacks?.add('texture:' + path);
    openfl.Assets.loadBitmapData(path)
      .onComplete(function(_)
      {
        try
        {
          FunkinMemory.cacheTexture(path);

          // FlxAnimate fetches spritemaps from OpenFL's BitmapData cache directly;
          // seed it manually since the FlxGraphic cache disables OpenFL caching.
          if (path.endsWith('spritemap1.png') #if FEATURE_COMPRESSED_TEXTURES || path.endsWith('spritemap1.astc') #end)
          {
            openfl.Assets.getBitmapData(path, true);
          }
        }
        catch (e:Dynamic)
        {
          trace('WARNING: Failed to cache texture $path: $e');
        }

        if (callback != null) callback();
      })
      .onError(function(_)
      {
        if (callback != null) callback();
      });
  }

  override function beatHit():Bool
  {
    // super.beatHit() returns false if a module cancelled the event.
    if (!super.beatHit()) return false;

    danceLeft = !danceLeft;

    return true;
  }

  var targetShit:Float = 0;

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    funkay.setGraphicSize(Std.int(FlxMath.lerp(FlxG.width * 0.88, funkay.width, 0.9)));
    funkay.updateHitbox();
    // funkay.updateHitbox();

    if (controls.ACCEPT_P)
    {
      funkay.setGraphicSize(Std.int(funkay.width + 60));
      funkay.updateHitbox();
      // funkay.setGraphicSize(0, Std.int(funkay.height + 50));
      // funkay.updateHitbox();
      // funkay.screenCenter();
    }

    if (callbacks != null)
    {
      targetShit = FlxMath.remapToRange(callbacks.numRemaining / callbacks.length, 1, 0, 0, 1);

      var lerpWidth:Int = Std.int(FlxMath.lerp(loadBar.width, FlxG.width * targetShit, 0.2));
      // this if-check prevents the setGraphicSize function
      // from setting the width of the loadBar to the height of the loadBar
      // this is a behaviour that is implemented in the setGraphicSize function
      // if the width parameter is equal to 0
      if (lerpWidth > 0)
      {
        loadBar.setGraphicSize(lerpWidth, loadBar.height);
        loadBar.updateHitbox();
      }
      FlxG.watch.addQuick('percentage?', callbacks.numRemaining / callbacks.length);
    }
  }

  function onLoad():Void
  {
    // Stop the instrumental.
    @:nullSafety(Off)
    if (stopMusic && FlxG.sound.music != null)
    {
      FlxG.sound.music.destroy();
      FlxG.sound.music = null;
    }

    if (asSubState)
    {
      this.close();
      // We will assume the target is a valid substate.
      FlxG.state.openSubState(cast target);
    }
    else
    {
      FlxG.switchState(target);
    }
  }

  static var stageDirectory:String = "shared";

  /**
   * Starts the transition to a new `PlayState` to start a new song.
   * First switches to the `LoadingState` if assets need to be loaded.
   * @param params The parameters for the next `PlayState`.
   * @param asSubState Whether to open as a substate rather than switching to the `PlayState`.
   * @param shouldStopMusic Whether to stop the current music while loading.
   */
  public static function loadPlayState(params:PlayStateParams, shouldStopMusic = false, asSubState = false, ?onConstruct:PlayState->Void):Void
  {
    var daChart:Null<SongDifficulty> = params.targetSong?.getDifficulty(params.targetDifficulty ?? Constants.DEFAULT_DIFFICULTY,
      params.targetVariation ?? Constants.DEFAULT_VARIATION);

    var daStage:Null<Stage> = funkin.data.stage.StageRegistry.instance.fetchEntry(daChart?.stage ?? Constants.DEFAULT_STAGE);
    stageDirectory = daStage?._data?.directory ?? "shared";
    Paths.setCurrentLevel(stageDirectory);

    if (funkin.ui.FullScreenScaleMode.instance != null) funkin.ui.FullScreenScaleMode.instance.onMeasurePostAwait();

    var playStateCtor:() -> PlayState = function()
    {
      return new PlayState(params);
    };

    if (onConstruct != null)
    {
      playStateCtor = function()
      {
        var result = new PlayState(params);
        onConstruct(result);
        return result;
      };
    }

    #if NO_PRELOAD_ALL
    // Switch to loading state while we load assets (default on HTML5 target).
    var loadStateCtor = function()
    {
      var result = new LoadingState(playStateCtor, shouldStopMusic, params);
      @:privateAccess
      result.asSubState = asSubState;
      return result;
    }
    if (asSubState)
    {
      FlxG.state.openSubState(cast loadStateCtor());
    }
    else
    {
      FlxG.switchState(loadStateCtor);
    }
    #else
    // All assets preloaded, switch directly to play state (default on other targets).
    @:nullSafety(Off)
    if (shouldStopMusic && FlxG.sound.music != null)
    {
      FlxG.sound.music.destroy();
      FlxG.sound.music = null;
    }

    // Load and cache the song's charts.
    // Don't do this if we already provided the music and charts.
    if (!(params.overrideMusic ?? false))
    {
      var chartStamp:Float = haxe.Timer.stamp();
      params.targetSong.cacheCharts(true, params.targetDifficulty ?? Constants.DEFAULT_DIFFICULTY);
      trace('[PERF] LoadingState cacheCharts: ${Std.int((haxe.Timer.stamp() - chartStamp) * 1000)}ms');
    }

    var shouldPreloadLevelAssets:Bool = !(params?.minimalMode ?? false);

    // Preloading must run AFTER the cache purge (see below): purging would otherwise destroy
    // everything it just cached, forcing PlayState to reload it all from disk.
    var preloadPlayStateAssets:() -> Void = function()
    {
      if (!shouldPreloadLevelAssets) return;

      var preloadStamp:Float = haxe.Timer.stamp();
      preloadLevelAssets(params);
      trace('[PERF] LoadingState preloadLevelAssets: ${Std.int((haxe.Timer.stamp() - preloadStamp) * 1000)}ms');

      // Cache the note style.
      var songDifficulty = params.targetSong.getDifficulty(params.targetDifficulty, params.targetVariation);
      if (songDifficulty != null)
      {
        var noteStyle = NoteStyleRegistry.instance.fetchEntry(songDifficulty.noteStyle ?? '');
        if (noteStyle == null) noteStyle = NoteStyleRegistry.instance.fetchDefault();
        FunkinMemory.cacheNoteStyle(noteStyle);

        // Warm the instrumental and vocals so PlayState.create() doesn't reload them from disk.
        if (!(params.overrideMusic ?? false))
        {
          songDifficulty.cacheInst(params.targetInstrumental ?? '');
          songDifficulty.cacheVocals();
        }
      }

      // TODO: This sucks lol.
      if (params.targetSong.songName == "2hot")
      {
        var spritesToCache = [
          "wked1_cutscene_1_can",
          "spraypaintExplosionEZ",
          "SpraypaintExplosion",
          "CanImpactParticle",
          "spraycanAtlas/spritemap1"
        ];

        var soundsToCache = [
          "Darnell_Lighter",
          "fuse_burning",
          "Gun_Prep",
          "Kick_Can_FORWARD",
          "Kick_Can_UP",
          "Lightning1",
          "Lightning2",
          "Lightning3",
          "Pico_Bonk",
          "Shoot_1",
          "shot1",
          "shot2",
          "shot3",
          "shot4"
        ];

        for (sprite in spritesToCache)
        {
          trace('Queueing $sprite to preload.');
          // new Future<String>(function() {
          var path = Paths.image(sprite, "weekend1");
          funkin.FunkinMemory.cacheTexture(path);
          // Another dumb hack: FlxAnimate fetches from OpenFL's BitmapData cache directly and skips the FlxGraphic cache.
          // Since FlxGraphic tells OpenFL to not cache it, we have to do it manually.
          if (path.endsWith('spritemap1.png') #if FEATURE_COMPRESSED_TEXTURES || path.endsWith('spritemap1.astc') #end)
          {
            trace('Preloading FlxAnimate asset: ${path}');
            openfl.Assets.getBitmapData(path, true);
          }
          // return '${path} successfuly loaded.';
          // }, true);
        }

        for (sound in soundsToCache)
        {
          trace('Queueing $sound to preload.');
          new Future<String>(function()
          {
            var path = Paths.sound(sound, "weekend1");
            funkin.FunkinMemory.cacheSound(path);
            return '${path} successfuly loaded.';
          }, true);
        }
      }
    };

    if (asSubState)
    {
      preloadPlayStateAssets();
      FlxG.state.openSubState(cast playStateCtor());
    }
    else
    {
      FlxG.signals.preStateSwitch.addOnce(function()
      {
        funkin.FunkinMemory.clearFreeplay();
        funkin.FunkinMemory.purgeCache(true);
        preloadPlayStateAssets();
      });
      FlxG.switchState(playStateCtor);
    }
    #end
  }

  #if NO_PRELOAD_ALL
  static function isSoundLoaded(path:String):Bool
  {
    return OpenFLAssets.cache.hasSound(path);
  }

  static function isLibraryLoaded(library:String):Bool
  {
    return Assets.getLibrary(library) != null;
  }
  #else
  /**
   * Synchronously cache every texture the target song's stage and characters need,
   * so `PlayState.create()` finds them in the graphic cache instead of stalling.
   */
  static function preloadLevelAssets(params:PlayStateParams):Void
  {
    for (texturePath in collectLevelTexturePaths(params))
    {
      try
      {
        FunkinMemory.cacheTexture(texturePath);

        // FlxAnimate fetches spritemaps from OpenFL's BitmapData cache directly;
        // seed it manually since the FlxGraphic cache disables OpenFL caching.
        if (texturePath.endsWith('spritemap1.png') #if FEATURE_COMPRESSED_TEXTURES || texturePath.endsWith('spritemap1.astc') #end)
        {
          openfl.Assets.getBitmapData(texturePath, true);
        }
      }
      catch (e:Dynamic)
      {
        trace('WARNING: Failed to preload texture $texturePath: $e');
      }
    }
  }
  #end

  /**
   * Enumerate every texture the given song's stage and characters will request.
   * Duplicate paths are removed; missing characters or stage data resolve to nothing.
   */
  static function collectLevelTexturePaths(params:PlayStateParams):Array<String>
  {
    var seen:Map<String, Bool> = new Map<String, Bool>();
    var result:Array<String> = [];

    var chart:Null<SongDifficulty> = params.targetSong?.getDifficulty(params.targetDifficulty ?? Constants.DEFAULT_DIFFICULTY,
      params.targetVariation ?? Constants.DEFAULT_VARIATION);
    if (chart == null) return result;

    var stageId:String = chart.stage ?? Constants.DEFAULT_STAGE;
    var stageEntry:Null<Stage> = funkin.data.stage.StageRegistry.instance.fetchEntry(stageId);
    var stageData = stageEntry?._data;
    if (stageData != null)
    {
      var directory:String = stageData.directory ?? '';
      for (dataProp in stageData.props)
      {
        if (dataProp.assetPath == null || dataProp.assetPath.startsWith('#')) continue;

        var texturePath:String;
        var isAnimated:Bool = dataProp.animations != null && dataProp.animations.length > 0;
        if (isAnimated && dataProp.animType == 'animateatlas')
        {
          var atlasKey:String = directory != '' ? Paths.animateAtlas(dataProp.assetPath, directory) : Paths.animateAtlas(dataProp.assetPath);
          texturePath = '$atlasKey/spritemap1.png';
        }
        else
        {
          texturePath = Paths.image(dataProp.assetPath);
        }

        if (!seen.exists(texturePath))
        {
          seen.set(texturePath, true);
          result.push(texturePath);
        }
      }
    }

    var characters = chart.characters;
    if (characters != null)
    {
      for (charId in [characters.player, characters.girlfriend, characters.opponent])
      {
        collectCharacterTexturePaths(charId, result, seen);
      }
    }

    return result;
  }

  static function collectCharacterTexturePaths(charId:String, result:Array<String>, seen:Map<String, Bool>):Void
  {
    if (charId == null || charId == '') return;

    var data:Null<CharacterData> = CharacterDataParser.fetchCharacterData(charId);
    if (data == null) return;

    var pushPath:String -> Void = function(texturePath:String)
    {
      if (texturePath == '' || seen.exists(texturePath)) return;
      seen.set(texturePath, true);
      result.push(texturePath);
    };

    switch (data.renderType)
    {
      case CharacterRenderType.AnimateAtlas:
        pushPath(atlasSpritemapPath(data.assetPath));
      case CharacterRenderType.MultiAnimateAtlas:
        for (anim in data.animations)
        {
          var animPath:String = anim.assetPath ?? '';
          if (animPath != '') pushPath(atlasSpritemapPath(animPath));
        }
      case CharacterRenderType.MultiSparrow:
        pushPath(Paths.image(data.assetPath));
        for (anim in data.animations)
        {
          var animPath:String = anim.assetPath ?? '';
          if (animPath != '') pushPath(Paths.image(animPath));
        }
      default:
        pushPath(Paths.image(data.assetPath));
    }
  }

  static function atlasSpritemapPath(assetPath:String):String
  {
    var assetLibrary:String = Paths.getLibrary(assetPath);
    var strippedPath:String = Paths.stripLibrary(assetPath);
    return '${Paths.animateAtlas(strippedPath, assetLibrary)}/spritemap1.png';
  }

  override function destroy():Void
  {
    super.destroy();

    callbacks = null;
  }

  static function initSongsManifest():Future<AssetLibrary>
  {
    var id = 'songs';
    var promise = new Promise<AssetLibrary>();

    var library = LimeAssets.getLibrary(id);

    if (library != null)
    {
      return Future.withValue(library);
    }

    var path = id;
    var rootPath = null;

    @:privateAccess
    var libraryPaths = LimeAssets.libraryPaths;
    if (libraryPaths.exists(id))
    {
      path = libraryPaths[id] ?? path;
      rootPath = Path.directory(path);
    }
    else
    {
      if (path.endsWith('.bundle'))
      {
        rootPath = path;
        path += '/library.json';
      }
      else
      {
        rootPath = Path.directory(path);
      }
      @:privateAccess
      path = LimeAssets.__cacheBreak(path);
    }

    AssetManifest.loadFromFile(path, rootPath).onComplete(function(manifest)
    {
      if (manifest == null)
      {
        promise.error('Cannot parse asset manifest for library \'' + id + '\'');
        return;
      }

      var library = AssetLibrary.fromManifest(manifest);

      if (library == null)
      {
        promise.error('Cannot open library \'' + id + '\'');
      }
      else
      {
        @:privateAccess
        LimeAssets.libraries.set(id, library);
        library.onChange.add(LimeAssets.onChange.dispatch);
        promise.completeWith(Future.withValue(library));
      }
    }).onError(function(_)
    {
        promise.error('There is no asset library with an ID of \'' + id + '\'');
    });

    return promise.future;
  }

  public static function transitionToState(state:NextState, stopMusic:Bool = false):Void
  {
    FlxG.switchState(() -> new LoadingState(state, stopMusic));
  }
}

@:nullSafety
class MultiCallback
{
  public var callback:Void->Void;
  public var logId:Null<String>;
  public var length(default, null) = 0;
  public var numRemaining(default, null) = 0;

  var unfired = new Map<String, Void->Void>();
  var fired = new Array<String>();

  public function new(callback:Void->Void, ?logId:String)
  {
    this.callback = callback;
    this.logId = logId;
  }

  public function add(id = 'untitled'):Void->Void
  {
    id = '$length:$id';
    length++;
    numRemaining++;
    var func:Void->Void = function()
    {
      if (unfired.exists(id))
      {
        unfired.remove(id);
        fired.push(id);
        numRemaining--;

        if (logId != null) log('fired $id, $numRemaining remaining');

        if (numRemaining == 0)
        {
          if (logId != null) log('all callbacks fired');
          callback();
        }
      }
      else
        log('already fired $id');
    }
    unfired[id] = func;
    return func;
  }

  inline function log(msg):Void
  {
    if (logId != null) trace('$logId: $msg');
  }

  public function getFired():Array<String> return fired.copy();

  public function getUnfired():Array<Void->Void> return unfired.array();

  /**
   * Perform an FlxG.switchState with a nice transition
   * @param state
   * @param transitionTex
   * @param time
   */
  public static function coolSwitchState(state:NextState, transitionTex:String = "shaderTransitionStuff/coolDots", time:Float = 2)
  {
    var screenShit:FunkinSprite = FunkinSprite.create('shaderTransitionStuff/coolDots');
    var screenWipeShit:ScreenWipeShader = new ScreenWipeShader();

    screenWipeShit.funnyShit.input = screenShit.pixels;
    FlxTween.tween(screenWipeShit, {daAlphaShit: 1}, time, {
      ease: FlxEase.quadInOut,
      onComplete: function(twn)
      {
        screenShit.destroy();
        FlxG.switchState(state);
      }
    });
    FlxG.camera.filters = [
      new ShaderFilter(screenWipeShit)
    ];
  }
}
