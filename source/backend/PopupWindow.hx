package backend;

import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxFrame;
import flixel.graphics.tile.FlxDrawTrianglesItem;
import flixel.math.FlxMatrix;
import flixel.system.FlxAssets.FlxShader;
import flixel.util.FlxDestroyUtil;
import lime.app.Application;
import openfl.display.BitmapData;
import openfl.display.BlendMode;
import openfl.display.ShaderParameter;
import openfl.display.Window;
import openfl.events.KeyboardEvent;
import openfl.geom.ColorTransform;
import openfl.geom.Point;
import openfl.geom.Rectangle;
#if !flash
import flixel.addons.display.FlxRuntimeShader;
#end

/**
 * A borderless, always-on-top, transparent OS window that Flixel cameras can draw into.
 * Ported from the "expunged.dat" window in VS Dave's Exploitation, but instead of
 * hand-copying bitmaps it hosts real `FlxCamera`s, so anything (characters, notes,
 * splashes, shaders...) can be shown by simply setting `sprite.cameras`.
 *
 * The pixel color `RGB(1, 1, 1)` is the transparency key (see `PlatformUtil`).
 */
class PopupWindow
{
	public static inline var TRANSPARENT_KEY:Int = 0x010101;

	public var window(default, null):Window;
	public var title(default, null):String;
	public var width(default, null):Int;
	public var height(default, null):Int;
	public var cameras(default, null):Array<PopupWindowCamera> = [];

	/** Where the window should be on the screen, applied by `update()`. Tween this to move the window. */
	public var pos:FlxPoint = FlxPoint.get();

	/** Called when the OS closed the window on its own (Alt+F4, etc). */
	public var onClosed:Void->Void;

	public var closed(default, null):Bool = false;
	var windowClosed:Bool = false;

	public function new(title:String, width:Int, height:Int)
	{
		this.title = title;
		this.width = width;
		this.height = height;

		window = cast Application.current.createWindow({
			title: title,
			width: width,
			height: height,
			borderless: true,
			alwaysOnTop: true,
			resizable: false
		});

		window.stage.color = TRANSPARENT_KEY;
		// keyboard input still has to reach the game if this window grabs focus
		@:privateAccess
		{
			window.stage.addEventListener(KeyboardEvent.KEY_DOWN, FlxG.keys.onKeyDown);
			window.stage.addEventListener(KeyboardEvent.KEY_UP, FlxG.keys.onKeyUp);
		}
		window.onClose.add(onWindowClose);

		PlatformUtil.makeWindowTransparent(title);

		pos.set(window.x, window.y);
	}

	/**
	 * Registers the camera with Flixel (not as a default draw target) and moves its
	 * display sprite into this window. Returns the camera for chaining.
	 */
	public function addCamera(cam:PopupWindowCamera):PopupWindowCamera
	{
		FlxG.cameras.add(cam, false);
		window.stage.addChild(cam.flashSprite);
		cameras.push(cam);
		return cam;
	}

	public function update():Void
	{
		if (closed || windowClosed || window == null)
			return;
		window.x = Std.int(pos.x);
		window.y = Std.int(pos.y);
	}

	/**
	 * Gives the cameras back to the main game window (destroying them) and closes the OS window.
	 * Anything that had `cameras` pointing at these cameras must be reset before calling this.
	 */
	public function close():Void
	{
		if (closed)
			return;
		closed = true;

		for (cam in cameras)
		{
			if (FlxG.cameras.list.contains(cam))
			{
				// FlxG.cameras.remove() expects the sprite to be a child of the game
				FlxG.game.addChild(cam.flashSprite);
				FlxG.cameras.remove(cam);
			}
			else if (!cam.isDestroyed)
			{
				// already dropped from the camera list (e.g. FlxG.cameras.reset() on a state switch)
				cam.destroy();
			}
		}
		cameras = [];

		if (window != null)
		{
			window.onClose.remove(onWindowClose);
			if (!windowClosed)
			{
				windowClosed = true;
				window.close();
			}
			window = null;
		}
		FlxTween.cancelTweensOf(pos);
		pos = FlxDestroyUtil.put(pos);
	}

	function onWindowClose():Void
	{
		windowClosed = true;
		if (!closed && onClosed != null)
			onClosed();
	}
}

/**
 * Camera meant to live inside a `PopupWindow`.
 *
 * Every window has its own GL context and OpenFL re-creates (and leaks) a texture each
 * time a `BitmapData` is drawn by a different context than the last one, so sharing a
 * graphic between the main window and a popup is a no-go. This camera therefore draws
 * private clones of every graphic/shader it receives. Graphics that are *only* drawn by
 * this window (e.g. a character that was hidden in the main window) can be listed in
 * `exclusiveGraphics` to skip the clone.
 */
class PopupWindowCamera extends FlxCamera
{
	static var cloneCount:Int = 0;

	public var exclusiveGraphics:Array<FlxGraphic> = [];
	public var isDestroyed(default, null):Bool = false;

