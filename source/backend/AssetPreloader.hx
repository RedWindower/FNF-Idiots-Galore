package backend;

import openfl.display.BitmapData;
import openfl.media.Sound;
import openfl.utils.AssetType;
import backend.Paths.SoundLocation;
import haxe.Json;

#if (target.threaded)
import sys.thread.Thread;
import sys.thread.Deque;
#end

private enum EntryKind {
	PRE_IMAGE;
	PRE_SOUND;
}

private typedef Entry = {
	var kind:EntryKind;
	var label:String;
	var key:String;
	var ?sound:SoundLocation;
}

private typedef Result = {
	var entry:Entry;
	var ?bitmap:BitmapData;
	var ?soundData:Sound;
}

class AssetPreloader
{
	public var total(default, null):Int = 0;
	public var done(default, null):Int = 0;
	public var started(default, null):Bool = false;
	public var finished(default, null):Bool = false;
	public var currentLabel(default, null):String = '';
	public var progress(get, never):Float;
	/** Number of assets waiting to be loaded (before `start()` locks the list). */
	public var queued(get, never):Int;

	/** When true everything loaded is excluded from Paths' memory dumps (kept for the whole session). */
	public var persist:Bool = false;
	public var onComplete:Void->Void;

	var entries:Array<Entry> = [];
	var workerDone:Bool = false;
	var cancelled:Bool = false;

	#if (target.threaded)
	var results:Deque<Result> = new Deque<Result>();
	#else
	var results:Array<Result> = [];
	#end

	public function new(persist:Bool = false)
	{
		this.persist = persist;
	}

	function get_progress():Float
		return total > 0 ? Math.min(done / total, 1) : (started ? 1 : 0);

	function get_queued():Int
		return entries.length;

	// ---- queueing ----

	/** `key` is the same key you'd give `Paths.image()`. */
	public function addImage(key:String, ?library:String):Bool
	{
		if (started || key == null) return false;
		var file:String = Paths.resolveImageFile(key, library);
		if (file == null) return false;
		if (Paths.currentTrackedAssets.exists(file))
		{
			if (persist) Paths.excludeAsset(file);
			return false;
		}
		for (entry in entries)
			if (entry.kind == PRE_IMAGE && entry.key == file) return false;

		entries.push({kind: PRE_IMAGE, label: key, key: file});
		return true;
	}

	public function addImageFile(file:String, label:String):Bool
	{
		if (started || file == null) return false;
		if (Paths.currentTrackedAssets.exists(file))
		{
			if (persist) Paths.excludeAsset(file);
			return false;
		}
		entries.push({kind: PRE_IMAGE, label: label, key: file});
		return true;
	}

	public function addSound(key:String, ?library:String):Bool
		return addSoundLocation(Paths.resolveSound('sounds', key, library), key);

	public function addMusic(key:String, ?library:String):Bool
		return addSoundLocation(Paths.resolveSound('music', key, library), key);

	public function addInst(song:String):Bool
	{
		var songKey:String = '${Paths.formatToSongPath(song)}/Inst';
		return addSoundLocation(Paths.resolveSound(null, songKey, 'songs'), songKey);
	}

	public function addVoices(song:String, ?postfix:String):Bool
	{
		var songKey:String = '${Paths.formatToSongPath(song)}/Voices';
		if (postfix != null) songKey += '-' + postfix;
		return addSoundLocation(Paths.resolveSound(null, songKey, 'songs'), songKey);
	}

	function addSoundLocation(location:SoundLocation, label:String):Bool
	{
		if (started || location == null || location.source == null) return false;
		if (Paths.currentTrackedSounds.exists(location.cacheKey))
		{
			if (persist) Paths.excludeAsset(location.cacheKey);
			return false;
		}
		for (entry in entries)
			if (entry.kind == PRE_SOUND && entry.key == location.cacheKey) return false;

		entries.push({kind: PRE_SOUND, label: label, key: location.cacheKey, sound: location});
		return true;
	}

