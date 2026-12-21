package cutscenes;

import flixel.FlxBasic;
import flixel.sound.FlxSound;
import objects.Character;
import cutscenes.CutsceneData;
import states.PlayState;

/**
 * Plays a `CutsceneFile` of type "scripted" inside PlayState, the same way Tank.hx does its
 * hardcoded intros: sprites get added around the characters, a CutsceneHandler fires timed
 * events, and when `endTime` is hit the countdown (or endSong) runs.
 */
class ScriptedCutscene
{
	public var handler:CutsceneHandler;
	public var sprites:Map<String, FlxSprite> = [];
	public var finished:Bool = false;

	var game:PlayState;
	var data:CutsceneFile;
	var onDone:Void->Void;
	var sounds:Array<FlxSound> = [];
	var prevCamSpeed:Float = 1;
	var prevBFCallback:String->Void;
	var prevGFCallback:String->Void;
	var prevDadCallback:String->Void;

	public function new(data:CutsceneFile, onDone:Void->Void)
	{
		this.game = PlayState.instance;
		this.data = data;
		this.onDone = onDone;
	}

	public function start()
	{
		handler = new CutsceneHandler();
		handler.endTime = Math.max(data.endTime, 0.01);
		if (data.music != null && data.music.length > 0) handler.music = data.music;

		game.inCutscene = false; // keep camera lerping like Tank does
		if (data.hideDad) game.dadGroup.alpha = 0.00001;
		if (data.hideBF) game.boyfriendGroup.alpha = 0.00001;
		if (data.hideGF) game.gfGroup.alpha = 0.00001;
		if (data.hideHUD) game.camHUD.visible = false;

		prevCamSpeed = game.cameraSpeed;
		if (game.boyfriend != null) prevBFCallback = game.boyfriend.animation.finishCallback;
		if (game.gf != null) prevGFCallback = game.gf.animation.finishCallback;
		if (game.dad != null) prevDadCallback = game.dad.animation.finishCallback;

		for (obj in data.objects)
		{
			var spr:FlxSprite = buildObject(obj);
			if (spr == null) continue;
			sprites.set(obj.name, spr);
			handler.push(spr);
		}

		var anchor:Character = charFor(data.cameraTarget);
		if (anchor != null)
			game.camFollow.setPosition(anchor.getMidpoint().x + data.cameraX, anchor.getMidpoint().y + data.cameraY);
		if (data.cameraZoom != 0 && data.cameraZoom != 1)
			FlxG.camera.zoom = game.defaultCamZoom * data.cameraZoom;

		for (event in data.events)
		{
			var ev:CutsceneEvent = event;
			handler.timer(ev.time, function() runEvent(ev));
		}

		handler.finishCallback = finish;
	}

	function finish()
	{
		if (finished) return;
		finished = true;

		var timeForStuff:Float = Conductor.crochet / 1000 * 4.5;
		if (FlxG.sound.music != null && handler.music != null) FlxG.sound.music.fadeOut(timeForStuff);
		FlxTween.tween(FlxG.camera, {zoom: game.defaultCamZoom}, timeForStuff, {ease: FlxEase.quadInOut});

		for (snd in sounds)
		{
			snd.stop();
			FlxG.sound.list.remove(snd, true);
			snd.destroy();
		}
		sounds = [];

		game.dadGroup.alpha = 1;
		game.boyfriendGroup.alpha = 1;
		game.gfGroup.alpha = 1;
		game.camHUD.visible = true;
		game.cameraSpeed = prevCamSpeed;
		if (game.boyfriend != null) game.boyfriend.animation.finishCallback = prevBFCallback;
		if (game.gf != null)
		{
			game.gf.animation.finishCallback = prevGFCallback;
			game.gf.dance();
		}
		if (game.dad != null) game.dad.animation.finishCallback = prevDadCallback;

		if (onDone != null) onDone();
	}

	/** Skips straight to the end; used by the editor's test mode and `canSkip`. */
	public function skip()
	{
		if (handler == null || finished) return;
		handler.endTime = 0;
	}

	// ---- objects ----

	function buildObject(obj:CutsceneObject):FlxSprite
	{
		var anchor:Character = charFor(obj.relativeTo);
		var x:Float = obj.x + (anchor != null ? anchor.x : 0);
		var y:Float = obj.y + (anchor != null ? anchor.y : 0);
		var spr:FlxSprite = null;

		try
		{
			switch (obj.type)
			{
				#if flxanimate
				case 'animate':
					var atlas:FlxAnimate = new FlxAnimate(x, y);
					atlas.showPivot = false;
					Paths.loadAnimateAtlas(atlas, obj.image);
					for (anim in obj.animations)
					{
						if (anim.indices != null && anim.indices.length > 0)
							atlas.anim.addBySymbolIndices(anim.name, anim.prefix, anim.indices, anim.fps, anim.loop);
						else
							atlas.anim.addBySymbol(anim.name, anim.prefix, anim.fps, anim.loop);
					}
					if (obj.startAnim != null && obj.startAnim.length > 0) atlas.anim.play(obj.startAnim, true);
					spr = atlas;
				#end
				case 'image':
					spr = new FlxSprite(x, y).loadGraphic(Paths.image(obj.image));
				default:
					spr = new FlxSprite(x, y);
					spr.frames = Paths.getSparrowAtlas(obj.image);
					for (anim in obj.animations)
					{
						if (anim.indices != null && anim.indices.length > 0)
							spr.animation.addByIndices(anim.name, anim.prefix, anim.indices, '', anim.fps, anim.loop);
						else
							spr.animation.addByPrefix(anim.name, anim.prefix, anim.fps, anim.loop);
					}
					if (obj.startAnim != null && obj.startAnim.length > 0) spr.animation.play(obj.startAnim, true);
			}
		}
		catch (e:Dynamic)
		{
			trace('Cutscene object "${obj.name}" failed to load: $e');
			return null;
		}

		spr.antialiasing = obj.antialiasing && ClientPrefs.data.antialiasing;
		spr.alpha = obj.alpha;
		spr.flipX = obj.flipX;
		if (obj.scale != 1)
		{
			spr.scale.set(obj.scale, obj.scale);
			spr.updateHitbox();
		}

		switch (obj.layer)
		{
			case 'behindDad': game.addBehindDad(spr);
			case 'behindGF': game.addBehindGF(spr);
			case 'behindBF': game.addBehindBF(spr);
			default: game.add(spr);
		}
		return spr;
	}