	var graphicClones:Map<FlxGraphic, FlxGraphic> = new Map<FlxGraphic, FlxGraphic>();
	var shaderClones:Map<FlxShader, FlxShader> = new Map<FlxShader, FlxShader>();
	var defaultShader:FlxShader = new FlxShader();

	public function new(X:Float = 0, Y:Float = 0, Width:Int = 0, Height:Int = 0, Zoom:Float = 0)
	{
		// older Flixel versions only take Int positions here; x/y themselves are Floats
		super(Std.int(X), Std.int(Y), Width, Height, Zoom);
		x = X;
		y = Y;
		bgColor = FlxColor.TRANSPARENT;
	}

	override public function drawPixels(?frame:FlxFrame, ?pixels:BitmapData, matrix:FlxMatrix, ?transform:ColorTransform, ?blend:BlendMode,
			?smoothing:Bool = false, ?shader:FlxShader):Void
	{
		if (frame == null)
		{
			super.drawPixels(frame, pixels, matrix, transform, blend, smoothing, localShader(shader));
			return;
		}

		var originalParent:FlxGraphic = frame.parent;
		frame.parent = localGraphic(originalParent);
		super.drawPixels(frame, pixels, matrix, transform, blend, smoothing, localShader(shader));
		frame.parent = originalParent;
	}

	override public function copyPixels(?frame:FlxFrame, ?pixels:BitmapData, ?sourceRect:Rectangle, destPoint:Point, ?transform:ColorTransform,
			?blend:BlendMode, ?smoothing:Bool = false, ?shader:FlxShader):Void
	{
		if (frame == null)
		{
			super.copyPixels(frame, pixels, sourceRect, destPoint, transform, blend, smoothing, localShader(shader));
			return;
		}

		var originalParent:FlxGraphic = frame.parent;
		frame.parent = localGraphic(originalParent);
		super.copyPixels(frame, pixels, sourceRect, destPoint, transform, blend, smoothing, localShader(shader));
		frame.parent = originalParent;
	}

	override public function drawTriangles(graphic:FlxGraphic, vertices:DrawData<Float>, indices:DrawData<Int>, uvtData:DrawData<Float>,
			?colors:DrawData<Int>, ?position:FlxPoint, ?blend:BlendMode, repeat:Bool = false, smoothing:Bool = false, ?transform:ColorTransform,
			?shader:FlxShader):Void
	{
		super.drawTriangles(localGraphic(graphic), vertices, indices, uvtData, colors, position, blend, repeat, smoothing, transform, localShader(shader));
	}

	function localGraphic(graphic:FlxGraphic):FlxGraphic
	{
		if (graphic == null || exclusiveGraphics.contains(graphic))
			return graphic;

		var clone:FlxGraphic = graphicClones.get(graphic);
		if (clone == null)
		{
			// GPU-only bitmaps ("Cache on GPU") have no pixels left to clone
			if (graphic.bitmap == null || graphic.bitmap.image == null)
				return graphic;

			clone = FlxGraphic.fromGraphic(graphic, true, 'popupwindow:${graphic.key}:${cloneCount++}');
			clone.persist = true;
			clone.destroyOnNoUse = false;
			graphicClones.set(graphic, clone);
		}
		return clone;
	}

	function localShader(shader:FlxShader):FlxShader
	{
		if (shader == null)
			return defaultShader;

		var clone:FlxShader = shaderClones.get(shader);
		if (clone == null)
		{
			clone = cloneShader(shader);
			if (clone == null)
				clone = shader; // couldn't clone, better to try the original than to draw nothing
			shaderClones.set(shader, clone);
		}

		if (clone != shader)
			syncShaderUniforms(shader, clone);
		return clone;
	}

	static function cloneShader(shader:FlxShader):FlxShader
	{
		try
		{
			#if !flash
			if (Std.isOfType(shader, FlxRuntimeShader))
				return new FlxRuntimeShader(shader.glFragmentSource, shader.glVertexSource);
			#end
			return Type.createInstance(Type.getClass(shader), []);
		}
		catch (e:Dynamic)
		{
			FlxG.log.warn('PopupWindowCamera: could not clone shader ${Type.getClassName(Type.getClass(shader))}: $e');
			return null;
		}
	}

	static function syncShaderUniforms(from:FlxShader, to:FlxShader):Void
	{
		for (name in Reflect.fields(from.data))
		{
			var src:Dynamic = Reflect.field(from.data, name);
			var dst:Dynamic = Reflect.field(to.data, name);
			if (src == null || dst == null)
				continue;
			if (Std.isOfType(src, ShaderParameter) && Std.isOfType(dst, ShaderParameter))
				dst.value = src.value;
		}
	}

	override public function destroy():Void
	{
		if (isDestroyed)
			return;
		isDestroyed = true;

		// the sprite may still be sitting in a popup window's stage
		if (flashSprite != null && flashSprite.parent != null)
			flashSprite.parent.removeChild(flashSprite);

		super.destroy();

		if (graphicClones != null)
		{
			for (clone in graphicClones)
				FlxG.bitmap.remove(clone);
			graphicClones.clear();
		}
		if (shaderClones != null)
			shaderClones.clear();
		exclusiveGraphics = null;
		defaultShader = null;
	}
}
