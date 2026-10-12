package funkin.play.stage;

import flixel.FlxG;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.math.FlxMath;
import flixel.system.FlxAssets.FlxShader;
import funkin.audio.FunkinSound;
import funkin.awards.Awards;
import funkin.graphics.FunkinSprite;
import funkin.modding.events.ScriptEvent;
import funkin.play.PlayState;
import openfl.utils.AssetType;

enum RoadkillState
{
  WAIT;
  KILLING;
  SPEEDING_OFFSCREEN;
  SPEEDING;
  STOPPING;
}

/**
 * Week 4 "roadkill" sequence (Psych parity for the "Kill Henchmen" event).
 *
 * A metal pole + limo light sweep across the stage from the left, flattening
 * the limo dancers (blood/limb gore particles), then the limo rushes offscreen
 * and drives back to its home position. Progresses the `roadkill_enthusiast` award.
 *
 * Instantiated and pumped by the stage script (limoRide.hxc / limoRideErect.hxc):
 * - `onSongEvent` forwards SongEventScriptEvents (fires BEFORE the event registry).
 * - `onUpdate` calls `update(elapsed)`.
 * - `onSongRetry` calls `reset()`.
 */
class LimoRoadkill
{
  public var paused:Bool = false;
  public var enabled:Bool = true;

  final stage:Stage;
  final shader:Null<FlxShader>;

  var dancers:Array<StageProp> = [];
  var dancerHomeX:Array<Float> = [];
  var bgLimo:StageProp;
  var bgLimoHome:Float = 0;

  var pole:FunkinSprite;
  var light:FunkinSprite;
  var corpse:FunkinSprite;
  var corpseTwo:FunkinSprite;
  var particles:Array<FunkinSprite> = [];

  var state:RoadkillState = RoadkillState.WAIT;
  var limoSpeed:Float = 0;

  static inline var POLE_Z:Int = 16;
  static inline var CORPSE_Z:Int = 25;
  static inline var CORPSE_TWO_Z:Int = 26;
  static inline var LIGHT_Z:Int = 35;
  static inline var PARTICLE_Z:Int = 36;

  public function new(stage:Stage, shader:Null<FlxShader>)
  {
    // When instantiated from a stage script (hxc), `this` is a Polymod proxy,
    // NOT the real Stage instance — calling methods on it (getNamedProp etc.)
    // throws "Null Object Reference". The live PlayState holds the real stage.
    var realStage:Null<Stage> = PlayState.instance?.currentStage;
    this.stage = (realStage != null) ? realStage : stage;
    this.shader = shader;

    try
    {
      initRoadkill();
    }
    catch (e:Dynamic)
    {
      // TEMP DEBUG: dump the exact failure so we can see it outside the game.
      var dump:String = 'LimoRoadkill init failed: ${e}\n${haxe.CallStack.toString(haxe.CallStack.exceptionStack())}';
      trace(dump);
      #if sys
      try sys.io.File.saveContent(Sys.getCwd() + 'roadkill_error.txt', dump) catch (e2:Dynamic) {}
      #end
      enabled = false;
    }

    // TEMP DEBUG: record final init outcome (silent enabled=false paths included).
    dbg('init done: enabled=$enabled dancers=${dancers.length} bgLimo=${bgLimo == null ? "NULL" : "ok"} state=$state');
  }

  /**
   * TEMP DEBUG: append a line to roadkill_debug.txt next to the executable.
   */
  public static function dbg(msg:String):Void
  {
    #if sys
    try
    {
      var f = sys.io.File.append(Sys.getCwd() + 'roadkill_debug.txt');
      f.writeString('[${haxe.Timer.stamp()}] $msg\n');
      f.close();
    }
    catch (e:Dynamic) {}
    #end
  }

