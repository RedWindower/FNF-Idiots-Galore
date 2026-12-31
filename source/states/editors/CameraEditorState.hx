package states.editors;

import flixel.util.FlxSpriteUtil;
import flixel.util.FlxSort;
import flixel.util.FlxStringUtil;
import haxe.Json;
import haxe.ui.components.CheckBox;
import haxe.ui.components.DropDown;
import haxe.ui.components.Label;
import haxe.ui.components.NumberStepper;
import haxe.ui.components.TextField;
import haxe.ui.containers.Absolute;
import haxe.ui.containers.HBox;
import haxe.ui.containers.ScrollView;
import haxe.ui.containers.VBox;
import haxe.ui.containers.dialogs.Dialog;
import haxe.ui.containers.dialogs.Dialog.DialogButton;
import haxe.ui.containers.dialogs.Dialog.DialogEvent;
import haxe.ui.containers.menus.MenuBar;
import haxe.ui.containers.menus.MenuCheckBox;
import haxe.ui.containers.menus.MenuItem;
import openfl.net.FileReference;
import openfl.events.Event;
import openfl.events.IOErrorEvent;

import backend.EditorHistory;
import backend.EditorUI;
import backend.Song;
import backend.Section;
import backend.StageData;
import backend.StagePreviewState;
import objects.Character;

/**
 * Camera Editor: scrub through a song and see exactly where the gameplay camera will be,
 * then fix it. Inspired by the camera editor of the official Funkin' playtest, but working
 * on Psych data:
 *
 *  - per-section camera target   (`mustHitSection` / `gfSection` in the chart)
 *  - `Camera Follow Pos` / `Add Camera Zoom` chart events (placed at section starts)
 *  - per-character camera offsets (`camera_position` in `characters/*.json`)
 *  - stage camera settings        (`defaultZoom`, `camera_speed`, `camera_*` in `stages/*.json`)
 *
 * Left-drag the camera frame to force a position (writes a Camera Follow Pos event), or hold
 * SHIFT while dragging to move the focused character's camera offset instead.
 */
class CameraEditorState extends StagePreviewState
{
	static inline var PANEL_WIDTH:Int = 340;
	static inline var TIMELINE_HEIGHT:Int = 120;
	static inline var EVENT_FOLLOW:String = 'Camera Follow Pos';
	static inline var EVENT_ZOOM:String = 'Add Camera Zoom';
	static final TARGET_NAMES:Array<String> = ['Opponent', 'Boyfriend', 'Girlfriend'];
	static final FOLLOW_MODES:Array<String> = ['No event', 'Force position', 'Release camera'];

	public static var instance:CameraEditorState;

	// song / audio
	var song:SwagSong;
	var chartPath:String;
	var difficultyName:String;
	var vocals:FlxSound;
	var opponentVocals:FlxSound;
	var sectionStarts:Array<Float> = [];
	var songLength:Float = 0;
	var curSec:Int = 0;
	var lastSec:Int = -1;
	var playing:Bool = false;

	// virtual (gameplay) camera
	var vcamPos:FlxPoint = FlxPoint.get();
	var vcamTarget:FlxPoint = FlxPoint.get();
	var vcamZoom:Float = 1;
	var vcamFrame:FlxSprite;
	var vcamCenter:FlxSprite;
	var focusPointers:Array<FlxSprite> = [];
	var previewMode:Bool = false;
	var showFrame:Bool = true;
	var followPlayhead:Bool = true;
	var editorZoom:Float = 0.5;
	var editorScroll:FlxPoint = FlxPoint.get();

	// editing
	var history:EditorHistory = new EditorHistory();
	var unsavedChart:Bool = false;
	var unsavedChars:Bool = false;
	var unsavedStage:Bool = false;
	var selectedChar:Int = 1;
	var updatingUI:Bool = false;
	var dragging:Bool = false;
	var dragShift:Bool = false;
	var dragStart:FlxPoint = FlxPoint.get();
	var dragStartValue:Array<Float> = [0, 0];
	var dragSection:Int = 0;
	var panning:Bool = false;
	var panStart:FlxPoint = FlxPoint.get();

	// timeline
	var tlY:Float;
	var tlPxPerSec:Float = 40;
	var tlScrollX:Float = 0;
	var tlBg:FlxSprite;
	var tlBlocks:Array<FlxSprite> = [];
	var tlBlockSections:Array<Int> = [];
	var tlMarkers:Array<FlxSprite> = [];
	var tlMarkerTimes:Array<Float> = [];
	var tlLabels:Array<FlxText> = [];
	var tlPlayhead:FlxSprite;
	var tlTimeTxt:FlxText;
	var tlScrubbing:Bool = false;

	// ui
	var root:Absolute;
	var menubar:MenuBar;
	var panel:VBox;
	var infoLabel:Label;
	var unsavedLabel:Label;
	var targetDropdown:DropDown;
	var followModeDropdown:DropDown;
	var followX:NumberStepper;
	var followY:NumberStepper;
	var zoomCheck:CheckBox;
	var zoomGame:NumberStepper;
	var zoomHud:NumberStepper;
	var charDropdown:DropDown;
	var charOffX:NumberStepper;
	var charOffY:NumberStepper;
	var stageZoom:NumberStepper;
	var stageSpeed:NumberStepper;
	var stageOffX:NumberStepper;
	var stageOffY:NumberStepper;
	var undoItem:MenuItem;
	var redoItem:MenuItem;
	var previewItem:MenuCheckBox;

	override function get_songName():String return song != null ? Paths.formatToSongPath(song.song) : 'camera-editor';

	override function create()
	{
		instance = this;
		#if DISCORD_ALLOWED
		DiscordClient.changePresence('Camera Editor', null);
		#end
		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		EditorUI.init();

		setupScene();
		persistentUpdate = true;

		if (PlayState.SONG == null)
			try PlayState.SONG = Song.loadFromJson('tutorial', 'tutorial') catch (e:Dynamic) {}
		if (Difficulty.list.length == 0) Difficulty.resetList();
		difficultyName = Difficulty.getString();
		if (difficultyName == null) difficultyName = Difficulty.getDefault();

		buildCameraFrame();
		buildTimeline();
		buildUI();

		loadSong(PlayState.SONG);
		history.onChange = refreshHistoryUI;
		refreshHistoryUI();

		FlxG.mouse.visible = true;
		super.create();
	}

	// ================================================================ loading

	function loadSong(data:SwagSong)
	{
		stopAudio();
		song = data;
		if (song.events == null) song.events = [];
		chartPath = resolveChartPath();

		Conductor.mapBPMChanges(song);
		Conductor.bpm = song.bpm;

		var stageToLoad:String = song.stage != null ? song.stage : StageData.vanillaSongStage(Paths.formatToSongPath(song.song));
		loadStageFile(stageToLoad);
		charNames = [song.player1 != null ? song.player1 : 'bf', song.player2 != null ? song.player2 : 'dad', song.gfVersion != null ? song.gfVersion : 'gf'];
		rebuildScene();
		buildFocusPointers();

		loadAudio();
		computeSectionTimes();
		Conductor.songPosition = 0;
		curSec = 0;
		lastSec = -1;

		history.clear();
		unsavedChart = unsavedChars = unsavedStage = false;
		vcamZoom = defaultCamZoom;
		editorZoom = Math.min(defaultCamZoom * 0.6, 0.6);
		FlxG.camera.zoom = editorZoom;
		simulateCamera(0, true);
		editorScroll.set(vcamPos.x, vcamPos.y);
		camFollow.setPosition(vcamPos.x, vcamPos.y);
		FlxG.camera.snapToTarget();

		refreshTimeline();
		fitTimeline();
		refreshPanel();
		refreshInfo();
	}

