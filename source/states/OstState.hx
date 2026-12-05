package states;

import backend.WeekData;
import flixel.text.FlxText.FlxTextAlign;
import flixel.util.FlxStringUtil;

class OstState extends MusicBeatState
{
	var songs:Array<{name:String, folder:String, color:FlxColor}> = [];
	var songTexts:Array<FlxText> = [];
	var curSelected:Int = 0;
	var curPlaying:Int = -1;
	var progressBar:FlxSprite;
	var timeTxt:FlxText;
	var nowPlayingTxt:FlxText;
	var selectedTxt:FlxText;
	var countTxt:FlxText;
	var statusTxt:FlxText;

	override function create()
	{
		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Listening to the OST", null);
		#end

		var bg:FlxSprite = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.antialiasing = ClientPrefs.data.antialiasing;
		bg.color = 0xFF49365E;
		bg.screenCenter();
		add(bg);
		panel(0, 0, FlxG.width, FlxG.height, 0xFF11101D, 0.65);

		WeekData.reloadWeekFiles(false);
		for (weekName in WeekData.weeksList)
		{
			var week:WeekData = WeekData.weeksLoaded.get(weekName);
			if(week == null) continue;
			for (song in week.songs)
			{
				var exists:Bool = false;
				for (s in songs) if(s.name == song[0]) { exists = true; break; }
				if(exists) continue;

				var colors:Array<Int> = song[2];
				var color:FlxColor = colors != null && colors.length > 2
					? FlxColor.fromRGB(colors[0], colors[1], colors[2]) : FlxColor.WHITE;
				songs.push({name: song[0], folder: week.folder, color: color});
			}
		}

		label(48, 24, 800, 'THE SOUNDTRACK', 38, FlxColor.WHITE);
		label(50, 72, 800, 'PICK A TRACK AND TURN IT UP', 16, 0xFFBDB4CF);
		panel(40, 110, 590, 520, 0xFF171522, 0.9);
		panel(650, 110, 590, 520, 0xFF171522, 0.9);
		label(66, 130, 350, 'TRACKLIST', 20, 0xFFC9B4ED);
		countTxt = label(430, 130, 170, '', 16, 0xFFBDB4CF, RIGHT);

		for (i in 0...7)
			songTexts.push(label(70, 180 + i * 58, 530, '', 23, FlxColor.WHITE));

		label(680, 145, 500, 'SELECTED TRACK', 16, 0xFFC9B4ED);
		selectedTxt = label(680, 180, 520, '', 30, FlxColor.WHITE);
		statusTxt = label(680, 250, 520, '', 16, 0xFFF9D86C);
		panel(680, 287, 530, 2, 0xFF766B87, 0.7);
		label(680, 315, 500, 'NOW PLAYING', 16, 0xFFC9B4ED);
		nowPlayingTxt = label(680, 350, 520, 'Nothing playing yet', 25, FlxColor.WHITE);
		panel(680, 458, 530, 8, 0xFF55505F, 1);
		progressBar = panel(680, 458, 1, 8, FlxColor.WHITE, 1);
		progressBar.origin.set(0, 0);
		progressBar.scale.x = 0;
		timeTxt = label(680, 480, 530, '--:-- / --:--', 18, 0xFFBDB4CF);
		label(680, 545, 530, 'P / GAMEPAD X  PAUSE OR RESUME', 16, 0xFFBDB4CF);
		label(40, FlxG.height - 55, FlxG.width - 80,
			'UP / DOWN  BROWSE     ACCEPT  PLAY     BACK  EXIT', 16, FlxColor.WHITE, CENTER);

		updateList();
		super.create();
	}

	function panel(x:Float, y:Float, width:Int, height:Int, color:FlxColor, alpha:Float):FlxSprite
	{
		var sprite:FlxSprite = new FlxSprite(x, y).makeGraphic(width, height, color);
		sprite.alpha = alpha;
		add(sprite);
		return sprite;
	}

