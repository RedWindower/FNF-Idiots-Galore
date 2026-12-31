package backend;

import flixel.FlxObject;
import flixel.addons.display.FlxBackdrop;
import flixel.addons.display.FlxGridOverlay;

import backend.StageData;
import objects.Character;

/**
 * Base for editors that show a stage with the three characters on it (Stage & Camera editors).
 *
 * Hardcoded stages (states.stages.*) reach the game through `game.*` with PlayState's field
 * names, so this class exposes the same names. Character index convention: 0 = BF, 1 = Dad, 2 = GF.
 */
class StagePreviewState extends MusicBeatState
{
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
	public var paused:Bool = false;
	public var inCutscene:Bool = false;
	public var canPause:Bool = true;
	public var startCallback:Void->Void;
	public var endCallback:Void->Void;
	public var songName(get, never):String;
	public var isPixelStage(get, never):Bool;

	public var boyfriendCameraOffset:Array<Float> = [0, 0];
	public var opponentCameraOffset:Array<Float> = [0, 0];
	public var girlfriendCameraOffset:Array<Float> = [0, 0];

	public var stageName:String;
	public var stage:StageFile;
	public var charNames:Array<String> = ['bf', 'dad', 'gf'];

	public static final CHAR_COLORS:Array<FlxColor> = [0xFF66CCFF, 0xFFFF6666, 0xFFFF99DD];
	public static final CHAR_LABELS:Array<String> = ['Boyfriend', 'Opponent', 'Girlfriend'];

	var stageObjects:Array<flixel.FlxBasic> = [];
	var grid:FlxBackdrop;

	function get_songName():String return 'editor';
	function get_isPixelStage():Bool return stage != null && stage.isPixelStage;

	// ---------------------------------------------------------------- setup

	/** camGame (default draw target), transparent camHUD/camOther, camFollow + grid. */
	function setupScene():Void
	{
		camGame = initPsychCamera();
		camHUD = new FlxCamera();
		camHUD.bgColor.alpha = 0;
		camOther = new FlxCamera();
		camOther.bgColor.alpha = 0;
		FlxG.cameras.add(camHUD, false);
		FlxG.cameras.add(camOther, false);

		grid = new FlxBackdrop(FlxGridOverlay.createGrid(100, 100, 200, 200, true, 0x22FFFFFF, 0x0));
		grid.cameras = [camGame];
		add(grid);

		camFollow = new FlxObject(0, 0, 1, 1);
		add(camFollow);
		FlxG.camera.follow(camFollow, LOCKON, 1);
	}

	/** Loads `stages/<name>.json` (dummy if missing) and normalises the optional fields. */
	function loadStageFile(name:String):Bool
	{
		stageName = name;
		var file:StageFile = StageData.getStageFile(name);
		var found:Bool = file != null;
		stage = found ? file : StageData.dummy();
		if (stage.camera_boyfriend == null) stage.camera_boyfriend = [0, 0];
		if (stage.camera_opponent == null) stage.camera_opponent = [0, 0];
		if (stage.camera_girlfriend == null) stage.camera_girlfriend = [0, 0];
		if (stage.camera_speed == null) stage.camera_speed = 1;
		if (stage.stageUI == null || stage.stageUI.length == 0) stage.stageUI = stage.isPixelStage ? 'pixel' : 'normal';
		if (stage.directory == null) stage.directory = '';
		defaultCamZoom = stage.defaultZoom;
		cameraSpeed = stage.camera_speed;
		boyfriendCameraOffset = stage.camera_boyfriend;
		opponentCameraOffset = stage.camera_opponent;
		girlfriendCameraOffset = stage.camera_girlfriend;
		return found;
	}

