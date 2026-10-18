#if FEATURE_CHART_EDITOR
package funkin.ui.debug.charting;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxSubState;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.tweens.FlxEase;
import funkin.data.song.SongData.SongEventData;
import funkin.data.song.SongData.SongNoteData;
import funkin.data.song.SongDataUtils;
import funkin.play.event.SongEvent;
import funkin.ui.debug.charting.commands.AddEventsCommand;
import funkin.ui.debug.charting.commands.RemoveEventsCommand;
import funkin.ui.debug.charting.commands.MoveEventsCommand;

/**
 * Visual modchart editor, opened from the chart editor with M.
 *
 * Direct manipulation of `NoteTween` events (X/Y lane offsets) on a live
 * preview of both strumlines, with a keyframe timeline and an inspector.
 * Everything is stored as native song events in the chart, so it round-trips
 * and needs no Lua. Styled after `LeaderboardState` (dim backdrop, white/amber
 * text rows, bottom hint bar).
 *
 * Keys:
 * - Mouse: click a lane = select/create keyframe at the playhead, drag = set offset
 * - A/D: edit the selected inspector field; UP/DOWN: select the field
 * - LEFT/RIGHT: scrub the playhead (SHIFT = x4)
 * - P: toggle X/Y creation mode; DEL: remove keyframe
 * - SPACE: play/stop the local preview loop; ESC: close
 */
@:access(funkin.ui.debug.charting.ChartEditorState)
class ModchartEditorSubState extends FlxSubState
{
  final chartEditorState:ChartEditorState;

  static final AMBER:FlxColor = 0xFFFFBB33;
  static final GRAY:FlxColor = 0xAAAAAA;
  static final DIM:FlxColor = 0xE6000000;

  static final DIR_GLYPHS:Array<String> = ['<', 'v', '^', '>'];
  static final DIR_COLORS:Array<FlxColor> = [0xFFC24B99, 0xFF00FFFF, 0xFF12FA05, 0xFFF9393F];
  static final DIR_NAMES:Array<String> = ['left', 'down', 'up', 'right'];

  static final SIDES:Array<String> = ['player', 'opponent'];
  static final PROP_MODES:Array<String> = ['x', 'y'];
  static final EASES:Array<String> = ['linear', 'INSTANT', 'sine', 'quad', 'cube', 'quart', 'quint', 'expo', 'smoothStep',
    'smootherStep', 'elastic', 'back', 'bounce', 'circ'];

  static final FIELD_NAMES:Array<String> = ['SIDE', 'LANE', 'PROP', 'OFFSET', 'DURATION', 'EASE'];

  static final LANE_BOX:Int = 96;
  static final LANE_GAP:Int = 28;
  static final ROW_OPP_Y:Float = 252;
  static final ROW_PLAYER_Y:Float = 448;
  static final STAGE_CENTER_X:Float = 470;
  static final LOOKAHEAD_STEPS:Float = 14;
  static final PX_PER_STEP:Float = 22;
  static final TIMELINE_Y:Float = 604;
  static final TIMELINE_H:Float = 56;
  static final TIMELINE_STEPS:Float = 64;
  static final INSPECTOR_X:Float = 968;
  static final INSPECTOR_W:Float = 288;
  static final ROW_H:Int = 44;

  var headerText:FlxText;
  var subHeaderText:FlxText;
  var stepText:FlxText;
  var hintText:FlxText;

  var laneBoxes:Array<FlxSprite> = [];
  var laneGlyphs:Array<FlxText> = [];
  var rowLabels:Array<FlxText> = [];
  var noteMarkers:Array<FlxText> = [];

  var timelineBand:FlxSprite;
  var timelinePlayhead:FlxSprite;
  var tickTexts:Array<FlxText> = [];
  var diamonds:Array<FlxSprite> = [];

  var inspectorTitle:FlxText;
  var fieldLabels:Array<FlxText> = [];
  var fieldValues:Array<FlxText> = [];
  var inspectorStatus:FlxText;

  var playheadStep:Float = 0;
  var previewPlaying:Bool = false;
  var propMode:String = 'x';
  var selectedField:Int = 0;
  var selectedEvent:Null<SongEventData> = null;
  var currentEvents:Array<SongEventData> = [];