	function label(x:Float, y:Float, width:Float, text:String, size:Int, color:FlxColor, alignment:FlxTextAlign = LEFT):FlxText
	{
		var result:FlxText = new FlxText(x, y, width, text, size);
		result.setFormat(Paths.font('vcr.ttf'), size, color, alignment);
		add(result);
		return result;
	}

	function changeSelection(change:Int)
	{
		if(songs.length < 1 || change == 0) return;
		FlxG.sound.play(Paths.sound('scrollMenu'));
		curSelected = FlxMath.wrap(curSelected + change, 0, songs.length - 1);
		statusTxt.text = '';
		updateList();
	}

	function shorten(text:String, max:Int):String
	{
		return text.length > max ? text.substr(0, max - 3) + '...' : text;
	}

	function updateList()
	{
		countTxt.text = songs.length == 0 ? '0 TRACKS' : (curSelected + 1) + ' / ' + songs.length;
		selectedTxt.text = songs.length == 0 ? 'No tracks found' : shorten(songs[curSelected].name, 26);
		var first:Int = Std.int(Math.max(0, Math.min(curSelected - 3, songs.length - songTexts.length)));
		for (i in 0...songTexts.length)
		{
			var index:Int = first + i;
			var txt:FlxText = songTexts[i];
			txt.visible = index < songs.length;
			if(!txt.visible) continue;
			txt.text = (index == curSelected ? '> ' : '  ') + shorten(songs[index].name, 25) + (index == curPlaying ? '  [PLAYING]' : '');
			txt.color = index == curSelected ? 0xFFF9D86C : (index == curPlaying ? 0xFFC9B4ED : 0xFFBDB4CF);
		}
	}

	function playSong(index:Int)
	{
		Mods.currentModDirectory = songs[index].folder != null ? songs[index].folder : '';
		var instrumental = Paths.inst(songs[index].name);
		if(instrumental == null)
		{
			statusTxt.text = 'Could not load instrumental';
			trace('Missing instrumental for ' + songs[index].name);
			return;
		}
		FlxG.sound.playMusic(instrumental, 0.8, true);
		curPlaying = index;
		nowPlayingTxt.text = shorten(songs[index].name, 30);
		statusTxt.text = '';
		progressBar.color = songs[index].color;
		updateList();
	}

	override function update(elapsed:Float)
	{
		if(controls.UI_UP_P) changeSelection(-1);
		if(controls.UI_DOWN_P) changeSelection(1);
		if(FlxG.mouse.wheel != 0) changeSelection(-FlxG.mouse.wheel);

		var togglePause:Bool = FlxG.keys.justPressed.P || FlxG.gamepads.anyJustPressed(X);
		if(togglePause && curPlaying > -1 && FlxG.sound.music != null)
		{
			if(FlxG.sound.music.playing) FlxG.sound.music.pause();
			else FlxG.sound.music.play();
		}
		else if(controls.ACCEPT && songs.length > 0)
			playSong(curSelected);

		if(controls.BACK)
		{
			Mods.loadTopMod();
			FlxG.sound.play(Paths.sound('cancelMenu'));
			FlxG.sound.playMusic(Paths.music('freakyMenu'));
			MusicBeatState.switchState(new MainMenuState());
			return;
		}

		if(curPlaying > -1 && FlxG.sound.music != null && FlxG.sound.music.length > 0)
		{
			progressBar.scale.x = 530 * FlxMath.bound(FlxG.sound.music.time / FlxG.sound.music.length, 0, 1);
			timeTxt.text = FlxStringUtil.formatTime(FlxG.sound.music.time / 1000, false)
				+ ' / ' + FlxStringUtil.formatTime(FlxG.sound.music.length / 1000, false)
				+ (FlxG.sound.music.playing ? '' : '  PAUSED');
		}
		super.update(elapsed);
	}
}
