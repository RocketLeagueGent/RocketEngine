package funkin.ui.story;

import funkin.play.stage.Bopper;
import funkin.util.assets.FlxAnimationUtil;
import funkin.data.story.level.LevelData.LevelPropData;

class LevelProp extends Bopper
{
  public var propData(default, set):Null<LevelPropData> = null;

  function set_propData(value:LevelPropData):LevelPropData
  {
    // Only reset the prop if the data actually changed.
    if (propData == null || !(thx.Dynamics.equals(value, propData)))
    {
      // Same spritesheet + same animation definitions: cosmetic fields only.
      // Reloading frames here would restart the idle animation every time the
      // player scrolls between levels (e.g. tutorial's danceEvery:2 vs the
      // default 1.0), which is exactly the "props reset on up/down" bug.
      if (canUpdateInPlace(value))
      {
        // Assign the field from INSIDE the setter: Haxe compiles that as a
        // physical write. applyDataInPlace() used to do `this.propData = value`
        // itself, but a property write from a sibling method RE-ENTERS this
        // setter — and since the assetPath still matches, canUpdateInPlace
        // stays true forever: infinite recursion -> stack overflow -> the
        // story-menu week-switch crash (tutorial -> week 1).
        var previousStartingAnimation:String = propData.startingAnimation;
        this.propData = value;
        applyDataInPlace(previousStartingAnimation, value);
        return this.propData;
      }

      this.propData = value;

      this.visible = this.propData != null;
      danceEvery = this.propData?.danceEvery ?? 1.0;

      applyData();
    }

    return this.propData;
  }

  /**
   * Whether `value` reuses the current spritesheet and animation definitions.
   * When true, cosmetic fields can be applied without reloading frames.
   */
  function canUpdateInPlace(value:LevelPropData):Bool
  {
    if (value == null || propData == null) return false;
    if (propData.assetPath != value.assetPath) return false;
    if (this.frames == null || this.frames.numFrames == 0) return false; // Never loaded (or failed to load): force a full apply.
    return thx.Dynamics.equals(propData.animations, value.animations);
  }

  /**
   * Apply cosmetic changes (position, scale, alpha, flips, bop rate) in place.
   * Leaves frames and animation state untouched so idles keep playing mid-scroll.
   * MUST NOT assign `this.propData` — see set_propData(): property writes from
   * a sibling method re-enter the setter and recurse forever. The caller has
   * already stored the new value; `previousStartingAnimation` is passed in
   * because `propData` now points at the new data.
   */
  function applyDataInPlace(previousStartingAnimation:String, value:LevelPropData):Void
  {
    this.visible = true;
    danceEvery = value.danceEvery;

    var scale:Float = value.scale * (value.isPixel ? 6 : 1);
    this.scale.set(scale, scale);
    this.antialiasing = !value.isPixel;
    this.alpha = value.alpha;
    this.x = value.offsets[0];
    this.y = value.offsets[1];
    this.flipX = value.flipX;
    this.flipY = value.flipY;

    // Only switch animations if the requested starting animation actually changed.
    if (value.startingAnimation != previousStartingAnimation && value.startingAnimation != '' && this.hasAnimation(value.startingAnimation))
    {
      this.playAnimation(value.startingAnimation, true);
    }
  }

  public function new(propData:LevelPropData)
  {
    super(propData.danceEvery);
    this.propData = propData;
  }

  public function playConfirm():Void
  {
    if (hasAnimation('confirm')) playAnimation('confirm', true, true);
  }

  function applyData():Void
  {
    if (propData == null)
    {
      this.visible = false;
      return;
    }
    else
    {
      this.visible = true;
    }

    // Reset animation state.
    this.shouldAlternate = null;

    var isAnimated:Bool = propData.animations.length > 0;
    if (isAnimated)
    {
      // Initalize sprite frames.
      // Sparrow atlas only LEL.
      this.frames = Paths.getSparrowAtlas(propData.assetPath);
    }
    else
    {
      // Initalize static sprite.
      this.loadGraphic(Paths.image(propData.assetPath));

      // Disables calls to update() for a performance boost.
      this.active = false;
    }

    if (this.frames == null || this.frames.numFrames == 0)
    {
      trace('ERROR: Could not build texture for level prop (${propData.assetPath}).');
      return;
    }

    var scale:Float = propData.scale * (propData.isPixel ? 6 : 1);
    this.scale.set(scale, scale);
    this.antialiasing = !propData.isPixel;
    this.alpha = propData.alpha;
    this.x = propData.offsets[0];
    this.y = propData.offsets[1];
    this.flipX = propData.flipX;
    this.flipY = propData.flipY;

    FlxAnimationUtil.addAtlasAnimations(this, propData.animations);
    for (propAnim in propData.animations)
    {
      this.setAnimationOffsets(propAnim.name, propAnim.offsets[0], propAnim.offsets[1]);
    }

    if (propData.startingAnimation != "" && this.hasAnimation(propData.startingAnimation))
    {
      this.playAnimation(propData.startingAnimation, true);
    }
    else
    {
      this.dance();
      this.animation.paused = true;
    }
  }

  public static function build(propData:Null<LevelPropData>):Null<LevelProp>
  {
    if (propData == null) return null;

    return new LevelProp(propData);
  }
}
