package backend;

import flixel.util.FlxTimer;
import haxe.ui.Toolkit;
import haxe.ui.components.Button;
import haxe.ui.components.CheckBox;
import haxe.ui.components.DropDown;
import haxe.ui.components.Label;
import haxe.ui.components.NumberStepper;
import haxe.ui.components.TextField;
import haxe.ui.containers.HBox;
import haxe.ui.containers.VBox;
import haxe.ui.containers.dialogs.Dialog.DialogButton;
import haxe.ui.containers.dialogs.Dialogs;
import haxe.ui.containers.dialogs.MessageBox.MessageBoxType;
import haxe.ui.containers.menus.Menu;
import haxe.ui.containers.menus.MenuBar;
import haxe.ui.containers.menus.MenuCheckBox;
import haxe.ui.containers.menus.MenuItem;
import haxe.ui.containers.menus.MenuSeparator;
import haxe.ui.core.Component;
import haxe.ui.core.Screen;
import haxe.ui.data.ArrayDataSource;
import haxe.ui.events.MouseEvent;
import haxe.ui.events.UIEvent;
import haxe.ui.focus.FocusManager;

/**
 * Shared HaxeUI plumbing for the debug editors: one-time toolkit setup, the editor theme,
 * small builder helpers so every editor looks the same, and toast notifications.
 *
 * Components are plain `FlxSpriteGroup`s under haxeui-flixel, so editors just `add()` their
 * root container to the state. Set `root.cameras = [camHUD]` *before* adding it: haxeui gives
 * every later root component (dropdown lists, dialogs, menus) the cameras of the first one.
 */
class EditorUI
{
	public static inline var THEME:String = 'dark';
	public static inline var MENUBAR_HEIGHT:Int = 30;

	static var initialized:Bool = false;

	/** Container that toast notifications are added to (set by the active editor). */
	public static var notificationHost:Component;

	public static function init():Void
	{
		if (initialized) return;
		initialized = true;

		Toolkit.theme = THEME;
		Toolkit.autoScale = false;
		Toolkit.init();
		Toolkit.styleSheet.parse(THEME_CSS, 'psych-editors');
	}

	/** True while a HaxeUI text input has keyboard focus, so editors can skip their hotkeys. */
	public static function isTyping():Bool
	{
		return FocusManager.instance.focus != null;
	}

	/** True when the mouse is over any HaxeUI component drawn on `uiCamera`. */
	public static function isMouseOverUI(uiCamera:FlxCamera):Bool
	{
		var p:FlxPoint = FlxG.mouse.getScreenPosition(uiCamera);
		var over:Bool = Screen.instance.findComponentsUnderPoint(p.x, p.y).length > 0;
		p.put();
		return over;
	}

	// ------------------------------------------------------------------ builders

	public static function menuBar(width:Float):MenuBar
	{
		var bar:MenuBar = new MenuBar();
		bar.styleNames = 'editor-menubar';
		bar.width = width;
		bar.height = MENUBAR_HEIGHT;
		return bar;
	}

	public static function menu(bar:MenuBar, text:String):Menu
	{
		var m:Menu = new Menu();
		m.text = text;
		bar.addComponent(m);
		return m;
	}

	public static function menuItem(parent:Component, id:String, text:String, ?shortcut:String, ?onClick:Void->Void):MenuItem
	{
		var item:MenuItem = new MenuItem();
		item.id = id;
		item.text = text;
		if (shortcut != null) item.shortcutText = shortcut;
		if (onClick != null) item.onClick = function(_:MouseEvent) onClick();
		parent.addComponent(item);
		return item;
	}

	public static function menuCheck(parent:Component, id:String, text:String, selected:Bool, onChange:Bool->Void):MenuCheckBox
	{
		var item:MenuCheckBox = new MenuCheckBox();
		item.id = id;
		item.text = text;
		item.selected = selected;
		item.onChange = function(_:UIEvent) onChange(item.selected);
		parent.addComponent(item);
		return item;
	}

	public static function menuSeparator(parent:Component):MenuSeparator
	{
		var sep:MenuSeparator = new MenuSeparator();
		parent.addComponent(sep);
		return sep;
	}

