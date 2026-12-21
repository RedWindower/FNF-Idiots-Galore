package states;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.addons.transition.FlxTransitionableState;
import backend.AssetPreloader;
import states.TitleState;
class CachingState extends MusicBeatState
{
	var toBeDone:Int = 0;
	var done:Int = 0;
	var loaded:Bool = false;
	var switching:Bool = false;

	var text:FlxText;
	var skipText:FlxText;
	var logo:FlxSprite;
	var preloader:AssetPreloader;

	inline static var CHARACTERS_DIR:String = 'images/characters';
	inline static var SONGS_DIR:String = 'assets/songs';

	override function create()
	{
		// Prefs normally get loaded on the title screen, but the cacher needs them now.
		FlxG.save.bind('funkin', CoolUtil.getSavePath());
		ClientPrefs.loadPrefs();
		FlxG.mouse.visible = false;
		FlxG.worldBounds.set(0, 0);

		FlxTransitionableState.skipNextTransOut = true;
		super.create();

		logo = new FlxSprite().loadGraphic(Paths.image('logo'));
		logo.setGraphicSize(Std.int(logo.width * 0.6));
		logo.updateHitbox();
		logo.screenCenter();
		logo.y -= 70;
		logo.antialiasing = ClientPrefs.data.antialiasing;
		logo.alpha = 0;
		add(logo);

		text = new FlxText(0, logo.y + logo.height + 40, FlxG.width, "Loading...", 34);
		text.setFormat(Paths.font('vcr.ttf'), 34, FlxColor.WHITE, CENTER);
		text.alpha = 0;
		add(text);

		skipText = new FlxText(0, FlxG.height - 40, FlxG.width, "Press ENTER to skip caching", 18);
		skipText.setFormat(Paths.font('vcr.ttf'), 18, 0xFF9A9A9A, CENTER);
		skipText.alpha = 0;
		add(skipText);
		FlxTween.tween(skipText, {alpha: 1}, 0.8, {startDelay: 0.6});

		preloader = new AssetPreloader(true);

		#if sys
		if (ClientPrefs.data.cacheImages)
		{
			trace("caching images...");
			var charDir:String = FileSystem.absolutePath(Paths.getSharedPath(CHARACTERS_DIR));
			if (FileSystem.exists(charDir))
			{
				for (file in FileSystem.readDirectory(charDir))
				{
					if (!file.endsWith('.png')) continue;
					preloader.addImageFile(Paths.getSharedPath('$CHARACTERS_DIR/$file'), file.replace('.png', ''));
				}
			}
		}

		trace("caching music...");
		var songsDir:String = FileSystem.absolutePath(SONGS_DIR);
		if (FileSystem.exists(songsDir))
		{
			for (song in FileSystem.readDirectory(songsDir))
			{
				if (!FileSystem.isDirectory('$songsDir/$song')) continue;
				preloader.addInst(song);
				preloader.addVoices(song);
				preloader.addVoices(song, 'Player');
				preloader.addVoices(song, 'Opponent');
			}
		}
		#end

		trace('starting caching..');
		preloader.start();
		toBeDone = preloader.total;
		trace('LOADING: $toBeDone OBJECTS.');
	}

	override function update(elapsed:Float)
	{
		if (!loaded && !switching && (FlxG.keys.justPressed.ENTER || controls.ACCEPT))
		{
			skipCaching();
			super.update(elapsed);
			return;
		}

		preloader.update();
		done = preloader.done;

		if (toBeDone != 0 && done != toBeDone)
		{
			// Truncate to two decimals like Kade's HelperFunctions.truncateFloat did.
			var alpha:Float = Math.floor(done / toBeDone * 100) / 100;
			logo.alpha = alpha;
			text.alpha = alpha;
			text.text = 'Loading... ($done/$toBeDone)';
		}

		if (preloader.finished && !loaded)
		{
			loaded = true;
			logo.alpha = 1;
			text.alpha = 1;
			text.text = 'Loading... ($toBeDone/$toBeDone)';
			trace("Finished caching...");
			new FlxTimer().start(0.35, function(_) goToIntro());
		}

		super.update(elapsed);
	}

	function skipCaching():Void
	{
		loaded = true;
		preloader.cancel();
		trace('Caching skipped at $done/$toBeDone');
		text.alpha = 1;
		text.text = 'Skipped! ($done/$toBeDone cached)';
		goToIntro();
	}

	function goToIntro():Void
	{
		if (switching) return;
		switching = true;
		FlxTween.tween(logo, {alpha: 0}, 0.3);
		FlxTween.tween(skipText, {alpha: 0}, 0.3);
		FlxTween.tween(text, {alpha: 0}, 0.3, {onComplete: function(_)
		{
			FlxTransitionableState.skipNextTransIn = true;
			MusicBeatState.switchState(new TitleState());
		}});
	}
}
