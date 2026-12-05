package states;

import flixel.FlxG;
import flixel.FlxState;
import sys.FileSystem;
import backend.MusicBeatState;
import backend.MP4Handler;
import backend.Paths;
import backend.Mods;

class CutsceneState extends MusicBeatState
{
    // Add all your song -> video file mappings here (lowercase, spaces as hyphens)
    public static var songCutscenes:Map<String, String> = [
        'circle-vaule' => 'samelcutscene',
        'cool-guy' => 'samelcutscene2'
    ];

    var videoName:String;
    var nextState:FlxState;
    var canSkip:Bool;
    var mp4:MP4Handler;

    public function new(videoName:String, nextState:FlxState, canSkip:Bool = true)
    {
        this.videoName = videoName;
        this.nextState = nextState;
        this.canSkip = canSkip;
        super();
    }

    public static function hasCutscene(songName:String):Bool
    {
        var formatted:String = Paths.formatToSongPath(songName);
        var exists:Bool = songCutscenes.exists(formatted);
        trace('[VideoCutscene] Checking song: "' + songName + '" -> formatted: "' + formatted + '" | Has cutscene: ' + exists);
        return exists;
    }

    public static function playForSong(songName:String, nextState:FlxState, canSkip:Bool = true):Void
    {
        var key:String = Paths.formatToSongPath(songName);
        var videoFile:String = songCutscenes.get(key);
        trace('[VideoCutscene] Switching to CutsceneState for video: ' + videoFile);
        MusicBeatState.switchState(new CutsceneState(videoFile, nextState, canSkip));
    }

    override function create()
    {
        super.create();

        var filepath:String = getVideoPath(videoName);
        trace('[VideoCutscene] Resolved video path: ' + filepath);

        if (filepath != null)
        {
            mp4 = new MP4Handler();
            mp4.playMP4(filepath, nextState);
        }
        else
        {
            trace('[VideoCutscene] ERROR: Video file not found! Skipping to nextState.');
            LoadingState.loadAndSwitchState(nextState);
        }
    }

    function getVideoPath(name:String):String
    {
        // Check active mod folder first, then base assets folder
        var modPath:String = 'mods/' + Mods.currentModDirectory + '/videos/' + name + '.mp4';
        if (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0 && FileSystem.exists(modPath))
            return modPath;

        var globalModPath:String = 'mods/videos/' + name + '.mp4';
        if (FileSystem.exists(globalModPath))
            return globalModPath;

        var assetsPath:String = 'assets/videos/' + name + '.mp4';
        if (FileSystem.exists(assetsPath))
            return assetsPath;

        return null;
    }

    override function update(elapsed:Float)
    {
        super.update(elapsed);

        if (canSkip && (controls.ACCEPT || FlxG.keys.justPressed.SPACE))
        {
            if (mp4 != null)
            {
                mp4.skipVideo();
                mp4 = null;
            }
        }
    }
}
