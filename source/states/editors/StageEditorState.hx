package states.editors;

import flixel.util.FlxSpriteUtil;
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
import haxe.ui.containers.menus.MenuBar;
import haxe.ui.containers.menus.MenuItem;
import openfl.net.FileReference;
import openfl.events.Event;
import openfl.events.IOErrorEvent;

import backend.EditorHistory;
import backend.EditorUI;
import backend.Song;
import backend.StageData;
import backend.StagePreviewState;
import objects.Character;

/**
 * Edits `stages/<name>.json`: character positions, camera offsets, zoom, UI style etc.
 * Hardcoded stages (states.stages.*) are loaded behind the characters so you see exactly
 * how it'll look in-game.
 *
 *  - left-drag a character to move it, left-drag a camera crosshair to move its camera offset
 *  - middle/right-drag or WASD to pan, wheel to zoom, F to focus the selected character
 *  - every edit is undoable (CTRL+Z / CTRL+Y), saving writes straight to the stage file
 */
class StageEditorState extends StagePreviewState
{
	static inline var PANEL_WIDTH:Int = 330;

	var stageList:Array<String> = [];
	var charList:Array<String> = [];
	var selected:Int = 1; // 0 bf, 1 dad, 2 gf

	var history:EditorHistory = new EditorHistory();
	var unsaved:Bool = false;
	var updatingUI:Bool = false;

	// scene gizmos
	var selectionBox:FlxSprite;
	var camFrame:FlxSprite;
	var pointers:Array<FlxSprite> = [];
	var charMarkers:Array<FlxSprite> = [];
	var showFrame:Bool = true;
	var editorZoom:Float = 0.5;
	var editorScroll:FlxPoint = FlxPoint.get();

	// input state
	var dragMode:Int = 0; // 0 none, 1 character, 2 camera offset
	var dragOffset:FlxPoint = FlxPoint.get();
	var dragStartValue:Array<Float> = [0, 0];
	var panning:Bool = false;
	var panStart:FlxPoint = FlxPoint.get();
	var panMouse:FlxPoint = FlxPoint.get();

	// ui
	var root:Absolute;
	var menubar:MenuBar;
	var panel:VBox;
	var infoLabel:Label;
	var unsavedLabel:Label;
	var stageDropdown:DropDown;
	var directoryField:TextField;
	var uiField:TextField;
	var zoomStepper:NumberStepper;
	var speedStepper:NumberStepper;
	var pixelCheck:CheckBox;
	var hideGFCheck:CheckBox;
	var charDropdowns:Array<DropDown> = [];
	var selectedDropdown:DropDown;
	var posX:NumberStepper;
	var posY:NumberStepper;
	var camX:NumberStepper;
	var camY:NumberStepper;
	var undoItem:MenuItem;
	var redoItem:MenuItem;

	public function new(?stageName:String)
	{
		this.stageName = stageName;
		super();
	}

	override function get_songName():String return 'stage-editor';

	override function create()
	{
		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Stage Editor", null);
		#end
		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		EditorUI.init();

		setupScene();
		persistentUpdate = true;

		if (PlayState.SONG == null)
			try PlayState.SONG = Song.loadFromJson('tutorial', 'tutorial') catch (e:Dynamic) {}

		stageList = StagePreviewState.findStages();
		charList = StagePreviewState.findCharacters();
		if (stageName == null) stageName = stageList.contains('stage') ? 'stage' : (stageList.length > 0 ? stageList[0] : 'stage');

		buildGizmos();
		buildUI();
		history.onChange = refreshHistoryUI;
		loadStage(stageName);
		refreshHistoryUI();

		FlxG.mouse.visible = true;
		super.create();
	}

	// ---------------------------------------------------------------- loading

	function loadStage(name:String)
	{
		loadStageFile(name);
		unsaved = false;
		history.clear();
		rebuildScene();
		resetView();
		refreshUI();
	}

