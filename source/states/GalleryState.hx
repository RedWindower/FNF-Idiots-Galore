package states;

#if sys
import openfl.display.BitmapData;
import haxe.Json;
import haxe.io.Path;
#end
#if (cpp && !mobile)
import vlc.VlcBitmap;
#end

typedef GalleryEntry = {
	var name:String;
	var path:String;
	var source:String;
	var artist:String;
	var isVideo:Bool;
	var metadataError:String;
}

class GalleryState extends MusicBeatState
{
	var images:Array<GalleryEntry> = [];
	var curSelected:Int = 0;
	var picture:FlxSprite;
	var nameTxt:FlxText;
	var counterTxt:FlxText;
	var sourceTxt:FlxText;
	var previewTxt:FlxText;
	#if (cpp && !mobile)
	var video:VlcBitmap;
	var videoFinished:Bool = false;
	var videoFailed:Bool = false;
	var musicWasPlaying:Bool = false;
	#end

	override function create()
	{
		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Viewing the Gallery", null);
		#end

		var bg:FlxSprite = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.antialiasing = ClientPrefs.data.antialiasing;
		bg.color = 0xFF3B3657;
		bg.screenCenter();
		add(bg);
		panel(0, 0, FlxG.width, FlxG.height, 0xFF11101D, 0.65);

		#if sys
		var folders:Array<{path:String, source:String}> = [
			{path: Paths.getSharedPath('images/gallery/'), source: 'BASE GAME'}
		];
		#if MODS_ALLOWED
		folders.push({path: Paths.mods('images/gallery/'), source: 'MODS'});
		for (mod in Mods.parseList().enabled)
			folders.push({path: Paths.mods(mod + '/images/gallery/'), source: mod});
		#end

		for (folder in folders)
		{
			if(!FileSystem.exists(folder.path) || !FileSystem.isDirectory(folder.path)) continue;
			for (file in FileSystem.readDirectory(folder.path))
			{
				var path:String = folder.path + file;
				var extension:String = Path.extension(file).toLowerCase();
				if((extension == 'png' || extension == 'mp4') && !FileSystem.isDirectory(path))
					images.push(loadEntry(path, file, folder.source, extension == 'mp4'));
			}
		}
		images.sort(function(a, b) {
			var left:String = a.name.toLowerCase() + '\n' + a.source.toLowerCase();
			var right:String = b.name.toLowerCase() + '\n' + b.source.toLowerCase();
			return left < right ? -1 : (left > right ? 1 : 0);
		});
		#end

		label(48, 24, 800, 'THE GALLERY', 38, FlxColor.WHITE);
		label(50, 72, 800, 'ART, CONCEPTS AND OTHER GOOD STUFF', 16, 0xFFBDB4CF);
		panel(40, 110, 1200, 475, 0xFF171522, 0.9);
		panel(55, 125, 1170, 445, 0xFF0D0C14, 1);

		picture = new FlxSprite();
		picture.antialiasing = ClientPrefs.data.antialiasing;
		add(picture);
		previewTxt = label(65, 310, 1150, '', 22, FlxColor.WHITE, CENTER);

		nameTxt = label(55, 600, 800, '', 25, FlxColor.WHITE);
		sourceTxt = label(55, 632, 1160, '', 15, 0xFFBDB4CF);
		counterTxt = label(890, 605, 290, '', 22, 0xFFF9D86C, RIGHT);
		label(40, FlxG.height - 35, FlxG.width - 80,
			'LEFT / RIGHT  BROWSE     ACCEPT  PLAY / STOP VIDEO     BACK  EXIT', 16, FlxColor.WHITE, CENTER);

		if(images.length == 0)
		{
			nameTxt.text = 'No gallery entries found';
			sourceTxt.text = 'Add PNG or MP4 files to images/gallery to display them here.';
		}
		else changeImage(0);
		super.create();
	}

	#if sys
	function loadEntry(path:String, file:String, source:String, isVideo:Bool):GalleryEntry
	{
		var entry:GalleryEntry = {
			name: Path.withoutExtension(file), path: path, source: source,
			artist: '', isVideo: isVideo, metadataError: ''
		};
		var metadataPath:String = Path.withoutExtension(path) + '.json';
		if(FileSystem.exists(metadataPath))
		{
			try
			{
				var metadata:Dynamic = Json.parse(File.getContent(metadataPath));
				if(metadata == null || !Reflect.isObject(metadata) || Std.isOfType(metadata, Array))
					throw 'Expected a JSON object';
				for(field in ['title', 'artist'])
				{
					var value:Dynamic = Reflect.field(metadata, field);
					if(value != null && !Std.isOfType(value, String))
						throw 'Expected "$field" to be a string';
				}
				var title:String = Reflect.field(metadata, 'title');
				var artist:String = Reflect.field(metadata, 'artist');
				if(title != null && title.trim().length > 0) entry.name = title.trim();
				if(artist != null) entry.artist = artist.trim();
			}
			catch(error:Dynamic)
			{
				entry.metadataError = 'Invalid credits JSON (see log)';
				FlxG.log.error('Gallery metadata error in $metadataPath: $error');
			}
		}
		return entry;
	}
	#end

	function panel(x:Float, y:Float, width:Int, height:Int, color:FlxColor, alpha:Float)
	{
		var sprite:FlxSprite = new FlxSprite(x, y).makeGraphic(width, height, color);
		sprite.alpha = alpha;
		add(sprite);
	}

	function label(x:Float, y:Float, width:Float, text:String, size:Int, color:FlxColor,
		alignment:flixel.text.FlxText.FlxTextAlign = LEFT):FlxText
	{
		var result:FlxText = new FlxText(x, y, width, text, size);
		result.setFormat(Paths.font('vcr.ttf'), size, color, alignment);
		add(result);
		return result;
	}

