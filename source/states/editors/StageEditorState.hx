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

import backend.Song;
import backend.StageData;
import objects.Character;

/**
 * Edits `stages/<name>.json`: character positions, camera offsets, zoom, UI style etc.
 * If the stage has a hardcoded class (states.stages.*) it's loaded behind the characters so
 * you can see exactly how it'll look in-game. Characters are draggable.
 */
class StageEditorState extends MusicBeatState
{
	// BaseStage reaches these through `game.*`, so they need PlayState's names
	public var boyfriendGroup:FlxSpriteGroup;
	public var dadGroup:FlxSpriteGroup;
	public var gfGroup:FlxSpriteGroup;
	public var boyfriend:Character;
	public var dad:Character;
	public var gf:Character;
	public var camGame:FlxCamera;
	public var camHUD:FlxCamera;
	public var camOther:FlxCamera;
	public var camFollow:FlxObject;
	public var defaultCamZoom:Float = 0.9;
	public var cameraSpeed:Float = 1;
	public var camZooming:Bool = false;
	public var songName(get, never):String;
	public var paused:Bool = false;
	public var inCutscene:Bool = false;
	public var canPause:Bool = true;
	public var startCallback:Void->Void;
	public var endCallback:Void->Void;
	public var isPixelStage(get, never):Bool;

	var stageName:String;
	var stage:StageFile;
	var stageList:Array<String> = [];
	var charList:Array<String> = [];
	var charNames:Array<String> = ['bf', 'dad', 'gf'];

	var stageObjects:Array<flixel.FlxBasic> = [];
	var grid:FlxBackdrop;
	var pointers:Array<FlxSprite> = [];
	var charMarkers:Array<FlxSprite> = [];
	var selected:Int = 1; // 0 bf, 1 dad, 2 gf

	var UI_box:FlxUITabMenu;
	var infoTxt:FlxText;
	var unsavedTxt:FlxText;
	var inputs:Array<FlxUIInputText> = [];

	var stageDropDown:FlxUIDropDownMenu;
	var directoryInput:FlxUIInputText;
	var zoomStepper:FlxUINumericStepper;
	var camSpeedStepper:FlxUINumericStepper;
	var uiInput:FlxUIInputText;
	var pixelCheck:FlxUICheckBox;
	var hideGFCheck:FlxUICheckBox;
	var charDropDowns:Array<FlxUIDropDownMenu> = [];

	var posSteppers:Array<Array<FlxUINumericStepper>> = [];
	var camSteppers:Array<Array<FlxUINumericStepper>> = [];

	public function new(?stageName:String)
	{
		this.stageName = stageName;
		super();
	}

	function get_songName():String return 'stage-editor';
	function get_isPixelStage():Bool return stage != null && stage.isPixelStage;