  var draggingEvent:Bool = false;
  var dragStartMouseX:Float = 0;
  var dragStartMouseY:Float = 0;
  var dragStartValue:Float = 0;
  var didDrag:Bool = false;

  var retiming:Bool = false;
  var retimingStep:Float = 0;
  var initialMouseVisible:Bool = true;

  public function new(chartEditorState:ChartEditorState)
  {
    super(DIM);

    this.chartEditorState = chartEditorState;
  }

  override function create():Void
  {
    super.create();

    initialMouseVisible = FlxG.mouse.visible;
    FlxG.mouse.visible = true;

    FlxG.sound.music?.pause();

    headerText = new FlxText(0, 44, FlxG.width, 'MODCHART EDITOR');
    headerText.setFormat(Paths.font(), 40, FlxColor.WHITE, CENTER);
    add(headerText);

    final songName:String = chartEditorState.currentSongMetadata.songName ?? 'Song';
    final difficulty:String = chartEditorState.selectedDifficulty ?? '';
    subHeaderText = new FlxText(0, 96, FlxG.width, '$songName  •  $difficulty');
    subHeaderText.setFormat(Paths.font(), 24, FlxColor.WHITE, CENTER);
    add(subHeaderText);

    hintText = new FlxText(0, FlxG.height - 56, FlxG.width,
      'DRAG lane: keyframe   A/D: edit field   ←/→: scrub   DEL: remove   P: X/Y mode   SPACE: preview   ESC: close');
    hintText.setFormat(Paths.font(), 22, GRAY, CENTER);
    add(hintText);

    buildStagePane();
    buildTimeline();
    buildInspector();

    playheadStep = (chartEditorState.scrollPositionInPixels + chartEditorState.playheadPositionInPixels)
      / ChartEditorState.GRID_SIZE;
    refreshEvents();
    refreshInspector();
  }

  function buildStagePane():Void
  {
    final startX:Float = STAGE_CENTER_X - (4 * LANE_BOX + 3 * LANE_GAP) / 2;

    for (row in 0...2)
    {
      final rowY:Float = (row == 0) ? ROW_OPP_Y : ROW_PLAYER_Y;

      final label:FlxText = new FlxText(24, rowY + LANE_BOX / 2 - 16, 180, row == 0 ? 'OPPONENT' : 'PLAYER');
      label.setFormat(Paths.font(), 24, GRAY, LEFT);
      add(label);
      rowLabels.push(label);

      for (col in 0...4)
      {
        final box:FlxSprite = new FlxSprite(startX + col * (LANE_BOX + LANE_GAP), rowY);
        box.makeGraphic(LANE_BOX, LANE_BOX, 0x59000000);
        add(box);
        laneBoxes.push(box);

        final glyph:FlxText = new FlxText(box.x, box.y + 14, LANE_BOX, DIR_GLYPHS[col]);
        glyph.setFormat(Paths.font(), 52, DIR_COLORS[col], CENTER);
        add(glyph);
        laneGlyphs.push(glyph);
      }
    }
  }

  function buildTimeline():Void
  {
    timelineBand = new FlxSprite(0, TIMELINE_Y).makeGraphic(Std.int(INSPECTOR_X), Std.int(TIMELINE_H), 0x33000000);
    add(timelineBand);

    stepText = new FlxText(12, TIMELINE_Y - 34, 300, 'STEP 0');
    stepText.setFormat(Paths.font(), 24, AMBER, LEFT);
    add(stepText);

    for (i in 0...9)
    {
      final tick:FlxText = new FlxText(0, TIMELINE_Y + TIMELINE_H - 24, 80, '');
      tick.setFormat(Paths.font(), 16, GRAY, LEFT);
      add(tick);
      tickTexts.push(tick);
    }

    timelinePlayhead = new FlxSprite(0, TIMELINE_Y).makeGraphic(2, Std.int(TIMELINE_H), AMBER);
    add(timelinePlayhead);
  }

