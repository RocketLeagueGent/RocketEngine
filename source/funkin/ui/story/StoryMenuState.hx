package funkin.ui.story;

import flixel.addons.transition.FlxTransitionableState;
import flixel.FlxCamera;
import flixel.FlxSprite;
import flixel.group.FlxGroup.FlxTypedGroup;
import flixel.math.FlxPoint;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.math.FlxMath;
import flixel.util.FlxColor;
import flixel.util.FlxTimer;
import flixel.util.FlxStringUtil;
import funkin.audio.FunkinSound;
import funkin.data.story.level.LevelRegistry;
import funkin.data.song.SongRegistry;
import funkin.graphics.FunkinSprite;
import funkin.modding.events.ScriptEvent;
import funkin.modding.events.ScriptEventType;
import funkin.modding.events.ScriptEventDispatcher;
import funkin.play.PlayStatePlaylist;
import funkin.play.song.Song;
import funkin.save.Save;
import funkin.save.Save.SaveScoreData;
import funkin.ui.freeplay.GameplayModifiersSubState;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.MusicBeatState;
import funkin.ui.transition.LoadingState;
import funkin.ui.transition.stickers.StickerSubState;
import funkin.util.MathUtil;
import funkin.util.SwipeUtil;
import funkin.util.TouchUtil;
import funkin.ui.FullScreenScaleMode;

class StoryMenuState extends MusicBeatState
{
  static final DEFAULT_BACKGROUND_COLOR:FlxColor = FlxColor.fromString('#F9CF51');
  static final BACKGROUND_HEIGHT:Int = 400;

  var currentDifficultyId:String = 'normal';
  var currentLevelId:String = 'tutorial';
  var currentLevel:Level;
  var isLevelUnlocked:Bool;
  var currentLevelTitle:LevelTitle;
  var highScore:Int = 42069420;
  var highScoreLerp:Int = 12345678;
  var exitingMenu:Bool = false;
  var selectedLevel:Bool = false;
  //
  // RENDER OBJECTS
  //

  /**
   * The title of the level at the top.
   */
  var levelTitleText:FlxText;

  /**
   * The score text at the top.
   */
  var scoreText:FlxText;

  /**
   * The list of songs on the left.
   */
  var tracklistText:FlxText;

  /**
   * The titles of the levels in the middle.
   */
  var levelTitles:FlxTypedGroup<LevelTitle>;

  /**
   * The props in the center.
   */
  var levelProps:FlxTypedGroup<LevelProp>;

  /**
   * The background behind the props.
   */
  var levelBackground:FlxSprite;

  /**
   * The left arrow of the difficulty selector.
   */
  var leftDifficultyArrow:FlxSprite;

  /**
   * The right arrow of the difficulty selector.
   */
  var rightDifficultyArrow:FlxSprite;

  /**
   * The text of the difficulty selector.
   */
  var difficultySprite:FlxSprite;

  /**
   * List of available level IDs.
   */
  var levelList:Array<String> = [];

  var difficultySprites:Map<String, FlxSprite>;
  var stickerSubState:StickerSubState;
  var stagePreview:Null<StoryStagePreview> = null;
  var stageCamera:Null<FlxCamera> = null;
  var black:Null<FunkinSprite> = null;
  var originalCamBg:FlxColor = FlxColor.BLACK;
  var stageCamTargetZoom:Float = 1.0;
  var stageCamTargetScroll:FlxPoint = new FlxPoint();
  var stagePreviewRefreshDelay:Float = -1;
  var stagePreviewIdleTime:Float = 0;
  var difficultyHomesCaptured:Bool = false;
  var difficultyHome:FlxPoint = new FlxPoint();

  static var rememberedLevelId:Null<String> = null;
  static var rememberedDifficulty:Null<String> = Constants.DEFAULT_DIFFICULTY;

  // [STORY-PREVIEW] diagnostic: once per second while the menu is open, report
  // process memory and the preview cache count so idle-prewarm memory growth
  // can be measured from the log without a debugger.
  static var diagTimer:Float = 0;

  public function new(?stickers:StickerSubState = null)
  {
    super();

    if (stickers?.members != null)
    {
      stickerSubState = stickers;
    }
  }

