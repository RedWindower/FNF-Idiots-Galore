package states;

import backend.Highscore;
import backend.ReplayData;
import backend.ReplayData.SongReplay;
import backend.Song;
import flixel.text.FlxText;

class ReplaysState extends MusicBeatState
{
	var replays:Array<SongReplay> = [];
	var curSelected:Int = 0;
	var listText:FlxText;
	var infoText:FlxText;
	var visibleRows:Int = 10;

	override function create()
	{
		ReplayData.load();
		replays = ReplayData.saved.copy();

		var bg:FlxSprite = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.color = 0xFF202020;
		add(bg);

		var title:FlxText = new FlxText(0, 40, FlxG.width, 'SONG REPLAYS', 40);
		title.setFormat(Paths.font('vcr.ttf'), 40, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		add(title);

		listText = new FlxText(100, 125, FlxG.width - 200, '', 22);
		listText.setFormat(Paths.font('vcr.ttf'), 22, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		add(listText);

		infoText = new FlxText(0, FlxG.height - 70, FlxG.width, '', 18);
		infoText.setFormat(Paths.font('vcr.ttf'), 18, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		add(infoText);

		if (replays.length == 0)
			infoText.text = 'No replays saved yet. Complete a song to save a replay.';
		else
			updateSelection();

		FlxG.mouse.visible = false;
		super.create();
	}

	override function update(elapsed:Float)
	{
		if (replays.length > 0)
		{
			if (controls.UI_UP_P)
				changeSelection(-1);
			else if (controls.UI_DOWN_P)
				changeSelection(1);
			else if (controls.ACCEPT || FlxG.keys.justPressed.ENTER)
				playSelected();
		}

		if (controls.BACK)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'));
			MusicBeatState.switchState(new MainMenuState());
			return;
		}
		super.update(elapsed);
	}

	function changeSelection(change:Int):Void
	{
		curSelected = FlxMath.wrap(curSelected + change, 0, replays.length - 1);
		FlxG.sound.play(Paths.sound('scrollMenu'));
		updateSelection();
	}

	function updateSelection():Void
	{
		var firstRow:Int = Std.int(Math.max(0, curSelected - visibleRows + 1));
		var lastRow:Int = Std.int(Math.min(replays.length, firstRow + visibleRows));
		var rows:Array<String> = [];
		for (i in firstRow...lastRow)
		{
			var replay:SongReplay = replays[i];
			var prefix:String = i == curSelected ? '> ' : '  ';
			var modLabel:String = replay.mod == null || replay.mod.length == 0 ? '' : ' [' + replay.mod + ']';
			rows.push(prefix + replay.song.toUpperCase() + ' - ' + replay.difficulty.toUpperCase() + modLabel);
		}
		listText.text = rows.join('\n');
		infoText.text = 'UP/DOWN - Select     ENTER - Watch     ESC - Back';
	}

	function playSelected():Void
	{
		var replay:SongReplay = replays[curSelected];
		Mods.currentModDirectory = replay.mod == null ? '' : replay.mod;
		Difficulty.list = [replay.difficulty];
		PlayState.SONG = Song.loadFromJson(Highscore.formatSong(replay.song, 0), replay.song);
		PlayState.isStoryMode = false;
		PlayState.storyDifficulty = 0;
		ReplayData.beginPlayback(replay);
		FlxG.sound.play(Paths.sound('confirmMenu'));
		LoadingState.loadAndSwitchState(new PlayState());
	}
}