	/** A titled side panel. */
	public static function panel(title:String, width:Float):VBox
	{
		var box:VBox = new VBox();
		box.styleNames = 'editor-panel';
		box.width = width;
		if (title != null)
		{
			var lbl:Label = new Label();
			lbl.text = title;
			lbl.styleNames = 'editor-panel-title';
			box.addComponent(lbl);
		}
		return box;
	}

	public static function sectionTitle(parent:Component, text:String):Label
	{
		var lbl:Label = new Label();
		lbl.text = text;
		lbl.styleNames = 'editor-section-title';
		parent.addComponent(lbl);
		return lbl;
	}

	public static function hint(parent:Component, text:String):Label
	{
		var lbl:Label = new Label();
		lbl.text = text;
		lbl.styleNames = 'editor-hint';
		lbl.percentWidth = 100;
		parent.addComponent(lbl);
		return lbl;
	}

	public static function label(text:String, ?styleName:String):Label
	{
		var lbl:Label = new Label();
		lbl.text = text;
		if (styleName != null) lbl.styleNames = styleName;
		return lbl;
	}

	/** `label: [component]` row. */
	public static function row(parent:Component, labelText:String, comp:Component, labelWidth:Float = 110):HBox
	{
		var hbox:HBox = new HBox();
		hbox.percentWidth = 100;
		hbox.styleString = 'spacing: 6px;';
		var lbl:Label = new Label();
		lbl.text = labelText;
		lbl.width = labelWidth;
		lbl.verticalAlign = 'center';
		hbox.addComponent(lbl);
		hbox.addComponent(comp);
		parent.addComponent(hbox);
		return hbox;
	}

	public static function hbox(parent:Component, spacing:Int = 6):HBox
	{
		var box:HBox = new HBox();
		box.percentWidth = 100;
		box.styleString = 'spacing: ${spacing}px;';
		parent.addComponent(box);
		return box;
	}

	public static function stepper(value:Float, step:Float, min:Float, max:Float, precision:Int, onChange:Float->Void, width:Float = 90):NumberStepper
	{
		var ns:NumberStepper = new NumberStepper();
		ns.width = width;
		ns.step = step;
		ns.min = min;
		ns.max = max;
		ns.precision = precision;
		ns.pos = value;
		ns.onChange = function(_:UIEvent) if (ns.pos != null) onChange(ns.pos);
		return ns;
	}

	public static function dropdown(items:Array<String>, selected:Int, onChange:Int->Void, width:Float = 150):DropDown
	{
		var dd:DropDown = new DropDown();
		dd.width = width;
		setDropdownItems(dd, items, selected);
		dd.onChange = function(_:UIEvent) if (dd.selectedIndex >= 0) onChange(dd.selectedIndex);
		return dd;
	}

	public static function setDropdownItems(dd:DropDown, items:Array<String>, selected:Int):Void
	{
		var ds:ArrayDataSource<Dynamic> = new ArrayDataSource<Dynamic>();
		for (item in items) ds.add({text: item});
		dd.dataSource = ds;
		if (items.length > 0) dd.selectedIndex = FlxMath.maxInt(0, FlxMath.minInt(selected, items.length - 1));
	}

	public static function checkbox(text:String, selected:Bool, onChange:Bool->Void):CheckBox
	{
		var cb:CheckBox = new CheckBox();
		cb.text = text;
		cb.selected = selected;
		cb.onChange = function(_:UIEvent) onChange(cb.selected);
		return cb;
	}

	public static function button(text:String, onClick:Void->Void, ?styleName:String, ?width:Float):Button
	{
		var btn:Button = new Button();
		btn.text = text;
		if (styleName != null) btn.styleNames = styleName;
		if (width != null) btn.width = width;
		btn.onClick = function(_:MouseEvent) onClick();
		return btn;
	}

	public static function textfield(text:String, onChange:String->Void, ?placeholder:String, width:Float = 150):TextField
	{
		var tf:TextField = new TextField();
		tf.width = width;
		tf.text = text;
		if (placeholder != null) tf.placeholder = placeholder;
		tf.onChange = function(_:UIEvent) onChange(tf.text);
		return tf;
	}

	// ------------------------------------------------------------------ dialogs / notifications

	public static function confirm(message:String, title:String, onYes:Void->Void, ?onNo:Void->Void):Void
	{
		Dialogs.messageBox(message, title, MessageBoxType.TYPE_QUESTION, true, function(button:DialogButton)
		{
			if (button == DialogButton.YES) onYes();
			else if (onNo != null) onNo();
		});
	}