	function resolveChartPath():String
	{
		var folder:String = Paths.formatToSongPath(song.song);
		var file:String = folder + (difficultyName != Difficulty.getDefault() ? '-' + Paths.formatToSongPath(difficultyName) : '');
		#if MODS_ALLOWED
		var moddy:String = Paths.modsJson('$folder/$file');
		if (FileSystem.exists(moddy)) return moddy;
		#end
		return Paths.json('$folder/$file');
	}

	function loadAudio()
	{
		var name:String = Paths.formatToSongPath(song.song);
		try FlxG.sound.playMusic(Paths.inst(name), 0.6) catch (e:Dynamic) trace('Camera editor: no inst for $name: $e');
		if (FlxG.sound.music != null)
		{
			FlxG.sound.music.pause();
			FlxG.sound.music.time = 0;
			FlxG.sound.music.onComplete = function() { pausePlayback(); seek(0); };
		}

		vocals = new FlxSound();
		opponentVocals = new FlxSound();
		if (song.needsVoices)
		{
			try
			{
				var p1:String = boyfriend != null && boyfriend.vocalsFile != null && boyfriend.vocalsFile.length > 0 ? boyfriend.vocalsFile : 'Player';
				var playerVocals:Dynamic = Paths.voices(name, p1);
				vocals.loadEmbedded(playerVocals != null ? playerVocals : Paths.voices(name));
			}
			catch (e:Dynamic) {}
			try
			{
				var p2:String = dad != null && dad.vocalsFile != null && dad.vocalsFile.length > 0 ? dad.vocalsFile : 'Opponent';
				var oppVocals:Dynamic = Paths.voices(name, p2);
				if (oppVocals != null) opponentVocals.loadEmbedded(oppVocals);
			}
			catch (e:Dynamic) {}
		}
		vocals.autoDestroy = false;
		opponentVocals.autoDestroy = false;
		FlxG.sound.list.add(vocals);
		FlxG.sound.list.add(opponentVocals);
	}

	function stopAudio()
	{
		playing = false;
		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		if (vocals != null) { vocals.stop(); FlxG.sound.list.remove(vocals, true); vocals.destroy(); vocals = null; }
		if (opponentVocals != null) { opponentVocals.stop(); FlxG.sound.list.remove(opponentVocals, true); opponentVocals.destroy(); opponentVocals = null; }
	}

	function computeSectionTimes()
	{
		sectionStarts = [];
		var bpm:Float = song.bpm;
		var pos:Float = 0;
		for (sec in song.notes)
		{
			sectionStarts.push(pos);
			if (sec.changeBPM && sec.bpm > 0) bpm = sec.bpm;
			var rawBeats:Null<Float> = sec.sectionBeats;
			var beats:Float = rawBeats != null && rawBeats > 0 ? rawBeats : 4;
			pos += beats * (60000 / bpm);
		}
		songLength = pos;
		if (FlxG.sound.music != null && FlxG.sound.music.length > songLength) songLength = FlxG.sound.music.length;
		if (songLength <= 0) songLength = 1000;
	}

	function sectionEnd(sec:Int):Float
	{
		return sec + 1 < sectionStarts.length ? sectionStarts[sec + 1] : songLength;
	}

	function sectionAt(time:Float):Int
	{
		var sec:Int = 0;
		for (i in 0...sectionStarts.length) if (sectionStarts[i] <= time + 0.5) sec = i;
		return sec;
	}

	// ================================================================ camera simulation

	/** Latest Camera Follow Pos state at `time`: null = characters, otherwise forced point. */
	function forcedPositionAt(time:Float):FlxPoint
	{
		var forced:FlxPoint = null;
		for (entry in sortedEvents())
		{
			if (entry[0] > time + 0.5) break;
			var subs:Array<Dynamic> = entry[1];
			for (sub in subs)
			{
				if (sub[0] != EVENT_FOLLOW) continue;
				var v1:Null<Float> = parseValue(sub[1]);
				var v2:Null<Float> = parseValue(sub[2]);
				if (forced != null) forced.put();
				forced = (v1 == null && v2 == null) ? null : FlxPoint.get(v1 == null ? 0 : v1, v2 == null ? 0 : v2);
			}
		}
		return forced;
	}

	function sectionTarget(sec:Int):Int
	{
		var s:SwagSection = song.notes[sec];
		if (s == null) return 1;
		if (s.gfSection && gf != null) return 2;
		return s.mustHitSection ? 0 : 1;
	}

	/** Where PlayState would point the camera at `time`. */
	function cameraTargetAt(time:Float):FlxPoint
	{
		var forced:FlxPoint = forcedPositionAt(time);
		if (forced != null) return forced;
		return cameraFocus(sectionTarget(sectionAt(time)));
	}

	function simulateCamera(elapsed:Float, snap:Bool = false)
	{
		var target:FlxPoint = cameraTargetAt(Conductor.songPosition);
		vcamTarget.copyFrom(target);
		target.put();

		if (snap)
		{
			vcamPos.copyFrom(vcamTarget);
			vcamZoom = defaultCamZoom;
		}
		else
		{
			// PlayState: FlxG.camera.followLerp = 2.4 * cameraSpeed
			var lerp:Float = FlxMath.bound(elapsed * 2.4 * cameraSpeed, 0, 1);
			vcamPos.x += (vcamTarget.x - vcamPos.x) * lerp;
			vcamPos.y += (vcamTarget.y - vcamPos.y) * lerp;
			vcamZoom = FlxMath.lerp(defaultCamZoom, vcamZoom, Math.exp(-elapsed * 3.125));
		}
	}

	/** Zoom bumps that happen while the song plays (section bops + Add Camera Zoom events). */
	function applyZoomBumps(prevTime:Float, time:Float)
	{
		if (!playing) return;
		if (curSec != lastSec && lastSec >= 0 && vcamZoom < 1.35) vcamZoom += 0.015;
		for (entry in sortedEvents())
		{
			var t:Float = entry[0];
			if (t <= prevTime || t > time) continue;
			var subs:Array<Dynamic> = entry[1];
			for (sub in subs)
			{
				if (sub[0] != EVENT_ZOOM || vcamZoom >= 1.35) continue;
				var v1:Null<Float> = parseValue(sub[1]);
				vcamZoom += v1 == null ? 0.015 : v1;
			}
		}
	}

	// ================================================================ events (data)

	static function parseValue(v:Dynamic):Null<Float>
	{
		if (v == null) return null;
		var str:String = Std.string(v).trim();
		if (str.length == 0) return null;
		var f:Float = Std.parseFloat(str);
		return Math.isNaN(f) ? null : f;
	}

	function sortedEvents():Array<Dynamic>
	{
		song.events.sort(function(a, b) return FlxSort.byValues(FlxSort.ASCENDING, a[0], b[0]));
		return song.events;
	}

	/** Event entry whose time is (almost) exactly the start of `sec`. */
	function entryAtSection(sec:Int, create:Bool = false):Array<Dynamic>
	{
		var t:Float = sectionStarts[sec];
		for (entry in song.events) if (Math.abs(entry[0] - t) < 1) return entry;
		if (!create) return null;
		var entry:Array<Dynamic> = [t, []];
		song.events.push(entry);
		return entry;
	}

