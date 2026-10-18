package funkin.ui.debug.charting;

#if FEATURE_CHART_EDITOR
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.tweens.FlxEase;
import funkin.data.song.SongData.SongChartData;
import funkin.data.song.SongData.SongEventData;
import funkin.data.song.SongData.SongNoteData;
import funkin.data.song.SongDataUtils;
import funkin.data.song.SongRegistry;
import funkin.data.story.level.LevelRegistry;
import funkin.modding.PsychModHandler;
import funkin.play.event.SongEvent;
import funkin.play.song.Song;
import funkin.ui.MusicBeatState;
import funkin.ui.debug.charting.handlers.ChartEditorImportExportHandler;
import funkin.ui.mainmenu.MainMenuState;
import funkin.util.FileUtil;
import funkin.util.FileUtil.FileWriteMode;
import haxe.io.Bytes;

/**
 * Standalone modchart editor, launched from the debug menu.
 *
 * Edits `NoteTween` events (X/Y lane offsets) for any installed song, with a
 * live preview of both strumlines, a keyframe timeline and an inspector.
 * Everything is stored as native song events in the chart, so it round-trips
 * and needs no Lua. Styled after `LeaderboardState` (dim backdrop, white/amber
 * text rows, bottom hint bar).
 *
 * Flow: song picker -> difficulty picker -> editor. Save (S) writes the chart
 * JSON back to the song's source path when possible, else Save As dialog.
 *
 * Keys:
 * - Mouse: click a lane = select/create keyframe at the playhead, drag = set offset
 * - A/D: edit the selected inspector field; UP/DOWN: select the field
 * - LEFT/RIGHT: scrub the playhead (SHIFT = x4)
 * - P: toggle X/Y creation mode; DEL: remove keyframe
 * - SPACE: play/stop the preview loop; CTRL+Z: undo
 * - S or CTRL+S: save; ESC: back / quit prompt
 */
class ModchartEditorState extends MusicBeatState
{
  static final AMBER:FlxColor = 0xFFFFBB33;
  static final GRAY:FlxColor = 0xAAAAAA;

  static final PHASE_SONGS:Int = 0;
  static final PHASE_DIFFICULTIES:Int = 1;
  static final PHASE_EDIT:Int = 2;
  static final PHASE_QUIT_PROMPT:Int = 3;

  static final PICKER_ROWS:Int = 10;
  static final ROW_H:Int = 44;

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

  static final UNDO_STACK_LIMIT:Int = 100;

  var phase:Int = PHASE_SONGS;

  var songIds:Array<String> = [];
  var comboVariations:Array<String> = [];
  var comboDifficulties:Array<String> = [];
  var pickerIndex:Int = 0;

  var songId:String = '';
  var song:Null<Song> = null;
  var songMetadata:Map<String, Dynamic> = [];
  var songChartData:Map<String, SongChartData> = [];
  var selectedVariation:String = 'default';
  var selectedDifficulty:String = 'hard';

  var currentEvents:Array<SongEventData> = [];
  var playheadStep:Float = 0;
  var songLengthInSteps:Float = 128;
  var previewPlaying:Bool = false;
  var propMode:String = 'x';
  var selectedField:Int = 0;
  var selectedEvent:Null<SongEventData> = null;
  var dirty:Bool = false;
  var undoStack:Array<Void->Void> = [];

  var draggingEvent:Bool = false;
  var dragStartMouseX:Float = 0;
  var dragStartMouseY:Float = 0;
  var dragStartValue:Float = 0;

  var retiming:Bool = false;
  var retimingStep:Float = 0;
  var initialMouseVisible:Bool = true;

  var pickerGroup:FlxGroup;
  var editorGroup:FlxGroup;

  var headerText:FlxText;
  var subHeaderText:FlxText;
  var hintText:FlxText;
  var statusText:FlxText;
  var statusTimer:Float = 0;
  var pickerRows:Array<FlxText> = [];

  var laneBoxes:Array<FlxSprite> = [];
  var laneGlyphs:Array<FlxText> = [];
  var noteMarkers:Array<FlxText> = [];

  var stepText:FlxText;
  var timelineBand:FlxSprite;
  var timelinePlayhead:FlxSprite;
  var tickTexts:Array<FlxText> = [];
  var diamonds:Array<FlxSprite> = [];