  override function create():Void
  {
    super.create();

    // Guard: if the deferred psych-song registration hasn't run yet (fast
    // navigation), load synchronously so story levels referencing mod songs work.
    SongRegistry.instance.loadPsychSongEntries();

    levelList = LevelRegistry.instance.listSortedLevelIds();
    levelList = levelList.filter(function(id)
    {
      var levelData = LevelRegistry.instance.fetchEntry(id);
      if (levelData == null) return false;

      return levelData.isVisible();
    });
    if (levelList.length == 0) levelList = ['tutorial']; // Make sure there's at least one level to display.

    difficultySprites = new Map<String, FlxSprite>();

    transIn = FlxTransitionableState.defaultTransIn;
    transOut = FlxTransitionableState.defaultTransOut;

    playMenuMusic();

    if (stickerSubState != null)
    {
      this.persistentUpdate = true;
      this.persistentDraw = true;

      openSubState(stickerSubState);
      stickerSubState.degenStickers();
    }

    persistentUpdate = persistentDraw = true;

    rememberSelection();

    updateData();

    levelTitles = new FlxTypedGroup<LevelTitle>();
    levelTitles.zIndex = 15;
    add(levelTitles);

    // Dedicated stage-preview camera: transparent, drawn BEFORE the default UI
    // camera and excluded from the default draw set so UI sprites never
    // double-render. The live stage renders here with gameplay-like framing;
    // everything else stays on the default camera. Created before
    // updateBackground() because that builds the first preview.
    originalCamBg = FlxG.cameras.bgColor;
    stageCamera = new FlxCamera();
    stageCamera.bgColor = FlxColor.TRANSPARENT;
    FlxG.cameras.insert(stageCamera, 0, false);

    updateBackground();

    black = new FunkinSprite(levelBackground.x, 0).makeSolidColor(FlxG.width, Std.int(400 + levelBackground.y), FlxColor.BLACK);
    black.zIndex = levelBackground.zIndex - 1;
    add(black);

    levelProps = new FlxTypedGroup<LevelProp>();
    levelProps.zIndex = 1000;
    add(levelProps);

    updateProps();

    // x on tracklistText is set/updated later, we dont need to init it.
    // Sit just below the level background (was levelBackground.x — an x/y typo).
    tracklistText = new FlxText(0, levelBackground.y + levelBackground.height + 10, 0, 'Tracks', 32);
    tracklistText.setFormat('PhantomMuff 1.5 Plus', 32);
    tracklistText.alignment = CENTER;
    tracklistText.color = 0xFFE55777;
    // Above the black band (99) and background (100) so a bottom-clamped tracklist
    // stays readable; below level props (1000).
    tracklistText.zIndex = 501;
    add(tracklistText);

    scoreText = new FlxText(Math.max(FullScreenScaleMode.gameNotchSize.x, 10), 10, 0, 'HIGH SCORE: 42069420');
    scoreText.setFormat('PhantomMuff 1.5 Plus', 32);
    scoreText.zIndex = 1000;
    add(scoreText);

    levelTitleText = new FlxText(Math.max((FlxG.width * 0.7), FlxG.width - FullScreenScaleMode.gameNotchSize.x), 10, 0, 'LEVEL 1');
    levelTitleText.setFormat('PhantomMuff 1.5 Plus', 32, FlxColor.WHITE, RIGHT);
    levelTitleText.alpha = 0.7;
    levelTitleText.zIndex = 1000;
    add(levelTitleText);

    buildLevelTitles();

    final useNotch:Bool = Math.max(35, FullScreenScaleMode.gameNotchSize.x) != 35;
    leftDifficultyArrow = new FlxSprite(FlxG.width - (useNotch ? (FullScreenScaleMode.gameNotchSize.x) + 410 : 410), 480);
    leftDifficultyArrow.frames = Paths.getSparrowAtlas('storymenu/ui/arrows');
    leftDifficultyArrow.animation.addByPrefix('idle', 'leftIdle0');
    leftDifficultyArrow.animation.addByPrefix('press', 'leftConfirm0');
    leftDifficultyArrow.animation.play('idle');
    add(leftDifficultyArrow);

    buildDifficultySprite(Constants.DEFAULT_DIFFICULTY);
    buildDifficultySprite();

    rightDifficultyArrow = new FlxSprite(FlxG.width - (useNotch ? FullScreenScaleMode.gameNotchSize.x * 1.5 : 35), leftDifficultyArrow.y);
    rightDifficultyArrow.frames = leftDifficultyArrow.frames;
    rightDifficultyArrow.animation.addByPrefix('idle', 'rightIdle0');
    rightDifficultyArrow.animation.addByPrefix('press', 'rightConfirm0');
    rightDifficultyArrow.animation.play('idle');
    add(rightDifficultyArrow);

    add(difficultySprite);

    updateText();
    changeDifficulty();
    changeLevel();
    refresh();

    #if mobile
    addBackButton(FlxG.width - 230, FlxG.height - 170, FlxColor.WHITE, goBack, 0.7);
    #end

    #if FEATURE_TOUCH_CONTROLS
    FlxG.touches.swipeThreshold.y = 100;
    #end
  }

  function rememberSelection():Void
  {
    if (rememberedLevelId != null)
    {
      currentLevelId = rememberedLevelId;
    }
    if (rememberedDifficulty != null)
    {
      currentDifficultyId = rememberedDifficulty;
    }
  }

  function playMenuMusic():Void
  {
    FunkinSound.playMusic('freakyMenu', {
      overrideExisting: true,
      restartTrack: false,
      // Continue playing this music between states, until a different music track gets played.
      persist: true
    });
  }

  function updateData():Void
  {
    currentLevel = LevelRegistry.instance.fetchEntry(currentLevelId);
    if (currentLevel == null) throw 'Could not fetch data for level: ${currentLevelId}';
    isLevelUnlocked = currentLevel == null ? false : currentLevel.isUnlocked();
  }

  /**
   * Difficulties the currently selected level offers, falling back to the default when none are known.
   */
  function getDifficultyList():Array<String>
  {
    if (currentLevel == null) return [Constants.DEFAULT_DIFFICULTY];

    var difficulties:Array<String> = currentLevel.getDifficulties();
    return difficulties.length > 0 ? difficulties : [Constants.DEFAULT_DIFFICULTY];
  }

