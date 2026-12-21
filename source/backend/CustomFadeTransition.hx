package backend;

import flixel.FlxCamera;
import flixel.tweens.FlxEase;
import backend.AssetPreloader;

/**
 * State transition: the whole screen spins while two bars close over it (out), real asset
 * loading progress is shown while the bars are shut, then the bars open and the spin
 * finishes on the new state (in). The bars/loading UI live on their own camera so they
 * stay put while every other camera rotates.
 */
class CustomFadeTransition extends MusicBeatSubstate {
	public static var finishCallback:Void->Void;
	public static var loadingPending:Bool = false;
	/** Set this before switching states; the outgoing transition waits on it and shows its progress. */
	public static var preloader:AssetPreloader;

	static inline var SPIN_DEGREES:Float = 180;
	static inline var BARS_CLOSE_START:Float = 0.5;
	static inline var BARS_OPEN_END:Float = 0.6;
	static inline var FINISHED_HOLD:Float = 0.25;
	static inline var MIN_LOADING_SHOWN:Float = 0.15;

	var isTransIn:Bool = false;
	var duration:Float;

	var transCam:FlxCamera;
	var spinCams:Array<FlxCamera> = [];
	var baseAngles:Array<Float> = [];

	var topBar:FlxSprite;
	var bottomBar:FlxSprite;
	var loadingBarBack:FlxSprite;
	var loadingBarFill:FlxSprite;
	var loadingText:FlxText;

	var elapsedTime:Float = 0;
	var finishDelay:Float = 0;
	var loadingShownTime:Float = 0;
	var finishedShown:Bool = false;
	var showLoading:Bool = false;
	var waitingOnLoad:Bool = false;
	var outFinished:Bool = false;
	var job:AssetPreloader;

	var viewWidth:Float = 0;
	var viewHeight:Float = 0;
	var overscan:Float = 96;

	public function new(duration:Float, isTransIn:Bool)
	{
		this.duration = duration;
		this.isTransIn = isTransIn;
		super();
	}

	override function create()
	{
		if (isTransIn)
		{
			showLoading = loadingPending;
			loadingPending = false;
		}
		else
		{
			job = preloader;
			preloader = null;
			showLoading = job != null;
			if (job != null && !job.started) job.start();
		}

		for (cam in FlxG.cameras.list)
		{
			spinCams.push(cam);
			baseAngles.push(cam.angle);
		}

		transCam = new FlxCamera();
		transCam.bgColor = 0x0;
		FlxG.cameras.add(transCam, false);
		cameras = [transCam];

		final zoom:Float = Math.max(transCam.zoom, 0.001);
		viewWidth = Math.ceil(FlxG.width / zoom);
		viewHeight = Math.ceil(FlxG.height / zoom);
		final barWidth:Int = Std.int(viewWidth + overscan * 2);
		final barHeight:Int = Std.int(Math.ceil(viewHeight * 0.5) + overscan);

		topBar = new FlxSprite(-overscan, 0).makeGraphic(barWidth, barHeight, FlxColor.BLACK);
		topBar.scrollFactor.set();
		add(topBar);

		bottomBar = new FlxSprite(-overscan, 0).makeGraphic(barWidth, barHeight, FlxColor.BLACK);
		bottomBar.scrollFactor.set();
		add(bottomBar);

		final loadingWidth:Int = Std.int(viewWidth * 0.45);
		final loadingHeight:Int = 14;
		final loadingX:Float = (viewWidth - loadingWidth) * 0.5;
		final loadingY:Float = (viewHeight - loadingHeight) * 0.5;

		loadingBarBack = new FlxSprite(loadingX, loadingY).makeGraphic(loadingWidth, loadingHeight, 0xFF222222);
		loadingBarBack.scrollFactor.set();
		add(loadingBarBack);

		loadingBarFill = new FlxSprite(loadingX + 2, loadingY + 2).makeGraphic(loadingWidth - 4, loadingHeight - 4, FlxColor.WHITE);
		loadingBarFill.scrollFactor.set();
		loadingBarFill.origin.set(0, 0);
		add(loadingBarFill);

		loadingText = new FlxText(0, loadingBarBack.y + 20, viewWidth, "Loading...", 18);
		loadingText.setFormat(Paths.font("vcr.ttf"), 18, FlxColor.WHITE, "center");
		loadingText.scrollFactor.set();
		add(loadingText);

		if (!showLoading)
		{
			loadingBarBack.visible = false;
			loadingBarFill.visible = false;
			loadingText.visible = false;
		}

		applyVisuals(0);

		super.create();
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if (isTransIn)
			updateTransIn(elapsed);
		else
			updateTransOut(elapsed);
	}