	function subEventAt(sec:Int, name:String):Array<Dynamic>
	{
		var entry:Array<Dynamic> = entryAtSection(sec);
		if (entry == null) return null;
		var subs:Array<Dynamic> = entry[1];
		for (sub in subs) if (sub[0] == name) return sub;
		return null;
	}

	/** Returns a copy of the event sub-array or null (for undo snapshots). */
	function snapshotEvent(sec:Int, name:String):Array<Dynamic>
	{
		var sub:Array<Dynamic> = subEventAt(sec, name);
		return sub == null ? null : [sub[0], sub[1], sub[2]];
	}

	/** Writes (or removes when `values` is null) the event `name` at the start of `sec`. */
	function writeEvent(sec:Int, name:String, values:Array<Dynamic>)
	{
		var entry:Array<Dynamic> = entryAtSection(sec, values != null);
		if (entry == null) return;
		var subs:Array<Dynamic> = entry[1];
		var existing:Array<Dynamic> = null;
		for (sub in subs) if (sub[0] == name) existing = sub;

		if (values == null)
		{
			if (existing != null) subs.remove(existing);
			if (subs.length == 0) song.events.remove(entry);
		}
		else if (existing != null)
		{
			existing[1] = values[1];
			existing[2] = values[2];
		}
		else subs.push([name, values[1], values[2]]);

		unsavedChart = true;
		refreshTimeline();
		refreshPanel();
	}

	function setEvent(sec:Int, name:String, values:Array<Dynamic>, label:String, ?mergeKey:String)
	{
		var before:Array<Dynamic> = snapshotEvent(sec, name);
		history.setValue(label, before, values, function(v:Array<Dynamic>) writeEvent(sec, name, v), mergeKey);
	}

	function setSectionTarget(sec:Int, target:Int)
	{
		var s:SwagSection = song.notes[sec];
		if (s == null) return;
		var before:Array<Bool> = [s.mustHitSection, s.gfSection];
		var after:Array<Bool> = [target == 0, target == 2];
		history.setValue('Camera target (section $sec)', before, after, function(v:Array<Bool>)
		{
			s.mustHitSection = v[0];
			s.gfSection = v[1];
			unsavedChart = true;
			refreshTimeline();
			refreshPanel();
		});
	}

	function setCharOffset(i:Int, x:Float, y:Float, ?mergeKey:String)
	{
		var char:Character = charAt(i);
		if (char == null) return;
		var before:Array<Float> = [char.cameraPosition[0], char.cameraPosition[1]];
		history.setValue('${StagePreviewState.CHAR_LABELS[i]} camera offset', before, [x, y], function(v:Array<Float>)
		{
			char.cameraPosition[0] = v[0];
			char.cameraPosition[1] = v[1];
			unsavedChars = true;
			refreshPanel();
		}, mergeKey);
	}

	function setStageOffset(i:Int, x:Float, y:Float, ?mergeKey:String)
	{
		var arr:Array<Float> = camOffsetAt(i);
		var before:Array<Float> = [arr[0], arr[1]];
		history.setValue('${StagePreviewState.CHAR_LABELS[i]} stage camera offset', before, [x, y], function(v:Array<Float>)
		{
			arr[0] = v[0];
			arr[1] = v[1];
			unsavedStage = true;
			refreshPanel();
		}, mergeKey);
	}

	// ================================================================ playback

	function seek(time:Float, snapCamera:Bool = true)
	{
		time = FlxMath.bound(time, 0, songLength - 1);
		Conductor.songPosition = time;
		if (FlxG.sound.music != null)
		{
			FlxG.sound.music.time = time;
			if (vocals != null) vocals.time = time;
			if (opponentVocals != null) opponentVocals.time = time;
		}
		curSec = sectionAt(time);
		lastSec = curSec;
		if (snapCamera) simulateCamera(0, true);
		refreshPanel();
	}

	function togglePlayback()
	{
		if (playing) pausePlayback() else resumePlayback();
	}

	function resumePlayback()
	{
		if (FlxG.sound.music == null) return;
		playing = true;
		FlxG.sound.music.time = Conductor.songPosition;
		FlxG.sound.music.play();
		if (vocals != null && vocals.length > 0) { vocals.time = Conductor.songPosition; vocals.play(); }
		if (opponentVocals != null && opponentVocals.length > 0) { opponentVocals.time = Conductor.songPosition; opponentVocals.play(); }
	}

	function pausePlayback()
	{
		playing = false;
		if (FlxG.sound.music != null) FlxG.sound.music.pause();
		if (vocals != null) vocals.pause();
		if (opponentVocals != null) opponentVocals.pause();
	}

	// ================================================================ scene bits

	function buildCameraFrame()
	{
		vcamFrame = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.TRANSPARENT, true);
		FlxSpriteUtil.drawRect(vcamFrame, 0, 0, FlxG.width, FlxG.height, FlxColor.TRANSPARENT, {thickness: 6, color: 0xFFFFD866});
		vcamFrame.cameras = [camGame];
		vcamFrame.antialiasing = true;
		add(vcamFrame);