	override function rebuildScene()
	{
		super.rebuildScene();
		// gizmos live above the stage: re-add them so they stay on top
		for (p in pointers) { remove(p, true); add(p); }
		for (m in charMarkers) { remove(m, true); add(m); }
		remove(camFrame, true); add(camFrame);
		remove(selectionBox, true); add(selectionBox);
		updateGizmos();
	}

	function buildGizmos()
	{
		for (i in 0...3)
		{
			var pointer:FlxSprite = new FlxSprite().makeGraphic(28, 28, FlxColor.TRANSPARENT, true);
			FlxSpriteUtil.drawLine(pointer, 0, 14, 28, 14, {thickness: 3, color: StagePreviewState.CHAR_COLORS[i]});
			FlxSpriteUtil.drawLine(pointer, 14, 0, 14, 28, {thickness: 3, color: StagePreviewState.CHAR_COLORS[i]});
			FlxSpriteUtil.drawCircle(pointer, 14, 14, 10, FlxColor.TRANSPARENT, {thickness: 2, color: StagePreviewState.CHAR_COLORS[i]});
			pointer.cameras = [camGame];
			add(pointer);
			pointers.push(pointer);

			var marker:FlxSprite = new FlxSprite().makeGraphic(14, 14, StagePreviewState.CHAR_COLORS[i], true);
			marker.cameras = [camGame];
			add(marker);
			charMarkers.push(marker);
		}

		camFrame = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.TRANSPARENT, true);
		FlxSpriteUtil.drawRect(camFrame, 0, 0, FlxG.width, FlxG.height, FlxColor.TRANSPARENT, {thickness: 5, color: 0xFFFFD866});
		camFrame.cameras = [camGame];
		add(camFrame);

