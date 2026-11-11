package tests;

import storypreview.StoryPreviewBuildState;

class StoryPreviewBuildStateTest
{
  static function main():Void
  {
    testFailuresAreScopedByLevelAndDifficulty();
    testAttemptDetectionPreservesSuccessfulLevelCache();
    testClearAllowsAttemptsAgain();
    testLevelContextRestoresAfterSuccess();
    testLevelContextRestoresAfterException();
    trace('StoryPreviewBuildStateTest: 5 tests passed');
  }

  static function testFailuresAreScopedByLevelAndDifficulty():Void
  {
    var state = new StoryPreviewBuildState();
    state.markFailed('week1', 'normal');

    assert(state.hasFailed('week1', 'normal'), 'normal failure should be remembered');
    assert(!state.hasFailed('week1', 'hard'), 'failure must not suppress another difficulty');
    assert(!state.hasFailed('week2', 'normal'), 'failure must not suppress another level');
  }

  static function testClearAllowsAttemptsAgain():Void
  {
    var state = new StoryPreviewBuildState();
    state.markFailed('week1', 'normal');
    state.clearFailures();

    assert(!state.hasFailed('week1', 'normal'), 'clearing state should allow a fresh attempt');
  }

  static function testAttemptDetectionPreservesSuccessfulLevelCache():Void
  {
    var state = new StoryPreviewBuildState();
    state.markFailed('week1', 'normal');

    assert(state.isAttempted('week1', 'normal', false), 'a failed attempt should count as attempted');
    assert(!state.isAttempted('week1', 'hard', false), 'a distinct difficulty should remain eligible');
    assert(state.isAttempted('week1', 'hard', true), 'a successful per-level preview should remain cached across difficulties');
  }

  static function testLevelContextRestoresAfterSuccess():Void
  {
    var currentLevel:Null<String> = 'before';
    var result = StoryPreviewBuildState.withLevelContext('during', function() return currentLevel, function(value) currentLevel = value,
      function() {
        assert(currentLevel == 'during', 'build callback should see requested level');
        return 42;
      });

    assert(result == 42, 'build result should pass through');
    assert(currentLevel == 'before', 'previous level should be restored after success');
  }

  static function testLevelContextRestoresAfterException():Void
  {
    var currentLevel:Null<String> = 'before';
    var caught:Dynamic = null;
    try
    {
      StoryPreviewBuildState.withLevelContext('during', function() return currentLevel, function(value) currentLevel = value, function() {
        throw 'build failed';
        return 0;
      });
    }
    catch (error:Dynamic)
    {
      caught = error;
    }

    assert(caught == 'build failed', 'original build error should be rethrown');
    assert(currentLevel == 'before', 'previous level should be restored after exception');
  }

  static function assert(condition:Bool, message:String):Void
  {
    if (!condition) throw message;
  }
}
