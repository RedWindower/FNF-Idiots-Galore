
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
		if (transitioning) return;

		if (currentIndex >= videoQueue.length)
		{
			finishIntro();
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

		currentIndex++;

		new FlxTimer().start(0.15, function(_)
		{
			if (!transitioning)
				playNextVideo();
		});
	}

	function finishIntro():Void
	{
		if (transitioning) return;

		transitioning = true;

		if (video != null)
		{
			video.dispose();
			video = null;
		}

		MusicBeatState.switchState(new CachingState());
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if (transitioning) return;

		if (FlxG.keys.justPressed.ENTER)
		{
			finishIntro();
			return;
		}

		if (video == null) return;

		if (!video.ready)
		{
			loadingTime += elapsed;

			if (loadingTime >= 5)
			{
				trace('Video timed out: ' + videoQueue[currentIndex]);

				video.dispose();
				video = null;

				advanceQueue();
			}
		}
	}
}
