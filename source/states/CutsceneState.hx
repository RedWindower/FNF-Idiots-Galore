package states;

import flixel.FlxG;
import flixel.FlxState;
import flixel.addons.transition.FlxTransitionableState;
import backend.MusicBeatState;
import backend.MP4Handler;
import backend.Paths;
import backend.Mods;
import cutscenes.CutsceneData;
import states.editors.CutsceneEditorState;

/**
 * Plays a video cutscene over a black screen before a song starts.
 * Normally entered through `LoadingState.loadAndSwitchState` when the song has a
 * `data/<song>/cutscene.json` of type "video" (see `CutsceneData`).
 */
class CutsceneState extends MusicBeatState
{
	// Legacy hardcoded song -> video mapping, used when a song has no cutscene.json
	public static var songCutscenes:Map<String, String> = [
		'circle-vaule' => 'samelcutscene',
		'cool-guy' => 'samelcutscene2'
	];

	/** Set while the video's target state is being switched to, so the loader doesn't replay it. */
	public static var justPlayed:Bool = false;

	var videoName:String;
	var nextState:FlxState;
	var canSkip:Bool;
	var mp4:MP4Handler;
	var skipHint:FlxText;
	var skipping:Bool = false;
	var holdTime:Float = 0;

	public function new(videoName:String, nextState:FlxState, canSkip:Bool = true)
	{
		this.videoName = videoName;
		this.nextState = nextState;
		this.canSkip = canSkip;
		super();
	}

	/** Returns the video to play for a song, or null. Checks cutscene.json first, then the legacy map. */
	public static function videoForSong(songName:String):String
	{
		var file = CutsceneData.loadForSong(songName);
		if (file != null)
			return (CutsceneData.isVideo(file) && CutsceneData.playsAtStart(file) && CutsceneData.shouldPlay(file)) ? file.video : null;

		var key:String = Paths.formatToSongPath(songName);
		if (songCutscenes.exists(key) && PlayState.isStoryMode && !PlayState.seenCutscene)
			return songCutscenes.get(key);
		return null;
	}

	public static function hasCutscene(songName:String):Bool
		return videoForSong(songName) != null;

	public static function playForSong(songName:String, nextState:FlxState, canSkip:Bool = true):Void
	{
		var videoFile:String = videoForSong(songName);
		if (videoFile == null)
		{
			LoadingState.loadAndSwitchState(nextState);
			return;
		}
		trace('[VideoCutscene] Switching to CutsceneState for video: ' + videoFile);
		MusicBeatState.switchState(new CutsceneState(videoFile, nextState, canSkip));
	}

	override function create()
	{
		FlxG.camera.bgColor = FlxColor.BLACK;
		FlxG.mouse.visible = false;
		// No bars sliding over the video; it covers the whole stage anyway
		FlxTransitionableState.skipNextTransOut = true;
		super.create();

		if (CutsceneData.testMode)
		{
			nextState = new CutsceneEditorState(CutsceneData.testSong, CutsceneData.testData);
			CutsceneData.testMode = false;
			CutsceneData.testData = null;
		}

		skipHint = new FlxText(0, FlxG.height - 40, FlxG.width, canSkip ? 'Hold ENTER to skip' : '', 18);
		skipHint.setFormat(Paths.font('vcr.ttf'), 18, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		skipHint.alpha = 0;
		add(skipHint);

		var filepath:String = getVideoPath(videoName);
		trace('[VideoCutscene] Resolved video path: ' + filepath);

		if (filepath != null)
		{
			mp4 = new MP4Handler();
			mp4.onFinish = goNext;
			mp4.playMP4(filepath, nextState);
		}
		else
		{
			trace('[VideoCutscene] ERROR: Video file not found! Skipping to nextState.');
			goNext();
		}
	}

	function goNext()
	{
		if (skipping) return;
		skipping = true;
		mp4 = null;
		justPlayed = (nextState is PlayState);
		FlxTransitionableState.skipNextTransIn = true;
		LoadingState.loadAndSwitchState(nextState);
	}

	public static function getVideoPath(name:String):String
	{
		if (name == null || name.length == 0) return null;
		#if MODS_ALLOWED
		var modPath:String = Paths.modFolders('videos/$name.${Paths.VIDEO_EXT}');
		if (FileSystem.exists(modPath)) return modPath;
		#end
		var assetsPath:String = 'assets/videos/$name.${Paths.VIDEO_EXT}';
		if (FileSystem.exists(assetsPath)) return assetsPath;
		return null;
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (skipping || mp4 == null) return;

		if (canSkip)
		{
			var holding:Bool = FlxG.keys.pressed.ENTER || controls.ACCEPT;
			if (holding)
			{
				holdTime += elapsed;
				skipHint.alpha = Math.min(skipHint.alpha + elapsed * 4, 1);
				skipHint.text = 'Hold ENTER to skip (' + Math.round(Math.max(0, 0.8 - holdTime) * 10) / 10 + ')';
				if (holdTime >= 0.8)
				{
					var handler = mp4;
					mp4 = null;
					handler.skipVideo();
				}
			}
			else
			{
				holdTime = 0;
				skipHint.text = 'Hold ENTER to skip';
				skipHint.alpha = Math.max(skipHint.alpha - elapsed * 2, 0);
			}
		}
	}
}
