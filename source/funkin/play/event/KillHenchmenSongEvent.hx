package funkin.play.event;

// Data from the chart
import funkin.data.song.SongData.SongEventData;
// Data from the event schema
import funkin.data.event.SongEventSchema;

/**
 * This class handles the "KillHenchmen" song event (Psych parity: "Kill Henchmen").
 *
 * The actual roadkill behavior (henchmen getting run over by the limo, gore sprites,
 * award progression) lives on the limo stage script via `onSongEvent`, which fires
 * BEFORE the registry handler. This class only exists so the event kind is registered
 * (no "WARNING: No event handler" spam) and shows up properly in the chart editor.
 *
 * Example:
 * ```
 * {
 *   "t": 3840,
 *   "e": "KillHenchmen",
 *   "v": null
 * }
 * ```
 */
class KillHenchmenSongEvent extends SongEvent
{
  public function new()
  {
    super('KillHenchmen');
  }

  override public function handleEvent(data:SongEventData):Void
  {
    // Intentionally empty. The limo stage script (limoRide.hxc / limoRideErect.hxc)
    // handles this event through onSongEvent() before this handler runs.
  }

  override public function getTitle():String
  {
    return 'Kill Henchmen';
  }

  /**
   * No configurable fields; the stage script handles timing via the chart event timestamp.
   * @return SongEventSchema
   */
  override public function getEventSchema():SongEventSchema
  {
    return new SongEventSchema([]);
  }
}