  function buildDifficultySprite(?diff:String):Void
  {
    if (diff == null) diff = currentDifficultyId;
    remove(difficultySprite);
    difficultySprite = difficultySprites.get(diff);
    if (difficultySprite == null)
    {
      difficultySprite = new FlxSprite(leftDifficultyArrow.x + leftDifficultyArrow.width + 10, leftDifficultyArrow.y);

      if (Assets.exists(Paths.file('images/storymenu/difficulties/${diff}.xml')))
      {
        difficultySprite.frames = Paths.getSparrowAtlas('storymenu/difficulties/${diff}');
        difficultySprite.animation.addByPrefix('idle', 'idle0', 24, true);
        if (Preferences.flashingLights) difficultySprite.animation.play('idle');
      }
      else
      {
        difficultySprite.loadGraphic(Paths.image('storymenu/difficulties/${diff}'));
      }

      difficultySprites.set(diff, difficultySprite);

      difficultySprite.x += (difficultySprites.get(Constants.DEFAULT_DIFFICULTY).width - difficultySprite.width) / 2;
    }
    difficultySprite.alpha = 0;

    difficultySprite.y = leftDifficultyArrow.y - 15;
    var targetY:Float = leftDifficultyArrow.y + 10;
    targetY -= (difficultySprite.height - difficultySprites.get(Constants.DEFAULT_DIFFICULTY).height) / 2;
    FlxTween.tween(difficultySprite, {y: targetY, alpha: 1}, 0.07);

    add(difficultySprite);
  }

  function buildLevelTitles():Void
  {
    levelTitles.clear();

    for (levelIndex in 0...levelList.length)
    {
      var levelId:String = levelList[levelIndex];
      var level:Level = LevelRegistry.instance.fetchEntry(levelId);
      if (level == null || !level.isVisible()) continue;

      // TODO: Readd lock icon if unlocked is false.

      var levelTitleItem:LevelTitle = new LevelTitle(0, Std.int(levelBackground.y + levelBackground.height + 10), level);
      levelTitleItem.targetY = ((levelTitleItem.height + 20) * levelIndex);
      levelTitleItem.screenCenter(X);
      levelTitles.add(levelTitleItem);
    }
  }

  override function update(elapsed:Float):Void
  {
    Conductor.instance.update();

    // Keep draining the deferred menu art while the story menu sits idle so
    // the menubackgrounds/storymenu layers land before gameplay entry.
    funkin.FunkinMemory.tickDeferredTexturePrewarm(elapsed);

    highScoreLerp = Std.int(MathUtil.snap(MathUtil.smoothLerpPrecision(highScoreLerp, highScore, elapsed, 0.307), highScore, 1));
    final scoreTextValue:String = 'LEVEL SCORE: ${FlxStringUtil.formatMoney(highScoreLerp, false, true)}';
    if (scoreText.text != scoreTextValue) scoreText.text = scoreTextValue;

    final titleValue:String = currentLevel.getTitle();
    if (levelTitleText.text != titleValue) levelTitleText.text = titleValue;

    levelTitleText.x = FlxG.width - (levelTitleText.width + Math.max(10, FullScreenScaleMode.gameNotchSize.x)); // Right align.

    if (stagePreviewRefreshDelay >= 0)
    {
      stagePreviewRefreshDelay -= elapsed;
      stagePreviewIdleTime = 0;
      if (stagePreviewRefreshDelay <= 0)
      {
        stagePreviewRefreshDelay = -1;
        refreshStagePreview();
      }
    }
    else if (subState == null)
    {
      // While the menu sits still, keep building one uncached week per idle
      // interval so scrolling is instant everywhere without a multi-second hitch
      // on entry. Gated on subState so sticker transitions and the modifiers
      // menu never hitch. Interval is wide (2.5s) because each build is a full
      // synchronous stage+characters load that can stall for seconds on mod
      // stages — back-to-back builds at 0.8s made the menu feel like it froze.
      stagePreviewIdleTime += elapsed;
      if (stagePreviewIdleTime >= 2.5)
      {
        stagePreviewIdleTime = 0;
        preloadNextUncachedWeek();
      }
    }

    handleKeyPresses();

    diagTimer += elapsed;
    if (diagTimer >= 1.0)
    {
      diagTimer = 0;
      final gcMem:Float = funkin.util.MemoryUtil.supportsGCMem() ? funkin.util.MemoryUtil.getGCMemory() : 0;
      final taskMem:Float = funkin.util.MemoryUtil.supportsTaskMem() ? funkin.util.MemoryUtil.getTaskMemory() : 0;
      trace('[STORY-PREVIEW] level=$currentLevelId diff=$currentDifficultyId cached=${StoryStagePreview.cachedCount()}'
        + ' gcMem=${Math.round(gcMem / 1048576)}MB taskMem=${Math.round(taskMem / 1048576)}MB');
    }

    if ((FlxG.sound.music?.volume ?? 1.0) < 0.8)
    {
      FlxG.sound.music.volume += 0.5 * elapsed;
    }

    if (stageCamera != null && stagePreview?.stage != null)
    {
      // Frame-rate independent glide toward the target frame; beat pulses
      // added on top decay back automatically through the same lerp.
      final factor:Float = 1 - Math.exp(-7 * elapsed);
      stageCamera.zoom += (stageCamTargetZoom - stageCamera.zoom) * factor;
      stageCamera.scroll.x += (stageCamTargetScroll.x - stageCamera.scroll.x) * factor;
      stageCamera.scroll.y += (stageCamTargetScroll.y - stageCamera.scroll.y) * factor;

      positionDifficultyOverGirlfriend();
    }

    super.update(elapsed);
  }

