package states.editors;

import flixel.FlxObject;
import flixel.addons.ui.*;
import flixel.ui.FlxButton;
import flixel.addons.display.FlxBackdrop;
import flixel.addons.display.FlxGridOverlay;
import flixel.graphics.FlxGraphic;
import flixel.system.debug.interaction.tools.Pointer.GraphicCursorCross;
import openfl.net.FileReference;
import openfl.events.Event;
import openfl.events.IOErrorEvent;
import lime.system.Clipboard;

import backend.Song;
import backend.StageData;
import backend.Highscore;
import objects.Character;
import cutscenes.CutsceneData;
import states.MainMenuState;
import states.CutsceneState;

/**
 * Editor for `data/<song>/cutscene.json`. Handles both video cutscenes and Tank-style
 * scripted ones (sprites + timed events). "Test" plays the cutscene in PlayState and
 * comes back here when it's over.
 */
class CutsceneEditorState extends MusicBeatState
{
	var song:String;
	var data:CutsceneFile;

	var camEditor:FlxCamera;
	var camHUD:FlxCamera;
	var camFollow:FlxObject;

	// preview
	var dad:Character;
	var bf:Character;
	var gf:Character;
	var dadGroup:FlxSpriteGroup;
	var bfGroup:FlxSpriteGroup;
	var gfGroup:FlxSpriteGroup;
	var previewSprites:Map<String, FlxSprite> = [];
	var previewGroup:FlxTypedGroup<FlxSprite>;
	var selectionBox:FlxSprite;
	var cameraPointer:FlxSprite;
	var stageZoom:Float = 0.9;

	// ui
	var UI_box:FlxUITabMenu;
	var infoTxt:FlxText;
	var timelineTxt:FlxText;
	var unsavedTxt:FlxText;
	var unsavedChanges:Bool = false;

	var songDropDown:FlxUIDropDownMenu;
	var difficultyDropDown:FlxUIDropDownMenu;
	var typeDropDown:FlxUIDropDownMenu;
	var whenDropDown:FlxUIDropDownMenu;
	var storyOnlyCheck:FlxUICheckBox;
	var canSkipCheck:FlxUICheckBox;
	var videoDropDown:FlxUIDropDownMenu;
	var videoInput:FlxUIInputText;
	var endTimeStepper:FlxUINumericStepper;
	var musicInput:FlxUIInputText;
	var camTargetDropDown:FlxUIDropDownMenu;
	var camXStepper:FlxUINumericStepper;
	var camYStepper:FlxUINumericStepper;
	var camZoomStepper:FlxUINumericStepper;
	var hideDadCheck:FlxUICheckBox;
	var hideBFCheck:FlxUICheckBox;
	var hideGFCheck:FlxUICheckBox;
	var hideHUDCheck:FlxUICheckBox;

	var objDropDown:FlxUIDropDownMenu;
	var objNameInput:FlxUIInputText;
	var objImageInput:FlxUIInputText;
	var objTypeDropDown:FlxUIDropDownMenu;
	var objRelDropDown:FlxUIDropDownMenu;
	var objLayerDropDown:FlxUIDropDownMenu;
	var objXStepper:FlxUINumericStepper;
	var objYStepper:FlxUINumericStepper;
	var objScaleStepper:FlxUINumericStepper;
	var objAlphaStepper:FlxUINumericStepper;
	var objAACheck:FlxUICheckBox;
	var objFlipCheck:FlxUICheckBox;
	var objStartAnimInput:FlxUIInputText;
	var animDropDown:FlxUIDropDownMenu;
	var animNameInput:FlxUIInputText;
	var animPrefixInput:FlxUIInputText;
	var animIndicesInput:FlxUIInputText;
	var animFpsStepper:FlxUINumericStepper;
	var animLoopCheck:FlxUICheckBox;
	var curObj:Int = -1;
	var curAnim:Int = -1;

	var evDropDown:FlxUIDropDownMenu;
	var evTimeStepper:FlxUINumericStepper;
	var evTypeDropDown:FlxUIDropDownMenu;
	var evTargetInput:FlxUIInputText;
	var evValueInput:FlxUIInputText;
	var evXStepper:FlxUINumericStepper;
	var evYStepper:FlxUINumericStepper;
	var evNumberStepper:FlxUINumericStepper;
	var evDurationStepper:FlxUINumericStepper;
	var evEaseDropDown:FlxUIDropDownMenu;
	var evRelativeCheck:FlxUICheckBox;
	var evLoopCheck:FlxUICheckBox;
	var evHelpTxt:FlxText;
	var curEv:Int = -1;

	var songList:Array<String> = [];
	var videoList:Array<String> = [];
	var inputs:Array<FlxUIInputText> = [];

	var initialData:CutsceneFile;

	public function new(?song:String, ?initialData:CutsceneFile)
	{
		this.song = song;
		this.initialData = initialData;
		super();
	}