	function updateTransIn(elapsed:Float)
	{
		// The destination's create() has returned by the time we get our first update.
		if (showLoading && !finishedShown)
		{
			finishedShown = true;
			finishDelay = FINISHED_HOLD;
			loadingText.text = "Finished! :]";
			setLoadingProgress(1);
			applyVisuals(0);
			return;
		}

		if (finishDelay > 0)
		{
			finishDelay = Math.max(finishDelay - elapsed, 0);
			if (finishDelay > 0) return;
		}

		elapsedTime += elapsed;
		final progress:Float = duration > 0 ? Math.min(elapsedTime / duration, 1) : 1;
		applyVisuals(progress);

		if (progress >= 1)
		{
			resetSpin();
			close();
		}
	}

	function updateTransOut(elapsed:Float)
	{
		if (outFinished) return;
		if (job != null) job.update();

		if (!waitingOnLoad)
		{
			elapsedTime += elapsed;
			final progress:Float = duration > 0 ? Math.min(elapsedTime / duration, 1) : 1;
			applyVisuals(progress);
			if (job != null) setLoadingProgress(job.progress, job.currentLabel);

			if (progress >= 1)
			{
				if (job != null && (!job.finished || loadingShownTime < MIN_LOADING_SHOWN))
					waitingOnLoad = true;
				else
					finishOut();
			}
			return;
		}

		// Bars are shut; sit here showing real progress until the preloader is done.
		loadingShownTime += elapsed;
		setLoadingProgress(job.progress, job.currentLabel);
		if (job.finished && loadingShownTime >= MIN_LOADING_SHOWN)
			finishOut();
	}

	function finishOut()
	{
		if (outFinished) return;
		outFinished = true;
		final callback = finishCallback;
		finishCallback = null;
		loadingPending = showLoading;
		job = null;
		close();
		if (callback != null) callback();
	}

	function applyVisuals(progress:Float)
	{
		final closedTopY:Float = viewHeight * 0.5 - topBar.height;
		final closedBottomY:Float = viewHeight * 0.5;
		final openTopY:Float = -topBar.height - overscan;
		final openBottomY:Float = viewHeight + overscan;

		var barsOpen:Float; // 1 = fully open, 0 = shut
		var spinOffset:Float;
		if (isTransIn)
		{
			final openP:Float = Math.min(progress / BARS_OPEN_END, 1);
			barsOpen = FlxEase.quadOut(openP);
			spinOffset = -SPIN_DEGREES * (1 - FlxEase.quadOut(progress));
		}
		else
		{
			final closeP:Float = Math.max((progress - BARS_CLOSE_START) / (1 - BARS_CLOSE_START), 0);
			barsOpen = 1 - FlxEase.quadIn(Math.min(closeP, 1));
			spinOffset = SPIN_DEGREES * FlxEase.quadIn(progress);
		}

		topBar.y = closedTopY + (openTopY - closedTopY) * barsOpen;
		bottomBar.y = closedBottomY + (openBottomY - closedBottomY) * barsOpen;

		for (i in 0...spinCams.length)
		{
			final cam:FlxCamera = spinCams[i];
			if (cam != null && FlxG.cameras.list.contains(cam))
				cam.angle = baseAngles[i] + spinOffset;
		}

		if (!showLoading) return;

		// Only show the loading UI once the bars are covering the screen.
		final alphaValue:Float = isTransIn ? 1 - Math.min(progress / 0.2, 1) : 1 - barsOpen;
		loadingBarBack.alpha = alphaValue;
		loadingBarFill.alpha = alphaValue;
		loadingText.alpha = alphaValue;
	}

	function setLoadingProgress(value:Float, ?label:String)
	{
		if (!showLoading) return;
		loadingBarFill.scale.x = Math.max(Math.min(value, 1), 0);
		loadingBarFill.updateHitbox();
		loadingBarFill.x = loadingBarBack.x + 2;
		loadingBarFill.y = loadingBarBack.y + 2;

		if (!finishedShown)
		{
			final percent:Int = Math.floor(value * 100);
			loadingText.text = (label != null && label.length > 0) ? 'Loading... $percent%  ($label)' : 'Loading... $percent%';
		}
	}

	function resetSpin()
	{
		for (i in 0...spinCams.length)
		{
			final cam:FlxCamera = spinCams[i];
			if (cam != null && FlxG.cameras.list.contains(cam))
				cam.angle = baseAngles[i];
		}
	}

	override function destroy()
	{
		resetSpin();
		spinCams = [];
		baseAngles = [];
		super.destroy();

		if (transCam != null && FlxG.cameras.list.contains(transCam))
			FlxG.cameras.remove(transCam, true);
		transCam = null;
	}
}
