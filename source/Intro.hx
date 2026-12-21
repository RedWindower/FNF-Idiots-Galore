package;

import flixel.FlxG;
import flixel.util.FlxTimer;
import flixel.addons.transition.FlxTransitionableState;
import backend.MP4Handler;
import states.CachingState;
import sys.FileSystem;

class Intro extends MusicBeatState
{
	var videoQueue:Array<String> = ["HaxeFlixel", "redintro", "hazeintro", "olympic"];
	var currentIndex:Int = 0;

	var video:MP4Handler;
	var loadingTime:Float = 0;
	var transitioning:Bool = false;

	override function create()
	{
		FlxTransitionableState.skipNextTransOut = true;
		super.create();

		playNextVideo();
	}

	function playNextVideo():Void
	{
		if (currentIndex >= videoQueue.length)
		{
			MusicBeatState.switchState(new CachingState());
			return;
		}

		var videoName:String = videoQueue[currentIndex];
		var videoPath:String = Paths.video(videoName);

		if (videoPath == null || !FileSystem.exists(videoPath))
		{
			trace('Skipping missing intro video: ' + videoName);
			currentIndex++;
			playNextVideo();
			return;
		}

		loadingTime = 0;
		transitioning = false;

		video = new MP4Handler();
		video.onFinish = function()
		{
			advanceQueue();
		};
		video.playMP4(videoPath, null);
	}

	function advanceQueue():Void
	{
		if (transitioning) return;
		transitioning = true;
		currentIndex++;

		// Small delay lets libVLC finish disposing before opening the next video
		new FlxTimer().start(0.15, function(_)
		{
			playNextVideo();
		});
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if (transitioning || video == null) return;

		if (video.ready)
		{
			if (FlxG.keys.justPressed.ENTER)
			{
				video.skipVideo();
			}
		}
		else
		{
			loadingTime += elapsed;
			if (loadingTime >= 5 || FlxG.keys.justPressed.ENTER)
			{
				trace('Video timed out or skipped before ready: ' + videoQueue[currentIndex]);
				video.dispose();
				advanceQueue();
			}
		}
	}
}
