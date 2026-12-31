package backend;

/**
 * Minimal undo/redo stack for the debug editors.
 *
 * Commands are closures so editors don't need a class per edit. Consecutive edits with the
 * same `mergeKey` (e.g. every frame of a drag) collapse into one history entry.
 */
class EditorHistory
{
	public var onChange:Void->Void;
	public var maxSize:Int = 200;

	var undoStack:Array<EditorCommand> = [];
	var redoStack:Array<EditorCommand> = [];

	public function new() {}

	public var canUndo(get, never):Bool;
	public var canRedo(get, never):Bool;
	function get_canUndo():Bool return undoStack.length > 0;
	function get_canRedo():Bool return redoStack.length > 0;

	public var undoName(get, never):String;
	public var redoName(get, never):String;
	function get_undoName():String return canUndo ? undoStack[undoStack.length - 1].name : null;
	function get_redoName():String return canRedo ? redoStack[redoStack.length - 1].name : null;

	/** Runs `redo()` immediately and records the command. */
	public function perform(cmd:EditorCommand):Void
	{
		cmd.redo();
		record(cmd);
	}

	/** Records a command whose change has already been applied (e.g. by a live drag). */
	public function record(cmd:EditorCommand):Void
	{
		if (cmd.mergeKey != null && undoStack.length > 0)
		{
			var last:EditorCommand = undoStack[undoStack.length - 1];
			if (last.mergeKey == cmd.mergeKey)
			{
				last.redo = cmd.redo;
				redoStack = [];
				changed();
				return;
			}
		}
		undoStack.push(cmd);
		if (undoStack.length > maxSize) undoStack.shift();
		redoStack = [];
		changed();
	}

	/**
	 * Convenience for "set a value" edits: `apply` is called with `after` now and with
	 * `before` on undo.
	 */
	public function setValue<T>(name:String, before:T, after:T, apply:T->Void, ?mergeKey:String):Void
	{
		perform({
			name: name,
			mergeKey: mergeKey,
			undo: function() apply(before),
			redo: function() apply(after)
		});
	}

	public function undo():Bool
	{
		if (!canUndo) return false;
		var cmd:EditorCommand = undoStack.pop();
		cmd.undo();
		redoStack.push(cmd);
		changed();
		return true;
	}

	public function redo():Bool
	{
		if (!canRedo) return false;
		var cmd:EditorCommand = redoStack.pop();
		cmd.redo();
		undoStack.push(cmd);
		changed();
		return true;
	}

	/** Stops the next command from merging into the previous one (call on mouse release). */
	public function breakMerge():Void
	{
		if (undoStack.length > 0) undoStack[undoStack.length - 1].mergeKey = null;
	}

	public function clear():Void
	{
		undoStack = [];
		redoStack = [];
		changed();
	}

	inline function changed():Void
	{
		if (onChange != null) onChange();
	}
}

typedef EditorCommand =
{
	var name:String;
	var undo:Void->Void;
	var redo:Void->Void;
	@:optional var mergeKey:String;
}