	public function addCharacter(name:String):Dynamic
	{
		if (name == null || name.length < 1) return null;

		var path:String = Paths.getPath('characters/$name.json', TEXT, null, true);
		#if MODS_ALLOWED
		if (!FileSystem.exists(path))
		#else
		if (!openfl.utils.Assets.exists(path))
		#end
			path = Paths.getSharedPath('characters/' + objects.Character.DEFAULT_CHARACTER + '.json');

		var json:Dynamic = null;
		try
		{
			#if MODS_ALLOWED
			json = Json.parse(File.getContent(path));
			#else
			json = Json.parse(openfl.utils.Assets.getText(path));
			#end
		}
		catch (e:Dynamic)
		{
			trace('AssetPreloader: could not read character "$name": $e');
			return null;
		}

		if (json != null && json.image != null)
		{
			var isAnimateAtlas:Bool = false;
			#if flxanimate
			var animToFind:String = Paths.getPath('images/${json.image}/Animation.json', TEXT, null, true);
			if (#if MODS_ALLOWED FileSystem.exists(animToFind) || #end openfl.utils.Assets.exists(animToFind))
				isAnimateAtlas = true;
			#end
			if (!isAnimateAtlas) addImage(json.image);
		}

		if (json != null && json.healthicon != null)
		{
			var icon:String = 'icons/' + json.healthicon;
			if (!Paths.fileExists('images/$icon.png', IMAGE)) icon = 'icons/icon-' + json.healthicon;
			if (Paths.fileExists('images/$icon.png', IMAGE)) addImage(icon);
		}
		return json;
	}

	// ---- running ----

	public function start():Void
	{
		if (started) return;
		started = true;
		total = entries.length;
		if (total == 0)
		{
			workerDone = true;
			finish();
			return;
		}

		#if (target.threaded)
		var queue:Array<Entry> = entries.copy();
		Thread.create(function()
		{
			for (entry in queue)
			{
				if (cancelled) break;
				results.add(loadEntry(entry));
			}
			workerDone = true;
		});
		#end
	}

	/**
	 * Stops loading. Anything the worker already decoded but that hasn't been registered yet
	 * gets thrown away; anything already registered stays cached.
	 */
	public function cancel():Void
	{
		if (finished) return;
		cancelled = true;
		#if (target.threaded)
		while (true)
		{
			var result:Result = results.pop(false);
			if (result == null) break;
			if (result.bitmap != null) result.bitmap.dispose();
		}
		#end
		onComplete = null;
		finish();
	}

	/** Call every frame from the main thread; registers whatever the worker has finished. */
	public function update():Void
	{
		if (!started || finished || cancelled) return;

		#if (target.threaded)
		while (true)
		{
			var result:Result = results.pop(false);
			if (result == null) break;
			register(result);
		}
		#else
		// No threads here, so decode a single asset per frame to keep the screen responsive.
		if (entries.length > 0)
			register(loadEntry(entries.shift()));
		else
			workerDone = true;
		#end

		if (workerDone && done >= total)
			finish();
	}

	function finish():Void
	{
		if (finished) return;
		finished = true;
		entries = [];
		if (onComplete != null)
		{
			var cb = onComplete;
			onComplete = null;
			cb();
		}
	}

	// Runs on the worker thread: only decodes, never touches shared caches.
	function loadEntry(entry:Entry):Result
	{
		var result:Result = {entry: entry};
		try
		{
			switch (entry.kind)
			{
				case PRE_IMAGE:
					result.bitmap = Paths.loadBitmapRaw(entry.key);
				case PRE_SOUND:
					result.soundData = Paths.loadSoundRaw(entry.sound);
			}
		}
		catch (e:Dynamic)
		{
			trace('AssetPreloader: failed to load "${entry.label}": $e');
		}
		return result;
	}

	// Main thread only.
	function register(result:Result):Void
	{
		var entry:Entry = result.entry;
		switch (entry.kind)
		{
			case PRE_IMAGE:
				if (result.bitmap != null)
				{
					if (Paths.currentTrackedAssets.exists(entry.key))
						result.bitmap.dispose();
					else
						Paths.cacheBitmap(entry.key, result.bitmap);
				}
				if (persist) Paths.excludeAsset(entry.key);
			case PRE_SOUND:
				if (result.soundData != null)
					Paths.registerSound(entry.key, result.soundData);
				if (persist) Paths.excludeAsset(entry.key);
		}
		currentLabel = entry.label;
		done++;
	}
}