		vcamCenter = new FlxSprite().makeGraphic(18, 18, FlxColor.TRANSPARENT, true);
		FlxSpriteUtil.drawLine(vcamCenter, 0, 9, 18, 9, {thickness: 2, color: 0xFFFFD866});
		FlxSpriteUtil.drawLine(vcamCenter, 9, 0, 9, 18, {thickness: 2, color: 0xFFFFD866});
		vcamCenter.cameras = [camGame];
		add(vcamCenter);
	}

	function buildFocusPointers()
	{
		for (p in focusPointers) { remove(p, true); p.destroy(); }
		focusPointers = [];
		for (i in 0...3)
		{
			var pointer:FlxSprite = new FlxSprite().makeGraphic(14, 14, FlxColor.TRANSPARENT, true);
			FlxSpriteUtil.drawCircle(pointer, 7, 7, 6, FlxColor.TRANSPARENT, {thickness: 2, color: StagePreviewState.CHAR_COLORS[i]});
			pointer.cameras = [camGame];
			add(pointer);
			focusPointers.push(pointer);
		}
	}

	function updateCameraFrame()
	{
		vcamFrame.visible = showFrame && !previewMode;
		vcamCenter.visible = showFrame && !previewMode;
		var scale:Float = 1 / vcamZoom;
		vcamFrame.scale.set(scale, scale);
		vcamFrame.updateHitbox();
		vcamFrame.setPosition(vcamPos.x - vcamFrame.width / 2, vcamPos.y - vcamFrame.height / 2);
		vcamCenter.setPosition(vcamPos.x - 9, vcamPos.y - 9);

		for (i in 0...3)
		{
			var p:FlxSprite = focusPointers[i];
			p.visible = showFrame && !previewMode && charVisible(i);
			if (!p.visible) continue;
			var f:FlxPoint = cameraFocus(i);
			p.setPosition(f.x - 7, f.y - 7);
			p.alpha = (sectionTarget(curSec) == i) ? 1 : 0.4;
			f.put();
		}
	}

	// ================================================================ timeline (flixel, camHUD)

	function buildTimeline()
	{
		tlY = FlxG.height - TIMELINE_HEIGHT;
		tlBg = new FlxSprite(0, tlY).makeGraphic(FlxG.width, TIMELINE_HEIGHT, 0xEE16161A);
		tlBg.scrollFactor.set();
		tlBg.cameras = [camHUD];
		add(tlBg);

		tlPlayhead = new FlxSprite(0, tlY).makeGraphic(2, TIMELINE_HEIGHT, 0xFFFFD866);
		tlPlayhead.scrollFactor.set();
		tlPlayhead.cameras = [camHUD];

		tlTimeTxt = new FlxText(8, tlY + 4, 400, '', 12);
		tlTimeTxt.setFormat(Paths.font('vcr.ttf'), 12, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		tlTimeTxt.scrollFactor.set();
		tlTimeTxt.cameras = [camHUD];
	}

	function timeToX(time:Float):Float return tlScrollX + (time / 1000) * tlPxPerSec;
	function xToTime(x:Float):Float return ((x - tlScrollX) / tlPxPerSec) * 1000;

	function fitTimeline()
	{
		tlPxPerSec = Math.max(4, (FlxG.width - 16) / (songLength / 1000));
		tlScrollX = 8;
	}

	/** Recreates the section blocks / markers (call when the chart data changes). */
	function refreshTimeline()
	{
		for (b in tlBlocks) { remove(b, true); b.destroy(); }
		for (m in tlMarkers) { remove(m, true); m.destroy(); }
		for (l in tlLabels) { remove(l, true); l.destroy(); }
		remove(tlPlayhead, true);
		remove(tlTimeTxt, true);
		tlBlocks = []; tlBlockSections = []; tlMarkers = []; tlMarkerTimes = []; tlLabels = [];

		var blockY:Float = tlY + 26;
		for (i in 0...song.notes.length)
		{
			var block:FlxSprite = new FlxSprite(0, blockY).makeGraphic(1, 56, FlxColor.WHITE);
			block.color = StagePreviewState.CHAR_COLORS[sectionTarget(i)];
			block.alpha = 0.8;
			block.scrollFactor.set();
			block.cameras = [camHUD];
			add(block);
			tlBlocks.push(block);
			tlBlockSections.push(i);

			var label:FlxText = new FlxText(0, blockY + 2, 60, Std.string(i), 10);
			label.setFormat(Paths.font('vcr.ttf'), 10, FlxColor.BLACK, LEFT);
			label.scrollFactor.set();
			label.cameras = [camHUD];
			add(label);
			tlLabels.push(label);
		}

		for (entry in sortedEvents())
		{
			var subs:Array<Dynamic> = entry[1];
			for (sub in subs)
			{
				if (sub[0] != EVENT_FOLLOW && sub[0] != EVENT_ZOOM) continue;
				var marker:FlxSprite = new FlxSprite(0, tlY + 88).makeGraphic(10, 10, sub[0] == EVENT_FOLLOW ? 0xFFFFD866 : 0xFF66FFAA);
				marker.angle = 45;
				marker.scrollFactor.set();
				marker.cameras = [camHUD];
				add(marker);
				tlMarkers.push(marker);
				tlMarkerTimes.push(entry[0]);
			}
		}

		add(tlPlayhead);
		add(tlTimeTxt);
		layoutTimeline();
	}

	function layoutTimeline()
	{
		for (k in 0...tlBlocks.length)
		{
			var i:Int = tlBlockSections[k];
			var x0:Float = timeToX(sectionStarts[i]);
			var x1:Float = timeToX(sectionEnd(i));
			var block:FlxSprite = tlBlocks[k];
			block.x = x0 + 1;
			block.scale.x = Math.max(1, x1 - x0 - 2);
			block.updateHitbox();
			block.x = x0 + 1;
			block.alpha = i == curSec ? 1 : 0.65;
			var label:FlxText = tlLabels[k];
			label.x = x0 + 3;
			label.visible = (x1 - x0) > 22 && x1 > 0 && x0 < FlxG.width;
			block.visible = x1 > 0 && x0 < FlxG.width;
		}
		for (k in 0...tlMarkers.length)
		{
			tlMarkers[k].x = timeToX(tlMarkerTimes[k]) - 5;
			tlMarkers[k].visible = tlMarkers[k].x > -10 && tlMarkers[k].x < FlxG.width;
		}
		tlPlayhead.x = timeToX(Conductor.songPosition);

		var secs:Float = Conductor.songPosition / 1000;
		tlTimeTxt.text = '${FlxStringUtil.formatTime(secs, true)} / ${FlxStringUtil.formatTime(songLength / 1000, true)}'
			+ '   Section $curSec / ${song.notes.length - 1}   BPM ${Conductor.bpm}'
			+ (playing ? '   [PLAYING]' : '   [PAUSED]');
	}

	function keepPlayheadVisible()
	{
		var x:Float = timeToX(Conductor.songPosition);
		if (x > FlxG.width - 60) tlScrollX -= x - (FlxG.width - 60);
		else if (x < 60) tlScrollX += 60 - x;
	}

	function mouseOverTimeline():Bool
	{
		var p:FlxPoint = FlxG.mouse.getScreenPosition(camHUD);
		var over:Bool = p.y >= tlY;
		p.put();
		return over;
	}

	// ================================================================ ui

	function buildUI()
	{
		updatingUI = true;
		root = new Absolute();
		root.styleNames = 'editor-root';
		root.width = FlxG.width;
		root.height = FlxG.height;
		root.scrollFactor.set();
		root.cameras = [camHUD];

		menubar = EditorUI.menuBar(FlxG.width);
		buildMenus();
		root.addComponent(menubar);

		var scroll:ScrollView = new ScrollView();
		scroll.left = FlxG.width - PANEL_WIDTH - 8;
		scroll.top = EditorUI.MENUBAR_HEIGHT + 8;
		scroll.width = PANEL_WIDTH + 8;
		scroll.height = FlxG.height - EditorUI.MENUBAR_HEIGHT - TIMELINE_HEIGHT - 16;
		scroll.styleString = 'background-color: #00000000; border-size: 0;';
		panel = EditorUI.panel('CAMERA EDITOR', PANEL_WIDTH - 12);
		scroll.addComponent(panel);
		root.addComponent(scroll);

		infoLabel = EditorUI.label('', 'editor-hint');
		infoLabel.percentWidth = 100;
		panel.addComponent(infoLabel);
		unsavedLabel = EditorUI.label('', 'editor-unsaved');
		panel.addComponent(unsavedLabel);

		// --- section target
		EditorUI.sectionTitle(panel, 'SECTION');
		targetDropdown = EditorUI.dropdown(TARGET_NAMES, 0, function(i:Int) if (!updatingUI) setSectionTarget(curSec, i), 180);
		EditorUI.row(panel, 'Camera on:', targetDropdown);
		EditorUI.hint(panel, 'Writes mustHitSection / gfSection. Click a block in the timeline to pick a section.');

		// --- follow pos event
		EditorUI.sectionTitle(panel, 'CAMERA FOLLOW POS  (event at section start)');
		followModeDropdown = EditorUI.dropdown(FOLLOW_MODES, 0, function(i:Int)
		{
			if (updatingUI) return;
			switch (i)
			{
				case 0: setEvent(curSec, EVENT_FOLLOW, null, 'Remove Camera Follow Pos');
				case 1: setEvent(curSec, EVENT_FOLLOW, [EVENT_FOLLOW, Std.string(Math.round(vcamPos.x)), Std.string(Math.round(vcamPos.y))], 'Force camera position');
				case 2: setEvent(curSec, EVENT_FOLLOW, [EVENT_FOLLOW, '', ''], 'Release camera');
			}
		}, 180);
		EditorUI.row(panel, 'Mode:', followModeDropdown);
		var posRow:HBox = EditorUI.hbox(panel);
		posRow.addComponent(EditorUI.label('X / Y:'));
		followX = EditorUI.stepper(0, 10, -99999, 99999, 0, function(v:Float) if (!updatingUI) setEvent(curSec, EVENT_FOLLOW, [EVENT_FOLLOW, Std.string(v), Std.string(followY.pos)], 'Camera Follow Pos', 'followpos-$curSec'));
		followY = EditorUI.stepper(0, 10, -99999, 99999, 0, function(v:Float) if (!updatingUI) setEvent(curSec, EVENT_FOLLOW, [EVENT_FOLLOW, Std.string(followX.pos), Std.string(v)], 'Camera Follow Pos', 'followpos-$curSec'));
		posRow.addComponent(followX);
		posRow.addComponent(followY);
		var followBtns:HBox = EditorUI.hbox(panel);
		followBtns.addComponent(EditorUI.button('Use editor view center', function()
		{
			var c:FlxPoint = FlxPoint.get(FlxG.camera.scroll.x + FlxG.camera.width / 2, FlxG.camera.scroll.y + FlxG.camera.height / 2);
			setEvent(curSec, EVENT_FOLLOW, [EVENT_FOLLOW, Std.string(Math.round(c.x)), Std.string(Math.round(c.y))], 'Force camera position');
			c.put();
		}));
		EditorUI.hint(panel, 'Drag the yellow camera frame in the scene to force a position for this section.');

		// --- zoom event
		EditorUI.sectionTitle(panel, 'ADD CAMERA ZOOM  (event at section start)');
		zoomCheck = EditorUI.checkbox('Zoom bump on this section', false, function(on:Bool)
		{
			if (updatingUI) return;
			if (on) setEvent(curSec, EVENT_ZOOM, [EVENT_ZOOM, '0.015', '0.03'], 'Add Camera Zoom')
			else setEvent(curSec, EVENT_ZOOM, null, 'Remove Camera Zoom');
		});
		panel.addComponent(zoomCheck);
		var zoomRow:HBox = EditorUI.hbox(panel);
		zoomRow.addComponent(EditorUI.label('Game / HUD:'));
		zoomGame = EditorUI.stepper(0.015, 0.005, -2, 2, 3, function(v:Float) if (!updatingUI && zoomCheck.selected) setEvent(curSec, EVENT_ZOOM, [EVENT_ZOOM, Std.string(v), Std.string(zoomHud.pos)], 'Add Camera Zoom', 'zoom-$curSec'));
		zoomHud = EditorUI.stepper(0.03, 0.005, -2, 2, 3, function(v:Float) if (!updatingUI && zoomCheck.selected) setEvent(curSec, EVENT_ZOOM, [EVENT_ZOOM, Std.string(zoomGame.pos), Std.string(v)], 'Add Camera Zoom', 'zoom-$curSec'));
		zoomRow.addComponent(zoomGame);
		zoomRow.addComponent(zoomHud);

		// --- character offsets
		EditorUI.sectionTitle(panel, 'CHARACTER CAMERA OFFSET  (characters/*.json)');
		charDropdown = EditorUI.dropdown(StagePreviewState.CHAR_LABELS, selectedChar, function(i:Int) { if (!updatingUI) { selectedChar = i; refreshPanel(); } }, 180);
		EditorUI.row(panel, 'Character:', charDropdown);
		var charRow:HBox = EditorUI.hbox(panel);
		charRow.addComponent(EditorUI.label('X / Y:'));
		charOffX = EditorUI.stepper(0, 5, -9999, 9999, 0, function(v:Float) if (!updatingUI) setCharOffset(selectedChar, v, charOffY.pos, 'charoff-$selectedChar'));
		charOffY = EditorUI.stepper(0, 5, -9999, 9999, 0, function(v:Float) if (!updatingUI) setCharOffset(selectedChar, charOffX.pos, v, 'charoff-$selectedChar'));
		charRow.addComponent(charOffX);
		charRow.addComponent(charOffY);
		var charBtns:HBox = EditorUI.hbox(panel);
		charBtns.addComponent(EditorUI.button('Save character JSONs', saveCharacters, 'editor-accent-button'));
		EditorUI.hint(panel, 'SHIFT + drag the camera frame to move the focused character\'s offset.');

		// --- stage
		EditorUI.sectionTitle(panel, 'STAGE CAMERA  (stages/*.json)');
		var stageRow:HBox = EditorUI.hbox(panel);
		stageRow.addComponent(EditorUI.label('Zoom / Speed:'));
		stageZoom = EditorUI.stepper(0.9, 0.05, 0.1, 5, 2, function(v:Float)
		{
			if (updatingUI) return;
			history.setValue('Stage default zoom', stage.defaultZoom, v, function(z:Float)
			{
				stage.defaultZoom = z;
				defaultCamZoom = z;
				vcamZoom = z;
				unsavedStage = true;
				refreshPanel();
			}, 'stagezoom');
		});
		stageSpeed = EditorUI.stepper(1, 0.1, 0.1, 20, 2, function(v:Float)
		{
			if (updatingUI) return;
			history.setValue('Stage camera speed', stage.camera_speed, v, function(s:Float)
			{
				stage.camera_speed = s;
				cameraSpeed = s;
				unsavedStage = true;
				refreshPanel();
			}, 'stagespeed');
		});
		stageRow.addComponent(stageZoom);
		stageRow.addComponent(stageSpeed);
		var stageOffRow:HBox = EditorUI.hbox(panel);
		stageOffRow.addComponent(EditorUI.label('Offset X / Y:'));
		stageOffX = EditorUI.stepper(0, 5, -9999, 9999, 0, function(v:Float) if (!updatingUI) setStageOffset(selectedChar, v, stageOffY.pos, 'stageoff-$selectedChar'));
		stageOffY = EditorUI.stepper(0, 5, -9999, 9999, 0, function(v:Float) if (!updatingUI) setStageOffset(selectedChar, stageOffX.pos, v, 'stageoff-$selectedChar'));
		stageOffRow.addComponent(stageOffX);
		stageOffRow.addComponent(stageOffY);
		var stageBtns:HBox = EditorUI.hbox(panel);
		stageBtns.addComponent(EditorUI.button('Save stage JSON', saveStage, 'editor-accent-button'));
		EditorUI.hint(panel, 'Stage offset applies to the character selected above.');

		EditorUI.sectionTitle(panel, 'CONTROLS');
		EditorUI.hint(panel, 'SPACE play/pause   LEFT/RIGHT section   HOME start   1/2/3 camera on Opp/BF/GF\nMiddle/right drag pan   wheel zoom   WASD pan   R reset view   P preview mode\nCTRL+Z / CTRL+Y undo/redo   CTRL+S save chart   ESC exit');

		add(root);
		EditorUI.notificationHost = root;
		updatingUI = false;
	}

	function buildMenus()
	{
		var file = EditorUI.menu(menubar, 'File');
		EditorUI.menuItem(file, 'load', 'Load song...', 'Ctrl+O', openLoadDialog);
		EditorUI.menuItem(file, 'reload', 'Reload from disk', null, function() loadSong(Song.loadFromJson(chartFileName(), Paths.formatToSongPath(song.song))));
		EditorUI.menuSeparator(file);
		EditorUI.menuItem(file, 'save', 'Save chart', 'Ctrl+S', saveChart);
		EditorUI.menuItem(file, 'saveas', 'Save chart as...', null, saveChartAs);
		EditorUI.menuItem(file, 'exportevents', 'Export events.json...', null, exportEvents);
		EditorUI.menuItem(file, 'importevents', 'Import events.json into chart', null, importEvents);
		EditorUI.menuSeparator(file);
		EditorUI.menuItem(file, 'savechars', 'Save character camera offsets', null, saveCharacters);
		EditorUI.menuItem(file, 'savestage', 'Save stage JSON', null, saveStage);
		EditorUI.menuSeparator(file);
		EditorUI.menuItem(file, 'exit', 'Exit to editors menu', 'Esc', requestExit);

		var edit = EditorUI.menu(menubar, 'Edit');
		undoItem = EditorUI.menuItem(edit, 'undo', 'Undo', 'Ctrl+Z', function() history.undo());
		redoItem = EditorUI.menuItem(edit, 'redo', 'Redo', 'Ctrl+Y', function() history.redo());
		EditorUI.menuSeparator(edit);
		EditorUI.menuItem(edit, 'clearcam', 'Remove all camera events', null, function()
		{
			EditorUI.confirm('Remove every Camera Follow Pos / Add Camera Zoom event from this chart?', 'Remove camera events', function()
			{
				var before:String = Json.stringify(song.events);
				var after:Array<Dynamic> = [];
				for (entry in song.events)
				{
					var subs:Array<Dynamic> = entry[1];
					var kept:Array<Dynamic> = [for (sub in subs) if (sub[0] != EVENT_FOLLOW && sub[0] != EVENT_ZOOM) sub];
					if (kept.length > 0) after.push([entry[0], kept]);
				}
				history.setValue('Remove camera events', before, Json.stringify(after), function(json:String)
				{
					song.events = Json.parse(json);
					unsavedChart = true;
					refreshTimeline();
					refreshPanel();
				});
			});
		});

		var view = EditorUI.menu(menubar, 'View');
		previewItem = EditorUI.menuCheck(view, 'preview', 'Preview mode (what the player sees)', false, setPreviewMode);
		EditorUI.menuCheck(view, 'frame', 'Show camera frame', true, function(v:Bool) showFrame = v);
		EditorUI.menuCheck(view, 'follow', 'Timeline follows playhead', true, function(v:Bool) followPlayhead = v);
		EditorUI.menuSeparator(view);
		EditorUI.menuItem(view, 'resetview', 'Reset editor view', 'R', resetEditorView);
		EditorUI.menuItem(view, 'fittimeline', 'Fit timeline to song', null, fitTimeline);

		var play = EditorUI.menu(menubar, 'Playback');
		EditorUI.menuItem(play, 'play', 'Play / Pause', 'Space', togglePlayback);
		EditorUI.menuItem(play, 'prev', 'Previous section', 'Left', function() gotoSection(curSec - 1));
		EditorUI.menuItem(play, 'next', 'Next section', 'Right', function() gotoSection(curSec + 1));
		EditorUI.menuItem(play, 'start', 'Go to start', 'Home', function() seek(0));
	}

	function chartFileName():String
	{
		var folder:String = Paths.formatToSongPath(song.song);
		return folder + (difficultyName != Difficulty.getDefault() ? '-' + Paths.formatToSongPath(difficultyName) : '');
	}

	function refreshHistoryUI()
	{
		undoItem.text = history.canUndo ? 'Undo ${history.undoName}' : 'Undo';
		redoItem.text = history.canRedo ? 'Redo ${history.redoName}' : 'Redo';
		undoItem.disabled = !history.canUndo;
		redoItem.disabled = !history.canRedo;
	}

	/** Pushes the current data into the side panel without triggering edits. */
	function refreshPanel()
	{
		if (panel == null || song == null) return;
		updatingUI = true;

		targetDropdown.selectedIndex = sectionTarget(curSec);

		var follow:Array<Dynamic> = subEventAt(curSec, EVENT_FOLLOW);
		if (follow == null) followModeDropdown.selectedIndex = 0;
		else
		{
			var v1:Null<Float> = parseValue(follow[1]);
			var v2:Null<Float> = parseValue(follow[2]);
			followModeDropdown.selectedIndex = (v1 == null && v2 == null) ? 2 : 1;
			followX.pos = v1 == null ? 0 : v1;
			followY.pos = v2 == null ? 0 : v2;
		}
		followX.disabled = followY.disabled = followModeDropdown.selectedIndex != 1;

		var zoom:Array<Dynamic> = subEventAt(curSec, EVENT_ZOOM);
		zoomCheck.selected = zoom != null;
		if (zoom != null)
		{
			var z1:Null<Float> = parseValue(zoom[1]);
			var z2:Null<Float> = parseValue(zoom[2]);
			zoomGame.pos = z1 == null ? 0.015 : z1;
			zoomHud.pos = z2 == null ? 0.03 : z2;
		}
		zoomGame.disabled = zoomHud.disabled = zoom == null;

		charDropdown.selectedIndex = selectedChar;
		var char:Character = charAt(selectedChar);
		charOffX.disabled = charOffY.disabled = char == null;
		if (char != null)
		{
			charOffX.pos = char.cameraPosition[0];
			charOffY.pos = char.cameraPosition[1];
		}

		stageZoom.pos = stage.defaultZoom;
		stageSpeed.pos = stage.camera_speed;
		var off:Array<Float> = camOffsetAt(selectedChar);
		stageOffX.pos = off[0];
		stageOffY.pos = off[1];

		updatingUI = false;
		refreshInfo();
	}

	function refreshInfo()
	{
		if (infoLabel == null || song == null) return;
		infoLabel.text = '${song.song} [$difficultyName]  -  stage: $stageName\n'
			+ 'BF ${charNames[0]}  -  Opp ${charNames[1]}  -  GF ${charNames[2]}\n'
			+ 'camera target -> ${TARGET_NAMES[sectionTarget(curSec)]}  @ ${Math.round(vcamTarget.x)}, ${Math.round(vcamTarget.y)}';
		var parts:Array<String> = [];
		if (unsavedChart) parts.push('chart');
		if (unsavedChars) parts.push('characters');
		if (unsavedStage) parts.push('stage');
		unsavedLabel.text = parts.length > 0 ? 'UNSAVED: ' + parts.join(', ') : '';
	}

	function setPreviewMode(on:Bool)
	{
		previewMode = on;
		if (previewItem != null && previewItem.selected != on) previewItem.selected = on;
		if (!on)
		{
			FlxG.camera.zoom = editorZoom;
			camFollow.setPosition(editorScroll.x, editorScroll.y);
			FlxG.camera.snapToTarget();
		}
	}

	function resetEditorView()
	{
		editorZoom = Math.min(defaultCamZoom * 0.6, 0.6);
		editorScroll.set(vcamPos.x, vcamPos.y);
		if (!previewMode)
		{
			FlxG.camera.zoom = editorZoom;
			camFollow.setPosition(editorScroll.x, editorScroll.y);
			FlxG.camera.snapToTarget();
		}
	}

	function gotoSection(sec:Int)
	{
		sec = FlxMath.maxInt(0, FlxMath.minInt(sec, song.notes.length - 1));
		seek(sectionStarts[sec]);
		keepPlayheadVisible();
	}

	// ================================================================ update

	override function update(elapsed:Float)
	{
		var prevTime:Float = Conductor.songPosition;
		if (playing && FlxG.sound.music != null)
		{
			Conductor.songPosition = FlxG.sound.music.time;
			if (vocals != null && Math.abs(vocals.time - Conductor.songPosition) > 25 && vocals.length > 0) vocals.time = Conductor.songPosition;
		}
		curSec = sectionAt(Conductor.songPosition);
		if (curSec != lastSec)
		{
			applyZoomBumps(prevTime, Conductor.songPosition);
			lastSec = curSec;
			refreshPanel();
			if (playing && followPlayhead) keepPlayheadVisible();
		}
		else applyZoomBumps(prevTime, Conductor.songPosition);

		super.update(elapsed);

		simulateCamera(elapsed);
		updateCameraFrame();

		if (previewMode)
		{
			camFollow.setPosition(vcamPos.x, vcamPos.y);
			FlxG.camera.zoom = vcamZoom;
		}
		else
		{
			camFollow.setPosition(editorScroll.x, editorScroll.y);
			FlxG.camera.zoom = editorZoom;
		}

		var typing:Bool = EditorUI.isTyping();
		ClientPrefs.toggleVolumeKeys(!typing);
		if (!typing) handleKeys();
		handleMouse();
		layoutTimeline();
	}

	function handleKeys()
	{
		var ctrl:Bool = FlxG.keys.pressed.CONTROL;
		if (FlxG.keys.justPressed.ESCAPE) { requestExit(); return; }
		if (ctrl && FlxG.keys.justPressed.S) saveChart();
		if (ctrl && FlxG.keys.justPressed.O) openLoadDialog();
		if (ctrl && FlxG.keys.justPressed.Z) history.undo();
		if (ctrl && (FlxG.keys.justPressed.Y || (FlxG.keys.pressed.SHIFT && FlxG.keys.justPressed.Z))) history.redo();
		if (FlxG.keys.justPressed.SPACE) togglePlayback();
		if (FlxG.keys.justPressed.LEFT) gotoSection(curSec - 1);
		if (FlxG.keys.justPressed.RIGHT) gotoSection(curSec + 1);
		if (FlxG.keys.justPressed.HOME) seek(0);
		if (FlxG.keys.justPressed.END) seek(songLength - 1);
		if (FlxG.keys.justPressed.P) setPreviewMode(!previewMode);
		if (FlxG.keys.justPressed.R) resetEditorView();
		if (FlxG.keys.justPressed.ONE) setSectionTarget(curSec, 1);
		if (FlxG.keys.justPressed.TWO) setSectionTarget(curSec, 0);
		if (FlxG.keys.justPressed.THREE) setSectionTarget(curSec, 2);

		if (!previewMode)
		{
			var speed:Float = elapsedPan(FlxG.keys.pressed.SHIFT ? 4 : 1);
			if (FlxG.keys.pressed.A) editorScroll.x -= speed;
			if (FlxG.keys.pressed.D) editorScroll.x += speed;
			if (FlxG.keys.pressed.W) editorScroll.y -= speed;
			if (FlxG.keys.pressed.S && !ctrl) editorScroll.y += speed;
		}
	}

	inline function elapsedPan(mult:Float):Float return FlxG.elapsed * 600 * mult / FlxG.camera.zoom;

	function handleMouse()
	{
		var overUI:Bool = EditorUI.isMouseOverUI(camHUD);
		var overTimeline:Bool = mouseOverTimeline();

		// --- timeline scrubbing / zoom
		if (overTimeline && !overUI)
		{
			if (FlxG.mouse.wheel != 0)
			{
				var p:FlxPoint = FlxG.mouse.getScreenPosition(camHUD);
				if (FlxG.keys.pressed.SHIFT) tlScrollX += FlxG.mouse.wheel * 80;
				else
				{
					var tAtMouse:Float = xToTime(p.x);
					tlPxPerSec = FlxMath.bound(tlPxPerSec * (1 + FlxG.mouse.wheel * 0.15), 2, 2000);
					tlScrollX = p.x - (tAtMouse / 1000) * tlPxPerSec;
				}
				p.put();
			}
			if (FlxG.mouse.justPressed)
			{
				tlScrubbing = true;
				if (playing) pausePlayback();
			}
		}
		if (tlScrubbing)
		{
			var p:FlxPoint = FlxG.mouse.getScreenPosition(camHUD);
			seek(xToTime(p.x));
			p.put();
			if (FlxG.mouse.justReleased) tlScrubbing = false;
			return;
		}
		if (overUI || overTimeline || previewMode) return;

		// --- editor camera pan / zoom
		if (FlxG.mouse.wheel != 0)
			editorZoom = FlxMath.bound(editorZoom * (1 + FlxG.mouse.wheel * 0.1), 0.05, 4);
		if (FlxG.mouse.justPressedMiddle || FlxG.mouse.justPressedRight)
		{
			panning = true;
			var sp:FlxPoint = FlxG.mouse.getScreenPosition(camHUD);
			dragStart.copyFrom(sp);
			sp.put();
			panStart.copyFrom(editorScroll);
		}
		if (panning)
		{
			// screen pixels -> world units at the current editor zoom
			var sp:FlxPoint = FlxG.mouse.getScreenPosition(camHUD);
			editorScroll.set(panStart.x - (sp.x - dragStart.x) / editorZoom, panStart.y - (sp.y - dragStart.y) / editorZoom);
			sp.put();
			if (FlxG.mouse.justReleasedMiddle || FlxG.mouse.justReleasedRight) panning = false;
		}

		// --- dragging the camera frame
		var world:FlxPoint = FlxG.mouse.getWorldPosition(camGame);
		if (FlxG.mouse.justPressed && vcamFrame.visible && !panning)
		{
			if (Math.abs(world.x - vcamPos.x) <= vcamFrame.width / 2 && Math.abs(world.y - vcamPos.y) <= vcamFrame.height / 2)
			{
				dragging = true;
				dragShift = FlxG.keys.pressed.SHIFT;
				dragSection = curSec;
				dragStart.copyFrom(world);
				if (dragShift)
				{
					var char:Character = charAt(sectionTarget(curSec));
					dragStartValue = char != null ? [char.cameraPosition[0], char.cameraPosition[1]] : [0, 0];
				}
				else dragStartValue = [vcamTarget.x, vcamTarget.y];
			}
		}
		if (dragging)
		{
			var dx:Float = world.x - dragStart.x;
			var dy:Float = world.y - dragStart.y;
			if (dragShift)
			{
				var target:Int = sectionTarget(dragSection);
				// BF's X offset is subtracted in PlayState.moveCamera
				var sign:Float = target == 0 ? -1 : 1;
				setCharOffset(target, Math.round(dragStartValue[0] + dx * sign), Math.round(dragStartValue[1] + dy), 'dragchar');
			}
			else
			{
				setEvent(dragSection, EVENT_FOLLOW, [EVENT_FOLLOW, Std.string(Math.round(dragStartValue[0] + dx)), Std.string(Math.round(dragStartValue[1] + dy))], 'Force camera position', 'dragfollow');
			}
			simulateCamera(0, true);
			if (FlxG.mouse.justReleased)
			{
				dragging = false;
				history.breakMerge();
			}
		}
		world.put();
	}

	// ================================================================ saving / loading

	function saveChart()
	{
		if (song.events != null && song.events.length > 1) sortedEvents();
		var data:String = Json.stringify({song: song}, '\t');
		try
		{
			File.saveContent(chartPath, data);
			unsavedChart = false;
			refreshInfo();
			EditorUI.notify('Saved chart to $chartPath');
		}
		catch (e:Dynamic)
		{
			EditorUI.notify('Could not write $chartPath: $e', true);
			saveChartAs();
		}
	}

	var _file:FileReference;
	function saveChartAs()
	{
		if (_file != null) return;
		sortedEvents();
		startFileSave(Json.stringify({song: song}, '\t'), chartFileName() + '.json', function() { unsavedChart = false; refreshInfo(); });
	}

	function exportEvents()
	{
		if (_file != null) return;
		sortedEvents();
		startFileSave(Json.stringify({song: {events: song.events}}, '\t'), 'events.json');
	}

	function importEvents()
	{
		try
		{
			var data:SwagSong = Song.loadFromJson('events', Paths.formatToSongPath(song.song));
			if (data == null || data.events == null) throw 'no events';
			var before:String = Json.stringify(song.events);
			var merged:Array<Dynamic> = Json.parse(before);
			for (entry in data.events) merged.push(entry);
			history.setValue('Import events.json', before, Json.stringify(merged), function(json:String)
			{
				song.events = Json.parse(json);
				unsavedChart = true;
				refreshTimeline();
				refreshPanel();
			});
			EditorUI.notify('Imported ${data.events.length} event entries');
		}
		catch (e:Dynamic)
		{
			EditorUI.notify('No events.json for this song', true);
		}
	}

	function saveCharacters()
	{
		var saved:Int = 0;
		for (i in 0...3)
		{
			var char:Character = charAt(i);
			if (char == null) continue;
			var path:String = StagePreviewState.characterFilePath(charNames[i]);
			try
			{
				var json:Dynamic = Json.parse(File.getContent(path));
				json.camera_position = [char.cameraPosition[0], char.cameraPosition[1]];
				File.saveContent(path, Json.stringify(json, '\t'));
				saved++;
			}
			catch (e:Dynamic)
			{
				EditorUI.notify('Could not save ${charNames[i]}: $e', true);
			}
		}
		if (saved > 0)
		{
			unsavedChars = false;
			refreshInfo();
			EditorUI.notify('Saved camera_position for $saved character(s)');
		}
	}

	function saveStage()
	{
		var path:String = StagePreviewState.stageFilePath(stageName);
		try
		{
			var json:Dynamic = FileSystem.exists(path) ? Json.parse(File.getContent(path)) : {};
			json.defaultZoom = stage.defaultZoom;
			json.camera_speed = stage.camera_speed;
			json.camera_boyfriend = stage.camera_boyfriend;
			json.camera_opponent = stage.camera_opponent;
			json.camera_girlfriend = stage.camera_girlfriend;
			if (json.boyfriend == null) json.boyfriend = stage.boyfriend;
			if (json.girlfriend == null) json.girlfriend = stage.girlfriend;
			if (json.opponent == null) json.opponent = stage.opponent;
			if (json.directory == null) json.directory = stage.directory;
			if (json.isPixelStage == null) json.isPixelStage = stage.isPixelStage;
			if (json.stageUI == null) json.stageUI = stage.stageUI;
			if (json.hide_girlfriend == null) json.hide_girlfriend = stage.hide_girlfriend;
			File.saveContent(path, Json.stringify(json, '\t'));
			unsavedStage = false;
			refreshInfo();
			EditorUI.notify('Saved stage to $path');
		}
		catch (e:Dynamic)
		{
			EditorUI.notify('Could not save stage: $e', true);
		}
	}

	var _afterSave:Void->Void;
	function startFileSave(data:String, fileName:String, ?after:Void->Void)
	{
		_afterSave = after;
		_file = new FileReference();
		_file.addEventListener(#if desktop Event.SELECT #else Event.COMPLETE #end, onSaveComplete);
		_file.addEventListener(Event.CANCEL, onSaveCancel);
		_file.addEventListener(IOErrorEvent.IO_ERROR, onSaveError);
		_file.save(data, fileName);
	}

	function clearFileListeners()
	{
		if (_file == null) return;
		_file.removeEventListener(#if desktop Event.SELECT #else Event.COMPLETE #end, onSaveComplete);
		_file.removeEventListener(Event.CANCEL, onSaveCancel);
		_file.removeEventListener(IOErrorEvent.IO_ERROR, onSaveError);
		_file = null;
	}

	function onSaveComplete(_):Void
	{
		clearFileListeners();
		if (_afterSave != null) _afterSave();
		_afterSave = null;
		EditorUI.notify('File saved');
	}

	function onSaveCancel(_):Void clearFileListeners();

	function onSaveError(_):Void
	{
		clearFileListeners();
		EditorUI.notify('Problem saving file', true);
	}

	function openLoadDialog()
	{
		pausePlayback();
		var dialog:Dialog = new Dialog();
		dialog.title = 'Load song';
		dialog.width = 320;
		var content:VBox = new VBox();
		content.styleString = 'spacing: 8px; padding: 8px;';
		var nameField:TextField = EditorUI.textfield(Paths.formatToSongPath(song.song), function(_) {}, 'song folder name', 200);
		EditorUI.row(content, 'Song:', nameField, 70);
		var diffs:Array<String> = Difficulty.list.length > 0 ? Difficulty.list : Difficulty.defaultList;
		var diffDrop:DropDown = EditorUI.dropdown(diffs, FlxMath.maxInt(0, diffs.indexOf(difficultyName)), function(_) {}, 200);
		EditorUI.row(content, 'Difficulty:', diffDrop, 70);
		EditorUI.hint(content, 'Loads data/<song>/<song>[-difficulty].json (mods folder first).');
		dialog.addComponent(content);
		dialog.buttons = DialogButton.CANCEL | DialogButton.OK;
		dialog.onDialogClosed = function(e:DialogEvent)
		{
			if (e.button != DialogButton.OK) return;
			var name:String = Paths.formatToSongPath(nameField.text);
			var diff:String = diffs[FlxMath.maxInt(0, diffDrop.selectedIndex)];
			try
			{
				var file:String = name + (diff != Difficulty.getDefault() ? '-' + Paths.formatToSongPath(diff) : '');
				var data:SwagSong = Song.loadFromJson(file, name);
				difficultyName = diff;
				PlayState.SONG = data;
				loadSong(data);
				EditorUI.notify('Loaded $name [$diff]');
			}
			catch (err:Dynamic)
			{
				EditorUI.error('Could not load "$name" ($diff):\n$err', 'Load failed');
			}
		};
		dialog.showDialog(true);
	}

	function requestExit()
	{
		if (unsavedChart || unsavedChars || unsavedStage)
		{
			EditorUI.confirm('You have unsaved changes. Leave anyway?', 'Unsaved changes', exit);
			return;
		}
		exit();
	}

	function exit()
	{
		stopAudio();
		FlxG.sound.playMusic(Paths.music('freakyMenu'));
		MusicBeatState.switchState(new MasterEditorMenu());
	}

	override function destroy()
	{
		stopAudio();
		EditorUI.notificationHost = null;
		instance = null;
		vcamPos.put();
		vcamTarget.put();
		editorScroll.put();
		dragStart.put();
		panStart.put();
		super.destroy();
	}
}
