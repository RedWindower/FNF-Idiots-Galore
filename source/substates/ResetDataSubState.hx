package substates;

import backend.Highscore;
import backend.ReplayData;
import states.StoryMenuState;
import states.TitleState;
import flixel.util.FlxSave;

class ResetDataSubState extends MusicBeatSubstate
{
	var onClose:Void->Void;
	var selection:Int = 1;
	var prompt:FlxText;
	var choices:Array<FlxText> = [];

	public function new(onClose:Void->Void)
	{
		super();
		this.onClose = onClose;
	}

	override function create()
	{
		super.create();

		var background:FlxSprite = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
		background.alpha = 0.75;
		background.scrollFactor.set();
		add(background);

		prompt = new FlxText(0, FlxG.height * 0.35, FlxG.width, 'Erase all saved progress, settings, and controls?', 28);
		prompt.setFormat(Paths.font('vcr.ttf'), 28, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		prompt.scrollFactor.set();
		add(prompt);

		var yes:FlxText = new FlxText(FlxG.width / 2 - 180, FlxG.height * 0.55, 150, 'YES', 30);
		var no:FlxText = new FlxText(FlxG.width / 2 + 30, FlxG.height * 0.55, 150, 'NO', 30);
		for (choice in [yes, no])
		{
			choice.setFormat(Paths.font('vcr.ttf'), 30, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
			choice.scrollFactor.set();
			choices.push(choice);
			add(choice);
		}
		updateSelection();
	}

	override function update(elapsed:Float)
	{
		if (controls.UI_LEFT_P || controls.UI_RIGHT_P)
		{
			selection = 1 - selection;
			FlxG.sound.play(Paths.sound('scrollMenu'));
			updateSelection();
		}

		if (controls.BACK)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'));
			closeAndResume();
			return;
		}

		if (controls.ACCEPT)
		{
			if (selection == 0)
				resetAllData();
			else
			{
				FlxG.sound.play(Paths.sound('cancelMenu'));
				closeAndResume();
			}
		}
		super.update(elapsed);
	}

	function updateSelection():Void
	{
		for (i in 0...choices.length)
			choices[i].color = i == selection ? FlxColor.YELLOW : FlxColor.WHITE;
	}

	function resetAllData():Void
	{
		var controlsSave:FlxSave = new FlxSave();
		if (!controlsSave.bind('controls_v3', CoolUtil.getSavePath()) || !controlsSave.erase())
		{
			prompt.text = 'Could not erase control settings. No game data was changed.';
			controlsSave.destroy();
			return;
		}
		controlsSave.destroy();

		if (!FlxG.save.erase())
		{
			prompt.text = 'Could not erase game data.';
			return;
		}

		ClientPrefs.resetKeys();
		ClientPrefs.data = {};
		ClientPrefs.loadPrefs();
		Highscore.weekScores = new Map<String, Int>();
		Highscore.songScores = new Map<String, Int>();
		Highscore.songRating = new Map<String, Float>();
		Highscore.completedSongs = new Map<String, Bool>();
		StoryMenuState.weekCompleted = new Map<String, Bool>();
		ReplayData.clear();
		FlxG.fullscreen = false;
		FlxG.sound.volume = 1;
		FlxG.sound.muted = false;
		#if ACHIEVEMENTS_ALLOWED
		Achievements.achievementsUnlocked = [];
		Achievements.variables = new Map<String, Float>();
		#end

		FlxG.sound.play(Paths.sound('confirmMenu'));
		closeAndResume();
		MusicBeatState.switchState(new TitleState());
	}

	function closeAndResume():Void
	{
		close();
		if (onClose != null)
			onClose();
	}
}
