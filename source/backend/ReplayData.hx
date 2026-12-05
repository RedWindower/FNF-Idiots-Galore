package backend;

typedef ReplayEvent =
{
	var time:Float;
	var lane:Int;
	var pressed:Bool;
}

typedef SongReplay =
{
	var song:String;
	var difficulty:String;
	var mod:String;
	var events:Array<ReplayEvent>;
}

class ReplayData
{
	public static var isPlaying:Bool = false;
	public static var recordingEnabled:Bool = false;
	public static var recording:Array<ReplayEvent> = [];
	public static var playbackEvents:Array<ReplayEvent> = [];
	public static var playbackIndex:Int = 0;
	public static var held:Array<Bool> = [false, false, false, false];
	public static var saved:Array<SongReplay> = [];

	public static function load():Void
	{
		if (FlxG.save.data.songReplays != null)
			saved = cast FlxG.save.data.songReplays;
		else
			saved = [];
	}

	public static function beginRecording():Void
	{
		recording = [];
		recordingEnabled = true;
	}

	public static function recordInput(lane:Int, pressed:Bool, time:Float):Void
	{
		if (!isPlaying && recordingEnabled)
			recording.push({time: time, lane: lane, pressed: pressed});
	}

	public static function saveRecording(song:String, difficulty:String, mod:String):Void
	{
		if (isPlaying || !recordingEnabled)
			return;
		recordingEnabled = false;
		if (recording.length == 0)
			return;

		load();
		for (i in 0...saved.length)
		{
			var replay:SongReplay = saved[i];
			if (replay.song == song && replay.difficulty == difficulty && replay.mod == mod)
			{
				saved.splice(i, 1);
				break;
			}
		}

		saved.unshift({
			song: song,
			difficulty: difficulty,
			mod: mod,
			events: recording.copy()
		});
		if (saved.length > 50)
			saved.splice(50, saved.length - 50);

		FlxG.save.data.songReplays = saved;
		FlxG.save.flush();
	}

	public static function beginPlayback(replay:SongReplay):Void
	{
		isPlaying = true;
		playbackEvents = replay.events;
		playbackIndex = 0;
		held = [false, false, false, false];
	}

	public static function restartPlayback():Void
	{
		playbackIndex = 0;
		held = [false, false, false, false];
	}

	public static function stopPlayback():Void
	{
		isPlaying = false;
		playbackEvents = [];
		playbackIndex = 0;
		held = [false, false, false, false];
	}

	public static function clear():Void
	{
		saved = [];
		recording = [];
		recordingEnabled = false;
		stopPlayback();
		FlxG.save.data.songReplays = saved;
	}
}
