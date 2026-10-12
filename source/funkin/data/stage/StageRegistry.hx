package funkin.data.stage;

import funkin.play.stage.Stage;
import funkin.play.stage.ScriptedStage;
import funkin.util.tools.ISingleton;
import funkin.data.DefaultRegistryImpl;

@:nullSafety
class StageRegistry extends BaseRegistry<Stage, StageData, StageEntryParams> implements ISingleton implements DefaultRegistryImpl
{
  /**
   * The current version string for the stage data format.
   * Handle breaking changes by incrementing this value
   * and adding migration to the `migrateStageData()` function.
   */
  public static final STAGE_DATA_VERSION:thx.semver.Version = '1.0.2';

  public static final STAGE_DATA_VERSION_RULE:thx.semver.VersionRule = '>=1.0.0 <1.1.0';

  public function new()
  {
    super('STAGE', 'stages', STAGE_DATA_VERSION_RULE);
  }

  /**
   * Psych Engine stages live in mod folders, not the asset manifest.
   * The macro-generated `_fetchData` on `Stage` routes through here, so
   * converting Psych JSON here lets `new Stage(id)` work for both formats.
   */
  override public function parseEntryDataWithMigration(id:String, version:Null<thx.semver.Version>):Null<StageData>
  {
    var psychData:Null<StageData> = funkin.modding.PsychModHandler.getStageData(id);
    if (psychData != null) return psychData;

    return super.parseEntryDataWithMigration(id, version);
  }
}

typedef StageEntryParams =
{
}
