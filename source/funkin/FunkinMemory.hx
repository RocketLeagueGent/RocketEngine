package funkin;

import flixel.graphics.FlxGraphic;
import flixel.FlxG;
import funkin.play.notes.notestyle.NoteStyle;
import openfl.utils.AssetType;
import openfl.Assets;
import openfl.system.System;
import openfl.media.Sound;
import lime.graphics.Image;
import haxe.io.Bytes;
import lime.app.Future;
import lime.app.Promise;
import funkin.audio.AudioCache;
import funkin.graphics.GPUBitmap;

/**
 * Handles caching of textures and sounds for the game.
 * I did this hello, this can be improved later on and I have ideas on how, but for now this functions well enough. -Zack
 */
@:nullSafety
class FunkinMemory
{
  static var permanentCachedTextures:Map<String, FlxGraphic> = [];
  static var currentCachedTextures:Map<String, FlxGraphic> = [];
  static var previousCachedTextures:Map<String, FlxGraphic> = [];
  static var permanentCachedSounds:Map<String, Sound> = [];
  static var currentCachedSounds:Map<String, Sound> = [];
  static var previousCachedSounds:Map<String, Sound> = [];
  static var purgeFilter:Array<String> = ['/week', '/characters', '/charSelect', '/results'];

  /**
   * Caches textures that are always required.
   */
  public static inline function initialCache():Void
  {
    var allImages:Array<String> = Assets.list(AssetType.IMAGE);
    funkin.util.BootTimer.mark('[perf] initialCache: list images (${allImages.length})');

    var menuKeys:Array<String> = [];
    for (file in allImages)
    {
      var isMenuLayer:Bool = file.contains('ui/') || file.contains('storymenu/') || file.contains('menubackgrounds/');

      if (!(file.endsWith('.png') #if FEATURE_COMPRESSED_TEXTURES || file.endsWith('.astc') #end)
        || file.contains('chart-editor')
        || !isMenuLayer)
      {
        continue;
      }

      menuKeys.push(file.replace(' ', '')); // Handle stray spaces.
    }

    var menuResolved:Array<String> = [];
    for (file in menuKeys)
    {
      menuResolved.push((file.contains('shared') || Assets.exists('shared:$file', AssetType.IMAGE)) ? 'shared:$file' : file);
    }

    // Explicit warmup keys (see below), collected before the parallel decode.
    var explicitKeys:Array<String> = [];

    explicitKeys.push(Paths.image('healthBar'));
    explicitKeys.push(Paths.image('menuDesat'));
    explicitKeys.push(Paths.image('notes', 'shared'));
    explicitKeys.push(Paths.image('noteSplashes', 'shared'));
    explicitKeys.push(Paths.image('noteStrumline', 'shared'));
    explicitKeys.push(Paths.image('NOTE_hold_assets'));
    // dude
    explicitKeys.push(Paths.image('fonts/bold', null));
    explicitKeys.push(Paths.image('fonts/default', null));
    explicitKeys.push(Paths.image('fonts/freeplay-clear', null));

    // Menu warmup: flixel destroys non-persistent graphics on every state switch
    // (main menu <-> options, story mode purge), which forced a full disk reload
    // and made menu transitions take seconds. Keep the menu layer resident.
    explicitKeys.push(Paths.image('menuBG'));

    // Main menu item atlases as MainMenuState resolves them
    // (story_mode -> storymode, achievements -> awards, options -> menu_options).
    var menuItemAtlases:Array<String> = ['storymode', 'freeplay', 'credits', 'awards', 'menu_options'];
    #if desktop
    // MODS banner ships with the assets; skip quietly if a build lacks it.
    if (openfl.Assets.exists(Paths.image('mainmenu/menu_mods'))) menuItemAtlases.push('menu_mods');
    #end
    for (menuItem in menuItemAtlases)
    {
      explicitKeys.push(Paths.image('mainmenu/$menuItem'));
    }

    // Freeplay static layer: selector, capsule kit, score/clear UI, transitions,
    // and the default character background. Per-song album art stays lazy.
    // These are NEVER shown at boot (title screen), so they are NOT decoded in
    // initialCache — they go on a deferred queue drained during menu idle time
    // (tickDeferredTexturePrewarm), which moves ~2.2s of decode out of boot.
    final freeplayKeys:Array<String> = [];
    for (freeplayAsset in [
      'freeplay/rankVignette',
      'freeplay/clearBox',
      'freeplay/transitionGradient',
      'freeplay/highscore',
      'freeplay/sparks',
      'freeplay/sparksadd',
      'freeplay/sparkle',
      'freeplay/favHeart',
      'freeplay/rankbadges',
      'freeplay/freeplaySelector',
      'freeplay/freeplayCapsule/capsule/freeplayCapsule',
      'freeplay/freeplayCapsule/bpmtext',
      'freeplay/freeplayCapsule/difficultytext',
      'freeplay/freeplayCapsule/new',
      'freeplay/freeplayCapsule/bignumbers',
      'freeplay/freeplayCapsule/smallnumbers',
      'freeplay/freeplayBGweek1-bf'
    ])
    {
      freeplayKeys.push(Paths.image(freeplayAsset));
    }

    // [parallel decode ruled out] TWO approaches measured and dead:
    // 1. lime Image.loadFromBytes futures: 0/116 settled in 15s — with
    //    lime_threads off they'd complete synchronously, but the pool delivers
    //    completion via the main event loop, which doesn't run during boot;
    //    spin-wait burned its timeout and regressed boot 13.3s -> 35.9s.
    // 2. Real hxcpp worker threads calling Image.loadFromBytes: throws
    //    "Call new ThreadPool() only from the main thread" — lime's decode
    //    always creates a ThreadPool internally. All 116 jobs failed instantly.
    // The sequential decode below (~2.4s for the set) is the working path.
    // To parallelize for real, decode PNGs with the pure-Haxe `format` library
    // on workers and construct pixels on the main thread.
    // [defer] The heavy menu-LAYER art (ui/, storymenu/, menubackgrounds/ —
    // full-screen story BGs are the bulk of the 2.15s) is DEFERRED to the idle
    // drain (tickDeferredTexturePrewarm), ahead of the freeplay art. Only the
    // boot-critical pieces stay synchronous: menuBG (title backdrop),
    // mainmenu item atlases, fonts, and gameplay-critical note/bar pieces.
    funkin.util.BootTimer.mark('[perf] initialCache: menu images (${menuKeys.length})');
    for (key in explicitKeys)
    {
      permanentCacheTexture(key);
    }
    funkin.util.BootTimer.mark('[perf] initialCache: menu+mainmenu boot-critical textures');

    // Menu-layer art is deferred, not boot-cached; freeplay art follows it
    // in the same drain queue.
    deferredTextureKeys = menuResolved.filter(function(key) return !permanentCachedTextures.exists(key) && !currentCachedTextures.exists(key));
    deferredTextureKeys = deferredTextureKeys.concat(freeplayKeys.filter(function(key) return !permanentCachedTextures.exists(key) && !currentCachedTextures.exists(key)));
    funkin.util.BootTimer.mark('[perf] initialCache: deferred menu+freeplay art (${deferredTextureKeys.length} keys)');

    var allSounds:Array<String> = Assets.list(AssetType.SOUND);
    funkin.util.BootTimer.mark('[perf] initialCache: list sounds (${allSounds.length})');

    // Countdown, miss-note and offsets-loop sounds are NOT pre-cached: booting
    // decodes them at ~2s total while the title screen never plays them.
    // FunkinSound falls back to a disk load on first use; the files are tiny.

    permanentCacheSound(Paths.sound('cancelMenu'));
    permanentCacheSound(Paths.sound('confirmMenu'));
    permanentCacheSound(Paths.sound('screenshot'));
    permanentCacheSound(Paths.sound('scrollMenu'));
    permanentCacheSound(Paths.sound('soundtray/Voldown'));
    permanentCacheSound(Paths.sound('soundtray/VolMAX'));
    permanentCacheSound(Paths.sound('soundtray/Volup'));
    permanentCacheSound(Paths.music('freakyMenu/freakyMenu'));
    funkin.util.BootTimer.mark('[perf] initialCache: sounds (explicit only)');
  }

  /**
   * Decodes a batch of textures in parallel on REAL hxcpp worker threads
   * (`cpp.vm.Thread`), then installs the resulting graphics on the MAIN thread
   * (BitmapData/GL must stay on the main thread) under their asset keys so
   * later `FlxGraphic.fromAssetKey` calls hit the bitmap cache instead of
   * decoding again. Bytes are read on the main thread only (mod redirect state
   * is not thread-safe); workers only run `Image.loadFromBytes`, which is a
   * pure-Haxe decode and safe off-thread. A 15s wall-time guard bails out —
   * any key not installed here still goes through the sequential
   * `permanentCacheTexture` path in the caller. No-op on non-cpp targets.
   * @param keys Asset keys to prewarm, in priority order.
   */
  public static function prewarmTexturesThreaded(keys:Array<String>):Void
  {
    #if cpp
    // NOTE: the lime-Future variant of this function NEVER settled (0/116
    // futures completed in 15s — lime's job pool doesn't run on this setup),
    // which regressed boot 13.3s -> 35.9s on 2026-11-13. Real OS threads do
    // run; hxcpp's GC is thread-aware, and each worker keeps its own context.
    final workerCount:Int = 4;
    final jobs:Array<{key:String, bytes:Bytes}> = [];

    for (key in keys)
    {
      if (permanentCachedTextures.exists(key) || currentCachedTextures.exists(key)) continue;
      if (!Assets.exists(key, AssetType.IMAGE)) continue;
      // getBytes throws Invalid Cast for assets registered as embedded classes
      // (lime fallback library casts a class instance to Bytes); those keys fall
      // through to the sequential permanentCacheTexture path instead.
      final bytes:Null<Bytes> = try Assets.getBytes(key) catch (e:Dynamic) null;
      if (bytes == null) continue;
      jobs.push({key: key, bytes: bytes});
    }
    if (jobs.length == 0) return;

    funkin.util.BootTimer.mark('[perf] prewarm: dispatched ${jobs.length} decodes on ${workerCount} hxcpp threads');

    final mainThread:cpp.vm.Thread = cpp.vm.Thread.current();
    final chunkSize:Int = Std.int(Math.ceil(jobs.length / workerCount));
    for (w in 0...workerCount)
    {
      final chunk:Array<{key:String, bytes:Bytes}> = jobs.slice(w * chunkSize, Std.int(Math.min((w + 1) * chunkSize, jobs.length)));
      if (chunk.length == 0) continue;
      cpp.vm.Thread.create(function() {
        for (job in chunk)
        {
          var img:Null<Image> = null;
          var err:Null<String> = null;
          try
          {
            // loadFromBytes returns a Future; with lime_threads NOT defined it
            // decodes SYNCHRONOUSLY inside the future, so .result() returns
            // immediately on this worker thread.
            img = Image.loadFromBytes(job.bytes).result();
          }
          catch (e:Dynamic)
          {
            img = null;
            err = Std.string(e);
          }
          mainThread.sendMessage({key: job.key, img: img, err: err});
        }
      });
    }

    // Blocking-ish receive loop with a wall-time guard. Failed decodes arrive
    // with img == null and are skipped (caller's sequential path covers them).
    var received:Int = 0;
    var installed:Int = 0;
    var failed:Int = 0;
    var firstErr:Null<String> = null;
    var waitedMs:Int = 0;
    while (received < jobs.length && waitedMs < 15000)
    {
      final msg:Dynamic = cpp.vm.Thread.readMessage(false);
      if (msg != null)
      {
        received++;
        final r:{key:String, img:Null<Image>, err:String} = msg;
        if (r.img != null)
        {
          installDecodedGraphic(r.key, r.img);
          installed++;
        }
        else
        {
          failed++;
          if (firstErr == null) firstErr = '(${r.key}) ${r.err}';
        }
        continue;
      }
      Sys.sleep(0.002);
      waitedMs += 2;
    }
    funkin.util.BootTimer.mark('[perf] prewarm: hxcpp decode complete (${installed}/${jobs.length} installed, ${failed} failed, ${waitedMs}ms${firstErr != null ? ' FIRST_ERR: ' + firstErr : ''})');
    #else
    // Non-cpp targets (html5): the sequential permanentCacheTexture loop in
    // initialCache() handles every key.
    #end
  }

  /**
   * Registers an already-decoded image as a persistent FlxGraphic under the
   * given asset key — mirrors what FlxGraphic.fromAssetKey does after its
   * (expensive, synchronous) decode step.
   */
  static function installDecodedGraphic(key:String, img:lime.graphics.Image):Void
  {
    final bitmap:openfl.display.BitmapData = openfl.display.BitmapData.fromImage(img);
    if (bitmap == null)
    {
      FlxG.log.warn('Threaded prewarm: null BitmapData for $key');
      return;
    }
    final graphic:Null<FlxGraphic> = FlxGraphic.fromBitmapData(bitmap, false, key);
    if (graphic == null) return;
    // fromBitmapData's key arg already sets assetsKey (public var is default-null).
    graphic.persist = true;
    GPUBitmap.toGPU(graphic); // Stage3D: drop the system-RAM copy once uploaded (no-op on html5).
    permanentCachedTextures.set(key, graphic);
    currentCachedTextures.set(key, graphic);
    forceRender(graphic);
  }

  /**
   * Deferred freeplay-art queue: keys NOT decoded at boot, drained one decode
   * per idle window by tickDeferredTexturePrewarm() so entering menus later
   * hits the warm cache instead of decoding on sprite creation.
   */
  static var deferredTextureKeys:Array<String> = [];
  static var deferredIdleTime:Float = 0;
  static var deferredFlushTimer:Float = 0;
  static var deferredFlushedCount:Int = 0;
  static var deferredFlushMsTotal:Float = 0;

  /**
   * Call from a state's update() loop (MainMenuState, FreeplayState). Drains
   * the deferred texture queue during idle time: one decode per 0.3s after
   * 0.5s of no input, so navigation never hitches and each decode is an
   * isolated ~30-80ms blip instead of one multi-second freeze.
   * @param elapsed Frame delta, seconds.
   */
  public static function tickDeferredTexturePrewarm(elapsed:Float):Void
  {
    if (deferredTextureKeys.length == 0) return;

    if (FlxG.keys.justPressed.ANY || FlxG.mouse.justPressed || FlxG.mouse.wheel != 0)
    {
      deferredIdleTime = 0;
      deferredFlushTimer = 0;
      return;
    }
    deferredIdleTime += elapsed;
    if (deferredIdleTime < 0.5) return;

    deferredFlushTimer += elapsed;
    if (deferredFlushTimer < 0.3) return;
    deferredFlushTimer = 0;

    // Pop until we find a key that is not already cached.
    var key:Null<String> = null;
    while (deferredTextureKeys.length > 0)
    {
      key = deferredTextureKeys.shift();
      if (key != null && (permanentCachedTextures.exists(key) || currentCachedTextures.exists(key))) key = null else break;
    }
    if (key == null)
    {
      if (deferredTextureKeys.length == 0)
      {
        funkin.util.BootTimer.mark('[perf] deferred prewarm: queue drained (${deferredFlushedCount} flushed, ${Math.round(deferredFlushMsTotal)}ms total decode)');
      }
      return;
    }

    final t0:Float = haxe.Timer.stamp();
    permanentCacheTexture(key);
    deferredFlushMsTotal += (haxe.Timer.stamp() - t0) * 1000;
    deferredFlushedCount++;
  }

  /**
   * Clears the current texture and sound caches.
   * @param callGarbageCollector Whether to call the system's garbage collector after purging.
   */
  public static inline function purgeCache(callGarbageCollector:Bool = false):Void
  {
    trace(' CLEARING CACHE '.bg_bright_lilac().bold() +  ' Disposing all cached textures, assets and sounds...');

    preparePurgeTextureCache();
    purgeTextureCache();
    preparePurgeSoundCache();
    purgeSoundCache();
    #if (cpp || neko || hl)
    if (callGarbageCollector) funkin.util.MemoryUtil.collect(true);
    #end
  }

  ///// TEXTURES /////

  /**
   * Ensures a texture with the given key is cached.
   * @param key The key of the texture to cache.
   */
  public static function cacheTexture(key:String):Void
  {
    if (currentCachedTextures.exists(key)) return;

    if (previousCachedTextures.exists(key))
    {
      // Move the texture from the previous cache to the current cache.
      var graphic:Null<FlxGraphic> = previousCachedTextures.get(key);
      previousCachedTextures.remove(key);
      if (graphic != null) currentCachedTextures.set(key, graphic);
      return;
    }

    var graphic:Null<FlxGraphic> = FlxGraphic.fromAssetKey(key, false, null, true);
    if (graphic == null)
    {
      FlxG.log.warn('Failed to cache graphic: $key');
      return;
    }

    GPUBitmap.toGPU(graphic); // Stage3D: drop the system-RAM copy once uploaded (no-op on html5).

    log('Cached asset $key');
    graphic.persist = true;
    currentCachedTextures.set(key, graphic);
    forceRender(graphic);
  }

  /**
   * Permanently caches a texture with the given key.
   * @param key The key of the texture to cache.
   */
  static function permanentCacheTexture(key:String):Void
  {
    if (permanentCachedTextures.exists(key)) return;

    var graphic:Null<FlxGraphic> = FlxGraphic.fromAssetKey(key, false, null, true);
    if (graphic == null)
    {
      FlxG.log.warn('Failed to cache graphic: $key');
      return;
    }

    GPUBitmap.toGPU(graphic); // Stage3D: drop the system-RAM copy once uploaded (no-op on html5).

    log('Cached graphic $key');
    graphic.persist = true;
    permanentCachedTextures.set(key, graphic);
    forceRender(graphic);
    currentCachedTextures.set(key, graphic);
  }

  public static function getCachedGraphic(path:String):Null<FlxGraphic>
  {
    if (permanentCachedTextures.exists(path)) return permanentCachedTextures.get(path);
    if (currentCachedTextures.exists(path)) return currentCachedTextures.get(path);
    if (previousCachedTextures.exists(path)) return previousCachedTextures.get(path); // just in case

    return null;
  }

  /**
   * Prepares the cache for purging unused textures.
   */
  public static inline function preparePurgeTextureCache():Void
  {
    previousCachedTextures = currentCachedTextures.copy();

    for (graphicKey in previousCachedTextures.keys())
    {
      if (permanentCachedTextures.exists(graphicKey))
      {
        previousCachedTextures.remove(graphicKey);
      }
    }

    currentCachedTextures = permanentCachedTextures.copy();
  }

  /**
   * Purges unused textures from the cache.
   */
  public static function purgeTextureCache():Void
  {
    for (graphicKey in previousCachedTextures.keys())
    {
      if (permanentCachedTextures.exists(graphicKey))
      {
        previousCachedTextures.remove(graphicKey);
        continue;
      }

      if (graphicKey.contains('fonts')) continue;

      var graphic:Null<FlxGraphic> = previousCachedTextures.get(graphicKey);
      if (graphic != null)
      {
        FlxG.bitmap.remove(graphic);
        graphic.persist = false;
        graphic.destroy();
        previousCachedTextures.remove(graphicKey);
        Assets.cache.clear(graphicKey);
      }
    }
    @:privateAccess
    if (FlxG.bitmap._cache == null)
    {
      @:privateAccess
      FlxG.bitmap._cache = new Map();
    }

    @:privateAccess
    for (key in FlxG.bitmap._cache.keys())
    {
      var obj:Null<FlxGraphic> = FlxG.bitmap.get(key);

      if (obj == null || (obj.persist && permanentCachedTextures.exists(key)) || key.contains('fonts'))
      {
        continue;
      }

      if (obj.useCount > 0)
      {
        for (purgeEntry in purgeFilter)
        {
          if (key.contains(purgeEntry))
          {
            FlxG.bitmap.removeKey(key);
            obj.persist = false;
            obj.destroy();
            break;
          }
        }
      }
    }
  }

  /**
   * Forces the GPU to load and upload a FlxGraphic.
   * @param graphic The graphic to force render.
   */
  static function forceRender(graphic:FlxGraphic):Void
  {
    if (graphic == null) return;

    var bmp:Null<FlxGraphic> = FlxG.bitmap.get(graphic.key);
    if (bmp != null && bmp.bitmap != null) var _:Int = bmp.bitmap.width; // Trigger

    // Draws sprite and actually caches it.
    var sprite = new flixel.FlxSprite();
    sprite.loadGraphic(graphic);
    sprite.draw(); // Draw sprite and load it into game's memory.
    if (FlxG.stage.context3D != null) graphic.bitmap?.getTexture(FlxG.stage.context3D); // Just in case that didn't work... (needs a GL context; skipped on the canvas renderer)
    sprite.destroy();
  }

  /**
   * Determine whether the texture with the given key is cached.
   * @param key The key of the texture to check.
   * @return Whether the texture is cached.
   */
  public static function isTextureCached(key:String):Bool
  {
    return FlxG.bitmap.get(key) != null
      && (permanentCachedTextures.exists(key) || currentCachedTextures.exists(key) || previousCachedTextures.exists(key));
  }

  ///// NOTE STYLE //////

  /**
   *  Caches all assets for the given note style.
   * @param style The note style to cache.
   */
  public static function cacheNoteStyle(style:NoteStyle):Void
  {
    // TODO: Texture paths should fall back to the default values.
    cacheTexture(Paths.image(style.getNoteAssetPath() ?? 'note'));
    cacheTexture(style.getHoldNoteAssetPath() ?? 'noteHold');
    cacheTexture(Paths.image(style.getStrumlineAssetPath() ?? 'strumline'));
    cacheTexture(Paths.image(style.getSplashAssetPath() ?? 'noteSplash'));

    cacheTexture(Paths.image(style.getHoldCoverDirectionAssetPath(LEFT) ?? 'LEFT'));
    cacheTexture(Paths.image(style.getHoldCoverDirectionAssetPath(RIGHT) ?? 'RIGHT'));
    cacheTexture(Paths.image(style.getHoldCoverDirectionAssetPath(UP) ?? 'UP'));
    cacheTexture(Paths.image(style.getHoldCoverDirectionAssetPath(DOWN) ?? 'DOWN'));

    // cacheTexture(Paths.image(style.buildCountdownSpritePath(THREE) ?? "THREE"));
    cacheTexture(Paths.image(style.buildCountdownSpritePath(TWO) ?? 'TWO'));
    cacheTexture(Paths.image(style.buildCountdownSpritePath(ONE) ?? 'ONE'));
    cacheTexture(Paths.image(style.buildCountdownSpritePath(GO) ?? 'GO'));

    cacheSound(style.getCountdownSoundPath(THREE) ?? 'THREE');
    cacheSound(style.getCountdownSoundPath(TWO) ?? 'TWO');
    cacheSound(style.getCountdownSoundPath(ONE) ?? 'ONE');
    cacheSound(style.getCountdownSoundPath(GO) ?? 'GO');

    cacheTexture(Paths.image(style.buildJudgementSpritePath('sick') ?? 'sick'));
    cacheTexture(Paths.image(style.buildJudgementSpritePath('good') ?? 'good'));
    cacheTexture(Paths.image(style.buildJudgementSpritePath('bad') ?? 'bad'));
    cacheTexture(Paths.image(style.buildJudgementSpritePath('shit') ?? 'shit'));

    cacheTexture(Paths.image(style.buildComboNumSpritePath(0) ?? '0'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(1) ?? '1'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(2) ?? '2'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(3) ?? '3'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(4) ?? '4'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(5) ?? '5'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(6) ?? '6'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(7) ?? '7'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(8) ?? '8'));
    cacheTexture(Paths.image(style.buildComboNumSpritePath(9) ?? '9'));
  }

  ///// SOUND //////

  /**
   * Caches a sound with the given key.
   * @param key The key of the sound to cache.
   */
  public static function cacheSound(key:String):Void
  {
    if (currentCachedSounds.exists(key)) return;

    if (previousCachedSounds.exists(key))
    {
      // Move the texture from the previous cache to the current cache.
      var sound:Null<Sound> = previousCachedSounds.get(key);
      previousCachedSounds.remove(key);
      if (sound != null) currentCachedSounds.set(key, sound);
      return;
    }

    // Check the filesystem first for loose audio (e.g. Psych mods): on native,
    // Assets.getSound throws on a missing manifest entry instead of returning null,
    // so we'd never reach a fallback below it.
    #if sys
    if (funkin.util.FileUtil.fileExists(key))
    {
      try
      {
        var fileSound:Null<Sound> = Sound.fromFile(key);
        if (fileSound != null)
        {
          Assets.cache.setSound(key, fileSound);
          currentCachedSounds.set(key, fileSound);
          return;
        }
      }
      catch (e:Dynamic)
      {
        trace('FunkinMemory.cacheSound: failed to read "$key": $e');
      }
    }
    #end

    var sound:Null<Sound> = null;
    try
    {
      sound = Assets.getSound(key, true);
    }
    catch (e:Dynamic)
    {
      trace('FunkinMemory.cacheSound: no sound asset "$key": $e');
    }
    if (sound == null) return;
    currentCachedSounds.set(key, sound);
  }

  /**
   * Permanently caches a sound with the given key.
   * @param key The key of the sound to cache.
   */
  public static function permanentCacheSound(key:String):Void
  {
    if (permanentCachedSounds.exists(key)) return;

    // See cacheSound(): check disk first, Assets.getSound throws on native for missing entries.
    #if sys
    if (funkin.util.FileUtil.fileExists(key))
    {
      try
      {
        var fileSound:Null<Sound> = Sound.fromFile(key);
        if (fileSound != null)
        {
          Assets.cache.setSound(key, fileSound);
          permanentCachedSounds.set(key, fileSound);
          currentCachedSounds.set(key, fileSound);
          return;
        }
      }
      catch (e:Dynamic)
      {
        trace('FunkinMemory.permanentCacheSound: failed to read "$key": $e');
      }
    }
    #end

    var sound:Null<Sound> = null;
    try
    {
      sound = Assets.getSound(key, true);
    }
    catch (e:Dynamic)
    {
      trace('FunkinMemory.permanentCacheSound: no sound asset "$key": $e');
    }
    if (sound == null) return;
    permanentCachedSounds.set(key, sound);

    currentCachedSounds.set(key, sound);
  }

  /**
   * Prepares the cache for purging unused sounds.
   */
  public static function preparePurgeSoundCache():Void
  {
    previousCachedSounds = currentCachedSounds.copy();

    for (key in previousCachedSounds.keys())
    {
      if (permanentCachedSounds.exists(key))
      {
        previousCachedSounds.remove(key);
      }
    }

    currentCachedSounds = permanentCachedSounds.copy();
  }

  /**
   * Purges unused sounds from the cache.
   */
  public static inline function purgeSoundCache():Void
  {
    for (key in previousCachedSounds.keys())
    {
      if (permanentCachedSounds.exists(key))
      {
        previousCachedSounds.remove(key);
        continue;
      }

      var sound:Null<Sound> = previousCachedSounds.get(key);
      if (sound != null)
      {
        Assets.cache.removeSound(key);
        previousCachedSounds.remove(key);
      }
    }
    Assets.cache.clear('songs');
    Assets.cache.clear('music');
    // Evict Sounds flixel cached through Paths but that never entered our maps
    // (FPS Plus AudioCache). Permanent keys — freakyMenu, menu SFX — stay resident.
    AudioCache.clear(k -> permanentCachedSounds.exists(k));
    // Felt lazy.
    var key = Paths.music('freakyMenu/freakyMenu');
    var sound:Null<Sound> = Assets.getSound(key, true);
    if (sound != null)
    {
      permanentCachedSounds.set(key, sound);
      currentCachedSounds.set(key, sound);
    }
  }

  ///// MISC /////

  /**
   * Clears all Freeplay assets from memory.
   */
  public static inline function clearFreeplay():Void
  {
    var keysToRemove:Array<String> = [];

    @:privateAccess
    for (key in FlxG.bitmap._cache.keys())
    {
      if (!key.contains('freeplay')) continue;
      if (permanentCachedTextures.exists(key) || key.contains('fonts')) continue;

      keysToRemove.push(key);
    }

    @:privateAccess
    for (key in keysToRemove)
    {
      log('Cleaning asset $key');
      var obj:Null<FlxGraphic> = FlxG.bitmap.get(key);
      if (obj != null)
      {
        obj.destroy();
      }
      FlxG.bitmap.removeKey(key);
      if (currentCachedTextures.exists(key)) currentCachedTextures.remove(key);
      Assets.cache.clear(key);
    }

    preparePurgeSoundCache();
    purgeSoundCache();
  }

  /**
   * Clears all sticker assets from memory.
   */
  public static inline function clearStickers():Void
  {
    var keysToRemove:Array<String> = [];

    @:privateAccess
    for (key in FlxG.bitmap._cache.keys())
    {
      if (!key.contains('stickers')) continue;
      if (permanentCachedTextures.exists(key) || key.contains('fonts')) continue;

      keysToRemove.push(key);
    }

    @:privateAccess
    for (key in keysToRemove)
    {
      log('Cleaning asset $key');
      var obj:Null<FlxGraphic> = FlxG.bitmap.get(key);
      if (obj != null)
      {
        obj.destroy();
      }
      FlxG.bitmap.removeKey(key);
      if (currentCachedTextures.exists(key)) currentCachedTextures.remove(key);
      Assets.cache.clear(key);
    }
  }

  /**
   * Sends a trace with fancy ANSI colors.
   * @param message The message to log.
   */
  static function log(message:String):Void
  {
    trace(' MEMORY '.bg_bright_lilac().bold() + ' ${message}');
  }
}