  function handleKeyPresses():Void
  {
    @:privateAccess
    if ((stickerSubState?.switchingState ?? false)) return;

    // Open the gameplay modifiers menu (same key as Freeplay). Blocked while a
    // level is launching (selectedLevel) or the menu is exiting.
    if (FlxG.keys.justPressed.CONTROL && subState == null && !exitingMenu && !selectedLevel)
    {
      final prevPersistent:Bool = persistentUpdate;
      persistentUpdate = false;

      final modifiers:GameplayModifiersSubState = new GameplayModifiersSubState();
      modifiers.closeCallback = function()
      {
        persistentUpdate = prevPersistent;
      };
      openSubState(modifiers);
      return;
    }

    if (!exitingMenu)
    {
      if (!selectedLevel)
      {
        if (controls.UI_UP_P || SwipeUtil.swipeUp)
        {
          changeLevel(-1);
          changeDifficulty(0);
        }

        if (controls.UI_DOWN_P || SwipeUtil.swipeDown)
        {
          changeLevel(1);
          changeDifficulty(0);
        }

        if (controls.FREEPLAY_JUMP_TO_TOP)
        {
          changeLevel(levelList.length);
          changeDifficulty(0);
        }

        if (controls.FREEPLAY_JUMP_TO_BOTTOM)
        {
          changeLevel(-levelList.length);
          changeDifficulty(0);
        }

        final wheelAmount:Int = Math.round(FlxMath.bound(FlxG.mouse.deltaWheel.y, -1, 1));

        if (wheelAmount != 0)
        {
          changeLevel(-wheelAmount);
        }

        // TODO: Querying UI_RIGHT_P (justPressed) after UI_RIGHT always returns false. Fix it!
        if (controls.UI_RIGHT_P #if FEATURE_TOUCH_CONTROLS
          || (SwipeUtil.swipeRight && TouchUtil.touch != null && TouchUtil.touch.deltaViewY < 10 && TouchUtil.touch.deltaViewY > -10)
          || (TouchUtil.pressAction(rightDifficultyArrow, null, false)) #end)
        {
          #if FEATURE_TOUCH_CONTROLS
          @:privateAccess
          if (TouchUtil.touch != null
            && !TouchUtil.pressAction(rightDifficultyArrow, null, false)) TouchUtil.touch._startY = TouchUtil.touch.viewY;
          #end
          changeDifficulty(1);
        }

        if (controls.UI_LEFT_P #if FEATURE_TOUCH_CONTROLS
          || (SwipeUtil.swipeLeft && TouchUtil.touch != null && TouchUtil.touch.deltaViewY < 10 && TouchUtil.touch.deltaViewY > -10)
          || (TouchUtil.pressAction(leftDifficultyArrow, null, false)) #end)
        {
          #if FEATURE_TOUCH_CONTROLS
          @:privateAccess
          if (TouchUtil.touch != null
            && !TouchUtil.pressAction(leftDifficultyArrow, null, false)) TouchUtil.touch._startY = TouchUtil.touch.viewY;
          #end
          changeDifficulty(-1);
        }

        if (controls.UI_RIGHT #if FEATURE_TOUCH_CONTROLS || TouchUtil.overlaps(rightDifficultyArrow) #end)
        {
          rightDifficultyArrow.animation.play('press');
        }
        else
        {
          rightDifficultyArrow.animation.play('idle');
        }

        if (controls.UI_LEFT #if FEATURE_TOUCH_CONTROLS || TouchUtil.overlaps(leftDifficultyArrow) #end)
        {
          leftDifficultyArrow.animation.play('press');
        }
        else
        {
          leftDifficultyArrow.animation.play('idle');
        }
      }

      if (controls.ACCEPT_P)
      {
        selectLevel();
      }

      #if FEATURE_TOUCH_CONTROLS
      if (!selectedLevel && TouchUtil.justReleased && !TouchUtil.overlaps(leftDifficultyArrow) && !SwipeUtil.justSwipedAny)
      {
        for (i in 0...levelTitles.members.length)
        {
          final item = levelTitles.members[i];
          final selectedItem = levelTitles.members[
            levelList.indexOf(currentLevelId)
          ];

          if (!TouchUtil.pressAction(item, null, false)) continue;

          (item == selectedItem) ? selectLevel() : changeLevel(i - levelList.indexOf(currentLevelId));
        }
      }
      #end
    }

    if (controls.BACK_P) goBack();
  }

  /**
   * Changes the selected level.
   * @param change +1 (down), -1 (up)
   */
  function changeLevel(change:Int = 0):Void
  {
    var currentIndex:Int = levelList.indexOf(currentLevelId);
    var prevIndex:Int = currentIndex;

    currentIndex += change;

    #if FEATURE_TOUCH_CONTROLS
    // Dont wrap around w/ touch.
    if (currentIndex < 0) currentIndex = 0;
    if (currentIndex >= levelList.length) currentIndex = levelList.length - 1;
    #else
    // Wrap around
    if (currentIndex < 0) currentIndex = levelList.length - 1;
    if (currentIndex >= levelList.length) currentIndex = 0;
    #end

    var previousLevelId:String = currentLevelId;
    currentLevelId = levelList[currentIndex];
    rememberedLevelId = currentLevelId;

    updateData();

    var difficultyList:Array<String> = getDifficultyList();
    if (!difficultyList.contains(currentDifficultyId))
    {
      var fallbackIndex:Int = difficultyList.indexOf(Constants.DEFAULT_DIFFICULTY);
      currentDifficultyId = difficultyList[fallbackIndex < 0 ? 0 : fallbackIndex];
      rememberedDifficulty = currentDifficultyId;
      buildDifficultySprite();
    }

    setDifficultyArrowsVisible(difficultyList.length > 1);

    for (index in 0...levelTitles.members.length)
    {
      var item:LevelTitle = levelTitles.members[index];

      if (index == currentIndex)
      {
        currentLevelTitle = item;
        item.alpha = 1.0;
      }
      else
      {
        item.alpha = 0.6;
      }
    }

    if (currentIndex != prevIndex) FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);

    repositionTitles();
    updateText();
    updateBackground(previousLevelId);
    updateProps();

    refresh();
  }

  /**
   * Changes the selected difficulty.
   * @param change +1 (right) to increase difficulty, -1 (left) to decrease difficulty
   */
  function changeDifficulty(change:Int = 0):Void
  {
    var difficultyList:Array<String> = getDifficultyList();
    var currentIndex:Int = difficultyList.indexOf(currentDifficultyId);
    if (currentIndex < 0) currentIndex = difficultyList.indexOf(Constants.DEFAULT_DIFFICULTY);
    if (currentIndex < 0) currentIndex = 0;

    currentIndex += change;

    // Wrap around
    if (currentIndex < 0) currentIndex = difficultyList.length - 1;
    if (currentIndex >= difficultyList.length) currentIndex = 0;

    var hasChanged:Bool = currentDifficultyId != difficultyList[currentIndex];
    currentDifficultyId = difficultyList[currentIndex];
    rememberedDifficulty = currentDifficultyId;

    setDifficultyArrowsVisible(difficultyList.length > 1);

    if (hasChanged)
    {
      buildDifficultySprite();
      if (change != 0) FunkinSound.playOnce(Paths.sound('scrollMenu'), 0.4);
      // Disable the funny music thing for now.
      // funnyMusicThing();
    }

    updateText();
    refresh();
  }

  final FADE_OUT_TIME:Float = 1.5;

  function funnyMusicThing():Void
  {
    if (currentDifficultyId == 'nightmare')
    {
      FlxG.sound.music.fadeOut(FADE_OUT_TIME, 0.0);
    }
    else
    {
      FlxG.sound.music.fadeOut(FADE_OUT_TIME, 1.0);
    }
  }

  override public function dispatchEvent(event:ScriptEvent):Void
  {
    // super.dispatchEvent(event) dispatches event to module scripts.
    super.dispatchEvent(event);

    if (levelProps?.members != null && levelProps.members.length > 0)
    {
      // Dispatch event to props.
      for (prop in levelProps.members)
      {
        ScriptEventDispatcher.callEvent(prop, event);
      }
    }

    // Dispatch event to the live stage preview (stage scripts + characters).
    if (stagePreview?.stage != null)
    {
      ScriptEventDispatcher.callEvent(stagePreview.stage, event);
      stagePreview.stage.dispatchToCharacters(event);

      // Gameplay-style beat bump; the update() glide decays it back.
      if (event.type == ScriptEventType.SONG_BEAT_HIT && stageCamera != null) stageCamera.zoom += 0.015;
    }
  }

  function selectLevel():Void
  {
    if (!currentLevel.isUnlocked())
    {
      FunkinSound.playOnce(Paths.sound('cancelMenu'));
      return;
    }

    if (selectedLevel) return;

    selectedLevel = true;

    FunkinSound.playOnce(Paths.sound('confirmMenu'));

    currentLevelTitle.isFlashing = true;

    for (prop in levelProps.members)
    {
      prop.playConfirm();
    }

    Paths.setCurrentLevel(currentLevel.id);

    PlayStatePlaylist.playlistSongIds = currentLevel.getSongs();
    PlayStatePlaylist.isStoryMode = true;
    PlayStatePlaylist.campaignScore = 0;

    var targetSongId:String = PlayStatePlaylist.playlistSongIds.shift();

    var targetSong:Song = SongRegistry.instance.fetchEntry(targetSongId, {variation: Constants.DEFAULT_VARIATION});
    // RocketEngine: fabricate any missing difficulties (Erect/Nightmare, or
    // easy/normal/hard on hard-only songs) so Story Mode can launch all of them.
    targetSong?.ensureFallbackDifficulties();

    PlayStatePlaylist.campaignId = currentLevel.id;
    PlayStatePlaylist.campaignTitle = currentLevel.getTitle();
    PlayStatePlaylist.campaignDifficulty = currentDifficultyId;

    Highscore.talliesLevel = new funkin.Highscore.Tallies();

    new FlxTimer().start(1, function(tmr:FlxTimer)
    {
      #if mobile
      FlxTween.tween(backButton, {alpha: 0}, 0.2, {ease: FlxEase.quadOut});
      #end

      FlxTransitionableState.skipNextTransIn = false;
      FlxTransitionableState.skipNextTransOut = false;

      var targetVariation:String = targetSong.getFirstValidVariation(PlayStatePlaylist.campaignDifficulty);
      // Fabricated Erect/Nightmare difficulties (songs with no erect metadata on disk)
      // live under the 'erect' variation, which isn't in `variations`, so
      // getFirstValidVariation() can't find them — check the difficulties map directly.
      if (targetVariation == null && targetSong.hasDifficulty(PlayStatePlaylist.campaignDifficulty, 'erect'))
      {
        targetVariation = 'erect';
      }
      if (targetVariation == null) targetVariation = Constants.DEFAULT_VARIATION;
      // Resolve the instrumental too: Erect songs carry Inst-erect via characters.instrumental.
      var targetInstId:String = targetSong.getBaseInstrumentalId(PlayStatePlaylist.campaignDifficulty,
        targetSong.getDifficulty(PlayStatePlaylist.campaignDifficulty, targetVariation)?.variation ?? targetVariation);

      FlxG.camera.fade(FlxColor.BLACK, 0.2, false, function()
      {
        LoadingState.loadPlayState({
          targetSong: targetSong,
          targetDifficulty: PlayStatePlaylist.campaignDifficulty,
          targetVariation: targetVariation,
          targetInstrumental: targetInstId
        }, true);
      });
    });
  }

  function updateBackground(?previousLevelId:String = ''):Void
  {
    if (levelBackground == null || previousLevelId == '')
    {
      // Build a new background and display it immediately.
      levelBackground = currentLevel.buildBackground();
      levelBackground.x = 0;
      levelBackground.y = 56;
      levelBackground.zIndex = 100;
      levelBackground.alpha = 1.0; // Not hidden.
      add(levelBackground);
    }
    else if (previousLevelId == currentLevelId)
    {
      // Same level selected (initial create, or wrapping a single-week list).
      // The old and new backgrounds are identical, so skip the crossfade entirely.
      // Crossfading here would add a duplicate background after the final refresh(),
      // then remove the old one 0.6s later (post-refresh null hole), which could
      // reorder members and push level props behind the background.
    }
    else
    {
      var previousLevel = LevelRegistry.instance.fetchEntry(previousLevelId);

      if (currentLevel.isBackgroundSimple() && previousLevel.isBackgroundSimple())
      {
        var previousColor:FlxColor = previousLevel.getBackgroundColor();
        var currentColor:FlxColor = currentLevel.getBackgroundColor();
        if (previousColor != currentColor)
        {
          // Both the previous and current level were simple backgrounds.
          // Fade between colors directly, rather than fading one background out and another in.
          // cancels potential tween in progress, and tweens from there
          FlxTween.cancelTweensOf(levelBackground);
          FlxTween.color(levelBackground, 0.9, levelBackground.color, currentColor, {ease: FlxEase.quartOut});
        }
        else
        {
          // Do no fade at all if the colors aren't different.
        }
      }
      else
      {
        // Either the previous or current level has a complex background.
        // We need to fade the old background out and the new one in.

        // Reference the old background and fade it out.
        var oldBackground:FlxSprite = levelBackground;
        FlxTween.tween(oldBackground, {alpha: 0.0}, 0.6, {
          ease: FlxEase.linear,
          onComplete: function(_)
          {
            // Splice (not default remove) so no null hole is left in members —
            // any add() after this would otherwise fill that hole at index 0 and
            // a later refresh() would leave level props behind the background.
            remove(oldBackground, true);
            refresh();
          }
        });

        // Build a new background and fade it in.
        levelBackground = currentLevel.buildBackground();
        levelBackground.x = 0;
        levelBackground.y = 56;
        levelBackground.alpha = 0.0; // Hidden to start.
        levelBackground.zIndex = 100;
        add(levelBackground);

        FlxTween.tween(levelBackground, {alpha: 1.0}, 0.6, {
          ease: FlxEase.linear
        });
      }
    }

    scheduleStagePreviewRefresh();
  }

  /**
   * Debounce the preview build: fast week-scrolling builds only the week you
   * settle on, not every week you cross (each build = stage parse + CREATE +
   * three character fetches). The static background shows until it fires.
   */
  function scheduleStagePreviewRefresh():Void
  {
    stagePreviewRefreshDelay = 0.15;
  }

  function preloadNextUncachedWeek():Void
  {
    final len:Int = levelList.length;
    if (len == 0) return;

    // [STORY-PREVIEW-BUILD] Idle prewarm is gated to levels KNOWN to build
    // cheaply (< 1500ms on their last build). Cold or heavy weeks are NOT
    // built here — a build runs inside the menu's update loop and would freeze
    // browsing for its full wall time (measured up to 57s for week7). Heavy
    // weeks build synchronously on deliberate selection instead.
    var startIdx:Int = levelList.indexOf(currentLevelId);
    if (startIdx < 0) startIdx = 0;

    for (i in 0...len)
    {
      final levelId:String = levelList[(startIdx + i) % len];
      if (StoryStagePreview.isAttempted(levelId, currentDifficultyId)) continue;
      // Only prewarm levels proven fast; unknown-cost levels wait for the
      // player to actually select them.
      final lastMs:Null<Int> = StoryStagePreview.getLastBuildMs(levelId);
      if (lastMs == null || lastMs > 1500) continue;

      final level:Null<Level> = LevelRegistry.instance.fetchEntry(levelId);
      if (level == null || !level.isVisible()) continue;

      final t0 = haxe.Timer.stamp();
      StoryStagePreview.fetchForLevel(levelId, currentDifficultyId);
      trace('[STORY-PREVIEW-BUILD] prewarm level=$levelId took=${Math.round((haxe.Timer.stamp() - t0) * 1000)}ms');

      // The selected week just finished building: swap the static background
      // for the live preview on the next idle tick.
      if (levelId == currentLevelId) scheduleStagePreviewRefresh();
      return; // One build per idle tick so the menu never stalls for long.
    }
  }

  /**
   * Show the live stage preview for the selected week (stage + characters dancing
   * to the menu music). Falls back to the static background art whenever the
   * week has no resolvable stage data.
   */
  function refreshStagePreview():Void
  {
    final t0 = haxe.Timer.stamp();
    // Build (or fetch) the live preview for the selected week. The build is
    // synchronous and can take seconds on cold heavy weeks — but it only runs
    // when the user deliberately lands on a week, and never during idle
    // browsing: preloadNextUncachedWeek() only prewarms levels that are known
    // to build cheaply (< 1500ms, see StoryStagePreview.lastBuildMs).
    final preview:Null<StoryStagePreview> = StoryStagePreview.fetchForLevel(currentLevelId, currentDifficultyId);
    trace('[STORY-PREVIEW-BUILD] select level=$currentLevelId took=${Math.round((haxe.Timer.stamp() - t0) * 1000)}ms');

    if (stagePreview != preview)
    {
      if (stagePreview?.stage != null)
      {
        remove(stagePreview.stage, true);
      }

      stagePreview = preview;

      if (stagePreview?.stage != null)
      {
        stagePreview.stage.zIndex = 100;
        // preAdd propagates these cameras to members added later (A-Bot etc).
        stagePreview.stage.cameras = [stageCamera];
        add(stagePreview.stage);

        applyStageCameraFraming(stagePreview);

        stagePreview.stage.alpha = 0.0;
        FlxTween.tween(stagePreview.stage, {alpha: 1.0}, 0.4, {ease: FlxEase.linear});
      }

      refresh();
    }

    var previewActive:Bool = stagePreview?.stage != null;
    if (levelBackground != null) levelBackground.visible = !previewActive;
    if (black != null) black.visible = !previewActive;

    // While the live stage is up, hide every piece of menu chrome except the
    // difficulty name, which update() floats over GF (arrows stay hidden).
    if (levelTitles != null)
    {
      for (title in levelTitles.members)
      {
        if (title != null) title.visible = !previewActive;
      }
    }
    if (tracklistText != null) tracklistText.visible = !previewActive;
    if (scoreText != null) scoreText.visible = !previewActive;
    if (levelTitleText != null) levelTitleText.visible = !previewActive;
    if (levelProps != null)
    {
      for (prop in levelProps.members)
      {
        if (prop != null) prop.visible = !previewActive;
      }
    }

    // The default camera clears itself with an opaque state background every
    // frame, which would paint over the stage camera underneath it. Clear both
    // transparently while the preview is live, restore otherwise; the stage
    // camera itself clears black so the contain-fit letterbox reads as bars.
    if (stageCamera != null)
    {
      stageCamera.bgColor = previewActive ? FlxColor.BLACK : FlxColor.TRANSPARENT;
      FlxG.cameras.bgColor = previewActive ? FlxColor.TRANSPARENT : originalCamBg;
    }

    if (!previewActive) restoreDifficultyLayout();
  }

  /**
   * Frame the shared stage camera like a whole-stage view: fit zoom + scroll
   * targets that update() glides toward, so switching weeks eases instead of
   * snapping, and the beat pulse can ride on top and decay naturally.
   */
  function applyStageCameraFraming(preview:StoryStagePreview):Void
  {
    if (stageCamera == null || preview?.stage == null) return;

    final frame = preview.getStageFitFrame();
    stageCamTargetZoom = frame.zoom;
    stageCamTargetScroll.set(frame.scroll.x, frame.scroll.y);
  }

  /**
   * While the live stage is up, float the difficulty name centered over GF.
   * The arrows stay hidden; uses flixel's camera transform (screen =
   * (world - scroll - size/2) * zoom + size/2), matching getStageFitFrame.
   */
  function positionDifficultyOverGirlfriend():Void
  {
    if (stageCamera == null || difficultySprite == null) return;

    final gfCenter:Null<FlxPoint> = stagePreview?.getGirlfriendCenter();
    if (gfCenter == null) return;

    if (!difficultyHomesCaptured)
    {
      difficultyHomesCaptured = true;
      difficultyHome.set(difficultySprite.x, difficultySprite.y);
    }

    final screenX:Float = (gfCenter.x - stageCamera.scroll.x - stageCamera.width * 0.5) * stageCamera.zoom + stageCamera.width * 0.5;
    final screenY:Float = (gfCenter.y - stageCamera.scroll.y - stageCamera.height * 0.5) * stageCamera.zoom
      + stageCamera.height * 0.5;
    gfCenter.put();

    difficultySprite.x = screenX - (difficultySprite.width / 2);
    difficultySprite.y = screenY - (difficultySprite.height / 2);
  }

  /**
   * Put the difficulty selector back where the menu normally lays it out when
   * the live stage preview goes away, and bring its arrows back.
   */
  function restoreDifficultyLayout():Void
  {
    setDifficultyArrowsVisible(getDifficultyList().length > 1);

    if (!difficultyHomesCaptured) return;

    difficultyHomesCaptured = false;
    difficultySprite.setPosition(difficultyHome.x, difficultyHome.y);
  }

  /**
   * Arrow visibility follows one rule everywhere: hidden while the live stage
   * preview floats the difficulty name over GF, otherwise gated on there
   * being more than one difficulty to choose between.
   */
  function setDifficultyArrowsVisible(allowed:Bool):Void
  {
    final show:Bool = allowed && stagePreview?.stage == null;
    leftDifficultyArrow.visible = show;
    rightDifficultyArrow.visible = show;
  }

  override function destroy():Void
  {
    if (stagePreview?.stage != null) remove(stagePreview.stage, true);
    StoryStagePreview.disposeAll();
    stagePreview = null;

    if (stageCamera != null)
    {
      FlxG.cameras.remove(stageCamera, true);
      stageCamera = null;
    }
    FlxG.cameras.bgColor = originalCamBg;

    super.destroy();
  }

  function updateProps():Void
  {
    // Snapshot the pool before rebuilding: buildProps() claims pooled props by
    // assetPath (not index), so the result may be REORDERED relative to the
    // group. replace()-by-index on a reordered list duplicates members and
    // drops others, leaving props behind the background after refresh().
    // clear() only empties the members array — it never destroys the sprites —
    // so pooled props survive with their idle animations intact.
    var pooled:Array<LevelProp> = [for (prop in levelProps.members) if (prop != null) prop];
    var nextProps:Array<LevelProp> = currentLevel.buildProps(pooled);

    levelProps.clear();

    for (prop in nextProps)
    {
      prop.x += (FullScreenScaleMode.gameCutoutSize.x / 4);
      prop.zIndex = 1000;
      levelProps.add(prop);
    }

    refresh();
  }

  function updateText():Void
  {
    tracklistText.text = 'TRACKS\n\n';
    tracklistText.text += currentLevel.getSongDisplayNames(currentDifficultyId).join('\n');

    tracklistText.screenCenter(X);
    tracklistText.x -= (FlxG.width * 0.33);

    // Keep long tracklists (4+ songs) on screen: clamp the bottom edge to the
    // window instead of letting it run past the bottom of the screen.
    final baseY:Float = levelBackground.y + levelBackground.height + 10;
    tracklistText.y = Math.min(baseY, FlxG.height - tracklistText.height - 12);

    var levelScore:Null<SaveScoreData> = Save.instance.getLevelScore(currentLevelId, currentDifficultyId);
    highScore = levelScore?.score ?? 0;
    // levelScore.accuracy
  }

  function goBack():Void
  {
    @:privateAccess
    if (exitingMenu || selectedLevel || (stickerSubState?.switchingState ?? false)) return;

    exitingMenu = true;
    FlxG.keys.enabled = false;
    FlxG.switchState(() -> new MainMenuState());
    FunkinSound.playOnce(Paths.sound('cancelMenu'));
  }

  /**
   * Reposition titles based on the currently selected one.
   */
  function repositionTitles()
  {
    var currentIndex:Int = levelList.indexOf(currentLevelId);

    // The current item should be at y 480.
    levelTitles.members[currentIndex].targetY = 480;

    // Every item above it should be positioned in relation to the next item.
    if (currentIndex > 0)
    {
      for (i in 0...currentIndex)
      {
        var itemIndex:Int = currentIndex - 1 - i;
        var nextItem:LevelTitle = levelTitles.members[itemIndex + 1];
        levelTitles.members[itemIndex].targetY = nextItem.targetY - Math.max(levelTitles.members[itemIndex].height + 20, 125);
      }
    }

    // Every item below it should be positioned in relation to the previous item.
    if (currentIndex < levelTitles.members.length - 1)
    {
      for (i in (currentIndex + 1)...levelTitles.members.length)
      {
        var previousItem:LevelTitle = levelTitles.members[i - 1];
        levelTitles.members[i].targetY = previousItem.targetY + (previousItem.height + 20);
      }
    }
  }
}