		selectionBox = new FlxSprite().makeGraphic(1, 1, 0x00000000, true);
		selectionBox.cameras = [camGame];
		add(selectionBox);
	}

	function updateGizmos()
	{
		for (i in 0...3)
		{
			var visible:Bool = charVisible(i);
			charMarkers[i].visible = visible;
			pointers[i].visible = visible;
			if (!visible) continue;
			var grp:FlxSpriteGroup = groupAt(i);
			charMarkers[i].setPosition(grp.x - 7, grp.y - 7);
			charMarkers[i].alpha = i == selected ? 1 : 0.5;
			var p:FlxPoint = cameraFocus(i);
			pointers[i].setPosition(p.x - 14, p.y - 14);
			pointers[i].alpha = i == selected ? 1 : 0.45;
			p.put();
		}

		// gameplay camera frame around the selected character's focus point
		camFrame.visible = showFrame && charVisible(selected);
		if (camFrame.visible)
		{
			var scale:Float = 1 / Math.max(0.05, stage.defaultZoom);
			camFrame.scale.set(scale, scale);
			camFrame.updateHitbox();
			var p:FlxPoint = cameraFocus(selected);
			camFrame.setPosition(p.x - camFrame.width / 2, p.y - camFrame.height / 2);
			p.put();
		}

		// outline around the selected character
		var char:Character = charAt(selected);
		selectionBox.visible = char != null && charVisible(selected);
		if (selectionBox.visible)
		{
			var w:Int = Std.int(Math.max(2, char.width));
			var h:Int = Std.int(Math.max(2, char.height));
			if (selectionBox.frameWidth != w || selectionBox.frameHeight != h)
			{
				selectionBox.makeGraphic(w, h, FlxColor.TRANSPARENT, true);
				FlxSpriteUtil.drawRect(selectionBox, 0, 0, w, h, FlxColor.TRANSPARENT, {thickness: 3, color: StagePreviewState.CHAR_COLORS[selected]});
			}
			selectionBox.setPosition(char.x, char.y);
		}
	}

	// ---------------------------------------------------------------- ui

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
		scroll.height = FlxG.height - EditorUI.MENUBAR_HEIGHT - 16;
		scroll.styleString = 'background-color: #00000000; border-size: 0;';
		panel = EditorUI.panel('STAGE EDITOR', PANEL_WIDTH - 12);
		scroll.addComponent(panel);
		root.addComponent(scroll);

		infoLabel = EditorUI.label('', 'editor-hint');
		infoLabel.percentWidth = 100;
		panel.addComponent(infoLabel);
		unsavedLabel = EditorUI.label('', 'editor-unsaved');
		panel.addComponent(unsavedLabel);

		// --- stage
		EditorUI.sectionTitle(panel, 'STAGE');
		stageDropdown = EditorUI.dropdown(stageList.length > 0 ? stageList : ['stage'], 0, function(i:Int)
		{
			if (updatingUI) return;
			var pick:String = stageList[i];
			if (pick != null && pick != stageName) confirmDiscard(function() loadStage(pick));
		}, 190);
		EditorUI.row(panel, 'Stage:', stageDropdown, 90);
		directoryField = EditorUI.textfield('', function(t:String) if (!updatingUI) setField('directory', stage.directory, t, 'Directory'), 'blank = shared', 190);
		EditorUI.row(panel, 'Directory:', directoryField, 90);
		uiField = EditorUI.textfield('', function(t:String) if (!updatingUI) setField('stageUI', stage.stageUI, t, 'UI style'), 'normal / pixel', 190);
		EditorUI.row(panel, 'UI style:', uiField, 90);
		var zoomRow:HBox = EditorUI.hbox(panel);
		zoomRow.addComponent(EditorUI.label('Zoom / Cam speed:'));
		zoomStepper = EditorUI.stepper(0.9, 0.05, 0.1, 5, 2, function(v:Float)
		{
			if (updatingUI) return;
			history.setValue('Default zoom', stage.defaultZoom, v, function(z:Float)
			{
				stage.defaultZoom = z;
				defaultCamZoom = z;
				markUnsaved();
			}, 'zoom');
		}, 80);
		speedStepper = EditorUI.stepper(1, 0.1, 0.1, 20, 2, function(v:Float)
		{
			if (updatingUI) return;
			history.setValue('Camera speed', stage.camera_speed, v, function(s:Float)
			{
				stage.camera_speed = s;
				cameraSpeed = s;
				markUnsaved();
			}, 'speed');
		}, 80);
		zoomRow.addComponent(zoomStepper);
		zoomRow.addComponent(speedStepper);
		var checkRow:HBox = EditorUI.hbox(panel);
		pixelCheck = EditorUI.checkbox('Pixel stage', false, function(on:Bool) if (!updatingUI) history.setValue('Pixel stage', stage.isPixelStage, on, function(v:Bool) { stage.isPixelStage = v; markUnsaved(); }));
		hideGFCheck = EditorUI.checkbox('Hide Girlfriend', false, function(on:Bool) if (!updatingUI) history.setValue('Hide girlfriend', stage.hide_girlfriend, on, function(v:Bool) { stage.hide_girlfriend = v; markUnsaved(); rebuildScene(); }));
		checkRow.addComponent(pixelCheck);
		checkRow.addComponent(hideGFCheck);

		// --- preview characters
		EditorUI.sectionTitle(panel, 'PREVIEW CHARACTERS  (not saved)');
		for (i in 0...3)
		{
			var idx:Int = i;
			var dd:DropDown = EditorUI.dropdown(charList.length > 0 ? charList : ['bf'], FlxMath.maxInt(0, charList.indexOf(charNames[i])), function(k:Int)
			{
				if (updatingUI) return;
				var pick:String = charList[k];
				if (pick == null || pick == charNames[idx]) return;
				charNames[idx] = pick;
				rebuildScene();
				refreshUI();
			}, 190);
			charDropdowns.push(dd);
			EditorUI.row(panel, StagePreviewState.CHAR_LABELS[i] + ':', dd, 90);
		}

		// --- selected character
		EditorUI.sectionTitle(panel, 'SELECTED CHARACTER');
		selectedDropdown = EditorUI.dropdown(StagePreviewState.CHAR_LABELS, selected, function(i:Int) { if (!updatingUI) select(i); }, 190);
		EditorUI.row(panel, 'Selected:', selectedDropdown, 90);
		var posRow:HBox = EditorUI.hbox(panel);
		posRow.addComponent(EditorUI.label('Position X / Y:'));
		posX = EditorUI.stepper(0, 10, -99999, 99999, 0, function(v:Float) if (!updatingUI) setPosition(selected, v, posY.pos, 'pos-$selected'), 80);
		posY = EditorUI.stepper(0, 10, -99999, 99999, 0, function(v:Float) if (!updatingUI) setPosition(selected, posX.pos, v, 'pos-$selected'), 80);
		posRow.addComponent(posX);
		posRow.addComponent(posY);
		var camRow:HBox = EditorUI.hbox(panel);
		camRow.addComponent(EditorUI.label('Camera off. X / Y:'));
		camX = EditorUI.stepper(0, 10, -99999, 99999, 0, function(v:Float) if (!updatingUI) setCamOffset(selected, v, camY.pos, 'cam-$selected'), 80);
		camY = EditorUI.stepper(0, 10, -99999, 99999, 0, function(v:Float) if (!updatingUI) setCamOffset(selected, camX.pos, v, 'cam-$selected'), 80);
		camRow.addComponent(camX);
		camRow.addComponent(camY);
		var btnRow:HBox = EditorUI.hbox(panel);
		btnRow.addComponent(EditorUI.button('Focus (F)', function() focusOn(selected)));
		btnRow.addComponent(EditorUI.button('Reset cam offset', function() setCamOffset(selected, 0, 0)));

		EditorUI.sectionTitle(panel, 'CONTROLS');
		EditorUI.hint(panel, 'Drag a character to move it, drag a crosshair to move its camera offset.\n'
			+ 'Arrows nudge (SHIFT x10)   1/2/3 select BF/Dad/GF   F focus\n'
			+ 'Middle/right drag or WASD pan   wheel zoom   R reset view\n'
			+ 'CTRL+Z / CTRL+Y undo/redo   CTRL+S save   ESC exit');

		add(root);
		EditorUI.notificationHost = root;
		updatingUI = false;
	}

	function buildMenus()
	{
		var file = EditorUI.menu(menubar, 'File');
		EditorUI.menuItem(file, 'new', 'New stage (dummy)', null, function() confirmDiscard(function()
		{
			stage = StageData.dummy();
			stageName = 'newStage';
			defaultCamZoom = stage.defaultZoom;
			cameraSpeed = stage.camera_speed;
			history.clear();
			unsaved = true;
			rebuildScene();
			resetView();
			refreshUI();
		}));
		EditorUI.menuItem(file, 'reload', 'Reload from disk', null, function() confirmDiscard(function() loadStage(stageName)));
		EditorUI.menuSeparator(file);
		EditorUI.menuItem(file, 'save', 'Save', 'Ctrl+S', saveStage);
		EditorUI.menuItem(file, 'saveas', 'Save as...', null, saveStageAs);
		EditorUI.menuSeparator(file);
		EditorUI.menuItem(file, 'exit', 'Exit to editors menu', 'Esc', requestExit);

		var edit = EditorUI.menu(menubar, 'Edit');
		undoItem = EditorUI.menuItem(edit, 'undo', 'Undo', 'Ctrl+Z', function() history.undo());
		redoItem = EditorUI.menuItem(edit, 'redo', 'Redo', 'Ctrl+Y', function() history.redo());
		EditorUI.menuSeparator(edit);
		EditorUI.menuItem(edit, 'resetcams', 'Reset all camera offsets', null, function()
		{
			var before:Array<Array<Float>> = [stage.camera_boyfriend.copy(), stage.camera_opponent.copy(), stage.camera_girlfriend.copy()];
			history.setValue('Reset camera offsets', before, [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0]], function(v:Array<Array<Float>>)
			{
				for (i in 0...3) { camOffsetAt(i)[0] = v[i][0]; camOffsetAt(i)[1] = v[i][1]; }
				markUnsaved();
			});
		});

		var view = EditorUI.menu(menubar, 'View');
		EditorUI.menuCheck(view, 'frame', 'Show gameplay camera frame', true, function(v:Bool) showFrame = v);
		EditorUI.menuCheck(view, 'grid', 'Show grid', true, function(v:Bool) grid.visible = v);
		EditorUI.menuSeparator(view);
		EditorUI.menuItem(view, 'focus', 'Focus selected character', 'F', function() focusOn(selected));
		EditorUI.menuItem(view, 'reset', 'Reset view', 'R', resetView);
	}

	function refreshHistoryUI()
	{
		undoItem.text = history.canUndo ? 'Undo ${history.undoName}' : 'Undo';
		redoItem.text = history.canRedo ? 'Redo ${history.redoName}' : 'Redo';
		undoItem.disabled = !history.canUndo;
		redoItem.disabled = !history.canRedo;
	}

	function refreshUI()
	{
		if (panel == null) return;
		updatingUI = true;
		if (stageList.contains(stageName)) stageDropdown.selectedIndex = stageList.indexOf(stageName);
		directoryField.text = stage.directory;
		uiField.text = stage.stageUI;
		zoomStepper.pos = stage.defaultZoom;
		speedStepper.pos = stage.camera_speed;
		pixelCheck.selected = stage.isPixelStage;
		hideGFCheck.selected = stage.hide_girlfriend;
		for (i in 0...3)
		{
			var idx:Int = charList.indexOf(charNames[i]);
			if (idx >= 0) charDropdowns[i].selectedIndex = idx;
		}
		selectedDropdown.selectedIndex = selected;
		posX.pos = posAt(selected)[0];
		posY.pos = posAt(selected)[1];
		camX.pos = camOffsetAt(selected)[0];
		camY.pos = camOffsetAt(selected)[1];
		updatingUI = false;

		var p:Array<Dynamic> = posAt(selected);
		infoLabel.text = 'Stage: $stageName   zoom ${stage.defaultZoom}   UI ${stage.stageUI}\n'
			+ 'Selected: ${StagePreviewState.CHAR_LABELS[selected]} (${charNames[selected]}) at ${p[0]}, ${p[1]}\n'
			+ 'File: ${StagePreviewState.stageFilePath(stageName)}';
		unsavedLabel.text = unsaved ? 'UNSAVED CHANGES' : '';
		updateGizmos();
	}

	function markUnsaved()
	{
		unsaved = true;
		refreshUI();
	}

	function confirmDiscard(action:Void->Void)
	{
		if (!unsaved) { action(); return; }
		EditorUI.confirm('Discard unsaved changes to "$stageName"?', 'Unsaved changes', action);
	}

	// ---------------------------------------------------------------- edits

	function setField(field:String, before:String, after:String, label:String)
	{
		history.setValue(label, before, after, function(v:String)
		{
			Reflect.setField(stage, field, v);
			markUnsaved();
		}, 'field-$field');
	}

	function setPosition(i:Int, x:Float, y:Float, ?mergeKey:String)
	{
		var arr:Array<Dynamic> = posAt(i);
		var before:Array<Float> = [arr[0], arr[1]];
		history.setValue('${StagePreviewState.CHAR_LABELS[i]} position', before, [x, y], function(v:Array<Float>)
		{
			arr[0] = v[0];
			arr[1] = v[1];
			applyPosition(i);
			markUnsaved();
		}, mergeKey);
	}

	function setCamOffset(i:Int, x:Float, y:Float, ?mergeKey:String)
	{
		var arr:Array<Float> = camOffsetAt(i);
		var before:Array<Float> = [arr[0], arr[1]];
		history.setValue('${StagePreviewState.CHAR_LABELS[i]} camera offset', before, [x, y], function(v:Array<Float>)
		{
			arr[0] = v[0];
			arr[1] = v[1];
			markUnsaved();
		}, mergeKey);
	}

	function select(i:Int)
	{
		if (!charVisible(i)) return;
		selected = i;
		refreshUI();
	}

	function focusOn(i:Int)
	{
		var p:FlxPoint = cameraFocus(i);
		editorScroll.copyFrom(p);
		p.put();
	}

	function resetView()
	{
		editorZoom = Math.min(stage.defaultZoom * 0.6, 0.6);
		FlxG.camera.zoom = editorZoom;
		focusOn(selected);
		camFollow.setPosition(editorScroll.x, editorScroll.y);
		FlxG.camera.snapToTarget();
	}

	// ---------------------------------------------------------------- input

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		camFollow.setPosition(editorScroll.x, editorScroll.y);
		FlxG.camera.zoom = editorZoom;

		var typing:Bool = EditorUI.isTyping();
		ClientPrefs.toggleVolumeKeys(!typing);
		if (!typing) handleKeys(elapsed);
		handleMouse();
		updateGizmos();
	}

	function handleKeys(elapsed:Float)
	{
		var ctrl:Bool = FlxG.keys.pressed.CONTROL;
		if (FlxG.keys.justPressed.ESCAPE) { requestExit(); return; }
		if (ctrl && FlxG.keys.justPressed.S) saveStage();
		if (ctrl && FlxG.keys.justPressed.Z) history.undo();
		if (ctrl && (FlxG.keys.justPressed.Y || (FlxG.keys.pressed.SHIFT && FlxG.keys.justPressed.Z))) history.redo();

		if (FlxG.keys.justPressed.ONE) select(0);
		if (FlxG.keys.justPressed.TWO) select(1);
		if (FlxG.keys.justPressed.THREE) select(2);
		if (FlxG.keys.justPressed.F) focusOn(selected);
		if (FlxG.keys.justPressed.R) resetView();

		var shiftMult:Float = FlxG.keys.pressed.SHIFT ? 4 : 1;
		var pan:Float = elapsed * 600 * shiftMult / FlxG.camera.zoom;
		if (FlxG.keys.pressed.A) editorScroll.x -= pan;
		if (FlxG.keys.pressed.D) editorScroll.x += pan;
		if (FlxG.keys.pressed.W) editorScroll.y -= pan;
		if (FlxG.keys.pressed.S && !ctrl) editorScroll.y += pan;
		if (FlxG.keys.pressed.E) editorZoom = Math.min(editorZoom + elapsed * editorZoom, 3);
		if (FlxG.keys.pressed.Q) editorZoom = Math.max(editorZoom - elapsed * editorZoom, 0.05);

		// nudge selected character
		var nudge:Float = FlxG.keys.pressed.SHIFT ? 10 : 1;
		var pos:Array<Dynamic> = posAt(selected);
		var nx:Float = pos[0], ny:Float = pos[1];
		if (FlxG.keys.justPressed.LEFT) nx -= nudge;
		if (FlxG.keys.justPressed.RIGHT) nx += nudge;
		if (FlxG.keys.justPressed.UP) ny -= nudge;
		if (FlxG.keys.justPressed.DOWN) ny += nudge;
		if (nx != pos[0] || ny != pos[1]) setPosition(selected, nx, ny, 'nudge-$selected');
	}

	function handleMouse()
	{
		if (EditorUI.isMouseOverUI(camHUD) && dragMode == 0 && !panning) return;

		if (FlxG.mouse.wheel != 0 && dragMode == 0)
			editorZoom = FlxMath.bound(editorZoom * (1 + FlxG.mouse.wheel * 0.1), 0.05, 3);

		// pan
		if (FlxG.mouse.justPressedMiddle || FlxG.mouse.justPressedRight)
		{
			panning = true;
			var sp:FlxPoint = FlxG.mouse.getScreenPosition(camHUD);
			panMouse.copyFrom(sp);
			sp.put();
			panStart.copyFrom(editorScroll);
		}
		if (panning)
		{
			var sp:FlxPoint = FlxG.mouse.getScreenPosition(camHUD);
			editorScroll.set(panStart.x - (sp.x - panMouse.x) / editorZoom, panStart.y - (sp.y - panMouse.y) / editorZoom);
			sp.put();
			if (FlxG.mouse.justReleasedMiddle || FlxG.mouse.justReleasedRight) panning = false;
			return;
		}

		var mouse:FlxPoint = FlxG.mouse.getWorldPosition(camGame);
		if (FlxG.mouse.justPressed)
		{
			// camera crosshairs first (small), then characters
			var hit:Int = -1;
			for (i in [selected, 0, 1, 2])
			{
				if (!charVisible(i)) continue;
				var p:FlxPoint = cameraFocus(i);
				var r:Float = 18 / FlxG.camera.zoom;
				var over:Bool = Math.abs(mouse.x - p.x) <= r && Math.abs(mouse.y - p.y) <= r;
				p.put();
				if (over) { hit = i; break; }
			}
			if (hit >= 0)
			{
				select(hit);
				dragMode = 2;
				dragOffset.copyFrom(mouse);
				dragStartValue = [camOffsetAt(hit)[0], camOffsetAt(hit)[1]];
			}
			else
			{
				for (i in [selected, 0, 1, 2])
				{
					if (!charVisible(i)) continue;
					var char:Character = charAt(i);
					if (char.overlapsPoint(mouse, true, camGame) || charMarkers[i].overlapsPoint(mouse, true, camGame)) { hit = i; break; }
				}
				if (hit >= 0)
				{
					select(hit);
					var grp:FlxSpriteGroup = groupAt(hit);
					dragOffset.set(mouse.x - grp.x, mouse.y - grp.y);
					dragMode = 1;
				}
			}
		}

		if (dragMode == 1 && FlxG.mouse.pressed)
			setPosition(selected, Math.round(mouse.x - dragOffset.x), Math.round(mouse.y - dragOffset.y), 'drag-$selected');
		else if (dragMode == 2 && FlxG.mouse.pressed)
			setCamOffset(selected, Math.round(dragStartValue[0] + mouse.x - dragOffset.x), Math.round(dragStartValue[1] + mouse.y - dragOffset.y), 'dragcam-$selected');

		if (FlxG.mouse.justReleased && dragMode != 0)
		{
			dragMode = 0;
			history.breakMerge();
		}
		mouse.put();
	}

	// ---------------------------------------------------------------- save

	function buildJson():String
	{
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
		return Json.stringify(json, '\t');
	}

	function saveStage()
	{
		var path:String = StagePreviewState.stageFilePath(stageName);
		try
		{
			File.saveContent(path, buildJson());
			unsaved = false;
			if (!stageList.contains(stageName))
			{
				stageList.push(stageName);
				stageList.sort(function(a, b) return a < b ? -1 : 1);
				EditorUI.setDropdownItems(stageDropdown, stageList, stageList.indexOf(stageName));
			}
			refreshUI();
			EditorUI.notify('Saved $path');
		}
		catch (e:Dynamic)
		{
			EditorUI.notify('Could not write $path: $e', true);
			saveStageAs();
		}
	}

	var _file:FileReference;
	function saveStageAs()
	{
		if (_file != null) return;
		_file = new FileReference();
		_file.addEventListener(#if desktop Event.SELECT #else Event.COMPLETE #end, onSaveComplete);
		_file.addEventListener(Event.CANCEL, onSaveCancel);
		_file.addEventListener(IOErrorEvent.IO_ERROR, onSaveError);
		_file.save(buildJson(), '$stageName.json');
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
		unsaved = false;
		refreshUI();
		EditorUI.notify('Saved $stageName.json');
	}

	function onSaveCancel(_):Void clearFileListeners();

	function onSaveError(_):Void
	{
		clearFileListeners();
		EditorUI.notify('Problem saving stage file', true);
	}

	function requestExit()
	{
		confirmDiscard(function()
		{
			FlxG.sound.playMusic(Paths.music('freakyMenu'));
			MusicBeatState.switchState(new MasterEditorMenu());
		});
	}

	override function destroy()
	{
		EditorUI.notificationHost = null;
		dragOffset.put();
		editorScroll.put();
		panStart.put();
		panMouse.put();
		super.destroy();
	}
}