  var inspectorTitle:FlxText;
  var fieldLabels:Array<FlxText> = [];
  var fieldValues:Array<FlxText> = [];
  var inspectorStatus:FlxText;

  override function create():Void
  {
    super.create();

    bgColor = 0xFF000000;

    initialMouseVisible = FlxG.mouse.visible;
    FlxG.mouse.visible = false;

    headerText = new FlxText(0, 44, FlxG.width, 'MODCHART EDITOR');
    headerText.setFormat(Paths.font(), 40, FlxColor.WHITE, CENTER);
    add(headerText);

    subHeaderText = new FlxText(0, 96, FlxG.width, '');
    subHeaderText.setFormat(Paths.font(), 24, FlxColor.WHITE, CENTER);
    add(subHeaderText);

    hintText = new FlxText(0, FlxG.height - 56, FlxG.width, '');
    hintText.setFormat(Paths.font(), 22, GRAY, CENTER);
    add(hintText);

    statusText = new FlxText(40, FlxG.height - 88, FlxG.width - 80, '');
    statusText.setFormat(Paths.font(), 20, AMBER, LEFT);
    add(statusText);

    pickerGroup = new FlxGroup();
    add(pickerGroup);
    buildPickerRows();

    editorGroup = new FlxGroup();
    add(editorGroup);
    buildStagePane();
    buildTimeline();
    buildInspector();

    collectSongIds();
    showPhase(PHASE_SONGS);
  }

  function collectSongIds():Void
  {
    for (levelId in LevelRegistry.instance.listSortedLevelIds())
    {
      var level = LevelRegistry.instance.fetchEntry(levelId);
      if (level == null) continue;

      for (id in level.getSongs())
      {
        songIds.pushUnique(id);
      }
    }

    for (id in PsychModHandler.allSongIds)
    {
      songIds.pushUnique(id);
    }
  }

  function buildPickerRows():Void
  {
    for (i in 0...PICKER_ROWS)
    {
      var row:FlxText = new FlxText((FlxG.width - 800) / 2, 170 + i * ROW_H, 800, '');
      row.setFormat(Paths.font(), 28, FlxColor.WHITE, LEFT);
      row.visible = false;
      pickerGroup.add(row);
      pickerRows.push(row);
    }
  }

  function buildStagePane():Void
  {
    final startX:Float = STAGE_CENTER_X - (4 * LANE_BOX + 3 * LANE_GAP) / 2;

    for (row in 0...2)
    {
      final rowY:Float = (row == 0) ? ROW_OPP_Y : ROW_PLAYER_Y;

      final label:FlxText = new FlxText(24, rowY + LANE_BOX / 2 - 16, 180, row == 0 ? 'OPPONENT' : 'PLAYER');
      label.setFormat(Paths.font(), 24, GRAY, LEFT);
      editorGroup.add(label);

      for (col in 0...4)
      {
        final box:FlxSprite = new FlxSprite(startX + col * (LANE_BOX + LANE_GAP), rowY);
        box.makeGraphic(LANE_BOX, LANE_BOX, 0x59000000);
        editorGroup.add(box);
        laneBoxes.push(box);

        final glyph:FlxText = new FlxText(box.x, box.y + 14, LANE_BOX, DIR_GLYPHS[col]);
        glyph.setFormat(Paths.font(), 52, DIR_COLORS[col], CENTER);
        editorGroup.add(glyph);
        laneGlyphs.push(glyph);
      }
    }
  }

  function buildTimeline():Void
  {
    timelineBand = new FlxSprite(0, TIMELINE_Y).makeGraphic(Std.int(INSPECTOR_X), Std.int(TIMELINE_H), 0x33000000);
    editorGroup.add(timelineBand);

    stepText = new FlxText(12, TIMELINE_Y - 34, 300, 'STEP 0');
    stepText.setFormat(Paths.font(), 24, AMBER, LEFT);
    editorGroup.add(stepText);

    for (i in 0...9)
    {
      final tick:FlxText = new FlxText(0, TIMELINE_Y + TIMELINE_H - 24, 80, '');
      tick.setFormat(Paths.font(), 16, GRAY, LEFT);
      editorGroup.add(tick);
      tickTexts.push(tick);
    }

    timelinePlayhead = new FlxSprite(0, TIMELINE_Y).makeGraphic(2, Std.int(TIMELINE_H), AMBER);
    editorGroup.add(timelinePlayhead);
  }

