package funkin.ui;

import funkin.graphics.FunkinSprite;

/**
 * The icon that gets used for Freeplay capsules and char select
 * NOT to be confused with the HealthIcon class, which is for the in-game icons
 */
@:nullSafety
class PixelatedIcon extends FunkinSprite
{
  public var char:String;

  /**
   * Position the icon was constructed at, so the health icon fallback can be re-aligned
   * without permanently drifting when switching between fallback and native icons.
   */
  final baseX:Float;
  final baseY:Float;

  public function new(x:Float, y:Float)
  {
    super(x, y);

    this.baseX = x;
    this.baseY = y;
    this.char = '';

    this.makeGraphic(32, 32, 0x00000000);
    this.antialiasing = false;
    this.active = false;
  }

  public function setCharacter(char:String):Void
  {
    if (this.char == char) return;

    var charPath:String = "freeplay/icons/";

    final charIDParts:Array<String> = char.split("-");
    var iconName:String = "";
    var lastValidIconName:String = "";
    for (i in 0...charIDParts.length)
    {
      iconName += charIDParts[i];

      if (imageAssetExists(Paths.image(charPath + '${iconName}pixel')))
      {
        lastValidIconName = iconName;
      }

      if (i < charIDParts.length - 1) iconName += '-';
    }

    charPath += '${lastValidIconName}pixel';

    var isAnimated = false;
    var isHealthIconFallback = false;

    if (imageAssetExists(Paths.image(charPath)))
    {
      isAnimated = imageAssetExists(Paths.file('images/$charPath.xml'));

      if (isAnimated)
      {
        this.frames = Paths.getSparrowAtlas(charPath);
      }
      else
      {
        this.loadGraphic(Paths.image(charPath));
      }
    }
    else
    {
      // Mods often ship only the health icon (`icons/icon-<char>`); fall back to it.
      var healthIconPath:String = 'icons/icon-$char';
      var healthIconPng:String = Paths.image(healthIconPath);
      var healthIconXml:String = Paths.file('images/$healthIconPath.xml');

      if (!imageAssetExists(healthIconPng) && !imageAssetExists(healthIconXml))
      {
        trace(' WARNING '.warning() + ' Character ${char} has no freeplay icon.');
        this.visible = false;
        return;
      }

      isHealthIconFallback = true;
      if (imageAssetExists(healthIconXml))
      {
        this.frames = Paths.getSparrowAtlas(healthIconPath);
      }
      else
      {
        this.loadTexture(healthIconPath);
        var cellSize:Int = this.height <= 48 ? 32 : 150;
        if (this.width > this.height && this.width % cellSize == 0 && this.height % cellSize == 0)
        {
          this.loadGraphic(this.graphic, true, cellSize, cellSize);
        }
      }
    }

    this.visible = true;
    this.char = char; // if we went past this its safe to assume the icon exists so we can assign it

    if (isHealthIconFallback)
    {
      final fallbackIconSize:Float = 100;
      final fallbackOffsetX:Float = 100;
      final fallbackOffsetY:Float = 25;

      this.scale.x = this.scale.y = fallbackIconSize / Math.max(this.frameWidth, this.frameHeight);
      this.origin.set(0, 0);
      this.x = this.baseX - fallbackOffsetX;
      this.y = this.baseY - fallbackOffsetY;
    }
    else
    {
      this.scale.x = this.scale.y = 2;
      this.x = this.baseX;
      this.y = this.baseY;

      // TODO: Move this to JSON later!! (This code pisses me off) - Abnormal
      switch (char)
      {
        case 'parents-christmas':
          this.origin.x = 140;
        case 'sserafim-kazuha':
          this.origin.x = 195;
        default:
          this.origin.x = 100;
      }
    }

    if (isAnimated)
    {
      this.active = true;
      this.animation.addByPrefix('idle', 'idle0', 10, true);
      this.animation.addByPrefix('confirm', 'confirm0', 10, false);
      this.animation.addByPrefix('confirm-hold', 'confirm-hold0', 10, true);

      this.animation.onFinish.add(function(name:String):Void
      {
        if (name == 'confirm') this.animation.play('confirm-hold');
      });

      this.animation.play('idle');
    }
    else if (isHealthIconFallback)
    {
      this.active = true;
      this.animation.add('idle', [0], 10, true);
      this.animation.add('confirm', [0], 10, false);
      this.animation.add('confirm-hold', [0], 10, true);
      this.animation.play('idle');
    }
  }

  static function imageAssetExists(path:String):Bool
  {
    if (Assets.exists(path)) return true;
    #if sys
    if (sys.FileSystem.exists(path)) return true;
    #end
    return false;
  }
}