  function initRoadkill():Void
  {
    bgLimo = stage.getNamedProp('bgLimo');
    for (i in 1...6)
    {
      var dancer:StageProp = stage.getNamedProp('limoDancer$i');
      if (dancer != null)
      {
        dancers.push(dancer);
        dancerHomeX.push(dancer.x);
      }
    }

    if (bgLimo == null || dancers.length < 5)
    {
      trace(' WARNING '.bg_yellow().bold() + ' LimoRoadkill: missing bgLimo/limoDancer props, roadkill disabled');
      enabled = false;
      return;
    }
    bgLimoHome = bgLimo.x;

    // Gore textures live in the week4 library; load them explicitly so we don't
    // depend on ambient Paths.currentLevel, and guard every lookup
    // (FunkinSprite.createSparrow would NRE inside FlxAtlasFrames.fromSparrow
    // if a path failed to resolve).
    pole = new FunkinSprite(-500, dancers[0].y + 140);
    light = new FunkinSprite(-500, 0);
    corpse = new FunkinSprite(-500, dancers[0].y + 10);
    corpseTwo = new FunkinSprite(-500, dancers[0].y + 140);

    var polePath:String = Paths.image('gore/metalPole', 'week4');
    var lightPath:String = Paths.image('gore/coldHeartKiller', 'week4');
    var goreImgPath:String = Paths.image('gore/noooooo', 'week4');
    var goreXmlPath:String = Paths.file('images/gore/noooooo.xml', TEXT, 'week4');

    if (!Assets.exists(polePath, IMAGE) || !Assets.exists(lightPath, IMAGE) || !Assets.exists(goreImgPath, IMAGE)
      || !Assets.exists(goreXmlPath, TEXT))
    {
      trace(' WARNING '.bg_yellow().bold() + ' LimoRoadkill: gore textures missing (check assets/week4/images/gore), roadkill disabled');
      enabled = false;
      return;
    }

    pole.loadGraphic(polePath);
    light.loadGraphic(lightPath);
    corpse.frames = FlxAtlasFrames.fromSparrow(goreImgPath, goreXmlPath);
    corpseTwo.frames = FlxAtlasFrames.fromSparrow(goreImgPath, goreXmlPath);

    light.y = pole.y - 80;

    corpse.animation.addByPrefix('idle', 'Henchmen on rail', 24, false);
    corpse.animation.play('idle');
    corpseTwo.animation.addByPrefix('idle', 'henchmen death', 24, false);
    corpseTwo.animation.play('idle');

    for (spr in [pole, light, corpse, corpseTwo])
    {
      spr.scrollFactor.copyFrom(bgLimo.scrollFactor);
      if (shader != null) spr.shader = shader;
      spr.visible = false;
      stage.add(spr);
    }
    pole.zIndex = POLE_Z;
    corpse.zIndex = CORPSE_Z;
    corpseTwo.zIndex = CORPSE_TWO_Z;
    light.zIndex = LIGHT_Z;
    stage.refresh();

    hideGore();
  }

  /**
   * Called on the "KillHenchmen" chart event (and any other song event).
   */
  public function onSongEvent(event:SongEventScriptEvent):Void
  {
    // TEMP DEBUG: prove the dispatch reached us (and with what payload).
    dbg('onSongEvent: enabled=$enabled state=$state kind=${event?.eventData?.eventKind ?? "NULL"} data=${event == null ? "EVT-NULL" : "ok"}');

    if (!enabled || event?.eventData == null) return;

    if (event.eventData.eventKind == 'KillHenchmen')
    {
      trigger();
    }
  }

  /**
   * Start the kill sequence (only when idle, matching Psych).
   */
  public function trigger():Void
  {
    if (!enabled || state != RoadkillState.WAIT)
    {
      dbg('trigger BLOCKED: enabled=$enabled state=$state');
      return;
    }

    dbg('TRIGGER -> KILLING');

    pole.x = -400;
    pole.visible = true;
    light.visible = true;
    corpse.visible = false;
    corpseTwo.visible = false;
    state = RoadkillState.KILLING;

    var kills:Float = Awards.addScore('roadkill_enthusiast');
    trace('Henchmen kills: $kills');
  }

  var firstUpdateLogged:Bool = false;