  function buildInspector():Void
  {
    inspectorTitle = new FlxText(INSPECTOR_X, 150, INSPECTOR_W, 'KEYFRAME');
    inspectorTitle.setFormat(Paths.font(), 28, FlxColor.WHITE, LEFT);
    editorGroup.add(inspectorTitle);

    for (i in 0...FIELD_NAMES.length)
    {
      final y:Float = 206 + i * ROW_H;

      final label:FlxText = new FlxText(INSPECTOR_X, y, 130, FIELD_NAMES[i]);
      label.setFormat(Paths.font(), 22, GRAY, LEFT);
      editorGroup.add(label);
      fieldLabels.push(label);

      final value:FlxText = new FlxText(INSPECTOR_X + 130, y, INSPECTOR_W - 130, '');
      value.setFormat(Paths.font(), 22, FlxColor.WHITE, RIGHT);
      editorGroup.add(value);
      fieldValues.push(value);
    }

    inspectorStatus = new FlxText(INSPECTOR_X, 206 + FIELD_NAMES.length * ROW_H + 16, INSPECTOR_W, '');
    inspectorStatus.setFormat(Paths.font(), 22, GRAY, LEFT);
    editorGroup.add(inspectorStatus);
  }

  function showPhase(newPhase:Int):Void
  {
    phase = newPhase;

    final inSongs:Bool = phase == PHASE_SONGS;
    final inDifficulties:Bool = phase == PHASE_DIFFICULTIES;
    final inEdit:Bool = phase == PHASE_EDIT || phase == PHASE_QUIT_PROMPT;

    pickerGroup.visible = inSongs || inDifficulties;
    editorGroup.visible = inEdit;
    FlxG.mouse.visible = inEdit ? true : false;

    switch (phase)
    {
      case PHASE_SONGS:
        subHeaderText.text = 'SELECT A SONG';
        hintText.text = 'UP/DOWN: select   ENTER: open   ESC: quit';
        pickerIndex = 0;
        updatePickerRows();
      case PHASE_DIFFICULTIES:
        subHeaderText.text = 'SELECT A DIFFICULTY';
        hintText.text = 'UP/DOWN: select   ENTER: edit   ESC: back';
        pickerIndex = 0;
        updatePickerRows();
      case PHASE_EDIT:
        subHeaderText.text = '${currentMetadata().songName}  •  $selectedVariation  •  $selectedDifficulty';
        hintText.text = 'DRAG lane: keyframe   A/D: edit   LEFT/RIGHT: scrub   DEL: remove   P: X/Y   SPACE: preview   CTRL+Z: undo   S: save   ESC: back';
      case PHASE_QUIT_PROMPT:
        hintText.text = 'UNSAVED CHANGES — S: save & exit   D: discard   Q: cancel';
    }
  }

  function updatePickerRows():Void
  {
    final total:Int = (phase == PHASE_SONGS) ? songIds.length : comboVariations.length;
    final windowStart:Int = Std.int(FlxMath.bound(pickerIndex - 5, 0, Math.max(0, total - PICKER_ROWS)));

    for (i in 0...PICKER_ROWS)
    {
      final row:FlxText = pickerRows[i];
      final idx:Int = windowStart + i;

      if (idx >= total || total == 0)
      {
        row.visible = false;
        continue;
      }

      final label:String = (phase == PHASE_SONGS) ? songIds[idx].toTitleCase() : '${comboVariations[idx]}  ·  ${comboDifficulties[idx]}';
      final isSelected:Bool = idx == pickerIndex;

      row.visible = true;
      row.text = (isSelected ? '> ' : '  ') + label;
      row.color = isSelected ? AMBER : FlxColor.WHITE;
    }
  }

  function handlePickerKeys():Void
  {
    final total:Int = (phase == PHASE_SONGS) ? songIds.length : comboVariations.length;
    if (total == 0) return;

    if (FlxG.keys.justPressed.UP)
    {
      pickerIndex = (pickerIndex + total - 1) % total;
      updatePickerRows();
    }
    if (FlxG.keys.justPressed.DOWN)
    {
      pickerIndex = (pickerIndex + 1) % total;
      updatePickerRows();
    }

    if (FlxG.keys.justPressed.ENTER)
    {
      if (phase == PHASE_SONGS) pickSong();
      else pickDifficulty();
    }
    else if (FlxG.keys.justPressed.ESCAPE)
    {
      if (phase == PHASE_SONGS) exitToMainMenu();
      else showPhase(PHASE_SONGS);
    }
  }