  function buildInspector():Void
  {
    inspectorTitle = new FlxText(INSPECTOR_X, 150, INSPECTOR_W, 'KEYFRAME');
    inspectorTitle.setFormat(Paths.font(), 28, FlxColor.WHITE, LEFT);
    add(inspectorTitle);

    for (i in 0...FIELD_NAMES.length)
    {
      final y:Float = 206 + i * ROW_H;

      final label:FlxText = new FlxText(INSPECTOR_X, y, 130, FIELD_NAMES[i]);
      label.setFormat(Paths.font(), 22, GRAY, LEFT);
      add(label);
      fieldLabels.push(label);

      final value:FlxText = new FlxText(INSPECTOR_X + 130, y, INSPECTOR_W - 130, '');
      value.setFormat(Paths.font(), 22, FlxColor.WHITE, RIGHT);
      add(value);
      fieldValues.push(value);
    }

    inspectorStatus = new FlxText(INSPECTOR_X, 206 + FIELD_NAMES.length * ROW_H + 16, INSPECTOR_W, '');
    inspectorStatus.setFormat(Paths.font(), 22, GRAY, LEFT);
    add(inspectorStatus);
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    refreshEvents();

    if (selectedEvent != null && !currentEvents.contains(selectedEvent))
    {
      selectedEvent = null;
      refreshInspector();
    }

    if (previewPlaying)
    {
      final stepsPerSecond:Float = 1000.0 / Math.max(Conductor.instance.stepLengthMs, 0.01);
      playheadStep += elapsed * stepsPerSecond;
      final maxStep:Float = chartEditorState.songLengthInSteps;
      if (playheadStep >= maxStep) playheadStep -= maxStep;
    }

    if (FlxG.keys.justPressed.ESCAPE)
    {
      close();
      return;
    }

    handleScrubKeys();
    handleInspectorKeys();
    handleMouse();
    handleHotkeys();

    stepText.text = 'STEP ${Math.floor(playheadStep)}';
    updateStagePane();
    updateTimeline();
    refreshInspector();
  }

  function handleScrubKeys():Void
  {
    var delta:Int = 0;
    if (FlxG.keys.justPressed.LEFT) delta = -1;
    if (FlxG.keys.justPressed.RIGHT) delta = 1;
    if (delta != 0 && FlxG.keys.pressed.SHIFT) delta *= 4;
    if (delta == 0) return;

    playheadStep = Math.max(0, playheadStep + delta);
    final maxStep:Float = chartEditorState.songLengthInSteps;
    if (playheadStep > maxStep) playheadStep = maxStep;
  }

  function handleHotkeys():Void
  {
    if (FlxG.keys.justPressed.P)
    {
      propMode = (propMode == 'x') ? 'y' : 'x';
      hintText.text = 'DRAG lane: keyframe   A/D: edit field   ←/→: scrub   DEL: remove   P: X/Y mode ('
        + propMode.toUpperCase()
        + ')   SPACE: preview   ESC: close';
    }

    if (FlxG.keys.justPressed.SPACE)
    {
      previewPlaying = !previewPlaying;
    }

    if ((FlxG.keys.justPressed.DELETE || FlxG.keys.justPressed.BACKSPACE) && selectedEvent != null)
    {
      final toRemove:SongEventData = selectedEvent;
      selectedEvent = null;
      chartEditorState.performCommand(new RemoveEventsCommand([toRemove]));
      refreshInspector();
    }
  }

  function handleInspectorKeys():Void
  {
    if (FlxG.keys.justPressed.UP)
    {
      selectedField = (selectedField + FIELD_NAMES.length - 1) % FIELD_NAMES.length;
      return;
    }
    if (FlxG.keys.justPressed.DOWN)
    {
      selectedField = (selectedField + 1) % FIELD_NAMES.length;
      return;
    }

    var dir:Int = 0;
    if (FlxG.keys.justPressed.A) dir = -1;
    if (FlxG.keys.justPressed.D) dir = 1;
    if (dir == 0 || selectedEvent == null) return;

    if (FlxG.keys.pressed.SHIFT) dir *= 5;
    adjustField(selectedEvent, selectedField, dir);
    markDirty();
    refreshInspector();
  }

