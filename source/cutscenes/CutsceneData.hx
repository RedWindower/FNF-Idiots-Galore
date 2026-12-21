package cutscenes;

import haxe.Json;
import openfl.utils.Assets;

typedef CutsceneAnim = {
	var name:String;
	var prefix:String;
	var fps:Int;
	var loop:Bool;
	@:optional var indices:Array<Int>;
}

typedef CutsceneObject = {
	var name:String;
	var image:String;
	/** "animate" (Adobe Animate atlas), "sparrow" (xml atlas) or "image" (plain png). */
	var type:String;
	var x:Float;
	var y:Float;
	/** "dad", "bf", "gf" or "none": x/y are added to that character's position. */
	var relativeTo:String;
	/** "behindDad", "behindBF", "behindGF" or "front". */
	var layer:String;
	var scale:Float;
	var antialiasing:Bool;
	var animations:Array<CutsceneAnim>;
	@:optional var startAnim:String;
	@:optional var alpha:Float;
	@:optional var flipX:Bool;
}

typedef CutsceneEvent = {
	var time:Float;
	/**
	 * sound, music, camera, zoom, charAnim, objAnim, show, hide, tween, flash, shake, snapCamera
	 */
	var type:String;
	@:optional var target:String;
	@:optional var value:String;
	@:optional var x:Float;
	@:optional var y:Float;
	@:optional var duration:Float;
	@:optional var ease:String;
	@:optional var relative:Bool;
	@:optional var number:Float;
	@:optional var loop:Bool;
}

typedef CutsceneFile = {
	/** "video" or "scripted". */
	var type:String;
	/** "start" or "end". */
	var when:String;
	var storyOnly:Bool;
	var canSkip:Bool;

	// video
	@:optional var video:String;

	// scripted
	@:optional var endTime:Float;
	@:optional var music:String;
	@:optional var cameraZoom:Float;
	@:optional var cameraX:Float;
	@:optional var cameraY:Float;
	@:optional var cameraTarget:String;
	@:optional var hideDad:Bool;
	@:optional var hideBF:Bool;
	@:optional var hideGF:Bool;
	@:optional var hideHUD:Bool;
	@:optional var objects:Array<CutsceneObject>;
	@:optional var events:Array<CutsceneEvent>;
}

/**
 * Loads `data/<song>/cutscene.json` (mods first) and decides when it should play.
 * Also carries the "test from the editor" state so the cutscene can hand control back.
 */
class CutsceneData
{
	public static final EVENT_TYPES:Array<String> = [
		'sound', 'music', 'camera', 'snapCamera', 'zoom', 'charAnim', 'objAnim', 'show', 'hide', 'tween', 'flash', 'shake'
	];
	public static final OBJECT_TYPES:Array<String> = ['sparrow', 'animate', 'image'];
	public static final RELATIVE_TARGETS:Array<String> = ['none', 'dad', 'bf', 'gf'];
	public static final LAYERS:Array<String> = ['behindDad', 'behindGF', 'behindBF', 'front'];
	public static final CHAR_TARGETS:Array<String> = ['bf', 'dad', 'gf', 'hud'];
	public static final EASES:Array<String> = [
		'linear', 'quadIn', 'quadOut', 'quadInOut', 'cubeIn', 'cubeOut', 'cubeInOut', 'quartIn', 'quartOut', 'quartInOut',
		'sineIn', 'sineOut', 'sineInOut', 'expoIn', 'expoOut', 'expoInOut', 'elasticIn', 'elasticOut', 'elasticInOut',
		'backIn', 'backOut', 'backInOut', 'bounceIn', 'bounceOut', 'bounceInOut', 'circIn', 'circOut', 'circInOut'
	];

	/** Set by the cutscene editor: play `testData` for the next PlayState and return to the editor afterwards. */
	public static var testMode:Bool = false;
	public static var testData:CutsceneFile = null;
	public static var testSong:String = null;

	public static function template():CutsceneFile
	{
		return {
			type: 'scripted',
			when: 'start',
			storyOnly: true,
			canSkip: true,
			video: '',
			endTime: 5,
			music: '',
			cameraZoom: 1,
			cameraX: 0,
			cameraY: 0,
			cameraTarget: 'dad',
			hideDad: false,
			hideBF: false,
			hideGF: false,
			hideHUD: true,
			objects: [],
			events: []
		};
	}

	public static function filePath(song:String):String
	{
		return 'data/${Paths.formatToSongPath(song)}/cutscene.json';
	}