	function changeImage(change:Int)
	{
		if(images.length == 0) return;
		stopVideo();
		if(change != 0) FlxG.sound.play(Paths.sound('scrollMenu'));
		curSelected = FlxMath.wrap(curSelected + change, 0, images.length - 1);

		#if sys
		var image = images[curSelected];
		picture.visible = !image.isVideo;
		previewTxt.text = image.isVideo ? 'VIDEO\nPress ACCEPT to play' : '';
		#if !(cpp && !mobile)
		if(image.isVideo) previewTxt.text = 'Video playback is not supported on this platform.';
		#end
		if(!image.isVideo)
		{
			var graphic = Paths.currentTrackedAssets.get(image.path);
			if(graphic == null)
				graphic = Paths.cacheBitmap(image.path, BitmapData.fromFile(image.path));
			else
				Paths.localTrackedAssets.push(image.path);
			picture.loadGraphic(graphic);
			var scale:Float = Math.min(1150 / picture.frameWidth, 425 / picture.frameHeight);
			scale = Math.min(scale, 1);
			picture.scale.set(scale, scale);
			picture.updateHitbox();
			picture.x = (FlxG.width - picture.width) / 2;
			picture.y = 125 + (445 - picture.height) / 2;
		}

		nameTxt.text = image.name.length > 45 ? image.name.substr(0, 42) + '...' : image.name;
		sourceTxt.text = image.source + (image.artist.length > 0 ? '  |  By ' + image.artist : '');
		if(image.metadataError.length > 0) sourceTxt.text += '  |  ' + image.metadataError;
		counterTxt.text = '<  ' + (curSelected + 1) + ' / ' + images.length + '  >';
		#end
	}

	function playVideo():Void
	{
		#if (cpp && !mobile)
		if(video != null)
		{
			stopVideo();
			previewTxt.text = 'VIDEO\nPress ACCEPT to play';
			return;
		}
		var entry = images[curSelected];
		videoFinished = false;
		videoFailed = false;
		previewTxt.text = 'Loading video...';
		musicWasPlaying = FlxG.sound.music != null && FlxG.sound.music.playing;
		if(musicWasPlaying) FlxG.sound.music.pause();
		video = new VlcBitmap();
		video.inWindow = false;
		video.fullscreen = false;
		video.visible = false;
		video.onVideoReady = function()
		{
			updateVideoBounds();
			video.visible = true;
			previewTxt.text = '';
		};
		video.onComplete = function() videoFinished = true;
		video.onError = function()
		{
			FlxG.log.error('Unable to play gallery video: ' + entry.path);
			videoFailed = true;
		};
		FlxG.stage.addChild(video);
		video.volume = FlxG.sound.muted ? 0 : FlxG.sound.volume;
		var path:String = FileSystem.fullPath(entry.path).split('\\').join('/');
		var parts:Array<String> = path.split('/');
		for(i in 0...parts.length)
			if(!(i == 0 && parts[i].endsWith(':'))) parts[i] = StringTools.urlEncode(parts[i]);
		video.play('file://' + (path.startsWith('/') ? '' : '/') + parts.join('/'));
		#end
	}

	#if (cpp && !mobile)
	function updateVideoBounds():Void
	{
		if(video == null || video.videoWidth <= 0 || video.videoHeight <= 0) return;
		var gameScale:Float = Math.min(FlxG.stage.stageWidth / FlxG.width, FlxG.stage.stageHeight / FlxG.height);
		var scale:Float = Math.min(1150 / video.videoWidth, 425 / video.videoHeight) * gameScale;
		video.width = video.videoWidth * scale;
		video.height = video.videoHeight * scale;
		video.x = (FlxG.stage.stageWidth - video.width) / 2;
		video.y = (FlxG.stage.stageHeight - FlxG.height * gameScale) / 2
			+ 125 * gameScale + (445 * gameScale - video.height) / 2;
	}
	#end

	function stopVideo():Void
	{
		#if (cpp && !mobile)
		if(video == null) return;
		video.onVideoReady = null;
		video.onComplete = null;
		video.onError = null;
		var bitmap = video.bitmapData;
		video.dispose();
		if(video.parent != null) video.parent.removeChild(video);
		video.bitmapData = null;
		if(bitmap != null) bitmap.dispose();
		video = null;
		if(musicWasPlaying && FlxG.sound.music != null) FlxG.sound.music.resume();
		musicWasPlaying = false;
		#end
	}

	override function update(elapsed:Float)
	{
		#if (cpp && !mobile)
		if(video != null)
		{
			if(videoFinished || videoFailed)
			{
				stopVideo();
				previewTxt.text = videoFailed ? 'Could not play video (see log).\nPress ACCEPT to retry.' : 'VIDEO\nPress ACCEPT to replay';
			}
			else
			{
				updateVideoBounds();
				video.volume = FlxG.sound.muted ? 0 : FlxG.sound.volume;
			}
		}
		#end
		if(controls.UI_LEFT_P) changeImage(-1);
		if(controls.UI_RIGHT_P) changeImage(1);
		if(FlxG.mouse.wheel != 0) changeImage(-FlxG.mouse.wheel);
		if(controls.ACCEPT && images.length > 0 && images[curSelected].isVideo) playVideo();
		if(controls.BACK)
		{
			stopVideo();
			FlxG.sound.play(Paths.sound('cancelMenu'));
			MusicBeatState.switchState(new MainMenuState());
			return;
		}
		super.update(elapsed);
	}

	override function destroy()
	{
		stopVideo();
		super.destroy();
	}
}
