package;

import flixel.FlxG;
import flixel.addons.transition.FlxTransitionableState;
import backend.MP4Handler;
import states.TitleState;

class Intro extends MusicBeatState
{
	var video:MP4Handler;
	var skippingVideo:Bool = false;
	var loadingTime:Float = 0;

	override function create()
	{
		FlxTransitionableState.skipNextTransOut = true;
		super.create();

		video = new MP4Handler();
		video.playMP4(Paths.video("homer"), new TitleState());
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if (!skippingVideo && FlxG.keys.justPressed.ENTER)
		{
			skippingVideo = true;
			if (video != null) video.skipVideo();
		}
		else if (!skippingVideo && video != null && !video.ready)
		{
			loadingTime += elapsed;
			if (loadingTime >= 15)
			{
				trace('Intro video did not start; continuing to the title screen.');
				skippingVideo = true;
				video.skipVideo();
			}
		}
	}
}
