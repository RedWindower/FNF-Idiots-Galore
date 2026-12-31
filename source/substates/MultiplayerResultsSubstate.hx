package substates;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;

import backend.CoolUtil;
import backend.Multiplayer;
import states.MainMenuState;
import states.MultiplayerLobbyState;
import states.PlayState;

/**
 * Side-by-side 1v1 results overlay shown when a multiplayer song finishes.
 */
class MultiplayerResultsSubstate extends MusicBeatSubstate
{
	var options:Array<String> = ['Rematch', 'Back to Lobby', 'Disconnect'];
	var optionTexts:Array<FlxText> = [];
	var curSelected:Int = 0;
	var partnerTxt:FlxText;
	var verdictTxt:FlxText;
	var canAct:Bool = false;

	override function create()
	{
		cameras = [FlxG.cameras.list[FlxG.cameras.list.length - 1]];

		var bg:FlxSprite = new FlxSprite().makeGraphic(FlxG.width, FlxG.height, FlxColor.BLACK);
		bg.scrollFactor.set();
		bg.alpha = 0;
		add(bg);
		FlxTween.tween(bg, {alpha: 0.78}, 0.35, {ease: FlxEase.quadOut});

		var header:FlxText = new FlxText(0, 48, FlxG.width, 'MULTIPLAYER RESULTS', 40);
		header.setFormat(Paths.font('vcr.ttf'), 40, 0xFFFFE97F, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		header.scrollFactor.set();
		add(header);

		var songLabel:FlxText = new FlxText(0, 98, FlxG.width, PlayState.SONG != null ? PlayState.SONG.song.toUpperCase() : '', 22);
		songLabel.setFormat(Paths.font('vcr.ttf'), 22, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		songLabel.scrollFactor.set();
		add(songLabel);

		verdictTxt = new FlxText(0, 145, FlxG.width, '', 48);
		verdictTxt.setFormat(Paths.font('vcr.ttf'), 48, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		verdictTxt.scrollFactor.set();
		add(verdictTxt);

		// Local player card (left)
		var localCard:FlxSprite = new FlxSprite(120, 230).makeGraphic(480, 230, 0xFF1E1E2B);
		localCard.alpha = 0.92;
		localCard.scrollFactor.set();
		add(localCard);

		var localRole:String = Multiplayer.localIsBF ? 'BOYFRIEND' : 'OPPONENT';
		var localText:FlxText = new FlxText(145, 250, 430,
			'YOU - ${Multiplayer.localName}\n'
			+ 'Side: $localRole\n\n'
			+ 'Score: ${Multiplayer.localStats.score}\n'
			+ 'Accuracy: ${CoolUtil.floorDecimal(Multiplayer.localStats.accuracy, 2)}%\n'
			+ 'Misses: ${Multiplayer.localStats.misses}\n'
			+ 'Hits: ${Multiplayer.localStats.hits}   ${Multiplayer.localStats.fc}', 22);
		localText.setFormat(Paths.font('vcr.ttf'), 22, Multiplayer.localIsBF ? 0xFF66CCFF : 0xFFFF88AA, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		localText.scrollFactor.set();
		add(localText);

		// Partner card (right)
		var remoteCard:FlxSprite = new FlxSprite(680, 230).makeGraphic(480, 230, 0xFF1E1E2B);
		remoteCard.alpha = 0.92;
		remoteCard.scrollFactor.set();
		add(remoteCard);

		partnerTxt = new FlxText(705, 250, 430, '', 22);
		partnerTxt.setFormat(Paths.font('vcr.ttf'), 22, Multiplayer.localIsBF ? 0xFFFF88AA : 0xFF66CCFF, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		partnerTxt.scrollFactor.set();
		add(partnerTxt);

		for (i in 0...options.length)
		{
			var txt:FlxText = new FlxText(0, 520 + i * 52, FlxG.width, options[i], 30);
			txt.setFormat(Paths.font('vcr.ttf'), 30, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
			txt.scrollFactor.set();
			add(txt);
			optionTexts.push(txt);
		}

		updateStatsDisplay();
		updateSelection();
		new flixel.util.FlxTimer().start(0.35, function(_) canAct = true);

		Multiplayer.onMessage = function(msg:Dynamic)
		{
			var t:String = Multiplayer.str(msg, 'type', '');
			if (t == 'mp_end')
			{
				Multiplayer.remoteStats.score = Multiplayer.int(msg, 'score', Multiplayer.remoteStats.score);
				Multiplayer.remoteStats.misses = Multiplayer.int(msg, 'misses', Multiplayer.remoteStats.misses);
				Multiplayer.remoteStats.hits = Multiplayer.int(msg, 'hits', Multiplayer.remoteStats.hits);
				Multiplayer.remoteStats.accuracy = Multiplayer.num(msg, 'acc', Multiplayer.remoteStats.accuracy);
				Multiplayer.remoteStats.fc = Multiplayer.str(msg, 'fc', Multiplayer.remoteStats.fc);
				Multiplayer.remoteStats.finished = true;
				updateStatsDisplay();
			}
			else if (t == 'mp_restart')
			{
				Multiplayer.resetMatchStats();
				MusicBeatState.resetState();
			}
			else if (t == 'mp_lobby')
			{
				Multiplayer.activeMode = 'lobby';
				MusicBeatState.switchState(new MultiplayerLobbyState());
			}
		};

		super.create();
	}

	function updateStatsDisplay():Void
	{
		var remoteRole:String = Multiplayer.localIsBF ? 'OPPONENT' : 'BOYFRIEND';
		var waitNote:String = Multiplayer.remoteStats.finished ? '' : ' (still playing...)';
		partnerTxt.text =
			'${Multiplayer.remoteName}$waitNote\n'
			+ 'Side: $remoteRole\n\n'
			+ 'Score: ${Multiplayer.remoteStats.score}\n'
			+ 'Accuracy: ${CoolUtil.floorDecimal(Multiplayer.remoteStats.accuracy, 2)}%\n'
			+ 'Misses: ${Multiplayer.remoteStats.misses}\n'
			+ 'Hits: ${Multiplayer.remoteStats.hits}   ${Multiplayer.remoteStats.fc}';

		var l:Int = Multiplayer.localStats.score;
		var r:Int = Multiplayer.remoteStats.score;
		if (l > r)
		{
			verdictTxt.text = 'YOU WIN!';
			verdictTxt.color = 0xFF7DFF91;
		}
		else if (l < r)
		{
			verdictTxt.text = 'YOU LOSE!';
			verdictTxt.color = 0xFFFF6B6B;
		}
		else
		{
			verdictTxt.text = 'TIE!';
			verdictTxt.color = 0xFFFFE97F;
		}
	}

	function updateSelection():Void
	{
		for (i in 0...optionTexts.length)
		{
			optionTexts[i].color = (i == curSelected) ? 0xFFFFE97F : FlxColor.WHITE;
			optionTexts[i].text = (i == curSelected) ? '> ${options[i]} <' : options[i];
		}
	}

	override function update(elapsed:Float)
	{
		Multiplayer.poll(elapsed);
		super.update(elapsed);
		if (!canAct) return;

		if (controls.UI_UP_P)
		{
			FlxG.sound.play(Paths.sound('scrollMenu'));
			curSelected = (curSelected - 1 + options.length) % options.length;
			updateSelection();
		}
		if (controls.UI_DOWN_P)
		{
			FlxG.sound.play(Paths.sound('scrollMenu'));
			curSelected = (curSelected + 1) % options.length;
			updateSelection();
		}
		if (controls.ACCEPT)
		{
			FlxG.sound.play(Paths.sound('confirmMenu'));
			switch (options[curSelected])
			{
				case 'Rematch':
					if (Multiplayer.isConnected) Multiplayer.send('mp_restart');
					Multiplayer.resetMatchStats();
					MusicBeatState.resetState();
				case 'Back to Lobby':
					if (Multiplayer.isConnected) Multiplayer.send('mp_lobby');
					Multiplayer.activeMode = 'lobby';
					MusicBeatState.switchState(new MultiplayerLobbyState());
				case 'Disconnect':
					Multiplayer.disconnect('Left results');
					MusicBeatState.switchState(new MainMenuState());
					FlxG.sound.playMusic(Paths.music('freakyMenu'));
			}
		}
	}
}
