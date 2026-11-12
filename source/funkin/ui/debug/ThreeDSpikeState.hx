package funkin.ui.debug;

#if FEATURE_3D
import flixel.FlxG;
import flixel.FlxState;
import flixel.text.FlxText;
import foxlite.FoxScene;
import foxlite.FoxModel;
import foxlite.loaders.FoxOBJLoader;
import foxlite.renderer.FoxRenderer;
import foxlite.loaders.FoxLoaderUtil;
import foxlite.extras.FoxFPSCamera;
import foxlite.flixel.FoxRenderMetrics;

/**
 * Foxlite 3D renderer spike (FEATURE_3D). Throwaway demo state:
 * renders a hand-written cube.obj through a FoxScene with an FPS camera
 * and a render-metrics overlay, to prove the renderer compiles and runs
 * with our pinned lime/hxcpp and to measure the FPS cost. Not a keeper.
 */
class ThreeDSpikeState extends FlxState
{
  var scene:FoxScene;
  var label:FlxText;

  override function create():Void
  {
    super.create();

    FoxRenderer.initLibs();
    FoxLoaderUtil.initPathClass(Paths);

    scene = new FoxScene(FlxG.width, FlxG.height);
    // foxlite 0.3.0 removed FoxScene.zoomFactor; camera FOV handles zoom now.
    scene.scrollFactor.set(0, 0);
    add(scene);

    final cam = new FoxFPSCamera();
    cam.bgColor = flixel.util.FlxColor.GRAY;
    scene.foxCameras.push(cam);

    final data = FoxOBJLoader.load("models/spike/cube.obj");
    if (data != null && data.meshes != null)
    {
      final model = new FoxModel();
      model.meshes = data.meshes;
      model.position.z = -5;
      scene.add(model);
    }
    else
    {
      trace('[3D-SPIKE] OBJ load failed (null meshes)');
    }

    add(new foxlite.flixel.FoxRenderMetrics());

    label = new FlxText(10, 10, FlxG.width - 20, "3D SPIKE — WASD move, drag look, ESC back", 14);
    label.setFormat(flixel.util.FlxColor.LIME, LEFT);
    add(label);
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);
    if (FlxG.keys.justPressed.ESCAPE) FlxG.switchState(() -> new funkin.ui.mainmenu.MainMenuState());
  }

  override function destroy():Void
  {
    scene?.destroy();
    super.destroy();
  }
}
#end