	override function create()
	{
		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Stage Editor", null);
		#end
		if (FlxG.sound.music != null) FlxG.sound.music.stop();

		camGame = initPsychCamera();
		camHUD = new FlxCamera();
		camHUD.bgColor.alpha = 0;
		camOther = new FlxCamera();
		camOther.bgColor.alpha = 0;
		FlxG.cameras.add(camHUD, false);
		FlxG.cameras.add(camOther, false);

		if (PlayState.SONG == null)
			try PlayState.SONG = Song.loadFromJson('tutorial', 'tutorial') catch (e:Dynamic) {}

		grid = new FlxBackdrop(FlxGridOverlay.createGrid(100, 100, 200, 200, true, 0x22FFFFFF, 0x0));
		add(grid);

		camFollow = new FlxObject(0, 0, 1, 1);
		add(camFollow);
		FlxG.camera.follow(camFollow, LOCKON, 25);

		stageList = findStages();
		charList = findCharacters();
		if (stageName == null) stageName = stageList.contains('stage') ? 'stage' : (stageList.length > 0 ? stageList[0] : 'stage');

		infoTxt = new FlxText(10, 10, 460, '', 14);
		infoTxt.setFormat(Paths.font('vcr.ttf'), 14, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		infoTxt.scrollFactor.set();
		infoTxt.cameras = [camHUD];
		add(infoTxt);

		unsavedTxt = new FlxText(0, 6, FlxG.width, 'UNSAVED CHANGES', 16);
		unsavedTxt.setFormat(Paths.font('vcr.ttf'), 16, 0xFFFF6A6A, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		unsavedTxt.scrollFactor.set();
		unsavedTxt.cameras = [camHUD];
		unsavedTxt.visible = false;
		add(unsavedTxt);

		makeUI();
		loadStage(stageName);

		FlxG.mouse.visible = true;
		super.create();
	}

	// ---------------------------------------------------------------- loading

	function loadStage(name:String)
	{
		stageName = name;
		var file:StageFile = StageData.getStageFile(name);
		stage = file != null ? file : StageData.dummy();
		if (stage.camera_boyfriend == null) stage.camera_boyfriend = [0, 0];
		if (stage.camera_opponent == null) stage.camera_opponent = [0, 0];
		if (stage.camera_girlfriend == null) stage.camera_girlfriend = [0, 0];
		if (stage.camera_speed == null) stage.camera_speed = 1;
		if (stage.stageUI == null || stage.stageUI.length == 0) stage.stageUI = stage.isPixelStage ? 'pixel' : 'normal';
		if (stage.directory == null) stage.directory = '';
		defaultCamZoom = stage.defaultZoom;
		cameraSpeed = stage.camera_speed;
		unsavedTxt.visible = false;

		rebuildScene();
		refreshUI();
	}

	function rebuildScene()
	{
		// tear down everything from the previous stage
		for (obj in stageObjects) { remove(obj, true); obj.destroy(); }
		stageObjects = [];
		for (s in stages) if (s != null) s.destroy();
		stages = [];
		for (grp in [gfGroup, dadGroup, boyfriendGroup]) if (grp != null) { remove(grp, true); grp.destroy(); }
		for (p in pointers) { remove(p, true); p.destroy(); }
		for (m in charMarkers) { remove(m, true); m.destroy(); }
		pointers = [];
		charMarkers = [];

		boyfriendGroup = new FlxSpriteGroup(stage.boyfriend[0], stage.boyfriend[1]);
		dadGroup = new FlxSpriteGroup(stage.opponent[0], stage.opponent[1]);
		gfGroup = new FlxSpriteGroup(stage.girlfriend[0], stage.girlfriend[1]);

		var lastLevel:String = Paths.currentLevel;
		Paths.setCurrentLevel(stage.directory != null && stage.directory.length > 0 ? stage.directory : 'shared');
		var membersBefore:Int = members.length;
		try
		{
			switch (stageName)
			{
				case 'stage': new states.stages.StageWeek1();
				case 'spooky': new states.stages.Spooky();
				case 'philly': new states.stages.Philly();
				case 'limo': new states.stages.Limo();
				case 'mall': new states.stages.Mall();
				case 'mallEvil': new states.stages.MallEvil();
				case 'school': new states.stages.School();
				case 'schoolEvil': new states.stages.SchoolEvil();
				case 'tank': new states.stages.Tank();
				case 'scenerystage': new states.stages.SceneryStage();
				case 'paperworld': new states.stages.Paperworld();
			}
		}
		catch (e:Dynamic)
		{
			trace('Stage editor: hardcoded stage "$stageName" failed in create(): $e');
		}
		for (i in membersBefore...members.length) stageObjects.push(members[i]);

		add(gfGroup);
		add(dadGroup);
		add(boyfriendGroup);

		gf = dad = boyfriend = null;
		if (!stage.hide_girlfriend) gf = makeChar(gfGroup, charNames[2], false, true);
		dad = makeChar(dadGroup, charNames[1], false);
		boyfriend = makeChar(boyfriendGroup, charNames[0], true);

		membersBefore = members.length;
		try stagesFunc(function(s:BaseStage) s.createPost()) catch (e:Dynamic) trace('Stage editor: createPost() failed: $e');
		for (i in membersBefore...members.length) stageObjects.push(members[i]);
		Paths.setCurrentLevel(lastLevel != null ? lastLevel : 'shared');

		// anything the stage dropped onto the HUD cameras shouldn't cover the editor UI
		for (obj in stageObjects)
			if ((obj is FlxSprite)) cast(obj, FlxSprite).cameras = [camGame];

		for (i in 0...3)
		{
			var pointer:FlxSprite = new FlxSprite().loadGraphic(FlxGraphic.fromClass(GraphicCursorCross));
			pointer.setGraphicSize(40, 40);
			pointer.updateHitbox();
			pointer.color = [0xFF66CCFF, 0xFFFF6666, 0xFFFF99DD][i];
			add(pointer);
			pointers.push(pointer);

			var marker:FlxSprite = new FlxSprite().makeGraphic(14, 14, [0xFF66CCFF, 0xFFFF6666, 0xFFFF99DD][i]);
			add(marker);
			charMarkers.push(marker);
		}

		FlxG.camera.zoom = defaultCamZoom;
		focusOn(1);
		FlxG.camera.snapToTarget();
		updateMarkers();
	}

	function makeChar(group:FlxSpriteGroup, name:String, isPlayer:Bool, isGF:Bool = false):Character
	{
		var char:Character = null;
		try
		{
			char = new Character(0, 0, name, isPlayer);
			char.x += char.positionArray[0];
			char.y += char.positionArray[1];
			if (isGF) char.scrollFactor.set(0.95, 0.95);
			char.animation.finishCallback = function(_) char.dance();
			group.add(char);
		}
		catch (e:Dynamic)
		{
			trace('Stage editor: could not load character "$name": $e');
		}
		return char;
	}

	function findStages():Array<String>
	{
		var found:Array<String> = [];
		function scan(dir:String)
		{
			#if sys
			if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return;
			for (file in FileSystem.readDirectory(dir))
				if (file.endsWith('.json'))
				{
					var name:String = file.substr(0, file.length - 5);
					if (!found.contains(name)) found.push(name);
				}
			#end
		}
		scan(Paths.getSharedPath('stages'));
		#if MODS_ALLOWED
		scan(Paths.mods('stages'));
		for (mod in Mods.getModDirectories()) scan(Paths.mods('$mod/stages'));
		#end
		found.sort(function(a, b) return a < b ? -1 : 1);
		return found;
	}

	function findCharacters():Array<String>
	{
		var found:Array<String> = [];
		function scan(dir:String)
		{
			#if sys
			if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return;
			for (file in FileSystem.readDirectory(dir))
				if (file.endsWith('.json'))
				{
					var name:String = file.substr(0, file.length - 5);
					if (!found.contains(name)) found.push(name);
				}
			#end
		}
		scan(Paths.getSharedPath('characters'));
		#if MODS_ALLOWED
		scan(Paths.mods('characters'));
		for (mod in Mods.getModDirectories()) scan(Paths.mods('$mod/characters'));
		#end
		found.sort(function(a, b) return a < b ? -1 : 1);
		return found;
	}

	// ---------------------------------------------------------------- scene helpers

	function charAt(i:Int):Character return [boyfriend, dad, gf][i];
	function groupAt(i:Int):FlxSpriteGroup return [boyfriendGroup, dadGroup, gfGroup][i];
	function posAt(i:Int):Array<Dynamic> return [stage.boyfriend, stage.opponent, stage.girlfriend][i];
	function camAt(i:Int):Array<Float> return [stage.camera_boyfriend, stage.camera_opponent, stage.camera_girlfriend][i];

	/** Where PlayState.moveCamera()/moveCameraSection() would point the camera for this character. */
	function cameraFocus(i:Int):FlxPoint
	{
		var char:Character = charAt(i);
		var offset:Array<Float> = camAt(i);
		if (char == null) return FlxPoint.get(groupAt(i).x, groupAt(i).y);
		var mid:FlxPoint = char.getMidpoint();
		return switch (i)
		{
			case 0: FlxPoint.get(mid.x - 100 - char.cameraPosition[0] + offset[0], mid.y - 100 + char.cameraPosition[1] + offset[1]);
			case 1: FlxPoint.get(mid.x + 150 + char.cameraPosition[0] + offset[0], mid.y - 100 + char.cameraPosition[1] + offset[1]);
			default: FlxPoint.get(mid.x + char.cameraPosition[0] + offset[0], mid.y + char.cameraPosition[1] + offset[1]);
		}
	}

	function focusOn(i:Int)
	{
		var p:FlxPoint = cameraFocus(i);
		camFollow.setPosition(p.x, p.y);
		p.put();
	}

	function updateMarkers()
	{
		for (i in 0...3)
		{
			var grp:FlxSpriteGroup = groupAt(i);
			var visible:Bool = !(i == 2 && stage.hide_girlfriend);
			charMarkers[i].visible = visible;
			pointers[i].visible = visible;
			if (!visible) continue;
			charMarkers[i].setPosition(grp.x - 7, grp.y - 7);
			charMarkers[i].alpha = i == selected ? 1 : 0.5;
			var p:FlxPoint = cameraFocus(i);
			pointers[i].setPosition(p.x - pointers[i].width / 2, p.y - pointers[i].height / 2);
			pointers[i].alpha = i == selected ? 1 : 0.4;
			p.put();
		}
	}

	function applyPosition(i:Int)
	{
		var grp:FlxSpriteGroup = groupAt(i);
		grp.setPosition(posAt(i)[0], posAt(i)[1]);
		updateMarkers();
	}

	// ---------------------------------------------------------------- ui

	function makeUI()
	{
		var tabs = [
			{name: 'Stage', label: 'Stage'},
			{name: 'Positions', label: 'Positions'}
		];
		UI_box = new FlxUITabMenu(null, tabs, true);
		UI_box.cameras = [camOther];
		UI_box.resize(360, 330);
		UI_box.x = FlxG.width - UI_box.width - 10;
		UI_box.y = 30;
		UI_box.scrollFactor.set();
		add(UI_box);

		addStageTab();
		addPositionsTab();
		UI_box.selected_tab_id = 'Stage';
	}

	inline function track(input:FlxUIInputText):FlxUIInputText
	{
		inputs.push(input);
		return input;
	}

	function addStageTab()
	{
		var tab = new FlxUI(null, UI_box);
		tab.name = 'Stage';

		stageDropDown = new FlxUIDropDownMenu(10, 25, FlxUIDropDownMenu.makeStrIdLabelArray(stageList.length > 0 ? stageList : [''], true), function(id:String)
		{
			var pick:String = stageList[Std.parseInt(id)];
			if (pick != null && pick != stageName) loadStage(pick);
		});
		tab.add(new FlxText(10, 8, 0, 'Stage:'));

		var reloadBtn:FlxButton = new FlxButton(180, 22, 'Reload', function() loadStage(stageName));
		var saveBtn:FlxButton = new FlxButton(265, 22, 'Save', saveStage);
		saveBtn.color = FlxColor.LIME;
		saveBtn.label.color = FlxColor.BLACK;
		var newBtn:FlxButton = new FlxButton(265, 52, 'New (dummy)', function()
		{
			stage = StageData.dummy();
			defaultCamZoom = stage.defaultZoom;
			markUnsaved();
			rebuildScene();
			refreshUI();
		});

		directoryInput = track(new FlxUIInputText(10, 70, 160, '', 8));
		tab.add(new FlxText(10, 53, 0, 'Directory (week_assets folder, blank = shared):'));

		zoomStepper = new FlxUINumericStepper(10, 110, 0.05, 0.9, 0.1, 5, 2);
		tab.add(new FlxText(10, 93, 0, 'Default zoom:'));
		camSpeedStepper = new FlxUINumericStepper(110, 110, 0.1, 1, 0.1, 20, 2);
		tab.add(new FlxText(110, 93, 0, 'Camera speed:'));
		uiInput = track(new FlxUIInputText(210, 112, 100, '', 8));
		tab.add(new FlxText(210, 93, 0, 'UI style (normal/pixel/...):'));

		pixelCheck = new FlxUICheckBox(10, 145, null, null, 'Pixel stage', 90);
		pixelCheck.callback = function()
		{
			stage.isPixelStage = pixelCheck.checked;
			markUnsaved();
		};
		hideGFCheck = new FlxUICheckBox(120, 145, null, null, 'Hide Girlfriend', 100);
		hideGFCheck.callback = function()
		{
			stage.hide_girlfriend = hideGFCheck.checked;
			markUnsaved();
			rebuildScene();
		};

		tab.add(new FlxText(10, 175, 0, '--- PREVIEW CHARACTERS (not saved) ---'));
		var labels:Array<String> = ['Boyfriend:', 'Opponent:', 'Girlfriend:'];
		for (i in 0...3)
		{
			var idx:Int = i;
			tab.add(new FlxText(10 + i * 115, 192, 0, labels[i]));
			var dd:FlxUIDropDownMenu = new FlxUIDropDownMenu(10 + i * 115, 210, FlxUIDropDownMenu.makeStrIdLabelArray(charList.length > 0 ? charList : [''], true), function(id:String)
			{
				var pick:String = charList[Std.parseInt(id)];
				if (pick == null || pick == charNames[idx]) return;
				charNames[idx] = pick;
				rebuildScene();
			});
			if (charList.contains(charNames[i])) dd.selectedLabel = charNames[i];
			charDropDowns.push(dd);
		}

		var help:FlxText = new FlxText(10, 245, 340,
			'Click a character to select it, drag to move it.\nArrows nudge (SHIFT x10). 1/2/3 select BF/Dad/GF.\n' +
			'F: camera on selected char. WASD/IJKL pan, Q/E or wheel zoom, R reset zoom.\n' +
			'Crosshairs = where the camera focuses on each character.\nSaves to stages/<name>.json', 8);
		tab.add(help);

		var items:Array<FlxSprite> = [reloadBtn, saveBtn, newBtn, directoryInput, zoomStepper, camSpeedStepper, uiInput, pixelCheck, hideGFCheck];
		for (item in items) tab.add(item);
		var i:Int = charDropDowns.length - 1;
		while (i >= 0) { tab.add(charDropDowns[i]); i--; }
		tab.add(stageDropDown);
		UI_box.addGroup(tab);
	}

	function addPositionsTab()
	{
		var tab = new FlxUI(null, UI_box);
		tab.name = 'Positions';

		var labels:Array<String> = ['Boyfriend', 'Opponent', 'Girlfriend'];
		for (i in 0...3)
		{
			var y:Float = 10 + i * 85;
			var idx:Int = i;
			tab.add(new FlxText(10, y, 0, labels[i] + ' position X / Y:'));
			var px:FlxUINumericStepper = new FlxUINumericStepper(10, y + 17, 10, 0, -9000, 9000, 0);
			var py:FlxUINumericStepper = new FlxUINumericStepper(80, y + 17, 10, 0, -9000, 9000, 0);
			tab.add(new FlxText(170, y, 0, 'Camera offset X / Y:'));
			var cx:FlxUINumericStepper = new FlxUINumericStepper(170, y + 17, 10, 0, -9000, 9000, 0);
			var cy:FlxUINumericStepper = new FlxUINumericStepper(240, y + 17, 10, 0, -9000, 9000, 0);
			posSteppers.push([px, py]);
			camSteppers.push([cx, cy]);
			var focus:FlxButton = new FlxButton(10, y + 45, 'Camera here', function()
			{
				selected = idx;
				focusOn(idx);
				updateMarkers();
				updateInfo();
			});
			var select:FlxButton = new FlxButton(100, y + 45, 'Select', function()
			{
				selected = idx;
				updateMarkers();
				updateInfo();
			});
			var items:Array<FlxSprite> = [px, py, cx, cy, focus, select];
			for (item in items) tab.add(item);
		}

		var resetCam:FlxButton = new FlxButton(190, 265, 'Reset cam offsets', function()
		{
			stage.camera_boyfriend = [0, 0];
			stage.camera_opponent = [0, 0];
			stage.camera_girlfriend = [0, 0];
			markUnsaved();
			refreshUI();
			updateMarkers();
		});
		tab.add(resetCam);
		UI_box.addGroup(tab);
	}

	function refreshUI()
	{
		if (stageList.contains(stageName)) stageDropDown.selectedLabel = stageName;
		directoryInput.text = stage.directory;
		zoomStepper.value = stage.defaultZoom;
		camSpeedStepper.value = stage.camera_speed;
		uiInput.text = stage.stageUI;
		pixelCheck.checked = stage.isPixelStage;
		hideGFCheck.checked = stage.hide_girlfriend;
		for (i in 0...3)
		{
			posSteppers[i][0].value = posAt(i)[0];
			posSteppers[i][1].value = posAt(i)[1];
			camSteppers[i][0].value = camAt(i)[0];
			camSteppers[i][1].value = camAt(i)[1];
		}
		updateInfo();
	}

	function updateInfo()
	{
		var names:Array<String> = ['Boyfriend', 'Opponent', 'Girlfriend'];
		var p:Array<Dynamic> = posAt(selected);
		infoTxt.text = 'STAGE EDITOR\nStage: $stageName   zoom: ${stage.defaultZoom}   UI: ${stage.stageUI}'
			+ '\nSelected: ${names[selected]} (${charNames[selected]}) at ${p[0]}, ${p[1]}'
			+ '\n\nESC: exit   CTRL+S: save';
	}

	function markUnsaved() unsavedTxt.visible = true;

	override function getEvent(id:String, sender:Dynamic, data:Dynamic, ?params:Array<Dynamic>)
	{
		if (id != FlxUIInputText.CHANGE_EVENT && id != FlxUINumericStepper.CHANGE_EVENT) return;

		if (sender is FlxUIInputText)
		{
			var text:String = cast(sender, FlxUIInputText).text;
			if (sender == directoryInput) stage.directory = text;
			else if (sender == uiInput) stage.stageUI = text;
			else return;
			markUnsaved();
			updateInfo();
		}
		else if (sender is FlxUINumericStepper)
		{
			var value:Float = cast(sender, FlxUINumericStepper).value;
			if (sender == zoomStepper)
			{
				stage.defaultZoom = value;
				defaultCamZoom = value;
				FlxG.camera.zoom = value;
			}
			else if (sender == camSpeedStepper)
			{
				stage.camera_speed = value;
				cameraSpeed = value;
			}
			else
			{
				var handled:Bool = false;
				for (i in 0...3)
				{
					if (sender == posSteppers[i][0]) { posAt(i)[0] = value; applyPosition(i); handled = true; }
					else if (sender == posSteppers[i][1]) { posAt(i)[1] = value; applyPosition(i); handled = true; }
					else if (sender == camSteppers[i][0]) { camAt(i)[0] = value; updateMarkers(); handled = true; }
					else if (sender == camSteppers[i][1]) { camAt(i)[1] = value; updateMarkers(); handled = true; }
				}
				if (!handled) return;
			}
			markUnsaved();
			updateInfo();
		}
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
		if (FlxG.keys.pressed.CONTROL && FlxG.keys.justPressed.S) saveStage();

		if (FlxG.keys.justPressed.ONE) { selected = 0; updateMarkers(); updateInfo(); }
		if (FlxG.keys.justPressed.TWO) { selected = 1; updateMarkers(); updateInfo(); }
		if (FlxG.keys.justPressed.THREE && !stage.hide_girlfriend) { selected = 2; updateMarkers(); updateInfo(); }
		if (FlxG.keys.justPressed.F) focusOn(selected);

		var shiftMult:Float = FlxG.keys.pressed.SHIFT ? 4 : 1;
		if (FlxG.keys.pressed.J || FlxG.keys.pressed.A) camFollow.x -= elapsed * 500 * shiftMult / FlxG.camera.zoom;
		if (FlxG.keys.pressed.L || FlxG.keys.pressed.D) camFollow.x += elapsed * 500 * shiftMult / FlxG.camera.zoom;
		if (FlxG.keys.pressed.I || FlxG.keys.pressed.W) camFollow.y -= elapsed * 500 * shiftMult / FlxG.camera.zoom;
		if (FlxG.keys.pressed.K || (FlxG.keys.pressed.S && !FlxG.keys.pressed.CONTROL)) camFollow.y += elapsed * 500 * shiftMult / FlxG.camera.zoom;
		if (FlxG.keys.justPressed.R) FlxG.camera.zoom = defaultCamZoom;
		if (FlxG.keys.pressed.E) FlxG.camera.zoom = Math.min(FlxG.camera.zoom + elapsed * FlxG.camera.zoom, 3);
		if (FlxG.keys.pressed.Q) FlxG.camera.zoom = Math.max(FlxG.camera.zoom - elapsed * FlxG.camera.zoom, 0.1);

		var overUI:Bool = FlxG.mouse.overlaps(UI_box, camOther);
		if (FlxG.mouse.wheel != 0 && !overUI)
			FlxG.camera.zoom = FlxMath.bound(FlxG.camera.zoom + FlxG.mouse.wheel * 0.1 * FlxG.camera.zoom, 0.1, 3);

		// nudge
		var nudge:Float = FlxG.keys.pressed.SHIFT ? 10 : 1;
		var moved:Bool = false;
		var pos:Array<Dynamic> = posAt(selected);
		if (FlxG.keys.justPressed.LEFT) { pos[0] -= nudge; moved = true; }
		if (FlxG.keys.justPressed.RIGHT) { pos[0] += nudge; moved = true; }
		if (FlxG.keys.justPressed.UP) { pos[1] -= nudge; moved = true; }
		if (FlxG.keys.justPressed.DOWN) { pos[1] += nudge; moved = true; }
		if (moved)
		{
			posSteppers[selected][0].value = pos[0];
			posSteppers[selected][1].value = pos[1];
			applyPosition(selected);
			markUnsaved();
			updateInfo();
		}

		// drag
		if (!overUI)
		{
			var mouse:FlxPoint = FlxG.mouse.getWorldPosition(camGame);
			if (FlxG.mouse.justPressed)
			{
				var hit:Int = -1;
				for (i in [0, 1, 2])
				{
					if (i == 2 && stage.hide_girlfriend) continue;
					var char:Character = charAt(i);
					if (char != null && char.overlapsPoint(mouse, true, camGame)) { hit = i; break; }
					if (charMarkers[i].overlapsPoint(mouse, true, camGame)) { hit = i; break; }
				}
				if (hit >= 0)
				{
					selected = hit;
					var grp:FlxSpriteGroup = groupAt(hit);
					dragOffset.set(mouse.x - grp.x, mouse.y - grp.y);
					dragging = true;
					updateMarkers();
					updateInfo();
				}
			}
			if (dragging && FlxG.mouse.pressed)
			{
				var p:Array<Dynamic> = posAt(selected);
				p[0] = Math.round(mouse.x - dragOffset.x);
				p[1] = Math.round(mouse.y - dragOffset.y);
				posSteppers[selected][0].value = p[0];
				posSteppers[selected][1].value = p[1];
				applyPosition(selected);
				markUnsaved();
				updateInfo();
			}
			mouse.put();
		}
		if (FlxG.mouse.justReleased) dragging = false;
	}

	// ---------------------------------------------------------------- save

	var _file:FileReference;
	function saveStage()
	{
		if (_file != null) return;
		var json:Dynamic = {
			directory: stage.directory,
			defaultZoom: stage.defaultZoom,
			isPixelStage: stage.isPixelStage,
			stageUI: stage.stageUI,
			boyfriend: stage.boyfriend,
			girlfriend: stage.girlfriend,
			opponent: stage.opponent,
			hide_girlfriend: stage.hide_girlfriend,
			camera_boyfriend: stage.camera_boyfriend,
			camera_opponent: stage.camera_opponent,
			camera_girlfriend: stage.camera_girlfriend,
			camera_speed: stage.camera_speed
		};
		var text:String = haxe.Json.stringify(json, '\t');
		_file = new FileReference();
		_file.addEventListener(#if desktop Event.SELECT #else Event.COMPLETE #end, onSaveComplete);
		_file.addEventListener(Event.CANCEL, onSaveCancel);
		_file.addEventListener(IOErrorEvent.IO_ERROR, onSaveError);
		_file.save(text, '$stageName.json');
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
		unsavedTxt.visible = false;
		FlxG.log.notice('Saved $stageName.json');
	}

	function onSaveCancel(_):Void clearFileListeners();

	function onSaveError(_):Void
	{
		clearFileListeners();
		FlxG.log.error('Problem saving stage file');
	}

	override function destroy()
	{
		dragOffset.put();
		super.destroy();
	}
}