  function adjustField(event:SongEventData, field:Int, dir:Int):Void
  {
    switch (field)
    {
      case 0:
        var side:String = event.getString('side') ?? 'player';
        if (side != 'player') event.value.set('side', 'player');
        else event.value.set('side', 'opponent');
      case 1:
        var lane:String = event.getString('dir') ?? 'all';
        if (lane == 'all') event.value.set('dir', '0');
        else
        {
          var idx:Int = Std.parseInt(lane) ?? 0;
          idx = (idx + dir + 5) % 5;
          event.value.set('dir', idx == 4 ? 'all' : Std.string(idx));
        }
      case 2:
        var prop:String = event.getString('prop') ?? 'x';
        event.value.set('prop', prop == 'x' ? 'y' : 'x');
      case 3:
        final value:Float = (event.getFloat('value') ?? 0) + dir * 5;
        event.value.set('value', value);
      case 4:
        final value:Float = Math.max(0, (event.getFloat('duration') ?? 4) + dir);
        event.value.set('duration', value);
      case 5:
        var ease:String = event.getString('ease') ?? 'linear';
        var idx:Int = EASES.indexOf(ease);
        if (idx < 0) idx = 0;
        idx = (idx + dir + EASES.length) % EASES.length;
        event.value.set('ease', EASES[idx]);
    }
  }

  function handleMouse():Void
  {
    if (FlxG.mouse.justPressed)
    {
      didDrag = false;
      draggingEvent = false;
      retiming = false;

      final clickedDiamond:Int = findDiamondAt(FlxG.mouse.x, FlxG.mouse.y);
      if (clickedDiamond >= 0)
      {
        selectEvent(currentEvents[clickedDiamond]);
        retiming = true;
        retimingStep = stepForEvent(selectedEvent);
        return;
      }

      final lane:Int = findLaneAt(FlxG.mouse.x, FlxG.mouse.y);
      if (lane >= 0)
      {
        final side:String = (lane < 4) ? 'opponent' : 'player';
        final dir:Int = lane % 4;
        final event:SongEventData = findEventAtPlayhead(side, dir, propMode);

        if (event != null)
        {
          selectEvent(event);
        }
        else
        {
          createEvent(side, dir, propMode);
        }

        if (selectedEvent != null)
        {
          draggingEvent = true;
          dragStartMouseX = FlxG.mouse.x;
          dragStartMouseY = FlxG.mouse.y;
          dragStartValue = selectedEvent.getFloat('value') ?? 0;
        }
        return;
      }

      selectEvent(null);
    }

    if (retiming && selectedEvent != null)
    {
      if (FlxG.mouse.justReleased)
      {
        final targetMs:Float = Conductor.instance.getStepTimeInMs(retimingStep);
        if (Math.abs(targetMs - selectedEvent.time) > 1)
        {
          chartEditorState.performCommand(new MoveEventsCommand([selectedEvent], targetMs, true));
          refreshEvents();
        }
        retiming = false;
      }
      else
      {
        retimingStep = Math.max(0, stepForPointer(FlxG.mouse.x));
      }
      return;
    }

    if (draggingEvent && selectedEvent != null)
    {
      if (FlxG.mouse.pressed)
      {
        didDrag = true;
        if (propMode == 'x')
        {
          selectedEvent.value.set('value', dragStartValue + (FlxG.mouse.x - dragStartMouseX));
        }
        else
        {
          selectedEvent.value.set('value', dragStartValue + (FlxG.mouse.y - dragStartMouseY));
        }
        markDirty();
      }
      if (FlxG.mouse.justReleased)
      {
        draggingEvent = false;
      }
    }
  }

  function createEvent(side:String, dir:Int, prop:String):Void
  {
    final timeMs:Float = Conductor.instance.getStepTimeInMs(playheadStep);
    final newEvent:SongEventData = new SongEventData(timeMs, 'NoteTween', {
      side: side,
      dir: Std.string(dir),
      prop: prop,
      value: 0.0,
      duration: 4.0,
      ease: 'linear',
      easeDir: 'InOut'
    });
    chartEditorState.performCommand(new AddEventsCommand([newEvent], false));
    refreshEvents();
    selectEvent(newEvent);
  }