	override function create()
	{
		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Cutscene Editor", null);
		#end
		if (FlxG.sound.music != null) FlxG.sound.music.stop();

		camEditor = initPsychCamera();
		camHUD = new FlxCamera();
		camHUD.bgColor.alpha = 0;
		FlxG.cameras.add(camHUD, false);

		var bg:FlxSprite = new FlxSprite().makeGraphic(1, 1, 0xFF1E1E2A);
		bg.scale.set(FlxG.width * 4, FlxG.height * 4);
		bg.updateHitbox();
		bg.screenCenter();
		bg.scrollFactor.set();
		add(bg);
		var grid:FlxBackdrop = new FlxBackdrop(FlxGridOverlay.createGrid(100, 100, 200, 200, true, 0x22FFFFFF, 0x0));
		add(grid);

		gfGroup = new FlxSpriteGroup();
		dadGroup = new FlxSpriteGroup();
		bfGroup = new FlxSpriteGroup();
		add(gfGroup);
		add(dadGroup);
		add(bfGroup);

		previewGroup = new FlxTypedGroup<FlxSprite>();
		add(previewGroup);

		selectionBox = new FlxSprite().makeGraphic(1, 1, FlxColor.TRANSPARENT);
		selectionBox.visible = false;
		add(selectionBox);

		cameraPointer = new FlxSprite().loadGraphic(FlxGraphic.fromClass(GraphicCursorCross));
		cameraPointer.setGraphicSize(40, 40);
		cameraPointer.updateHitbox();
		cameraPointer.color = 0xFFFFE97F;
		add(cameraPointer);

		camFollow = new FlxObject(0, 0, 1, 1);
		add(camFollow);
		FlxG.camera.follow(camFollow, LOCKON, 25);

		songList = findSongs();
		videoList = findVideos();
		if (song == null) song = songList.length > 0 ? songList[0] : 'tutorial';

		infoTxt = new FlxText(10, 10, 420, '', 14);
		infoTxt.setFormat(Paths.font('vcr.ttf'), 14, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		infoTxt.scrollFactor.set();
		infoTxt.cameras = [camHUD];
		add(infoTxt);

		timelineTxt = new FlxText(10, FlxG.height - 10, 520, '', 13);
		timelineTxt.setFormat(Paths.font('vcr.ttf'), 13, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		timelineTxt.scrollFactor.set();
		timelineTxt.cameras = [camHUD];
		add(timelineTxt);

		unsavedTxt = new FlxText(0, 6, FlxG.width, 'UNSAVED CHANGES', 16);
		unsavedTxt.setFormat(Paths.font('vcr.ttf'), 16, 0xFFFF6A6A, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		unsavedTxt.scrollFactor.set();
		unsavedTxt.cameras = [camHUD];
		unsavedTxt.visible = false;
		add(unsavedTxt);

		makeUI();
		loadSong(song);

		FlxG.mouse.visible = true;
		super.create();
	}

	// ---------------------------------------------------------------- loading

	function loadSong(name:String)
	{
		song = Paths.formatToSongPath(name);
		CutsceneData.testMode = false;
		CutsceneData.testData = null;
		// Coming back from a test: keep the unsaved edits instead of re-reading the file
		var fromTest:Bool = initialData != null;
		var loaded:CutsceneFile = fromTest ? initialData : CutsceneData.loadForSong(song);
		initialData = null;
		data = loaded != null ? loaded : CutsceneData.template();
		CutsceneData.normalize(data);
		unsavedChanges = fromTest;
		unsavedTxt.visible = fromTest;

		loadStagePreview();
		curObj = data.objects.length > 0 ? 0 : -1;
		curAnim = -1;
		curEv = data.events.length > 0 ? 0 : -1;
		rebuildPreview();
		refreshAllUI();
	}

	function loadStagePreview()
	{
		for (grp in [gfGroup, dadGroup, bfGroup]) grp.clear();
		dad = bf = gf = null;

		var chart:SwagSong = null;
		try chart = Song.loadFromJson(song, song) catch (e:Dynamic) {}

		var stageName:String = (chart != null && chart.stage != null && chart.stage.length > 0) ? chart.stage : StageData.vanillaSongStage(song);
		var stage:StageFile = StageData.getStageFile(stageName);
		if (stage == null) stage = StageData.dummy();
		stageZoom = stage.defaultZoom;

		gfGroup.setPosition(stage.girlfriend[0], stage.girlfriend[1]);
		dadGroup.setPosition(stage.opponent[0], stage.opponent[1]);
		bfGroup.setPosition(stage.boyfriend[0], stage.boyfriend[1]);

		var gfName:String = chart != null && chart.gfVersion != null && chart.gfVersion.length > 0 ? chart.gfVersion : 'gf';
		var dadName:String = chart != null ? chart.player2 : 'dad';
		var bfName:String = chart != null ? chart.player1 : 'bf';

		if (!stage.hide_girlfriend) gf = makeChar(gfGroup, gfName, false);
		dad = makeChar(dadGroup, dadName, false);
		bf = makeChar(bfGroup, bfName, true);
		for (c in [gf, dad, bf]) if (c != null) c.alpha = 0.75;

		camFollow.setPosition(dad != null ? dad.getMidpoint().x : 400, dad != null ? dad.getMidpoint().y : 300);
		FlxG.camera.zoom = stageZoom;
		FlxG.camera.snapToTarget();
	}

	function makeChar(group:FlxSpriteGroup, name:String, isPlayer:Bool):Character
	{
		var char:Character = null;
		try
		{
			char = new Character(0, 0, name, isPlayer);
			char.x += char.positionArray[0];
			char.y += char.positionArray[1];
			char.animation.finishCallback = function(_) char.dance();
			group.add(char);
		}
		catch (e:Dynamic)
		{
			trace('Cutscene editor: could not load character "$name": $e');
		}
		return char;
	}

	function findSongs():Array<String>
	{
		var found:Array<String> = [];
		function scan(dir:String)
		{
			#if sys
			if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return;
			for (folder in FileSystem.readDirectory(dir))
			{
				var full:String = '$dir/$folder';
				if (!FileSystem.isDirectory(full)) continue;
				if (FileSystem.exists('$full/$folder.json') && !found.contains(folder)) found.push(folder);
			}
			#end
		}
		scan(Paths.getSharedPath('data'));
		#if MODS_ALLOWED
		scan(Paths.mods('data'));
		for (mod in Mods.getModDirectories()) scan(Paths.mods('$mod/data'));
		#end
		found.sort(function(a, b) return a < b ? -1 : 1);
		return found;
	}

	function findVideos():Array<String>
	{
		var found:Array<String> = [];
		function scan(dir:String)
		{
			#if sys
			if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return;
			for (file in FileSystem.readDirectory(dir))
			{
				if (!file.toLowerCase().endsWith('.' + Paths.VIDEO_EXT)) continue;
				var name:String = file.substr(0, file.length - Paths.VIDEO_EXT.length - 1);
				if (!found.contains(name)) found.push(name);
			}
			#end
		}
		scan('assets/videos');
		#if MODS_ALLOWED
		scan(Paths.mods('videos'));
		for (mod in Mods.getModDirectories()) scan(Paths.mods('$mod/videos'));
		#end
		found.sort(function(a, b) return a < b ? -1 : 1);
		return found;
	}

	// ---------------------------------------------------------------- preview

	function anchorFor(name:String):Character
	{
		return switch (name)
		{
			case 'dad': dad;
			case 'bf': bf;
			case 'gf': gf;
			default: null;
		}
	}

	function rebuildPreview()
	{
		for (spr in previewGroup.members) if (spr != null) spr.destroy();
		previewGroup.clear();
		previewSprites = [];

		for (obj in data.objects)
		{
			var spr:FlxSprite = buildPreviewSprite(obj);
			if (spr == null) continue;
			previewSprites.set(obj.name, spr);
			previewGroup.add(spr);
		}
		updatePreviewPositions();
		updateCameraPointer();
	}

	function buildPreviewSprite(obj:CutsceneObject):FlxSprite
	{
		var spr:FlxSprite = null;
		try
		{
			switch (obj.type)
			{
				#if flxanimate
				case 'animate':
					var atlas:FlxAnimate = new FlxAnimate(0, 0);
					atlas.showPivot = false;
					Paths.loadAnimateAtlas(atlas, obj.image);
					for (anim in obj.animations)
					{
						if (anim.indices != null && anim.indices.length > 0)
							atlas.anim.addBySymbolIndices(anim.name, anim.prefix, anim.indices, anim.fps, anim.loop);
						else
							atlas.anim.addBySymbol(anim.name, anim.prefix, anim.fps, anim.loop);
					}
					if (obj.startAnim != null && obj.startAnim.length > 0) atlas.anim.play(obj.startAnim, true);
					spr = atlas;
				#end
				case 'image':
					spr = new FlxSprite().loadGraphic(Paths.image(obj.image));
				default:
					spr = new FlxSprite();
					spr.frames = Paths.getSparrowAtlas(obj.image);
					for (anim in obj.animations)
					{
						if (anim.indices != null && anim.indices.length > 0)
							spr.animation.addByIndices(anim.name, anim.prefix, anim.indices, '', anim.fps, anim.loop);
						else
							spr.animation.addByPrefix(anim.name, anim.prefix, anim.fps, anim.loop);
					}
					if (obj.startAnim != null && obj.startAnim.length > 0) spr.animation.play(obj.startAnim, true);
					else if (spr.animation.getNameList().length > 0) spr.animation.play(spr.animation.getNameList()[0], true);
			}
		}
		catch (e:Dynamic)
		{
			trace('Cutscene editor: object "${obj.name}" failed to load: $e');
			spr = new FlxSprite().makeGraphic(120, 120, 0x88FF0000);
		}
		if (spr.graphic == null) spr.makeGraphic(120, 120, 0x88FF0000);
		spr.antialiasing = obj.antialiasing && ClientPrefs.data.antialiasing;
		spr.alpha = obj.alpha;
		spr.flipX = obj.flipX;
		spr.scale.set(obj.scale, obj.scale);
		spr.updateHitbox();
		return spr;
	}

	function updatePreviewPositions()
	{
		for (obj in data.objects)
		{
			var spr:FlxSprite = previewSprites.get(obj.name);
			if (spr == null) continue;
			var anchor:Character = anchorFor(obj.relativeTo);
			spr.setPosition(obj.x + (anchor != null ? anchor.x : 0), obj.y + (anchor != null ? anchor.y : 0));
		}
		updateSelectionBox();
	}

	function updateSelectionBox()
	{
		var obj:CutsceneObject = currentObj();
		var spr:FlxSprite = obj != null ? previewSprites.get(obj.name) : null;
		selectionBox.visible = spr != null;
		if (spr == null) return;
		var w:Int = Std.int(Math.max(spr.width, 4));
		var h:Int = Std.int(Math.max(spr.height, 4));
		if (selectionBox.width != w || selectionBox.height != h)
		{
			selectionBox.makeGraphic(w, h, FlxColor.TRANSPARENT, true);
			var rect = new openfl.geom.Rectangle(0, 0, w, h);
			selectionBox.pixels.fillRect(rect, 0x8800FF88);
			rect.inflate(-3, -3);
			selectionBox.pixels.fillRect(rect, FlxColor.TRANSPARENT);
			selectionBox.dirty = true;
		}
		selectionBox.setPosition(spr.x, spr.y);
	}

	function updateCameraPointer()
	{
		var anchor:Character = anchorFor(data.cameraTarget);
		var x:Float = (anchor != null ? anchor.getMidpoint().x : FlxG.width / 2) + data.cameraX;
		var y:Float = (anchor != null ? anchor.getMidpoint().y : FlxG.height / 2) + data.cameraY;
		cameraPointer.setPosition(x - cameraPointer.width / 2, y - cameraPointer.height / 2);
	}

	// ---------------------------------------------------------------- ui

	function makeUI()
	{
		var tabs = [
			{name: 'Cutscene', label: 'Cutscene'},
			{name: 'Objects', label: 'Objects'},
			{name: 'Events', label: 'Events'}
		];
		UI_box = new FlxUITabMenu(null, tabs, true);
		UI_box.cameras = [camHUD];
		UI_box.resize(380, 430);
		UI_box.x = FlxG.width - UI_box.width - 10;
		UI_box.y = 30;
		UI_box.scrollFactor.set();
		add(UI_box);

		addCutsceneTab();
		addObjectsTab();
		addEventsTab();
		UI_box.selected_tab_id = 'Cutscene';
	}

	inline function track(input:FlxUIInputText):FlxUIInputText
	{
		inputs.push(input);
		return input;
	}

	function addCutsceneTab()
	{
		var tab = new FlxUI(null, UI_box);
		tab.name = 'Cutscene';

		songDropDown = new FlxUIDropDownMenu(10, 25, FlxUIDropDownMenu.makeStrIdLabelArray(songList.length > 0 ? songList : [''], true), function(id:String)
		{
			var pick:String = songList[Std.parseInt(id)];
			if (pick != null && pick != song) loadSong(pick);
		});
		tab.add(new FlxText(10, 8, 0, 'Song:'));

		Difficulty.resetList();
		difficultyDropDown = new FlxUIDropDownMenu(170, 25, FlxUIDropDownMenu.makeStrIdLabelArray(Difficulty.list, true), function(_) {});
		difficultyDropDown.selectedLabel = Difficulty.getDefault();
		tab.add(new FlxText(170, 8, 0, 'Test difficulty:'));

		var reloadBtn:FlxButton = new FlxButton(290, 22, 'Reload', function() loadSong(song));
		var saveBtn:FlxButton = new FlxButton(290, 52, 'Save', saveCutscene);
		saveBtn.color = FlxColor.LIME;
		saveBtn.label.color = FlxColor.BLACK;
		var testBtn:FlxButton = new FlxButton(290, 82, 'Test', testCutscene);
		testBtn.color = 0xFFFFE97F;
		testBtn.label.color = FlxColor.BLACK;
		var newBtn:FlxButton = new FlxButton(290, 112, 'New / Clear', function()
		{
			data = CutsceneData.template();
			curObj = curEv = curAnim = -1;
			markUnsaved();
			rebuildPreview();
			refreshAllUI();
		});

		typeDropDown = new FlxUIDropDownMenu(10, 75, FlxUIDropDownMenu.makeStrIdLabelArray(['scripted', 'video'], true), function(id:String)
		{
			data.type = ['scripted', 'video'][Std.parseInt(id)];
			markUnsaved();
			updateInfo();
		});
		tab.add(new FlxText(10, 58, 0, 'Type:'));

		whenDropDown = new FlxUIDropDownMenu(100, 75, FlxUIDropDownMenu.makeStrIdLabelArray(['start', 'end'], true), function(id:String)
		{
			data.when = ['start', 'end'][Std.parseInt(id)];
			markUnsaved();
			updateInfo();
		});
		tab.add(new FlxText(100, 58, 0, 'Plays at:'));

		storyOnlyCheck = new FlxUICheckBox(190, 75, null, null, 'Story mode only', 90);
		storyOnlyCheck.callback = function()
		{
			data.storyOnly = storyOnlyCheck.checked;
			markUnsaved();
		};
		canSkipCheck = new FlxUICheckBox(190, 100, null, null, 'Can skip (ENTER)', 90);
		canSkipCheck.callback = function()
		{
			data.canSkip = canSkipCheck.checked;
			markUnsaved();
		};

		// video
		tab.add(new FlxText(10, 125, 0, '--- VIDEO (type = video) ---'));
		videoInput = track(new FlxUIInputText(10, 145, 150, '', 8));
		videoDropDown = new FlxUIDropDownMenu(170, 143, FlxUIDropDownMenu.makeStrIdLabelArray(videoList.length > 0 ? videoList : [''], true), function(id:String)
		{
			var pick:String = videoList[Std.parseInt(id)];
			if (pick == null) return;
			data.video = pick;
			videoInput.text = pick;
			markUnsaved();
		});

		// scripted
		tab.add(new FlxText(10, 175, 0, '--- SCRIPTED (type = scripted) ---'));
		endTimeStepper = new FlxUINumericStepper(10, 210, 0.5, 5, 0.1, 999, 2);
		tab.add(new FlxText(10, 195, 0, 'Length (sec):'));
		musicInput = track(new FlxUIInputText(110, 212, 120, '', 8));
		tab.add(new FlxText(110, 195, 0, 'Music (music/*.ogg):'));

		camTargetDropDown = new FlxUIDropDownMenu(10, 255, FlxUIDropDownMenu.makeStrIdLabelArray(CutsceneData.RELATIVE_TARGETS, true), function(id:String)
		{
			data.cameraTarget = CutsceneData.RELATIVE_TARGETS[Std.parseInt(id)];
			markUnsaved();
			updateCameraPointer();
		});
		tab.add(new FlxText(10, 238, 0, 'Camera on:'));
		camXStepper = new FlxUINumericStepper(110, 257, 10, 0, -5000, 5000, 0);
		camYStepper = new FlxUINumericStepper(180, 257, 10, 0, -5000, 5000, 0);
		tab.add(new FlxText(110, 238, 0, 'Cam offset X / Y:'));
		camZoomStepper = new FlxUINumericStepper(250, 257, 0.05, 1, 0.1, 5, 2);
		tab.add(new FlxText(250, 238, 0, 'Zoom mult:'));

		hideDadCheck = new FlxUICheckBox(10, 295, null, null, 'Hide Opponent', 80);
		hideBFCheck = new FlxUICheckBox(100, 295, null, null, 'Hide BF', 80);
		hideGFCheck = new FlxUICheckBox(190, 295, null, null, 'Hide GF', 80);
		hideHUDCheck = new FlxUICheckBox(280, 295, null, null, 'Hide HUD', 80);
		hideDadCheck.callback = function() { data.hideDad = hideDadCheck.checked; markUnsaved(); };
		hideBFCheck.callback = function() { data.hideBF = hideBFCheck.checked; markUnsaved(); };
		hideGFCheck.callback = function() { data.hideGF = hideGFCheck.checked; markUnsaved(); };
		hideHUDCheck.callback = function() { data.hideHUD = hideHUDCheck.checked; markUnsaved(); };

		var help:FlxText = new FlxText(10, 330, 360,
			'File: assets/shared/data/<song>/cutscene.json (or mods/.../data/<song>/)\n' +
			'Test plays the cutscene in-game then returns here.\n' +
			'"End" cutscenes are previewed at the start when testing.\n' +
			'Camera: WASD/IJKL move, Q/E or wheel zoom, R reset.\n' +
			'Click an object to select it, drag to move. Arrows nudge.', 8);

		var items:Array<FlxSprite> = [help, reloadBtn, saveBtn, testBtn, newBtn, storyOnlyCheck, canSkipCheck, videoInput, endTimeStepper, musicInput,
			camXStepper, camYStepper, camZoomStepper, hideDadCheck, hideBFCheck, hideGFCheck, hideHUDCheck,
			// dropdowns last so they draw over everything
			camTargetDropDown, videoDropDown, whenDropDown, typeDropDown, difficultyDropDown, songDropDown];
		for (item in items) tab.add(item);
		UI_box.addGroup(tab);
	}

	function addObjectsTab()
	{
		var tab = new FlxUI(null, UI_box);
		tab.name = 'Objects';

		objDropDown = new FlxUIDropDownMenu(10, 25, FlxUIDropDownMenu.makeStrIdLabelArray([''], true), function(id:String)
		{
			curObj = Std.parseInt(id);
			curAnim = -1;
			refreshObjectUI();
		});
		tab.add(new FlxText(10, 8, 0, 'Object:'));

		var addObj:FlxButton = new FlxButton(170, 22, 'Add', function()
		{
			var n:Int = data.objects.length + 1;
			while (findObj('object$n') != null) n++;
			data.objects.push({
				name: 'object$n', image: '', type: 'sparrow', x: 0, y: 0, relativeTo: 'none', layer: 'front',
				scale: 1, antialiasing: true, animations: [], startAnim: '', alpha: 1, flipX: false
			});
			curObj = data.objects.length - 1;
			curAnim = -1;
			markUnsaved();
			rebuildPreview();
			refreshObjectUI();
		});
		var removeObj:FlxButton = new FlxButton(250, 22, 'Remove', function()
		{
			if (currentObj() == null) return;
			data.objects.splice(curObj, 1);
			curObj = data.objects.length > 0 ? Std.int(Math.min(curObj, data.objects.length - 1)) : -1;
			curAnim = -1;
			markUnsaved();
			rebuildPreview();
			refreshObjectUI();
		});
		var cloneObj:FlxButton = new FlxButton(250, 50, 'Clone', function()
		{
			var obj:CutsceneObject = currentObj();
			if (obj == null) return;
			var copy:CutsceneObject = haxe.Json.parse(haxe.Json.stringify(obj));
			copy.name += '_copy';
			data.objects.insert(curObj + 1, copy);
			curObj++;
			markUnsaved();
			rebuildPreview();
			refreshObjectUI();
		});

		objNameInput = track(new FlxUIInputText(10, 70, 110, '', 8));
		tab.add(new FlxText(10, 53, 0, 'Name:'));
		objImageInput = track(new FlxUIInputText(130, 70, 110, '', 8));
		tab.add(new FlxText(130, 53, 0, 'Image (images/...):'));

		objTypeDropDown = new FlxUIDropDownMenu(10, 108, FlxUIDropDownMenu.makeStrIdLabelArray(CutsceneData.OBJECT_TYPES, true), function(id:String)
		{
			var obj = currentObj();
			if (obj == null) return;
			obj.type = CutsceneData.OBJECT_TYPES[Std.parseInt(id)];
			markUnsaved();
			rebuildPreview();
		});
		tab.add(new FlxText(10, 92, 0, 'Type:'));
		objRelDropDown = new FlxUIDropDownMenu(110, 108, FlxUIDropDownMenu.makeStrIdLabelArray(CutsceneData.RELATIVE_TARGETS, true), function(id:String)
		{
			var obj = currentObj();
			if (obj == null) return;
			obj.relativeTo = CutsceneData.RELATIVE_TARGETS[Std.parseInt(id)];
			markUnsaved();
			updatePreviewPositions();
		});
		tab.add(new FlxText(110, 92, 0, 'Position relative to:'));
		objLayerDropDown = new FlxUIDropDownMenu(240, 108, FlxUIDropDownMenu.makeStrIdLabelArray(CutsceneData.LAYERS, true), function(id:String)
		{
			var obj = currentObj();
			if (obj == null) return;
			obj.layer = CutsceneData.LAYERS[Std.parseInt(id)];
			markUnsaved();
		});
		tab.add(new FlxText(240, 92, 0, 'Layer:'));

		objXStepper = new FlxUINumericStepper(10, 150, 10, 0, -9000, 9000, 0);
		objYStepper = new FlxUINumericStepper(80, 150, 10, 0, -9000, 9000, 0);
		tab.add(new FlxText(10, 133, 0, 'X / Y:'));
		objScaleStepper = new FlxUINumericStepper(150, 150, 0.05, 1, 0.05, 20, 2);
		tab.add(new FlxText(150, 133, 0, 'Scale:'));
		objAlphaStepper = new FlxUINumericStepper(220, 150, 0.1, 1, 0, 1, 2);
		tab.add(new FlxText(220, 133, 0, 'Alpha:'));
		objAACheck = new FlxUICheckBox(290, 133, null, null, 'Antialias', 70);
		objFlipCheck = new FlxUICheckBox(290, 155, null, null, 'Flip X', 70);
		objAACheck.callback = function()
		{
			var obj = currentObj();
			if (obj == null) return;
			obj.antialiasing = objAACheck.checked;
			markUnsaved();
			rebuildPreview();
		};
		objFlipCheck.callback = function()
		{
			var obj = currentObj();
			if (obj == null) return;
			obj.flipX = objFlipCheck.checked;
			markUnsaved();
			rebuildPreview();
		};
		objStartAnimInput = track(new FlxUIInputText(10, 190, 110, '', 8));
		tab.add(new FlxText(10, 173, 0, 'Starting anim:'));
		var reloadImg:FlxButton = new FlxButton(130, 187, 'Reload Image', function() rebuildPreview());

		// animations
		tab.add(new FlxText(10, 215, 0, '--- ANIMATIONS (sparrow prefix / animate symbol) ---'));
		animDropDown = new FlxUIDropDownMenu(10, 250, FlxUIDropDownMenu.makeStrIdLabelArray([''], true), function(id:String)
		{
			curAnim = Std.parseInt(id);
			refreshAnimUI();
		});
		tab.add(new FlxText(10, 233, 0, 'Animation:'));
		animNameInput = track(new FlxUIInputText(10, 290, 100, '', 8));
		tab.add(new FlxText(10, 273, 0, 'Name:'));
		animPrefixInput = track(new FlxUIInputText(120, 290, 160, '', 8));
		tab.add(new FlxText(120, 273, 0, 'Prefix / Symbol:'));
		animFpsStepper = new FlxUINumericStepper(290, 290, 1, 24, 0, 240, 0);
		tab.add(new FlxText(290, 273, 0, 'FPS:'));
		animIndicesInput = track(new FlxUIInputText(10, 325, 200, '', 8));
		tab.add(new FlxText(10, 308, 0, 'Indices (optional, comma separated):'));
		animLoopCheck = new FlxUICheckBox(220, 322, null, null, 'Loop', 50);

		var addAnim:FlxButton = new FlxButton(10, 355, 'Add/Update', function()
		{
			var obj = currentObj();
			if (obj == null || animNameInput.text.length == 0) return;
			var anim:CutsceneAnim = {
				name: animNameInput.text, prefix: animPrefixInput.text, fps: Std.int(animFpsStepper.value), loop: animLoopCheck.checked,
				indices: parseIndices(animIndicesInput.text)
			};
			var existing:Int = -1;
			for (i in 0...obj.animations.length) if (obj.animations[i].name == anim.name) existing = i;
			if (existing >= 0) obj.animations[existing] = anim;
			else obj.animations.push(anim);
			curAnim = existing >= 0 ? existing : obj.animations.length - 1;
			markUnsaved();
			rebuildPreview();
			refreshAnimUI();
		});
		var removeAnim:FlxButton = new FlxButton(100, 355, 'Remove', function()
		{
			var obj = currentObj();
			if (obj == null || curAnim < 0 || curAnim >= obj.animations.length) return;
			obj.animations.splice(curAnim, 1);
			curAnim = obj.animations.length > 0 ? 0 : -1;
			markUnsaved();
			rebuildPreview();
			refreshAnimUI();
		});
		var playAnim:FlxButton = new FlxButton(190, 355, 'Play', function()
		{
			var obj = currentObj();
			if (obj == null || curAnim < 0 || curAnim >= obj.animations.length) return;
			var spr = previewSprites.get(obj.name);
			if (spr == null) return;
			#if flxanimate
			if (spr is FlxAnimate) cast(spr, FlxAnimate).anim.play(obj.animations[curAnim].name, true);
			else
			#end
			spr.animation.play(obj.animations[curAnim].name, true);
		});

		var items:Array<FlxSprite> = [addObj, removeObj, cloneObj, objNameInput, objImageInput, objXStepper, objYStepper, objScaleStepper, objAlphaStepper,
			objAACheck, objFlipCheck, objStartAnimInput, reloadImg, animNameInput, animPrefixInput, animFpsStepper, animIndicesInput, animLoopCheck,
			addAnim, removeAnim, playAnim, animDropDown, objLayerDropDown, objRelDropDown, objTypeDropDown, objDropDown];
		for (item in items) tab.add(item);
		UI_box.addGroup(tab);
	}

	function addEventsTab()
	{
		var tab = new FlxUI(null, UI_box);
		tab.name = 'Events';

		evDropDown = new FlxUIDropDownMenu(10, 25, FlxUIDropDownMenu.makeStrIdLabelArray([''], true), function(id:String)
		{
			curEv = Std.parseInt(id);
			refreshEventUI();
		});
		tab.add(new FlxText(10, 8, 0, 'Event:'));

		var addEv:FlxButton = new FlxButton(200, 22, 'Add', function()
		{
			var lastTime:Float = data.events.length > 0 ? data.events[data.events.length - 1].time + 1 : 0;
			var ev:CutsceneEvent = {time: lastTime, type: 'sound', target: '', value: '', x: 0, y: 0, duration: 0, ease: 'linear', relative: false, number: 1, loop: false};
			data.events.push(ev);
			sortEvents();
			curEv = data.events.indexOf(ev);
			markUnsaved();
			refreshEventUI();
		});
		var removeEv:FlxButton = new FlxButton(280, 22, 'Remove', function()
		{
			if (currentEv() == null) return;
			data.events.splice(curEv, 1);
			curEv = data.events.length > 0 ? Std.int(Math.min(curEv, data.events.length - 1)) : -1;
			markUnsaved();
			refreshEventUI();
		});
		var cloneEv:FlxButton = new FlxButton(280, 50, 'Clone', function()
		{
			var ev = currentEv();
			if (ev == null) return;
			var copy:CutsceneEvent = haxe.Json.parse(haxe.Json.stringify(ev));
			data.events.insert(curEv + 1, copy);
			curEv++;
			markUnsaved();
			refreshEventUI();
		});

		evTimeStepper = new FlxUINumericStepper(10, 70, 0.1, 0, 0, 9999, 2);
		tab.add(new FlxText(10, 53, 0, 'Time (sec):'));
		evTypeDropDown = new FlxUIDropDownMenu(100, 70, FlxUIDropDownMenu.makeStrIdLabelArray(CutsceneData.EVENT_TYPES, true), function(id:String)
		{
			var ev = currentEv();
			if (ev == null) return;
			ev.type = CutsceneData.EVENT_TYPES[Std.parseInt(id)];
			markUnsaved();
			refreshEventUI();
		});
		tab.add(new FlxText(100, 53, 0, 'Type:'));

		evTargetInput = track(new FlxUIInputText(10, 110, 120, '', 8));
		tab.add(new FlxText(10, 93, 0, 'Target:'));
		evValueInput = track(new FlxUIInputText(140, 110, 160, '', 8));
		tab.add(new FlxText(140, 93, 0, 'Value:'));

		evXStepper = new FlxUINumericStepper(10, 150, 10, 0, -9000, 9000, 0);
		evYStepper = new FlxUINumericStepper(80, 150, 10, 0, -9000, 9000, 0);
		tab.add(new FlxText(10, 133, 0, 'X / Y:'));
		evNumberStepper = new FlxUINumericStepper(150, 150, 0.1, 1, -100, 100, 2);
		tab.add(new FlxText(150, 133, 0, 'Number:'));
		evDurationStepper = new FlxUINumericStepper(220, 150, 0.1, 0, 0, 999, 2);
		tab.add(new FlxText(220, 133, 0, 'Duration:'));

		evEaseDropDown = new FlxUIDropDownMenu(10, 190, FlxUIDropDownMenu.makeStrIdLabelArray(CutsceneData.EASES, true), function(id:String)
		{
			var ev = currentEv();
			if (ev == null) return;
			ev.ease = CutsceneData.EASES[Std.parseInt(id)];
			markUnsaved();
		});
		tab.add(new FlxText(10, 173, 0, 'Ease:'));
		evRelativeCheck = new FlxUICheckBox(150, 188, null, null, 'Relative', 70);
		evLoopCheck = new FlxUICheckBox(240, 188, null, null, 'Loop', 70);
		evRelativeCheck.callback = function()
		{
			var ev = currentEv();
			if (ev == null) return;
			ev.relative = evRelativeCheck.checked;
			markUnsaved();
		};
		evLoopCheck.callback = function()
		{
			var ev = currentEv();
			if (ev == null) return;
			ev.loop = evLoopCheck.checked;
			markUnsaved();
		};

		evHelpTxt = new FlxText(10, 220, 360, '', 8);

		var items:Array<FlxSprite> = [addEv, removeEv, cloneEv, evTimeStepper, evTargetInput, evValueInput, evXStepper, evYStepper, evNumberStepper, evDurationStepper,
			evRelativeCheck, evLoopCheck, evHelpTxt, evEaseDropDown, evTypeDropDown, evDropDown];
		for (item in items) tab.add(item);
		UI_box.addGroup(tab);
	}

	// ---------------------------------------------------------------- ui refresh

	function refreshAllUI()
	{
		if (songList.contains(song)) songDropDown.selectedLabel = song;
		typeDropDown.selectedLabel = data.type;
		whenDropDown.selectedLabel = data.when;
		storyOnlyCheck.checked = data.storyOnly;
		canSkipCheck.checked = data.canSkip;
		videoInput.text = data.video != null ? data.video : '';
		if (videoList.contains(data.video)) videoDropDown.selectedLabel = data.video;
		endTimeStepper.value = data.endTime;
		musicInput.text = data.music != null ? data.music : '';
		camTargetDropDown.selectedLabel = data.cameraTarget;
		camXStepper.value = data.cameraX;
		camYStepper.value = data.cameraY;
		camZoomStepper.value = data.cameraZoom;
		hideDadCheck.checked = data.hideDad;
		hideBFCheck.checked = data.hideBF;
		hideGFCheck.checked = data.hideGF;
		hideHUDCheck.checked = data.hideHUD;
		refreshObjectUI();
		refreshEventUI();
		updateInfo();
	}

	function refreshObjectUI()
	{
		var names:Array<String> = [for (o in data.objects) o.name];
		objDropDown.setData(FlxUIDropDownMenu.makeStrIdLabelArray(names.length > 0 ? names : [''], true));
		var obj:CutsceneObject = currentObj();
		if (obj != null)
		{
			objDropDown.selectedLabel = obj.name;
			objNameInput.text = obj.name;
			objImageInput.text = obj.image;
			objTypeDropDown.selectedLabel = obj.type;
			objRelDropDown.selectedLabel = obj.relativeTo;
			objLayerDropDown.selectedLabel = obj.layer;
			objXStepper.value = obj.x;
			objYStepper.value = obj.y;
			objScaleStepper.value = obj.scale;
			objAlphaStepper.value = obj.alpha;
			objAACheck.checked = obj.antialiasing;
			objFlipCheck.checked = obj.flipX;
			objStartAnimInput.text = obj.startAnim != null ? obj.startAnim : '';
		}
		else
		{
			objNameInput.text = objImageInput.text = objStartAnimInput.text = '';
		}
		if (curAnim < 0 && obj != null && obj.animations.length > 0) curAnim = 0;
		refreshAnimUI();
		updateSelectionBox();
		updateInfo();
	}

	function refreshAnimUI()
	{
		var obj:CutsceneObject = currentObj();
		var names:Array<String> = obj != null ? [for (a in obj.animations) a.name] : [];
		animDropDown.setData(FlxUIDropDownMenu.makeStrIdLabelArray(names.length > 0 ? names : [''], true));
		if (obj != null && curAnim >= 0 && curAnim < obj.animations.length)
		{
			var anim:CutsceneAnim = obj.animations[curAnim];
			animDropDown.selectedLabel = anim.name;
			animNameInput.text = anim.name;
			animPrefixInput.text = anim.prefix;
			animFpsStepper.value = anim.fps;
			animLoopCheck.checked = anim.loop;
			animIndicesInput.text = anim.indices != null ? anim.indices.join(',') : '';
		}
		else
		{
			animNameInput.text = animPrefixInput.text = animIndicesInput.text = '';
			animFpsStepper.value = 24;
			animLoopCheck.checked = false;
		}
	}

	function refreshEventUI()
	{
		var labels:Array<String> = [for (e in data.events) eventLabel(e)];
		evDropDown.setData(FlxUIDropDownMenu.makeStrIdLabelArray(labels.length > 0 ? labels : [''], true));
		var ev:CutsceneEvent = currentEv();
		if (ev != null)
		{
			evDropDown.selectedId = Std.string(curEv);
			evTimeStepper.value = ev.time;
			evTypeDropDown.selectedLabel = ev.type;
			evTargetInput.text = ev.target != null ? ev.target : '';
			evValueInput.text = ev.value != null ? ev.value : '';
			evXStepper.value = ev.x != null ? ev.x : 0;
			evYStepper.value = ev.y != null ? ev.y : 0;
			evNumberStepper.value = ev.number != null ? ev.number : 1;
			evDurationStepper.value = ev.duration != null ? ev.duration : 0;
			evEaseDropDown.selectedLabel = ev.ease != null && CutsceneData.EASES.contains(ev.ease) ? ev.ease : 'linear';
			evRelativeCheck.checked = ev.relative == true;
			evLoopCheck.checked = ev.loop == true;
			evHelpTxt.text = eventHelp(ev.type);
		}
		else
		{
			evTargetInput.text = evValueInput.text = '';
			evHelpTxt.text = 'Add an event to get started.';
		}
		updateTimeline();
	}

	function eventLabel(e:CutsceneEvent):String
	{
		var extra:String = e.type;
		if (e.target != null && e.target.length > 0) extra += ' ' + e.target;
		if (e.value != null && e.value.length > 0) extra += ' "' + e.value + '"';
		return FlxMath.roundDecimal(e.time, 2) + 's  ' + extra;
	}

	function eventHelp(type:String):String
	{
		return switch (type)
		{
			case 'sound': 'Plays sounds/<Value>.ogg. Loop = looped. Stops when the cutscene ends.';
			case 'music': 'Plays music/<Value>.ogg as background music. Number = volume, Loop = looped.';
			case 'camera': 'Moves the camera focus. Target = bf/dad/gf (X/Y become an offset from them) or empty.\nRelative = add X/Y to the current position. Duration > 0 tweens it with Ease.';
			case 'snapCamera': 'Snaps the camera to its focus point instantly. Number > 0 also sets camera speed.';
			case 'zoom': 'Zooms the camera to (stage zoom x Number). Duration > 0 tweens it with Ease.';
			case 'charAnim': 'Target = bf/dad/gf. Value = animation name (singUP, hey...). Loop = keep replaying.';
			case 'objAnim': 'Target = object name. Value = one of its animation names.';
			case 'show' | 'hide': 'Target = bf/dad/gf/hud or an object name.';
			case 'tween': 'Target = object name or bf/dad/gf. Tweens X/Y (Relative = offset) and alpha (Number) over Duration with Ease.';
			case 'flash': 'Flashes the screen. Value = hex color like 0xFFFFFFFF (optional), Duration = seconds.';
			case 'shake': 'Shakes the camera. Number = intensity (0.01 default), Duration = seconds.';
			default: '';
		}
	}

	function updateTimeline()
	{
		var lines:Array<String> = ['EVENTS (${data.events.length})  length: ${data.endTime}s'];
		var count:Int = 0;
		for (i in 0...data.events.length)
		{
			if (count >= 14) { lines.push('...'); break; }
			lines.push((i == curEv ? '> ' : '  ') + eventLabel(data.events[i]));
			count++;
		}
		timelineTxt.text = lines.join('\n');
		timelineTxt.y = FlxG.height - timelineTxt.height - 10;
	}

	function updateInfo()
	{
		var obj:CutsceneObject = currentObj();
		infoTxt.text = 'CUTSCENE EDITOR\nSong: $song  |  Type: ${data.type}  |  Plays at: ${data.when}'
			+ (data.type == 'video' ? '\nVideo: ${data.video}' : '\nObjects: ${data.objects.length}  Events: ${data.events.length}')
			+ (obj != null ? '\nSelected: ${obj.name} (${obj.x}, ${obj.y}) rel. ${obj.relativeTo}' : '')
			+ '\n\nESC: exit   CTRL+S: save   F1: test';
	}

	function markUnsaved()
	{
		unsavedChanges = true;
		unsavedTxt.visible = true;
	}

	inline function currentObj():CutsceneObject
		return (curObj >= 0 && curObj < data.objects.length) ? data.objects[curObj] : null;

	inline function currentEv():CutsceneEvent
		return (curEv >= 0 && curEv < data.events.length) ? data.events[curEv] : null;

	function findObj(name:String):CutsceneObject
	{
		for (o in data.objects) if (o.name == name) return o;
		return null;
	}

	function sortEvents()
		data.events.sort(function(a, b) return a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));

	function parseIndices(text:String):Array<Int>
	{
		var out:Array<Int> = [];
		for (part in text.split(','))
		{
			var n:Null<Int> = Std.parseInt(part.trim());
			if (n != null) out.push(n);
		}
		return out.length > 0 ? out : null;
	}

	override function getEvent(id:String, sender:Dynamic, data:Dynamic, ?params:Array<Dynamic>)
	{
		if (id != FlxUIInputText.CHANGE_EVENT && id != FlxUINumericStepper.CHANGE_EVENT) return;
		var file:CutsceneFile = this.data;

		if (sender is FlxUIInputText)
		{
			var text:String = cast(sender, FlxUIInputText).text;
			if (sender == videoInput) file.video = text;
			else if (sender == musicInput) file.music = text;
			else if (sender == objNameInput)
			{
				var obj = currentObj();
				if (obj != null && text.length > 0 && findObj(text) == null)
				{
					// keep events pointing at the renamed object
					for (ev in file.events) if (ev.target == obj.name) ev.target = text;
					obj.name = text;
					rebuildPreview();
					refreshObjectUI();
					refreshEventUI();
				}
			}
			else if (sender == objImageInput) { var obj = currentObj(); if (obj != null) obj.image = text; }
			else if (sender == objStartAnimInput) { var obj = currentObj(); if (obj != null) obj.startAnim = text; }
			else if (sender == evTargetInput) { var ev = currentEv(); if (ev != null) { ev.target = text; refreshEventList(); } }
			else if (sender == evValueInput) { var ev = currentEv(); if (ev != null) { ev.value = text; refreshEventList(); } }
			else return;
			markUnsaved();
			updateInfo();
		}
		else if (sender is FlxUINumericStepper)
		{
			var value:Float = cast(sender, FlxUINumericStepper).value;
			if (sender == endTimeStepper) { file.endTime = value; updateTimeline(); }
			else if (sender == camXStepper) { file.cameraX = value; updateCameraPointer(); }
			else if (sender == camYStepper) { file.cameraY = value; updateCameraPointer(); }
			else if (sender == camZoomStepper) file.cameraZoom = value;
			else if (sender == objXStepper) { var obj = currentObj(); if (obj != null) { obj.x = value; updatePreviewPositions(); } }
			else if (sender == objYStepper) { var obj = currentObj(); if (obj != null) { obj.y = value; updatePreviewPositions(); } }
			else if (sender == objScaleStepper) { var obj = currentObj(); if (obj != null) { obj.scale = value; rebuildPreview(); } }
			else if (sender == objAlphaStepper) { var obj = currentObj(); if (obj != null) { obj.alpha = value; rebuildPreview(); } }
			else if (sender == evTimeStepper)
			{
				var ev = currentEv();
				if (ev != null)
				{
					ev.time = value;
					sortEvents();
					curEv = file.events.indexOf(ev);
					refreshEventUI();
				}
			}
			else if (sender == evXStepper) { var ev = currentEv(); if (ev != null) ev.x = value; }
			else if (sender == evYStepper) { var ev = currentEv(); if (ev != null) ev.y = value; }
			else if (sender == evNumberStepper) { var ev = currentEv(); if (ev != null) ev.number = value; }
			else if (sender == evDurationStepper) { var ev = currentEv(); if (ev != null) ev.duration = value; }
			else return;
			markUnsaved();
			updateInfo();
		}
	}

	// Updates dropdown labels without touching the input fields the user is typing in
	function refreshEventList()
	{
		var labels:Array<String> = [for (e in data.events) eventLabel(e)];
		evDropDown.setData(FlxUIDropDownMenu.makeStrIdLabelArray(labels.length > 0 ? labels : [''], true));
		if (currentEv() != null) evDropDown.selectedId = Std.string(curEv);
		updateTimeline();
	}

	// ---------------------------------------------------------------- input

	var dragging:Bool = false;
	var dragOffset:FlxPoint = FlxPoint.get();

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		var typing:Bool = false;
		for (input in inputs) if (input.hasFocus) typing = true;
		ClientPrefs.toggleVolumeKeys(!typing);
		if (typing) return;

		if (FlxG.keys.justPressed.ESCAPE)
		{
			FlxG.sound.playMusic(Paths.music('freakyMenu'));
			MusicBeatState.switchState(new MasterEditorMenu());
			return;
		}
		if (FlxG.keys.pressed.CONTROL && FlxG.keys.justPressed.S) saveCutscene();
		if (FlxG.keys.justPressed.F1) testCutscene();

		var shiftMult:Float = FlxG.keys.pressed.SHIFT ? 4 : 1;
		if (FlxG.keys.pressed.J || FlxG.keys.pressed.A) camFollow.x -= elapsed * 500 * shiftMult / FlxG.camera.zoom;
		if (FlxG.keys.pressed.L || FlxG.keys.pressed.D) camFollow.x += elapsed * 500 * shiftMult / FlxG.camera.zoom;
		if (FlxG.keys.pressed.I || FlxG.keys.pressed.W) camFollow.y -= elapsed * 500 * shiftMult / FlxG.camera.zoom;
		if (FlxG.keys.pressed.K || FlxG.keys.pressed.S && !FlxG.keys.pressed.CONTROL) camFollow.y += elapsed * 500 * shiftMult / FlxG.camera.zoom;
		if (FlxG.keys.justPressed.R) FlxG.camera.zoom = stageZoom;
		if (FlxG.keys.pressed.E) FlxG.camera.zoom = Math.min(FlxG.camera.zoom + elapsed * FlxG.camera.zoom, 3);
		if (FlxG.keys.pressed.Q) FlxG.camera.zoom = Math.max(FlxG.camera.zoom - elapsed * FlxG.camera.zoom, 0.1);

		var overUI:Bool = FlxG.mouse.overlaps(UI_box, camHUD);
		if (FlxG.mouse.wheel != 0 && !overUI)
			FlxG.camera.zoom = FlxMath.bound(FlxG.camera.zoom + FlxG.mouse.wheel * 0.1 * FlxG.camera.zoom, 0.1, 3);

		// nudge selected object with arrows
		var obj:CutsceneObject = currentObj();
		if (obj != null)
		{
			var nudge:Float = FlxG.keys.pressed.SHIFT ? 10 : 1;
			var moved:Bool = false;
			if (FlxG.keys.justPressed.LEFT) { obj.x -= nudge; moved = true; }
			if (FlxG.keys.justPressed.RIGHT) { obj.x += nudge; moved = true; }
			if (FlxG.keys.justPressed.UP) { obj.y -= nudge; moved = true; }
			if (FlxG.keys.justPressed.DOWN) { obj.y += nudge; moved = true; }
			if (moved)
			{
				objXStepper.value = obj.x;
				objYStepper.value = obj.y;
				markUnsaved();
				updatePreviewPositions();
				updateInfo();
			}
		}

		// mouse select / drag
		if (!overUI)
		{
			var mouse:FlxPoint = FlxG.mouse.getWorldPosition(camEditor);
			if (FlxG.mouse.justPressed)
			{
				var hit:Int = -1;
				var i:Int = data.objects.length - 1;
				while (i >= 0)
				{
					var spr:FlxSprite = previewSprites.get(data.objects[i].name);
					if (spr != null && spr.overlapsPoint(mouse, true, camEditor)) { hit = i; break; }
					i--;
				}
				if (hit >= 0)
				{
					if (hit != curObj)
					{
						curObj = hit;
						curAnim = -1;
						refreshObjectUI();
					}
					var spr:FlxSprite = previewSprites.get(data.objects[hit].name);
					dragOffset.set(mouse.x - spr.x, mouse.y - spr.y);
					dragging = true;
				}
			}
			if (dragging && FlxG.mouse.pressed && obj != null)
			{
				var anchor:Character = anchorFor(obj.relativeTo);
				obj.x = Math.round(mouse.x - dragOffset.x - (anchor != null ? anchor.x : 0));
				obj.y = Math.round(mouse.y - dragOffset.y - (anchor != null ? anchor.y : 0));
				objXStepper.value = obj.x;
				objYStepper.value = obj.y;
				markUnsaved();
				updatePreviewPositions();
				updateInfo();
			}
			mouse.put();
		}
		if (FlxG.mouse.justReleased) dragging = false;
	}

	// ---------------------------------------------------------------- save / test

	function testCutscene()
	{
		var diffIndex:Int = Std.parseInt(difficultyDropDown.selectedId);
		if (diffIndex < 0 || diffIndex >= Difficulty.list.length) diffIndex = Difficulty.list.indexOf(Difficulty.getDefault());
		var poop:String = Highscore.formatSong(song, diffIndex);
		try
		{
			PlayState.SONG = Song.loadFromJson(poop, song);
		}
		catch (e:Dynamic)
		{
			try PlayState.SONG = Song.loadFromJson(song, song) catch (e2:Dynamic)
			{
				infoTxt.text = 'Could not load chart for "$song":\n$e2';
				return;
			}
		}
		PlayState.storyDifficulty = diffIndex;
		PlayState.isStoryMode = true;
		PlayState.seenCutscene = false;
		CutsceneData.testMode = true;
		CutsceneData.testData = haxe.Json.parse(haxe.Json.stringify(data));
		CutsceneData.normalize(CutsceneData.testData);
		CutsceneData.testSong = song;
		LoadingState.loadAndSwitchState(new PlayState(), true);
	}

	var _file:FileReference;
	function saveCutscene()
	{
		if (_file != null) return;
		sortEvents();
		var json:String = CutsceneData.save(data);
		_file = new FileReference();
		_file.addEventListener(#if desktop Event.SELECT #else Event.COMPLETE #end, onSaveComplete);
		_file.addEventListener(Event.CANCEL, onSaveCancel);
		_file.addEventListener(IOErrorEvent.IO_ERROR, onSaveError);
		_file.save(json, 'cutscene.json');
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
		unsavedChanges = false;
		unsavedTxt.visible = false;
		FlxG.log.notice('Saved cutscene.json');
	}

	function onSaveCancel(_):Void clearFileListeners();

	function onSaveError(_):Void
	{
		clearFileListeners();
		FlxG.log.error('Problem saving cutscene.json');
	}

	override function destroy()
	{
		dragOffset.put();
		super.destroy();
	}
}
