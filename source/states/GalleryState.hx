package states;

#if sys
import openfl.display.BitmapData;
#end

class GalleryState extends MusicBeatState
{
	var images:Array<{name:String, path:String, source:String}> = [];
	var curSelected:Int = 0;
	var picture:FlxSprite;
	var nameTxt:FlxText;
	var counterTxt:FlxText;
	var sourceTxt:FlxText;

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
				if(file.toLowerCase().endsWith('.png') && !FileSystem.isDirectory(path))
					images.push({name: file.substr(0, file.length - 4), path: path, source: folder.source});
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

		nameTxt = label(55, 600, 800, '', 25, FlxColor.WHITE);
		sourceTxt = label(55, 634, 800, '', 15, 0xFFBDB4CF);
		counterTxt = label(890, 605, 290, '', 22, 0xFFF9D86C, RIGHT);
		label(40, FlxG.height - 35, FlxG.width - 80,
			'LEFT / RIGHT  BROWSE     BACK  EXIT', 16, FlxColor.WHITE, CENTER);

		if(images.length == 0)
		{
			nameTxt.text = 'No images found';
			sourceTxt.text = 'Add PNG files to images/gallery to display them here.';
		}
		else changeImage(0);
		super.create();
	}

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
		if(change != 0) FlxG.sound.play(Paths.sound('scrollMenu'));
		curSelected = FlxMath.wrap(curSelected + change, 0, images.length - 1);

		#if sys
		var image = images[curSelected];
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

		nameTxt.text = image.name.length > 45 ? image.name.substr(0, 42) + '...' : image.name;
		sourceTxt.text = image.source.length > 60 ? image.source.substr(0, 57) + '...' : image.source;
		counterTxt.text = '<  ' + (curSelected + 1) + ' / ' + images.length + '  >';
		#end
	}

	override function update(elapsed:Float)
	{
		if(controls.UI_LEFT_P) changeImage(-1);
		if(controls.UI_RIGHT_P) changeImage(1);
		if(FlxG.mouse.wheel != 0) changeImage(-FlxG.mouse.wheel);
		if(controls.BACK)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'));
			MusicBeatState.switchState(new MainMenuState());
			return;
		}
		super.update(elapsed);
	}
}
