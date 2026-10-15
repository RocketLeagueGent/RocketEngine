package funkin.play.event;

// Data from the chart
import funkin.data.song.SongData.SongEventData;
// Data from the event schema
import funkin.data.event.SongEventSchema;

/**
 * This class handles the "MidSongCountdown" song event.
 *
 * Starts the countdown graphics, sounds, and script events at the charted time
 * while the song keeps playing — the Conductor position is never touched, so
 * nothing rewinds and no time is skipped.
 *
 * Example:
 * ```
 * {
 *   "t": 7680,
 *   "e": "MidSongCountdown",
 *   "v": null
 * }
 * ```
 */
class MidSongCountdownSongEvent extends SongEvent
{
  public function new()
  {
    super('MidSongCountdown');
  }

  override public function handleEvent(data:SongEventData):Void
  {
    if (PlayState.instance == null) return;

    Countdown.performMidSongCountdown();
  }

  override public function getTitle():String
  {
    return 'Mid-Song Countdown';
  }

  /**
   * No configurable fields; the countdown runs for five beats at the current BPM.
   * @return SongEventSchema
   */
  override public function getEventSchema():SongEventSchema
  {
    return new SongEventSchema([]);
  }
}