	/** Tears down and recreates the hardcoded stage + the three characters. */
	function rebuildScene():Void
	{
		for (obj in stageObjects) { remove(obj, true); obj.destroy(); }
		stageObjects = [];
		for (s in stages) if (s != null) s.destroy();
		stages = [];
		for (grp in [gfGroup, dadGroup, boyfriendGroup]) if (grp != null) { remove(grp, true); grp.destroy(); }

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
			trace('Stage preview: hardcoded stage "$stageName" failed in create(): $e');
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
		try stagesFunc(function(s:BaseStage) s.createPost()) catch (e:Dynamic) trace('Stage preview: createPost() failed: $e');
		for (i in membersBefore...members.length) stageObjects.push(members[i]);
		Paths.setCurrentLevel(lastLevel != null ? lastLevel : 'shared');

		// anything the stage dropped onto the HUD cameras shouldn't cover the editor UI
		for (obj in stageObjects)
			if ((obj is FlxSprite)) cast(obj, FlxSprite).cameras = [camGame];
		for (grp in [gfGroup, dadGroup, boyfriendGroup]) grp.cameras = [camGame];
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
			trace('Stage preview: could not load character "$name": $e');
		}
		return char;
	}

	// ---------------------------------------------------------------- lookups

	public function charAt(i:Int):Character return [boyfriend, dad, gf][i];
	public function groupAt(i:Int):FlxSpriteGroup return [boyfriendGroup, dadGroup, gfGroup][i];
	public function posAt(i:Int):Array<Dynamic> return [stage.boyfriend, stage.opponent, stage.girlfriend][i];
	public function camOffsetAt(i:Int):Array<Float> return [stage.camera_boyfriend, stage.camera_opponent, stage.camera_girlfriend][i];
	public function charVisible(i:Int):Bool return !(i == 2 && stage.hide_girlfriend) && charAt(i) != null;

	/** Where PlayState.moveCamera()/moveCameraSection() points the camera for this character. */
	public function cameraFocus(i:Int):FlxPoint
	{
		var char:Character = charAt(i);
		var offset:Array<Float> = camOffsetAt(i);
		if (char == null) return FlxPoint.get(groupAt(i).x, groupAt(i).y);
		var mid:FlxPoint = char.getMidpoint();
		var p:FlxPoint = switch (i)
		{
			case 0: FlxPoint.get(mid.x - 100 - char.cameraPosition[0] + offset[0], mid.y - 100 + char.cameraPosition[1] + offset[1]);
			case 1: FlxPoint.get(mid.x + 150 + char.cameraPosition[0] + offset[0], mid.y - 100 + char.cameraPosition[1] + offset[1]);
			default: FlxPoint.get(mid.x + char.cameraPosition[0] + offset[0], mid.y + char.cameraPosition[1] + offset[1]);
		}
		mid.put();
		return p;
	}

	public function applyPosition(i:Int):Void
	{
		var grp:FlxSpriteGroup = groupAt(i);
		grp.setPosition(posAt(i)[0], posAt(i)[1]);
	}

	// ---------------------------------------------------------------- file discovery

	public static function findStages():Array<String> return findJsons('stages');
	public static function findCharacters():Array<String> return findJsons('characters');

	static function findJsons(folder:String):Array<String>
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
		scan(Paths.getSharedPath(folder));
		#if MODS_ALLOWED
		scan(Paths.mods(folder));
		for (mod in Mods.getModDirectories()) scan(Paths.mods('$mod/$folder'));
		#end
		found.sort(function(a, b) return a < b ? -1 : 1);
		return found;
	}

	/** Resolves where `stages/<name>.json` lives (mod folder first), or where it should be created. */
	public static function stageFilePath(name:String):String
	{
		#if MODS_ALLOWED
		var modPath:String = Paths.modFolders('stages/$name.json');
		if (FileSystem.exists(modPath)) return modPath;
		#end
		return Paths.getSharedPath('stages/$name.json');
	}

	/** Resolves where `characters/<name>.json` lives. */
	public static function characterFilePath(name:String):String
	{
		return Paths.getPath('characters/$name.json', TEXT, null, true);
	}
}