	// ---- events ----

	function runEvent(ev:CutsceneEvent)
	{
		switch (ev.type)
		{
			case 'sound':
				var snd:FlxSound = new FlxSound().loadEmbedded(Paths.sound(ev.value));
				snd.looped = ev.loop == true;
				FlxG.sound.list.add(snd);
				sounds.push(snd);
				snd.play(true);

			case 'music':
				FlxG.sound.playMusic(Paths.music(ev.value), ev.number != null && ev.number > 0 ? ev.number : 1, ev.loop == true);

			case 'camera':
				var anchor:Character = charFor(ev.target);
				var tx:Float = ev.x != null ? ev.x : 0;
				var ty:Float = ev.y != null ? ev.y : 0;
				if (anchor != null)
				{
					tx += anchor.getMidpoint().x;
					ty += anchor.getMidpoint().y;
				}
				else if (ev.relative == true)
				{
					tx += game.camFollow.x;
					ty += game.camFollow.y;
				}
				if (ev.duration != null && ev.duration > 0)
					FlxTween.tween(game.camFollow, {x: tx, y: ty}, ev.duration, {ease: CutsceneData.easeFromString(ev.ease)});
				else
					game.camFollow.setPosition(tx, ty);

			case 'snapCamera':
				FlxG.camera.snapToTarget();
				if (ev.number != null && ev.number > 0) game.cameraSpeed = ev.number;

			case 'zoom':
				var target:Float = game.defaultCamZoom * (ev.number != null ? ev.number : 1);
				if (ev.duration != null && ev.duration > 0)
					FlxTween.tween(FlxG.camera, {zoom: target}, ev.duration, {ease: CutsceneData.easeFromString(ev.ease)});
				else
					FlxG.camera.zoom = target;

			case 'charAnim':
				var char:Character = charFor(ev.target);
				if (char != null && ev.value != null)
				{
					char.playAnim(ev.value, true);
					char.specialAnim = true;
					if (ev.loop == true)
					{
						var animName:String = ev.value;
						char.animation.finishCallback = function(name:String) char.playAnim(animName, true);
					}
				}

			case 'objAnim':
				var spr:FlxSprite = sprites.get(ev.target);
				if (spr != null && ev.value != null)
				{
					#if flxanimate
					if (spr is FlxAnimate) cast(spr, FlxAnimate).anim.play(ev.value, true);
					else
					#end
					spr.animation.play(ev.value, true);
				}

			case 'show' | 'hide':
				var alpha:Float = ev.type == 'show' ? 1 : 0.00001;
				switch (ev.target)
				{
					case 'bf': game.boyfriendGroup.alpha = alpha;
					case 'dad': game.dadGroup.alpha = alpha;
					case 'gf': game.gfGroup.alpha = alpha;
					case 'hud': game.camHUD.visible = ev.type == 'show';
					default:
						var spr:FlxSprite = sprites.get(ev.target);
						if (spr != null) spr.visible = ev.type == 'show';
				}

			case 'tween':
				var spr:FlxBasic = sprites.get(ev.target);
				if (spr == null) spr = charFor(ev.target);
				if (spr != null)
				{
					var values:Dynamic = {};
					if (ev.x != null) Reflect.setField(values, 'x', (ev.relative == true ? cast(spr, FlxSprite).x : 0) + ev.x);
					if (ev.y != null) Reflect.setField(values, 'y', (ev.relative == true ? cast(spr, FlxSprite).y : 0) + ev.y);
					if (ev.number != null) Reflect.setField(values, 'alpha', ev.number);
					FlxTween.tween(spr, values, ev.duration != null && ev.duration > 0 ? ev.duration : 1, {ease: CutsceneData.easeFromString(ev.ease)});
				}

			case 'flash':
				var color:FlxColor = ev.value != null && ev.value.length > 0 ? FlxColor.fromString(ev.value) : FlxColor.WHITE;
				FlxG.camera.flash(color, ev.duration != null && ev.duration > 0 ? ev.duration : 0.5);

			case 'shake':
				FlxG.camera.shake(ev.number != null ? ev.number : 0.01, ev.duration != null && ev.duration > 0 ? ev.duration : 0.3);
		}
	}

	function charFor(name:String):Character
	{
		if (name == null) return null;
		return switch (name)
		{
			case 'bf', 'boyfriend': game.boyfriend;
			case 'dad', 'opponent': game.dad;
			case 'gf', 'girlfriend': game.gf;
			default: null;
		}
	}
}