  function selectEvent(event:SongEventData):Void
  {
    selectedEvent = event;
    refreshInspector();
  }

  function refreshEvents():Void
  {
    currentEvents = SongDataUtils.getEventsWithKind(chartEditorState.currentSongChartEventData, ['NoteTween']);
    currentEvents.sort((a, b) -> Std.int(a.time - b.time));
  }

  function stepForEvent(event:Null<SongEventData>):Float
  {
    if (event == null) return playheadStep;
    return Conductor.instance.getTimeInSteps(event.time);
  }

  function stepForPointer(x:Float):Float
  {
    final pxPerStep:Float = (INSPECTOR_X - 40) / TIMELINE_STEPS;
    final offsetSteps:Float = (x - 40) / pxPerStep;
    return Math.floor(playheadStep - TIMELINE_STEPS / 2 + offsetSteps + 0.5);
  }

  function findEventAtPlayhead(side:String, dir:Int, prop:String):Null<SongEventData>
  {
    for (event in currentEvents)
    {
      final eventSide:String = event.getString('side') ?? 'player';
      if (eventSide != side && eventSide != 'both') continue;

      final eventDir:String = event.getString('dir') ?? 'all';
      if (eventDir != 'all' && (Std.parseInt(eventDir) ?? -1) != dir) continue;

      final eventProp:String = event.getString('prop') ?? 'x';
      if (eventProp != prop) continue;

      if (Math.abs(Conductor.instance.getTimeInSteps(event.time) - playheadStep) < 0.5) return event;
    }
    return null;
  }

  function findLaneAt(x:Float, y:Float):Int
  {
    final startX:Float = STAGE_CENTER_X - (4 * LANE_BOX + 3 * LANE_GAP) / 2;

    for (row in 0...2)
    {
      final rowY:Float = (row == 0) ? ROW_OPP_Y : ROW_PLAYER_Y;
      if (y < rowY || y > rowY + LANE_BOX) continue;

      for (col in 0...4)
      {
        final boxX:Float = startX + col * (LANE_BOX + LANE_GAP);
        if (x >= boxX && x <= boxX + LANE_BOX) return row * 4 + col;
      }
    }
    return -1;
  }

  function findDiamondAt(x:Float, y:Float):Int
  {
    if (y < TIMELINE_Y || y > TIMELINE_Y + TIMELINE_H) return -1;

    var best:Int = -1;
    var bestDist:Float = 14;
    for (i => diamond in diamonds)
    {
      if (!diamond.visible) continue;
      final dist:Float = Math.abs(x - (diamond.x + 6));
      if (dist < bestDist)
      {
        bestDist = dist;
        best = i;
      }
    }
    return best;
  }

  /**
   * Deterministically replay this lane's NoteTween chain up to `atStep`
   * and return the pixel offset to preview (see design doc section 4).
   */
  function evalLaneOffset(side:String, dir:Int, prop:String, atStep:Float):Float
  {
    var current:Float = 0;
    var activeStart:Float = 0;
    var activeDur:Float = 0;
    var activeFrom:Float = 0;
    var activeTo:Float = 0;
    var activeEase:String = 'linear';
    var activeEaseDir:String = '';
    var hasActive:Bool = false;

    for (event in currentEvents)
    {
      final eventSide:String = event.getString('side') ?? 'player';
      if (eventSide != side && eventSide != 'both') continue;

      final eventDir:String = event.getString('dir') ?? 'all';
      if (eventDir != 'all' && (Std.parseInt(eventDir) ?? -1) != dir) continue;

      final eventProp:String = event.getString('prop') ?? 'x';
      if (eventProp != prop) continue;

      final eventStep:Float = Conductor.instance.getTimeInSteps(event.time);
      if (eventStep > atStep) break;

      final value:Float = event.getFloat('value') ?? 0;
      final duration:Float = event.getFloat('duration') ?? 4;

      activeFrom = current;
      activeTo = current + value;
      activeStart = eventStep;
      activeDur = Math.max(duration, 0.0001);
      activeEase = event.getString('ease') ?? 'linear';
      activeEaseDir = event.getString('easeDir') ?? '';
      if (SongEvent.EASE_TYPE_DIR_REGEX.match(activeEase) || activeEase == 'linear') activeEaseDir = '';
      hasActive = true;
      current = activeTo;
    }

    if (hasActive && atStep < activeStart + activeDur && activeEase != 'INSTANT')
    {
      final progress:Float = (atStep - activeStart) / activeDur;
      final easeName:String = activeEase + activeEaseDir;
      final easeFn:Null<Float->Float> = Reflect.field(FlxEase, easeName);
      final eased:Float = (easeFn == null) ? progress : easeFn(progress.clamp(0, 1));
      return activeFrom + (activeTo - activeFrom) * eased;
    }

    return current;
  }