  function pickSong():Void
  {
    songId = songIds[pickerIndex];
    song = SongRegistry.instance.fetchEntry(songId);

    if (song == null)
    {
      showStatus('Could not load song ($songId)');
      return;
    }

    comboVariations = [];
    comboDifficulties = [];

    for (metadata in song.getRawMetadata())
    {
      if (metadata == null || metadata.playData == null || metadata.playData.difficulties == null) continue;
      var variation:String = (metadata.variation == null || metadata.variation == '')
        ? Constants.DEFAULT_VARIATION
        : metadata.variation;

      for (difficulty in metadata.playData.difficulties)
      {
        comboVariations.push(variation);
        comboDifficulties.push(difficulty);
      }
    }

    if (comboVariations.length == 0)
    {
      showStatus('Song ($songId) has no difficulties');
      return;
    }

    showPhase(PHASE_DIFFICULTIES);
  }

  function pickDifficulty():Void
  {
    selectedVariation = comboVariations[pickerIndex];
    selectedDifficulty = comboDifficulties[pickerIndex];

    if (loadSongData()) showPhase(PHASE_EDIT);
  }

  function loadSongData():Bool
  {
    if (song == null) return false;

    songMetadata = [];
    songChartData = [];

    for (metadata in song.getRawMetadata())
    {
      if (metadata == null) continue;
      var variation:String = (metadata.variation == null || metadata.variation == '')
        ? Constants.DEFAULT_VARIATION
        : metadata.variation;

      var metadataClone = metadata.clone();
      metadataClone.variation = variation;
      songMetadata.set(variation, metadataClone);

      var chartData:Null<SongChartData> = SongRegistry.instance.parseEntryChartData(songId, variation);
      if (chartData == null) chartData = ChartEditorImportExportHandler.buildChartDataFromSong(song, variation);
      if (chartData != null) songChartData.set(variation, chartData);
    }

    if (currentChartData() == null)
    {
      showStatus('No chart data for ($songId : $selectedVariation)');
      showPhase(PHASE_DIFFICULTIES);
      return false;
    }

    Conductor.instance.forceBPM(null);
    Conductor.instance.mapTimeChanges(currentMetadata().timeChanges);

    playheadStep = 0;
    previewPlaying = false;
    propMode = 'x';
    selectedField = 0;
    selectedEvent = null;
    dirty = false;
    undoStack = [];

    computeSongLength();
    refreshEvents();
    refreshInspector();
    return true;
  }

  function currentMetadata():Dynamic
  {
    var result = songMetadata.get(selectedVariation);
    if (result == null)
    {
      for (metadata in songMetadata)
      {
        result = metadata;
        break;
      }
    }
    return result;
  }

  function currentChartData():Null<SongChartData>
  {
    return songChartData.get(selectedVariation);
  }

  function currentNotes():Null<Array<SongNoteData>>
  {
    var chartData = currentChartData();
    if (chartData == null || chartData.notes == null) return null;
    return chartData.notes.get(selectedDifficulty);
  }

  function computeSongLength():Void
  {
    var maxTime:Float = 0;

    var notes = currentNotes();
    if (notes != null)
    {
      for (note in notes)
      {
        if (note.time > maxTime) maxTime = note.time;
      }
    }

    var chartData = currentChartData();
    if (chartData != null && chartData.events != null)
    {
      for (event in chartData.events)
      {
        if (event.time > maxTime) maxTime = event.time;
      }
    }

    songLengthInSteps = Math.max(64, Conductor.instance.getTimeInSteps(maxTime) + 8);
  }

  override function update(elapsed:Float):Void
  {
    super.update(elapsed);

    if (statusTimer > 0)
    {
      statusTimer -= elapsed;
      if (statusTimer <= 0) statusText.text = '';
    }

    if (phase == PHASE_SONGS || phase == PHASE_DIFFICULTIES)
    {
      handlePickerKeys();
      return;
    }

    if (phase == PHASE_QUIT_PROMPT)
    {
      handleQuitPromptKeys();
      return;
    }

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
      if (playheadStep >= songLengthInSteps) playheadStep -= songLengthInSteps;
    }

