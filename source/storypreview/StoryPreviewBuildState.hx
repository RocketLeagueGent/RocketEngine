package storypreview;

/**
 * Small state helpers for Story Mode preview construction.
 *
 * Failed preview attempts are scoped by level and difficulty, while successful
 * previews remain cached by level in StoryStagePreview. This preserves the
 * menu's existing no-rebuild-on-difficulty-change behavior.
 */
class StoryPreviewBuildState
{
  var failedAttempts:Map<String, Map<String, Bool>> = new Map();

  public function new() {}

  public function hasFailed(levelId:String, difficulty:String):Bool
  {
    var levelAttempts = failedAttempts.get(levelId);
    return levelAttempts != null && levelAttempts.exists(difficulty);
  }

  public function isAttempted(levelId:String, difficulty:String, hasSuccessfulPreview:Bool):Bool
  {
    return hasSuccessfulPreview || hasFailed(levelId, difficulty);
  }

  public function markFailed(levelId:String, difficulty:String):Void
  {
    var levelAttempts = failedAttempts.get(levelId);
    if (levelAttempts == null)
    {
      levelAttempts = new Map();
      failedAttempts.set(levelId, levelAttempts);
    }
    levelAttempts.set(difficulty, true);
  }

  public function clearFailures():Void
  {
    failedAttempts = new Map();
  }

  /**
   * Temporarily redirects asset lookup to a level and restores the previous
   * context on both normal return and exceptions. Haxe has no `finally` block,
   * so the catch path restores before rethrowing the original error.
   */
  public static function withLevelContext<T>(levelId:String, getCurrentLevel:Void->Null<String>, setCurrentLevel:Null<String>->Void,
      build:Void->T):T
  {
    var previousLevel:Null<String> = getCurrentLevel();
    setCurrentLevel(levelId);

    var result:T;
    try
    {
      result = build();
    }
    catch (error:Dynamic)
    {
      setCurrentLevel(previousLevel);
      throw error;
    }

    setCurrentLevel(previousLevel);
    return result;
  }
}