  function updateStagePane():Void
  {
    final startX:Float = STAGE_CENTER_X - (4 * LANE_BOX + 3 * LANE_GAP) / 2;

    for (row in 0...2)
    {
      final side:String = (row == 0) ? 'opponent' : 'player';
      final baseY:Float = (row == 0) ? ROW_OPP_Y : ROW_PLAYER_Y;

      for (col in 0...4)
      {
        final idx:Int = row * 4 + col;
        final offX:Float = evalLaneOffset(side, col, 'x', playheadStep);
        final offY:Float = evalLaneOffset(side, col, 'y', playheadStep);

        final box:FlxSprite = laneBoxes[idx];
        box.x = startX + col * (LANE_BOX + LANE_GAP) + offX;
        box.y = baseY + offY;

        final glyph:FlxText = laneGlyphs[idx];
        glyph.x = box.x;
        glyph.y = box.y + 14;

        final isLaneSelected:Bool = selectedEvent != null
          && (selectedEvent.getString('side') ?? 'player') == side
          && (selectedEvent.getString('dir') ?? 'all') == Std.string(col);
        glyph.color = isLaneSelected ? AMBER : DIR_COLORS[col];
      }
    }

    refreshNoteMarkers(startX);
  }

  function refreshNoteMarkers(startX:Float):Void
  {
    final notes:Array<SongNoteData> = chartEditorState.currentSongChartData.notes.get(chartEditorState.selectedDifficulty);
    if (notes == null)
    {
      for (marker in noteMarkers) marker.visible = false;
      return;
    }

    var used:Int = 0;
    for (note in notes)
    {
      final noteStep:Float = Conductor.instance.getTimeInSteps(note.time);
      if (noteStep < playheadStep - 1 || noteStep > playheadStep + LOOKAHEAD_STEPS) continue;

      final strumIndex:Int = note.getStrumlineIndex();
      if (strumIndex != 0 && strumIndex != 1) continue;
      final side:String = (strumIndex == 0) ? 'player' : 'opponent';
      final dir:Int = note.getDirection();

      final offX:Float = evalLaneOffset(side, dir, 'x', playheadStep);
      final offY:Float = evalLaneOffset(side, dir, 'y', playheadStep);

      final row:Int = (side == 'opponent') ? 0 : 1;
      final baseY:Float = (row == 0) ? ROW_OPP_Y : ROW_PLAYER_Y;

      var marker:FlxText = noteMarkers[used];
      if (marker == null)
      {
        marker = new FlxText(0, 0, LANE_BOX, '*');
        marker.setFormat(Paths.font(), 34, FlxColor.WHITE, CENTER);
        add(marker);
        marker.visible = false;
        noteMarkers[used] = marker;
      }

      marker.text = '*';
      marker.color = DIR_COLORS[dir];
      marker.x = startX + dir * (LANE_BOX + LANE_GAP) + offX;
      marker.y = baseY + offY - (noteStep - playheadStep) * PX_PER_STEP + 24;
      marker.visible = true;
      used++;
    }

    for (i in used...noteMarkers.length)
    {
      if (noteMarkers[i] != null) noteMarkers[i].visible = false;
    }
  }

