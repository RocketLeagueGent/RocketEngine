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

    // Menu-layer files resolve their 'shared:' prefix exactly as the install
    // loop always has, so the prewarm sees the same keys as the install loop.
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
      explicitKeys.push(Paths.image(freeplayAsset));
    }

    // [ruled-out] Parallel decode via lime Image.loadFromBytes futures: futures
    // NEVER settle in this environment (measured 0/116 settled in 15s —
    // lime's job pool doesn't run them), so the spin-wait burned its timeout
    // and boot regressed 13.3s -> 35.9s. Sequential decode of this set costs
    // ~2.4s. prewarmTexturesThreaded() is kept for a future hxcpp-thread
    // implementation, but is NOT called.
    var resolvedKeys:Array<String> = menuResolved.concat(explicitKeys);
    funkin.util.BootTimer.mark('[perf] initialCache: menu images (${menuKeys.length})');

    for (key in resolvedKeys)
    {
      permanentCacheTexture(key);
    }
    funkin.util.BootTimer.mark('[perf] initialCache: explicit textures');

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
   * Decodes a batch of textures in parallel using lime's background-thread
   * image decoder (`Image.loadFromBytes` runs its decode off-thread on native
   * targets), then installs the resulting graphics under their asset keys so
   * later `FlxGraphic.fromAssetKey` calls hit the bitmap cache instead of
   * decoding again. Reads bytes on the main thread only (mod redirect state is
   * not thread-safe); decodes and GL uploads stay off/ on the main thread
   * respectively. No-op on non-cpp targets (sequential path handles it).
   * @param keys Asset keys to prewarm, in priority order.
   */
  public static function prewarmTexturesThreaded(keys:Array<String>):Void
  {
    #if (lime_threads && !html5)
    final pending:Array<Future<Image>> = [];
    final pendingLocalKeys:Array<String> = [];

    for (key in keys)
    {
      if (permanentCachedTextures.exists(key) || currentCachedTextures.exists(key)) continue;
      if (!Assets.exists(key, AssetType.IMAGE)) continue;
      // getBytes throws Invalid Cast for assets registered as embedded classes
      // (lime fallback library casts a class instance to Bytes); those keys fall
      // through to the sequential permanentCacheTexture path instead.
      final bytes:Null<Bytes> = try Assets.getBytes(key) catch (e:Dynamic) null;
      if (bytes == null) continue;
      pending.push(cast lime.graphics.Image.loadFromBytes(bytes));
      pendingLocalKeys.push(key);
    }

    funkin.util.BootTimer.mark('[perf] prewarm: dispatched ${pending.length} thread decodes');

    // Spin-wait on the main thread while workers decode in parallel.
    // A future that ERRORED never sets isComplete, so count settled futures
    // (complete or error) and bail with a timeout — failed keys fall through
    // to the sequential permanentCacheTexture path below.
    var settled:Int = 0;
    var waitedMs:Int = 0;
    while (settled < pending.length && waitedMs < 15000)
    {
      settled = 0;
      for (f in pending)
      {
        if (f.isComplete || f.isError) settled++;
      }
      if (settled < pending.length)
      {
        Sys.sleep(0.002);
        waitedMs += 2;
      }
    }
    funkin.util.BootTimer.mark('[perf] prewarm: parallel decode complete (${settled}/${pending.length} settled, ${waitedMs}ms)');

    for (i in 0...pending.length)
    {
      final img = pending[i].result();
      final key = pendingLocalKeys[i];
      if (img == null)
      {
        FlxG.log.warn('Threaded prewarm: failed to decode $key');
        continue;
      }
      installDecodedGraphic(key, img);
    }
    #else
    // lime_threads is not enabled in this build: lime's Future decodes
    // SYNCHRONOUSLY in the constructor, so this path adds nothing while the
    // boot hang of 2026-11-12 21:42 proved it fragile. The sequential
    // permanentCacheTexture loop in initialCache() handles every key.
    // Revisit by defining -D lime_threads in project.hxp and re-measuring.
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