	public static function info(message:String, title:String = 'Info'):Void
	{
		Dialogs.messageBox(message, title, MessageBoxType.TYPE_INFO, true);
	}

	public static function error(message:String, title:String = 'Error'):Void
	{
		Dialogs.messageBox(message, title, MessageBoxType.TYPE_ERROR, true);
	}

	/** Toast in the bottom-left corner of `notificationHost`, gone after a few seconds. */
	public static function notify(message:String, isError:Bool = false, duration:Float = 3.5):Void
	{
		if (notificationHost == null)
		{
			if (isError) FlxG.log.error(message) else FlxG.log.notice(message);
			return;
		}
		var toast:Label = new Label();
		toast.text = message;
		toast.styleNames = isError ? 'editor-notification editor-notification-error' : 'editor-notification';
		toast.left = 12;
		toast.top = notificationHost.height - 48 - (notificationHost.childComponents.length % 4) * 40;
		notificationHost.addComponent(toast);
		new FlxTimer().start(duration, function(_)
		{
			if (toast.parentComponent != null) toast.parentComponent.removeComponent(toast);
		});
	}

	// ------------------------------------------------------------------ theme

	/** Overrides on top of HaxeUI's "dark" theme. Parsed once in `init()`. */
	public static inline var THEME_CSS:String = '
.editor-root { background-color: #00000000; }

.editor-menubar {
	background-color: #1B1B1F;
	border-bottom-size: 1px;
	border-color: #3A3A44;
	padding-left: 4px;
	padding-right: 4px;
}
.editor-menubar .menubar-button { font-size: 13px; padding: 6px 12px; color: #E6E6EB; }
.editor-menubar .menubar-button:hover { background-color: #2E2E38; }

.menu { background-color: #202026; border-color: #3A3A44; border-size: 1px; border-radius: 4px; padding: 4px; }
.menuitem { color: #E6E6EB; font-size: 12px; padding: 5px 10px; border-radius: 3px; }
.menuitem:hover { background-color: #5C5CE6; color: #FFFFFF; }
.menuseparator { background-color: #3A3A44; }

.editor-panel {
	background-color: #1F1F25EE;
	border-color: #3A3A44;
	border-size: 1px;
	border-radius: 6px;
	padding: 8px;
	spacing: 6px;
}
.editor-panel-title { color: #B9B9FF; font-size: 13px; font-bold: true; }
.editor-section-title { color: #8E8EF0; font-size: 12px; font-bold: true; padding-top: 6px; }
.editor-hint { color: #9A9AA8; font-size: 11px; }
.editor-status { background-color: #1B1B1FDD; color: #E6E6EB; font-size: 12px; padding: 4px 8px; border-radius: 4px; }
.editor-unsaved { color: #FF8A8A; font-bold: true; }
.editor-toolbar { background-color: #1B1B1FEE; border-color: #3A3A44; border-size: 1px; border-radius: 6px; padding: 4px; spacing: 4px; }

.editor-notification {
	background-color: #2A2A33;
	border-color: #5C5CE6;
	border-size: 1px;
	border-radius: 6px;
	color: #FFFFFF;
	font-size: 13px;
	padding: 10px 14px;
}
.editor-notification-error { border-color: #E65C5C; }

.frame { border-color: #3A3A44; border-radius: 4px; padding: 8px; }
.frame .frame-title { color: #B9B9FF; font-size: 12px; font-bold: true; }

.button { border-radius: 4px; padding: 5px 10px; font-size: 12px; }
.editor-accent-button { background-color: #5C5CE6; border-color: #7A7AFF; color: #FFFFFF; }
.editor-accent-button:hover { background-color: #7A7AFF; }
.editor-danger-button { background-color: #6A2A2A; border-color: #E65C5C; color: #FFFFFF; }

.label { font-size: 12px; color: #E6E6EB; }
.textfield { font-size: 12px; border-radius: 3px; }
.dropdown { font-size: 12px; border-radius: 3px; }
.checkbox .checkbox-label { font-size: 12px; }
.tabview .tabbar .tabbar-button { font-size: 12px; padding: 5px 10px; }
';
}