  function updateTimeline():Void
  {
    final timelineX:Float = 40;
    final timelineW:Float = INSPECTOR_X - 40;
    final pxPerStep:Float = timelineW / TIMELINE_STEPS;

    timelinePlayhead.x = timelineX + (TIMELINE_STEPS / 2) * pxPerStep;
    timelinePlayhead.y = TIMELINE_Y;

    for (i in 0...tickTexts.length)
    {
      final tickStep:Float = Math.floor((playheadStep - TIMELINE_STEPS / 2) / 8) * 8 + i * 8;
      final tick:FlxText = tickTexts[i];
      if (tickStep < 0 || tickStep > chartEditorState.songLengthInSteps)
      {
        tick.visible = false;
        continue;
      }
      final x:Float = timelineX + (tickStep - (playheadStep - TIMELINE_STEPS / 2)) * pxPerStep;
      if (x < timelineX || x > timelineX + timelineW - 40)
      {
        tick.visible = false;
        continue;
      }
      tick.visible = true;
      tick.x = x;
      tick.y = TIMELINE_Y + TIMELINE_H - 24;
      tick.text = Std.string(Math.floor(tickStep));
    }

    for (i => event in currentEvents)
    {
      var diamond:FlxSprite = diamonds[i];
      if (diamond == null)
      {
        diamond = new FlxSprite().makeGraphic(12, 12, AMBER);
        diamond.angle = 45;
        add(diamond);
        diamonds[i] = diamond;
      }

      final eventStep:Float = Conductor.instance.getTimeInSteps(event.time);
      final x:Float = timelineX + (eventStep - (playheadStep - TIMELINE_STEPS / 2)) * pxPerStep - 6;

      if (x < timelineX - 10 || x > timelineX + timelineW)
      {
        diamond.visible = false;
        continue;
      }

      diamond.visible = true;
      diamond.x = retiming && event == selectedEvent ? timelineX + (retimingStep - (playheadStep - TIMELINE_STEPS / 2)) * pxPerStep - 6
        : x;
      diamond.y = TIMELINE_Y + 12;
      diamond.color = (event == selectedEvent) ? FlxColor.WHITE : AMBER;
      final scale:Float = (event == selectedEvent) ? 1.5 : 1.0;
      diamond.scale.set(scale, scale);
    }

    for (i in currentEvents.length...diamonds.length)
    {
      if (diamonds[i] != null) diamonds[i].visible = false;
    }
  }

  function refreshInspector():Void
  {
    if (selectedEvent == null)
    {
      inspectorStatus.text = 'No keyframe selected.';
      for (i in 0...fieldValues.length)
      {
        fieldValues[i].text = '';
        fieldLabels[i].color = GRAY;
      }
      return;
    }

    inspectorStatus.text = propMode == 'x' ? 'New keyframes: X (P toggles)' : 'New keyframes: Y (P toggles)';

    final side:String = selectedEvent.getString('side') ?? 'player';
    final lane:String = selectedEvent.getString('dir') ?? 'all';
    final prop:String = selectedEvent.getString('prop') ?? 'x';
    final value:Float = selectedEvent.getFloat('value') ?? 0;
    final duration:Float = selectedEvent.getFloat('duration') ?? 4;
    final ease:String = selectedEvent.getString('ease') ?? 'linear';

    final laneLabel:String = (lane == 'all') ? 'all' : DIR_NAMES[Std.parseInt(lane) ?? 0];

    final values:Array<String> = [side, laneLabel, prop, '${Math.round(value)} px', '$duration steps', ease];

    for (i in 0...fieldValues.length)
    {
      fieldValues[i].text = values[i];
      final isSelected:Bool = i == selectedField;
      fieldLabels[i].color = isSelected ? AMBER : GRAY;
      fieldValues[i].color = isSelected ? AMBER : FlxColor.WHITE;
      fieldLabels[i].text = (isSelected ? '> ' : '  ') + FIELD_NAMES[i];
    }
  }

  function markDirty():Void
  {
    chartEditorState.saveDataDirty = true;
    chartEditorState.noteDisplayDirty = true;
    chartEditorState.notePreviewDirty = true;
  }

  override function close():Void
  {
    FlxG.mouse.visible = initialMouseVisible;
    super.close();
  }
}
#end
