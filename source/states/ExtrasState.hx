package states;

import lime.app.Application;
import substates.ResetDataSubState;

class ExtrasState extends MusicBeatState
{
	var options:Array<String> = ['Replays', 'Reset Data'];
	var curSelected:Int = 0;
	var optionTexts:Array<FlxText> = [];

	override function create()
	{
		#if desktop
		options.push('Quit Game');
		#end

		var bg:FlxSprite = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.color = 0xFF202020;
		add(bg);

		var title:FlxText = new FlxText(0, 100, FlxG.width, 'EXTRAS', 40);
		title.setFormat(Paths.font('vcr.ttf'), 40, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		add(title);

		for (i in 0...options.length)
		{
			var option:FlxText = new FlxText(0, 240 + i * 75, FlxG.width, options[i], 30);
			option.setFormat(Paths.font('vcr.ttf'), 30, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
			optionTexts.push(option);
			add(option);
		}

		updateSelection();
		FlxG.mouse.visible = false;
		super.create();
	}

	override function update(elapsed:Float)
	{
		if (controls.UI_UP_P)
			changeSelection(-1);
		else if (controls.UI_DOWN_P)
			changeSelection(1);
		else if (controls.ACCEPT)
			confirmSelection();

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
		curSelected = FlxMath.wrap(curSelected + change, 0, options.length - 1);
		FlxG.sound.play(Paths.sound('scrollMenu'));
		updateSelection();
	}

	function updateSelection():Void
	{
		for (i in 0...optionTexts.length)
			optionTexts[i].color = i == curSelected ? FlxColor.YELLOW : FlxColor.WHITE;
	}

	function confirmSelection():Void
	{
		FlxG.sound.play(Paths.sound('confirmMenu'));
		switch (options[curSelected])
		{
			case 'Replays':
				MusicBeatState.switchState(new ReplaysState());
			case 'Reset Data':
				persistentUpdate = false;
				openSubState(new ResetDataSubState(function()
				{
					persistentUpdate = true;
				}));
			#if desktop
			case 'Quit Game':
				FlxTween.tween(FlxG.camera, {zoom: 0.05}, 0.8, {
					ease: FlxEase.quadIn,
					onComplete: function(tween:FlxTween)
					{
						if (Application.current != null && Application.current.window != null)
							Application.current.window.close();
					}
				});
			#end
		}
	}
}
