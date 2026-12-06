package states;

import backend.MusicBeatSubstate;
import backend.Song;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.addons.ui.FlxInputText;

class TerminalSubState extends MusicBeatSubstate
{
	var onExit:Bool->Void;
	var input:FlxInputText;
	var output:FlxText;
	var transition:FlxSprite;
	var ready:Bool = false;
	var transcript:Array<String> = [
		'Microsoft Windows [Version 10.0.19045.0]',
		'(c) Microsoft Corporation. All rights reserved.',
		''
	];
	var leaving:Bool = false;
	var prompt:String = 'C:\\Users\\Player>';

	public function new(onExit:Bool->Void)
	{
		super();
		this.onExit = onExit;
	}

	override function create()
	{
		super.create();

		var windowWidth:Int = Std.int(FlxG.width * 0.82);
		var windowHeight:Int = Std.int(FlxG.height * 0.78);
		var windowX:Int = Std.int((FlxG.width - windowWidth) / 2);
		var windowY:Int = Std.int((FlxG.height - windowHeight) / 2);
		var titleHeight:Int = 34;

		var backdrop:FlxSprite = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
		backdrop.scrollFactor.set();
		add(backdrop);

		var titleBar:FlxSprite = new FlxSprite(windowX, windowY).makeGraphic(windowWidth, titleHeight, 0xFFCCCCCC);
		titleBar.scrollFactor.set();
		add(titleBar);

		var window:FlxSprite = new FlxSprite(windowX, windowY + titleHeight).makeGraphic(windowWidth, windowHeight - titleHeight, FlxColor.BLACK);
		window.scrollFactor.set();
		add(window);

		var title:FlxText = new FlxText(windowX + 12, windowY + 7, windowWidth - 24, 'Command Prompt', 18);
		title.setFormat(Paths.font('vcr.ttf'), 18, FlxColor.BLACK, LEFT);
		title.scrollFactor.set();
		add(title);

		var innerX:Float = windowX + 24;
		var innerY:Float = windowY + titleHeight + 20;
		var inputY:Float = windowY + windowHeight - 42;
		output = new FlxText(innerX, innerY, windowWidth - 48, transcript.join('\n'), 18);
		output.setFormat(Paths.font('vcr.ttf'), 18, FlxColor.WHITE, LEFT);
		output.scrollFactor.set();
		add(output);

		var promptText:FlxText = new FlxText(innerX, inputY, 170, prompt, 18);
		promptText.setFormat(Paths.font('vcr.ttf'), 18, FlxColor.WHITE, LEFT);
		promptText.scrollFactor.set();
		add(promptText);

		input = new FlxInputText(innerX + promptText.width, inputY, windowWidth - Std.int(promptText.width) - 48, '', 18, FlxColor.WHITE, FlxColor.BLACK);
		input.scrollFactor.set();
		add(input);

		transition = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
		transition.scrollFactor.set();
		add(transition);
		FlxTween.tween(transition, {alpha: 0}, 0.35, {onComplete: function(tween:FlxTween)
		{
			ready = true;
			input.hasFocus = true;
		}});

		FlxG.mouse.visible = false;
	}

	override function update(elapsed:Float)
	{
		ClientPrefs.toggleVolumeKeys(false);
		if (ready && !leaving && FlxG.keys.justPressed.ESCAPE)
		{
			leave(false);
		}
		else if (ready && !leaving && FlxG.keys.justPressed.ENTER)
			runCommand();
		super.update(elapsed);
		if (ready && !leaving && !input.hasFocus)
			input.hasFocus = true;
	}

	function runCommand()
	{
		var command:String = input.text.trim();
		input.text = '';
		input.caretIndex = 0;
		if (command.length == 0)
			return;

		transcript.push(prompt + command);
		switch (command.toLowerCase())
		{
			case '/help':
				transcript.push('Available commands:');
				transcript.push('  /help             Lists available commands.');
				transcript.push('  /play  Starts A Song.');
			case '/play scratch-it':
				output.text = transcript.join('\n');
				leave(true, 'scratch-it');
				return;
			case '/play scenery':
				output.text = transcript.join('\n');
				leave(true, 'scenery');
				return;
			case '/play':
				transcript.push('u gotta type a fucking song dickweed :/');
			default:
				transcript.push("'" + command + "' is not recognized as a command. Type /help for a list of commands.");
		}

		if (transcript.length > 30)
			transcript.splice(0, transcript.length - 30);
		output.text = transcript.join('\n');
	}

	function leave(launchedSong:Bool, song:String = 'scratch-it')
	{
		if (leaving)
			return;
		leaving = true;
		input.hasFocus = false;
		FlxTween.tween(transition, {alpha: 1}, 0.35, {onComplete: function(tween:FlxTween)
		{
			ClientPrefs.toggleVolumeKeys(true);
			close();
			onExit(launchedSong);
			if (launchedSong)
			{
				PlayState.SONG = Song.loadFromJson(song, song);
				PlayState.isStoryMode = false;
				PlayState.storyDifficulty = 1;
				LoadingState.loadAndSwitchState(new PlayState());
			}
		}});
	}
}