    if (FlxG.keys.justPressed.ESCAPE)
    {
      if (dirty) showPhase(PHASE_QUIT_PROMPT);
      else returnToDifficulties();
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

  function handleQuitPromptKeys():Void
  {
    if (FlxG.keys.justPressed.S || FlxG.keys.justPressed.ENTER)
    {
      saveChart(() -> returnToDifficulties());
    }
    else if (FlxG.keys.justPressed.D)
    {
      dirty = false;
      returnToDifficulties();
    }
    else if (FlxG.keys.justPressed.Q || FlxG.keys.justPressed.ESCAPE)
    {
      showPhase(PHASE_EDIT);
    }
  }

  function returnToDifficulties():Void
  {
    previewPlaying = false;
    FlxG.mouse.visible = false;
    showPhase(PHASE_DIFFICULTIES);
  }

  function exitToMainMenu():Void
  {
    FlxG.mouse.visible = initialMouseVisible;
    FlxG.switchState(() -> new MainMenuState());
  }

  function handleScrubKeys():Void
  {
    var delta:Int = 0;
    if (FlxG.keys.justPressed.LEFT) delta = -1;
    if (FlxG.keys.justPressed.RIGHT) delta = 1;
    if (delta != 0 && FlxG.keys.pressed.SHIFT) delta *= 4;
    if (delta == 0) return;

    playheadStep = Math.max(0, playheadStep + delta);
    if (playheadStep > songLengthInSteps) playheadStep = songLengthInSteps;
  }

  function handleHotkeys():Void
  {
    if (FlxG.keys.justPressed.P)
    {
      propMode = (propMode == 'x') ? 'y' : 'x';
      hintText.text = 'DRAG lane: keyframe   A/D: edit   LEFT/RIGHT: scrub   DEL: remove   P: X/Y ('
        + propMode.toUpperCase()
        + ')   SPACE: preview   CTRL+Z: undo   S: save   ESC: back';
    }

    if (FlxG.keys.justPressed.SPACE)
    {
      previewPlaying = !previewPlaying;
    }

    if ((FlxG.keys.justPressed.DELETE || FlxG.keys.justPressed.BACKSPACE) && selectedEvent != null)
    {
      removeEvent(selectedEvent);
      refreshInspector();
    }

    if (FlxG.keys.pressed.CONTROL && FlxG.keys.justPressed.Z)
    {
      undo();
    }

    if ((FlxG.keys.justPressed.S && !FlxG.keys.pressed.CONTROL) || (FlxG.keys.pressed.CONTROL && FlxG.keys.justPressed.S))
    {
      saveChart(null);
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
    dirty = true;
    refreshInspector();
  }

  function adjustField(event:SongEventData, field:Int, dir:Int):Void
  {
    switch (field)
    {
      case 0:
        var side:String = event.getString('side') ?? 'player';
        if (side != 'player') setEventField(event, 'side', 'player');
        else setEventField(event, 'side', 'opponent');
      case 1:
        var lane:String = event.getString('dir') ?? 'all';
        if (lane == 'all') setEventField(event, 'dir', '0');
        else
        {
          var idx:Int = Std.parseInt(lane) ?? 0;
          idx = (idx + dir + 5) % 5;
          setEventField(event, 'dir', idx == 4 ? 'all' : Std.string(idx));
        }
      case 2:
        var prop:String = event.getString('prop') ?? 'x';
        setEventField(event, 'prop', prop == 'x' ? 'y' : 'x');
      case 3:
        final value:Float = (event.getFloat('value') ?? 0) + dir * 5;
        setEventField(event, 'value', value);
      case 4:
        final value:Float = Math.max(0, (event.getFloat('duration') ?? 4) + dir);
        setEventField(event, 'duration', value);
      case 5:
        var ease:String = event.getString('ease') ?? 'linear';
        var idx:Int = EASES.indexOf(ease);
        if (idx < 0) idx = 0;
        idx = (idx + dir + EASES.length) % EASES.length;
        setEventField(event, 'ease', EASES[idx]);
    }
  }

  static function setEventField(event:SongEventData, key:String, val:Dynamic):Void
  {
    if (event.value == null) event.value = {};
    Reflect.setField(event.value, key, val);
  }

  function handleMouse():Void
  {
    if (FlxG.mouse.justPressed)
    {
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
          retimeEvent(selectedEvent, targetMs);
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
        if (propMode == 'x')
        {
          setEventField(selectedEvent, 'value', dragStartValue + (FlxG.mouse.x - dragStartMouseX));
        }
        else
        {
          setEventField(selectedEvent, 'value', dragStartValue + (FlxG.mouse.y - dragStartMouseY));
        }
        dirty = true;
      }
      if (FlxG.mouse.justReleased)
      {
        draggingEvent = false;
      }
    }
  }

  function createEvent(side:String, dir:Int, prop:String):Void
  {
    var chartData = currentChartData();
    if (chartData == null) return;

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

    chartData.events.push(newEvent);
    sortChartEvents();
    undoStack.push(() ->
    {
      chartData.events.remove(newEvent);
      refreshEvents();
    });
    trimUndoStack();
    dirty = true;
    refreshEvents();
    selectEvent(newEvent);
  }

  function removeEvent(event:SongEventData):Void
  {
    var chartData = currentChartData();
    if (chartData == null) return;

    final index:Int = chartData.events.indexOf(event);
    if (index < 0) return;

    chartData.events.splice(index, 1);
    undoStack.push(() ->
    {
      chartData.events.push(event);
      sortChartEvents();
      refreshEvents();
    });
    trimUndoStack();
    dirty = true;
    selectedEvent = null;
    refreshEvents();
  }

  function retimeEvent(event:SongEventData, targetMs:Float):Void
  {
    final oldTime:Float = event.time;
    event.time = targetMs;
    sortChartEvents();
    undoStack.push(() ->
    {
      event.time = oldTime;
      sortChartEvents();
      refreshEvents();
    });
    trimUndoStack();
    dirty = true;
    refreshEvents();
  }

  function undo():Void
  {
    if (undoStack.length == 0) return;

    final undoOp:Void->Void = undoStack.pop();
    undoOp();
    dirty = true;
    refreshEvents();
    refreshInspector();
  }

  function trimUndoStack():Void
  {
    while (undoStack.length > UNDO_STACK_LIMIT)
    {
      undoStack.shift();
    }
  }

  function sortChartEvents():Void
  {
    var chartData = currentChartData();
    if (chartData == null || chartData.events == null) return;
    chartData.events.sort((a, b) -> Std.int(a.time - b.time));
  }

  function saveChart(?onSaved:Void->Void):Void
  {
    var chartData = currentChartData();
    if (chartData == null) return;

    chartData.version = SongRegistry.SONG_CHART_DATA_VERSION;
    chartData.generatedBy = SongRegistry.DEFAULT_GENERATEDBY;
    final json:String = chartData.serialize();

    final suffix:String = (selectedVariation == Constants.DEFAULT_VARIATION) ? '' : '-$selectedVariation';
    final path:String = Paths.json('songs/$songId/$songId-chart$suffix');

    try
    {
      FileUtil.writeStringToPath(path, json, Force);
      dirty = false;
      showStatus('Saved to $path');
      if (onSaved != null) onSaved();
    }
    catch (e)
    {
      FileUtil.saveFile('Save Modchart Chart', Bytes.ofString(json), [FileUtil.FILE_FILTER_JSON], (savePath) ->
      {
        dirty = false;
        showStatus('Saved to $savePath');
        if (onSaved != null) onSaved();
      }, null);
    }
  }

  function selectEvent(event:SongEventData):Void
  {
    selectedEvent = event;
    refreshInspector();
  }

  function showStatus(message:String):Void
  {
    statusText.text = message;
    statusTimer = 4.0;
    trace('[ModchartEditor] $message');
  }

  function refreshEvents():Void
  {
    var chartData = currentChartData();
    if (chartData == null || chartData.events == null)
    {
      currentEvents = [];
      return;
    }

    currentEvents = SongDataUtils.getEventsWithKind(chartData.events, ['NoteTween']);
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
   * and return the pixel offset to preview.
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
    var notes = currentNotes();
    if (notes == null)
    {
      for (marker in noteMarkers)
      {
        if (marker != null) marker.visible = false;
      }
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
        editorGroup.add(marker);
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
      if (tickStep < 0 || tickStep > songLengthInSteps)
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
        editorGroup.add(diamond);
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
        fieldLabels[i].text = '  ' + FIELD_NAMES[i];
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

  override function destroy():Void
  {
    FlxG.mouse.visible = initialMouseVisible;
    super.destroy();
  }
}
#end