	public static function loadForSong(song:String):CutsceneFile
	{
		if (song == null) return null;
		if (testMode && testData != null && Paths.formatToSongPath(song) == Paths.formatToSongPath(testSong))
			return testData;

		var raw:String = null;
		var key:String = filePath(song);
		#if MODS_ALLOWED
		var modPath:String = Paths.modFolders(key);
		if (FileSystem.exists(modPath)) raw = File.getContent(modPath);
		else
		#end
		{
			var path:String = Paths.getPath(key, TEXT);
			#if sys
			if (FileSystem.exists(path)) raw = File.getContent(path);
			else
			#end
			if (Assets.exists(path)) raw = Assets.getText(path);
		}
		if (raw == null) return null;

		try
		{
			return normalize(cast Json.parse(raw));
		}
		catch (e:Dynamic)
		{
			trace('Bad cutscene file for "$song": $e');
			return null;
		}
	}

	/** Fills in anything missing so the rest of the code never has to null check. */
	public static function normalize(file:CutsceneFile):CutsceneFile
	{
		var base:CutsceneFile = template();
		if (file == null) return base;
		for (field in Reflect.fields(base))
			if (Reflect.field(file, field) == null)
				Reflect.setField(file, field, Reflect.field(base, field));

		for (obj in file.objects)
		{
			def(obj, 'type', 'sparrow');
			def(obj, 'relativeTo', 'none');
			def(obj, 'layer', 'front');
			def(obj, 'x', 0);
			def(obj, 'y', 0);
			def(obj, 'scale', 1);
			def(obj, 'antialiasing', true);
			def(obj, 'animations', []);
			def(obj, 'alpha', 1);
			def(obj, 'flipX', false);
			if (obj.scale == 0) obj.scale = 1;
		}
		for (event in file.events)
		{
			def(event, 'time', 0);
			def(event, 'type', 'sound');
		}
		file.events.sort(function(a, b) return a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));
		return file;
	}

	static inline function def(obj:Dynamic, field:String, value:Dynamic)
	{
		if (Reflect.field(obj, field) == null) Reflect.setField(obj, field, value);
	}

	public static function shouldPlay(file:CutsceneFile):Bool
	{
		if (file == null) return false;
		if (testMode) return true;
		if (PlayState.seenCutscene) return false;
		if (file.storyOnly && !PlayState.isStoryMode) return false;
		return true;
	}

	public static function isVideo(file:CutsceneFile):Bool
		return file != null && file.type == 'video' && file.video != null && file.video.length > 0;

	/** In test mode "end" cutscenes are previewed at the start so you don't have to play the song first. */
	public static function playsAtStart(file:CutsceneFile):Bool
		return file.when != 'end' || testMode;

	public static function save(file:CutsceneFile):String
	{
		return Json.stringify(file, '\t');
	}

	public static function easeFromString(name:String):Float->Float
	{
		if (name == null) return FlxEase.linear;
		return switch (name)
		{
			case 'quadIn': FlxEase.quadIn;
			case 'quadOut': FlxEase.quadOut;
			case 'quadInOut': FlxEase.quadInOut;
			case 'cubeIn': FlxEase.cubeIn;
			case 'cubeOut': FlxEase.cubeOut;
			case 'cubeInOut': FlxEase.cubeInOut;
			case 'quartIn': FlxEase.quartIn;
			case 'quartOut': FlxEase.quartOut;
			case 'quartInOut': FlxEase.quartInOut;
			case 'sineIn': FlxEase.sineIn;
			case 'sineOut': FlxEase.sineOut;
			case 'sineInOut': FlxEase.sineInOut;
			case 'expoIn': FlxEase.expoIn;
			case 'expoOut': FlxEase.expoOut;
			case 'expoInOut': FlxEase.expoInOut;
			case 'elasticIn': FlxEase.elasticIn;
			case 'elasticOut': FlxEase.elasticOut;
			case 'elasticInOut': FlxEase.elasticInOut;
			case 'backIn': FlxEase.backIn;
			case 'backOut': FlxEase.backOut;
			case 'backInOut': FlxEase.backInOut;
			case 'bounceIn': FlxEase.bounceIn;
			case 'bounceOut': FlxEase.bounceOut;
			case 'bounceInOut': FlxEase.bounceInOut;
			case 'circIn': FlxEase.circIn;
			case 'circOut': FlxEase.circOut;
			case 'circInOut': FlxEase.circInOut;
			default: FlxEase.linear;
		}
	}
}