  public function update(elapsed:Float):Void
  {
    if (!enabled || paused) return;

    // TEMP DEBUG: prove update forwarding happens at all (log once).
    if (!firstUpdateLogged)
    {
      firstUpdateLogged = true;
      dbg('first update() reached');
    }

    // Clean up finished gore particles.
    var i:Int = particles.length - 1;
    while (i >= 0)
    {
      var p:FunkinSprite = particles[i];
      var curAnim = p.animation != null ? p.animation.curAnim : null;
      if (curAnim == null || curAnim.finished)
      {
        stage.remove(p);
        p.kill();
        p.destroy();
        particles.splice(i, 1);
      }
      i--;
    }

    switch (state)
    {
      case KILLING:
        pole.x += 5000 * elapsed;
        light.x = pole.x - 180;
        corpse.x = light.x - 50;
        corpseTwo.x = light.x + 35;

        for (i in 0...dancers.length)
        {
          var dancer = dancers[i];
          if (dancer != null && dancer.x < FlxG.width * 1.5 && light.x > dancerHomeX[i])
          {
            switch (i)
            {
              case 0 | 3:
                if (i == 0) FunkinSound.playOnce(Paths.sound('dancerdeath', 'week4'), 0.5);
                spawnGore(dancer, i == 3 ? ' 2 ' : ' ');
              case 1:
                corpse.visible = true;
              case 2:
                corpseTwo.visible = true;
              default:
            }
            dancer.x += FlxG.width * 2;
          }
        }

        if (pole.x > FlxG.width * 2)
        {
          hideGore();
          limoSpeed = 800;
          state = RoadkillState.SPEEDING_OFFSCREEN;
        }

      case SPEEDING_OFFSCREEN:
        limoSpeed -= 4000 * elapsed;
        bgLimo.x -= limoSpeed * elapsed;
        if (bgLimo.x > FlxG.width * 1.5)
        {
          limoSpeed = 3000;
          state = RoadkillState.SPEEDING;
        }

      case SPEEDING:
        limoSpeed -= 2000 * elapsed;
        if (limoSpeed < 1000) limoSpeed = 1000;

        bgLimo.x -= limoSpeed * elapsed;
        if (bgLimo.x < bgLimoHome - 125)
        {
          state = RoadkillState.STOPPING;
          limoSpeed = 800;
        }
        dancersParenting();

      case STOPPING:
        bgLimo.x = FlxMath.lerp(bgLimoHome, bgLimo.x, Math.exp(-elapsed * 9));
        if (Math.round(bgLimo.x) == Math.round(bgLimoHome))
        {
          bgLimo.x = bgLimoHome;
          state = RoadkillState.WAIT;
        }
        dancersParenting();

      case WAIT:
    }
  }

  /**
   * Reset everything (song retry / countdown start).
   */
  public function reset():Void
  {
    if (!enabled) return;

    state = RoadkillState.WAIT;
    limoSpeed = 0;
    bgLimo.x = bgLimoHome;
    for (i in 0...dancers.length)
    {
      if (dancers[i] != null) dancers[i].x = dancerHomeX[i];
    }

    hideGore();

    for (p in particles)
    {
      stage.remove(p);
      p.kill();
      p.destroy();
    }
    particles = [];
  }

  function hideGore():Void
  {
    pole.x = -500;
    pole.visible = false;
    light.x = -500;
    light.visible = false;
    corpse.x = -500;
    corpse.visible = false;
    corpseTwo.x = -500;
    corpseTwo.visible = false;
  }

  /**
   * Keep the dancers glued to the limo while it rushes offscreen and returns.
   */
  function dancersParenting():Void
  {
    for (i in 0...dancers.length)
    {
      if (dancers[i] != null) dancers[i].x = dancerHomeX[i] + (bgLimo.x - bgLimoHome);
    }
  }

  /**
   * Spawn limb + blood gore where a dancer got flattened.
   */
  function spawnGore(dancer:StageProp, diffStr:String):Void
  {
    spawnParticle(dancer.x + 200, dancer.y, 'gore/noooooo', 'hench leg spin${diffStr}PINK');
    spawnParticle(dancer.x + 160, dancer.y + 200, 'gore/noooooo', 'hench arm spin${diffStr}PINK');
    spawnParticle(dancer.x, dancer.y + 50, 'gore/noooooo', 'hench head spin${diffStr}PINK');

    var blood:FunkinSprite = spawnParticle(dancer.x - 110, dancer.y + 20, 'gore/stupidBlood', 'blood');
    if (blood != null)
    {
      blood.flipX = true;
      blood.angle = -57.5;
    }
  }

  function spawnParticle(x:Float, y:Float, assetPath:String, prefix:String):Null<FunkinSprite>
  {
    var p:FunkinSprite = new FunkinSprite(x, y);

    // Explicit week4 library + exists guard (createSparrow would NRE on a bad path).
    var imgPath:String = Paths.image(assetPath, 'week4');
    var xmlPath:String = Paths.file('images/$assetPath.xml', TEXT, 'week4');
    if (!Assets.exists(imgPath, IMAGE) || !Assets.exists(xmlPath, TEXT))
    {
      p.destroy();
      return null;
    }

    p.frames = FlxAtlasFrames.fromSparrow(imgPath, xmlPath);
    p.animation.addByPrefix('gore', prefix, 24, false);
    p.animation.play('gore');
    p.scrollFactor.copyFrom(bgLimo.scrollFactor);
    if (shader != null) p.shader = shader;
    p.zIndex = PARTICLE_Z;
    stage.add(p);
    stage.refresh();
    particles.push(p);
    return p;
  }
}
