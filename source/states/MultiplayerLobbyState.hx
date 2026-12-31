package states;

import haxe.Json;
import haxe.ui.components.Button;
import haxe.ui.components.DropDown;
import haxe.ui.components.Label;
import haxe.ui.components.TextField;
import haxe.ui.containers.Absolute;
import haxe.ui.containers.HBox;
import haxe.ui.containers.ScrollView;
import haxe.ui.containers.VBox;

import backend.Difficulty;
import backend.EditorUI;
import backend.Mods;
import backend.Multiplayer;
import backend.Paths;
import backend.Song;
import backend.StageData;
import backend.WeekData;
import states.editors.ChartingState;

typedef LobbySongEntry =
{
	var name:String;
	var folder:String;
	var modDir:String;
	var diffs:Array<String>;
}

/**
 * Online / LAN Multiplayer Lobby.
 * Lets players Host or Join via TCP (IP + Port), chat, pick a song & side,
 * and launch either a 1v1 PlayState match or a live collaborative ChartingState session.
 */
class MultiplayerLobbyState extends MusicBeatState
{
	var root:Absolute;
	var camHUD:FlxCamera;

	var nameField:TextField;
	var ipField:TextField;
	var portField:TextField;
	var relayHostField:TextField;
	var relayPortField:TextField;
	var roomField:TextField;
	var createRoomBtn:Button;
	var joinRoomBtn:Button;
	var statusLabel:Label;
	var pingLabel:Label;
	var hostBtn:Button;
	var joinBtn:Button;
	var disconnectBtn:Button;

	var songDropdown:DropDown;
	var diffDropdown:DropDown;
	var sideBtn:Button;
	var sideLabel:Label;
	var readyBtn:Button;
	var readyLabel:Label;
	var startPlayBtn:Button;
	var startChartBtn:Button;

	var chatScroll:ScrollView;
	var chatBox:VBox;
	var chatInput:TextField;
	var lastChatVersion:Int = -1;

	var songEntries:Array<LobbySongEntry> = [];
	var songLabels:Array<String> = [];
	var currentDiffs:Array<String> = [];
	var selectedSongIdx:Int = 0;
	var selectedDiffIdx:Int = 1;
	var updatingUI:Bool = false;
	var transitioning:Bool = false;

	override function create()
	{
		Multiplayer.loadPrefs();
		Multiplayer.activeMode = 'lobby';
		Multiplayer.resetMatchStats();

		#if DISCORD_ALLOWED
		DiscordClient.changePresence('Multiplayer Lobby', Multiplayer.isConnected ? 'Connected' : 'Offline');
		#end

		if (FlxG.sound.music == null || !FlxG.sound.music.playing)
			FlxG.sound.playMusic(Paths.music('freakyMenu'), 0.6);

		FlxG.mouse.visible = true;
		persistentUpdate = true;

		camHUD = initPsychCamera();
		var bg:FlxSprite = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.color = 0xFF28283A;
		bg.scrollFactor.set();
		bg.screenCenter();
		add(bg);

		EditorUI.init();
		loadSongs();
		buildUI();

		Multiplayer.onMessage = handleNetMessage;
		Multiplayer.onLobbyUpdate = refreshUI;
		Multiplayer.onDisconnect = function(reason:String)
		{
			EditorUI.notify(reason, true);
			refreshUI();
		};
		Multiplayer.onChat = function(_, _, _) refreshChat();

		refreshChat();
		refreshUI();
		super.create();
	}

	function loadSongs():Void
	{
		songEntries = [];
		songLabels = [];
		var seen:Map<String, Bool> = new Map<String, Bool>();

		try
		{
			WeekData.reloadWeekFiles(null);
			for (weekName in WeekData.weeksList)
			{
				var week:WeekData = WeekData.weeksLoaded.get(weekName);
				if (week == null || week.songs == null) continue;
				var diffs:Array<String> = Difficulty.defaultList.copy();
				if (week.difficulties != null && week.difficulties.trim().length > 0)
				{
					var parsed:Array<String> = [for (d in week.difficulties.split(',')) if (d.trim().length > 0) d.trim()];
					if (parsed.length > 0) diffs = parsed;
				}
				for (s in week.songs)
				{
					if (s == null || s.length < 1) continue;
					var sName:String = Std.string(s[0]);
					var folder:String = Paths.formatToSongPath(sName);
					var key:String = '${week.folder}:$folder';
					if (seen.exists(key)) continue;
					seen.set(key, true);
					songEntries.push({
						name: sName,
						folder: folder,
						modDir: week.folder != null ? week.folder : '',
						diffs: diffs
					});
				}
			}
		}
		catch (e:Dynamic)
		{
			trace('MultiplayerLobby: week scan failed: $e');
		}

		// Also scan raw data folders so songs without a week JSON appear
		#if sys
		function scanData(baseDir:String, modDir:String)
		{
			if (!FileSystem.exists(baseDir) || !FileSystem.isDirectory(baseDir)) return;
			for (entry in FileSystem.readDirectory(baseDir))
			{
				var full:String = haxe.io.Path.join([baseDir, entry]);
				if (!FileSystem.isDirectory(full)) continue;
				var folder:String = Paths.formatToSongPath(entry);
				var key:String = '$modDir:$folder';
				if (seen.exists(key)) continue;
				// Check if at least one json exists inside
				var hasJson:Bool = false;
				try
				{
					for (f in FileSystem.readDirectory(full))
						if (f.endsWith('.json') && f != 'events.json' && f != 'dialogue.json') { hasJson = true; break; }
				}
				catch (_:Dynamic) {}
				if (!hasJson) continue;
				seen.set(key, true);
				songEntries.push({
					name: entry,
					folder: folder,
					modDir: modDir,
					diffs: Difficulty.defaultList.copy()
				});
			}
		}
		scanData(Paths.getSharedPath('data'), '');
		#if MODS_ALLOWED
		scanData(Paths.mods('data'), '');
		for (mod in Mods.getModDirectories())
			scanData(Paths.mods('$mod/data'), mod);
		#end
		#end

		songEntries.sort(function(a, b) return a.name.toLowerCase() < b.name.toLowerCase() ? -1 : 1);
		if (songEntries.length == 0)
			songEntries.push({name: 'Tutorial', folder: 'tutorial', modDir: '', diffs: Difficulty.defaultList.copy()});

		for (entry in songEntries)
			songLabels.push(entry.modDir.length > 0 ? '${entry.name} [${entry.modDir}]' : entry.name);

		// Restore previous selection if present
		selectedSongIdx = 0;
		if (Multiplayer.selectedSong.length > 0)
		{
			var target:String = Paths.formatToSongPath(Multiplayer.selectedSong);
			for (i in 0...songEntries.length)
			{
				if (songEntries[i].folder == target)
				{
					selectedSongIdx = i;
					break;
				}
			}
		}
		currentDiffs = songEntries[selectedSongIdx].diffs.copy();
		selectedDiffIdx = currentDiffs.indexOf(Difficulty.getDefault());
		if (selectedDiffIdx < 0) selectedDiffIdx = 0;
		if (Multiplayer.selectedDifficulty.length > 0)
		{
			var di:Int = currentDiffs.indexOf(Multiplayer.selectedDifficulty);
			if (di >= 0) selectedDiffIdx = di;
		}
		syncSelectedToManager();
	}

	function syncSelectedToManager():Void
	{
		var e:LobbySongEntry = songEntries[selectedSongIdx];
		if (e == null) return;
		Multiplayer.selectedSong = e.name;
		Multiplayer.selectedDifficulty = currentDiffs[selectedDiffIdx] != null ? currentDiffs[selectedDiffIdx] : Difficulty.getDefault();
		Multiplayer.selectedModDir = e.modDir;
	}

	function buildUI():Void
	{
		updatingUI = true;

		root = new Absolute();
		root.styleNames = 'editor-root';
		root.width = FlxG.width;
		root.height = FlxG.height;
		root.scrollFactor.set();
		root.cameras = [camHUD];

		// Top bar
		var title:Label = EditorUI.label('MULTIPLAYER LOBBY  (ONLINE / LAN)', 'editor-panel-title');
		title.left = 28;
		title.top = 18;
		title.styleString = 'font-size: 24px; color: #FFE97F; font-bold: true;';
		root.addComponent(title);

		var backBtn:Button = EditorUI.button('Back to Menu (ESC)', function() leaveLobby());
		backBtn.left = FlxG.width - 185;
		backBtn.top = 16;
		backBtn.width = 160;
		root.addComponent(backBtn);

		// Left column: Connection + Match settings
		var leftCol:VBox = new VBox();
		leftCol.left = 28;
		leftCol.top = 64;
		leftCol.width = 560;
		leftCol.styleString = 'spacing: 12px;';

		// --- Connection Panel
		var connPanel:VBox = EditorUI.panel('CONNECTION', 560);
		nameField = EditorUI.textfield(Multiplayer.localName, function(t:String)
		{
			if (updatingUI) return;
			var clean:String = StringTools.trim(t);
			if (clean.length > 0)
			{
				Multiplayer.localName = clean.length > 20 ? clean.substr(0, 20) : clean;
				Multiplayer.savePrefs();
				if (Multiplayer.isConnected) Multiplayer.sendLobbyState();
			}
		}, 'Your name', 220);
		EditorUI.row(connPanel, 'Player Name:', nameField, 110);

		var relayRow:HBox = EditorUI.hbox(connPanel, 6);
		relayRow.addComponent(EditorUI.label('Relay:'));
		relayHostField = EditorUI.textfield(Multiplayer.relayHost, function(t:String)
		{
			if (!updatingUI) Multiplayer.relayHost = StringTools.trim(t);
		}, Multiplayer.DEFAULT_RELAY_HOST, 250);
		relayPortField = EditorUI.textfield(Std.string(Multiplayer.relayPort), function(t:String)
		{
			if (updatingUI) return;
			var p:Int = Std.parseInt(StringTools.trim(t));
			if (p > 0 && p <= 65535) Multiplayer.relayPort = p;
		}, Std.string(Multiplayer.DEFAULT_RELAY_PORT), 74);
		roomField = EditorUI.textfield(Multiplayer.roomCode, function(t:String)
		{
			if (!updatingUI) Multiplayer.roomCode = StringTools.trim(t).toUpperCase();
		}, 'ROOM CODE', 110);
		relayRow.addComponent(relayHostField);
		relayRow.addComponent(relayPortField);
		relayRow.addComponent(roomField);

		var relayBtnRow:HBox = EditorUI.hbox(connPanel, 8);
		createRoomBtn = EditorUI.button('CREATE ROOM', function()
		{
			var p:Int = Std.parseInt(StringTools.trim(relayPortField.text));
			if (p <= 0 || p > 65535) p = Multiplayer.DEFAULT_RELAY_PORT;
			Multiplayer.localName = StringTools.trim(nameField.text).length > 0 ? StringTools.trim(nameField.text) : 'Host';
			Multiplayer.createRoom(relayHostField.text, p, roomField.text);
			refreshUI();
		}, 'editor-accent-button', 140);
		joinRoomBtn = EditorUI.button('JOIN ROOM', function()
		{
			var p:Int = Std.parseInt(StringTools.trim(relayPortField.text));
			if (p <= 0 || p > 65535) p = Multiplayer.DEFAULT_RELAY_PORT;
			Multiplayer.localName = StringTools.trim(nameField.text).length > 0 ? StringTools.trim(nameField.text) : 'Guest';
			Multiplayer.joinRoom(relayHostField.text, p, roomField.text);
			refreshUI();
		}, 'editor-accent-button', 130);
		disconnectBtn = EditorUI.button('DISCONNECT', function()
		{
			Multiplayer.disconnect('Disconnected');
			refreshUI();
		}, 'editor-danger-button', 130);
		relayBtnRow.addComponent(createRoomBtn);
		relayBtnRow.addComponent(joinRoomBtn);
		relayBtnRow.addComponent(disconnectBtn);

		var addrRow:HBox = EditorUI.hbox(connPanel, 6);
		addrRow.addComponent(EditorUI.label('Direct LAN:'));
		ipField = EditorUI.textfield(Multiplayer.lastIp, function(t:String)
		{
			if (!updatingUI) Multiplayer.lastIp = StringTools.trim(t);
		}, '127.0.0.1', 150);
		portField = EditorUI.textfield(Std.string(Multiplayer.lastPort), function(t:String)
		{
			if (updatingUI) return;
			var p:Int = Std.parseInt(StringTools.trim(t));
			if (p > 0 && p <= 65535) Multiplayer.lastPort = p;
		}, '25566', 70);
		hostBtn = EditorUI.button('HOST', function()
		{
			var p:Int = Std.parseInt(StringTools.trim(portField.text));
			if (p <= 0 || p > 65535) p = Multiplayer.DEFAULT_PORT;
			Multiplayer.localName = StringTools.trim(nameField.text).length > 0 ? StringTools.trim(nameField.text) : 'Host';
			Multiplayer.host(p);
			refreshUI();
		}, null, 80);
		joinBtn = EditorUI.button('JOIN', function()
		{
			var p:Int = Std.parseInt(StringTools.trim(portField.text));
			if (p <= 0 || p > 65535) p = Multiplayer.DEFAULT_PORT;
			Multiplayer.localName = StringTools.trim(nameField.text).length > 0 ? StringTools.trim(nameField.text) : 'Guest';
			Multiplayer.join(ipField.text, p);
			refreshUI();
		}, null, 80);
		addrRow.addComponent(ipField);
		addrRow.addComponent(portField);
		addrRow.addComponent(hostBtn);
		addrRow.addComponent(joinBtn);

		statusLabel = EditorUI.label('Offline', 'editor-hint');
		statusLabel.percentWidth = 100;
		connPanel.addComponent(statusLabel);

		pingLabel = EditorUI.label('', 'editor-hint');
		pingLabel.percentWidth = 100;
		connPanel.addComponent(pingLabel);

		EditorUI.hint(connPanel, 'Online: pre-configured for ${Multiplayer.DEFAULT_RELAY_HOST}:${Multiplayer.DEFAULT_RELAY_PORT}. Click CREATE ROOM or enter a code and JOIN ROOM.\nLAN / Local: use Direct LAN HOST & JOIN (default port ${Multiplayer.DEFAULT_PORT}).');
		leftCol.addComponent(connPanel);

		// --- Match / Session Panel
		var matchPanel:VBox = EditorUI.panel('MATCH & CHARTING SESSION', 560);
		songDropdown = EditorUI.dropdown(songLabels, selectedSongIdx, function(i:Int)
		{
			if (updatingUI || i < 0 || i >= songEntries.length) return;
			selectedSongIdx = i;
			currentDiffs = songEntries[i].diffs.copy();
			selectedDiffIdx = currentDiffs.indexOf(Difficulty.getDefault());
			if (selectedDiffIdx < 0) selectedDiffIdx = 0;
			EditorUI.setDropdownItems(diffDropdown, currentDiffs, selectedDiffIdx);
			syncSelectedToManager();
			if (Multiplayer.isConnected && Multiplayer.isHosting)
				Multiplayer.sendLobbyState();
		}, 380);
		EditorUI.row(matchPanel, 'Song:', songDropdown, 110);

		diffDropdown = EditorUI.dropdown(currentDiffs, selectedDiffIdx, function(i:Int)
		{
			if (updatingUI || i < 0 || i >= currentDiffs.length) return;
			selectedDiffIdx = i;
			syncSelectedToManager();
			if (Multiplayer.isConnected && Multiplayer.isHosting)
				Multiplayer.sendLobbyState();
		}, 220);
		EditorUI.row(matchPanel, 'Difficulty:', diffDropdown, 110);

		var sideRow:HBox = EditorUI.hbox(matchPanel, 8);
		sideBtn = EditorUI.button('Swap Sides (Host)', function()
		{
			if (!Multiplayer.isHosting && Multiplayer.isConnected) return;
			Multiplayer.hostPlaysBF = !Multiplayer.hostPlaysBF;
			if (Multiplayer.isConnected) Multiplayer.sendLobbyState();
			refreshUI();
		}, null, 180);
		sideLabel = EditorUI.label('', 'editor-hint');
		sideLabel.verticalAlign = 'center';
		sideRow.addComponent(sideBtn);
		sideRow.addComponent(sideLabel);

		var readyRow:HBox = EditorUI.hbox(matchPanel, 8);
		readyBtn = EditorUI.button('Toggle Ready', function()
		{
			Multiplayer.localReady = !Multiplayer.localReady;
			if (Multiplayer.isConnected) Multiplayer.sendLobbyState();
			refreshUI();
		}, null, 150);
		readyLabel = EditorUI.label('', 'editor-hint');
		readyLabel.verticalAlign = 'center';
		readyRow.addComponent(readyBtn);
		readyRow.addComponent(readyLabel);

		var launchRow:HBox = EditorUI.hbox(matchPanel, 10);
		startPlayBtn = EditorUI.button('START 1V1 MATCH', function() launchGameplay(), 'editor-accent-button', 230);
		startChartBtn = EditorUI.button('START COLLAB CHARTING', function() launchCharting(), 'editor-accent-button', 250);
		launchRow.addComponent(startPlayBtn);
		launchRow.addComponent(startChartBtn);

		EditorUI.hint(matchPanel, 'Only the Host can change the song, swap sides, or start a match/charting session.\nBoth sides receive the exact chart data from the Host.');
		leftCol.addComponent(matchPanel);

		root.addComponent(leftCol);

		// Right column: Chat & Status Log
		var chatPanel:VBox = EditorUI.panel('CHAT & STATUS LOG', 640);
		chatPanel.left = 612;
		chatPanel.top = 64;
		chatPanel.height = FlxG.height - 92;

		chatScroll = new ScrollView();
		chatScroll.percentWidth = 100;
		chatScroll.height = FlxG.height - 200;
		chatScroll.styleString = 'background-color: #14141A; border-color: #3A3A44; border-size: 1px; border-radius: 4px; padding: 6px;';
		chatBox = new VBox();
		chatBox.percentWidth = 100;
		chatBox.styleString = 'spacing: 4px;';
		chatScroll.addComponent(chatBox);
		chatPanel.addComponent(chatScroll);

		var inputRow:HBox = EditorUI.hbox(chatPanel, 8);
		chatInput = EditorUI.textfield('', function(_) {}, 'Type a message... (Enter to send)', 510);
		var sendBtn:Button = EditorUI.button('Send', sendCurrentChat, 'editor-accent-button', 90);
		inputRow.addComponent(chatInput);
		inputRow.addComponent(sendBtn);

		root.addComponent(chatPanel);

		add(root);
		EditorUI.notificationHost = root;
		updatingUI = false;
	}

	function sendCurrentChat():Void
	{
		if (chatInput == null) return;
		var txt:String = chatInput.text;
		if (txt != null && StringTools.trim(txt).length > 0)
		{
			Multiplayer.sendChat(txt);
			chatInput.text = '';
			refreshChat();
		}
	}

	function refreshChat():Void
	{
		if (chatBox == null || lastChatVersion == Multiplayer.chatVersion) return;
		lastChatVersion = Multiplayer.chatVersion;
		chatBox.removeAllComponents();
		for (entry in Multiplayer.chatLog)
		{
			var lbl:Label = new Label();
			lbl.text = '[${entry.sender}] ${entry.text}';
			lbl.percentWidth = 100;
			var hex:String = StringTools.hex(entry.color & 0xFFFFFF, 6);
			lbl.styleString = 'color: #$hex; font-size: 12px;';
			chatBox.addComponent(lbl);
		}
		// Keep scrolled to bottom
		chatScroll.vscrollPos = chatScroll.vscrollMax + 1000;
	}

	function refreshUI():Void
	{
		if (root == null) return;
		updatingUI = true;

		var busy:Bool = Multiplayer.isConnected || Multiplayer.isConnecting || Multiplayer.isWaitingForClient || Multiplayer.relayConnected;
		hostBtn.disabled = busy;
		joinBtn.disabled = busy;
		createRoomBtn.disabled = busy;
		joinRoomBtn.disabled = busy;
		disconnectBtn.disabled = !busy;
		ipField.disabled = busy;
		portField.disabled = busy;
		relayHostField.disabled = busy;
		relayPortField.disabled = busy;
		roomField.disabled = busy;
		if (Multiplayer.roomCode.length > 0 && roomField.text != Multiplayer.roomCode)
			roomField.text = Multiplayer.roomCode;

		var hostControl:Bool = !Multiplayer.isConnected || Multiplayer.isHosting;
		songDropdown.disabled = !hostControl;
		diffDropdown.disabled = !hostControl;
		sideBtn.disabled = !hostControl;
		startPlayBtn.disabled = !(Multiplayer.isConnected && Multiplayer.isHosting);
		startChartBtn.disabled = !(Multiplayer.isConnected && Multiplayer.isHosting);
		readyBtn.disabled = !Multiplayer.isConnected;

		// Sync dropdown selection if guest received update from host
		if (Multiplayer.isConnected && !Multiplayer.isHosting)
		{
			var target:String = Paths.formatToSongPath(Multiplayer.selectedSong);
			for (i in 0...songEntries.length)
			{
				if (songEntries[i].folder == target)
				{
					selectedSongIdx = i;
					currentDiffs = songEntries[i].diffs.copy();
					break;
				}
			}
			var di:Int = currentDiffs.indexOf(Multiplayer.selectedDifficulty);
			if (di < 0) di = 0;
			selectedDiffIdx = di;
			songDropdown.selectedIndex = selectedSongIdx;
			EditorUI.setDropdownItems(diffDropdown, currentDiffs, selectedDiffIdx);
		}

		statusLabel.text = 'Status: ${Multiplayer.statusText}';
		if (Multiplayer.isConnected)
		{
			pingLabel.text = 'Partner: ${Multiplayer.remoteName}   |   Ping: ${Multiplayer.pingMs} ms   |   Role: ' + (Multiplayer.isHosting ? 'HOST' : 'GUEST');
		}
		else if (Multiplayer.isWaitingForClient)
		{
			if (Multiplayer.isRelay)
				pingLabel.text = 'Room Code: ${Multiplayer.roomCode}   |   Share this code with your partner!';
			else
				pingLabel.text = 'Your LAN IP: ${Multiplayer.getLocalIP()}   |   Port: ${Multiplayer.lastPort}';
		}
		else
		{
			pingLabel.text = 'Not connected.';
		}

		var hostRole:String = Multiplayer.hostPlaysBF ? 'BF' : 'Opponent';
		var guestRole:String = Multiplayer.hostPlaysBF ? 'Opponent' : 'BF';
		sideLabel.text = 'Host: $hostRole   /   Guest: $guestRole';

		if (Multiplayer.isConnected)
		{
			var meR:String = Multiplayer.localReady ? 'READY' : 'not ready';
			var pR:String = Multiplayer.remoteReady ? 'READY' : 'not ready';
			readyLabel.text = 'You: $meR   |   ${Multiplayer.remoteName}: $pR';
		}
		else
		{
			readyLabel.text = '';
		}

		updatingUI = false;
	}

	function loadSelectedSong():SwagSong
	{
		var entry:LobbySongEntry = songEntries[selectedSongIdx];
		if (entry == null) return null;
		var diff:String = currentDiffs[selectedDiffIdx] != null ? currentDiffs[selectedDiffIdx] : Difficulty.getDefault();
		Difficulty.copyFrom(currentDiffs);
		PlayState.storyDifficulty = selectedDiffIdx;
		#if MODS_ALLOWED
		Mods.currentModDirectory = entry.modDir;
		#end
		var suffix:String = diff != Difficulty.getDefault() ? '-' + Paths.formatToSongPath(diff) : '';
		try
		{
			return Song.loadFromJson(entry.folder + suffix, entry.folder);
		}
		catch (e:Dynamic)
		{
			try
			{
				return Song.loadFromJson(entry.folder, entry.folder);
			}
			catch (e2:Dynamic)
			{
				EditorUI.error('Could not load song "${entry.name}" ($diff):\n$e2', 'Load Error');
				return null;
			}
		}
	}

	function launchGameplay():Void
	{
		if (!Multiplayer.isConnected || !Multiplayer.isHosting || transitioning) return;
		var songData:SwagSong = loadSelectedSong();
		if (songData == null) return;
		transitioning = true;

		Multiplayer.resetMatchStats();
		Multiplayer.activeMode = 'play';
		Multiplayer.send('start_play', {
			song: Multiplayer.selectedSong,
			diff: Multiplayer.selectedDifficulty,
			modDir: Multiplayer.selectedModDir,
			hostPlaysBF: Multiplayer.hostPlaysBF,
			diffs: currentDiffs,
			chart: Json.stringify(songData)
		});

		enterPlayState(songData);
	}

	function launchCharting():Void
	{
		if (!Multiplayer.isConnected || !Multiplayer.isHosting || transitioning) return;
		var songData:SwagSong = loadSelectedSong();
		if (songData == null) return;
		transitioning = true;

		Multiplayer.activeMode = 'chart';
		Multiplayer.send('start_chart', {
			song: Multiplayer.selectedSong,
			diff: Multiplayer.selectedDifficulty,
			modDir: Multiplayer.selectedModDir,
			diffs: currentDiffs,
			chart: Json.stringify(songData)
		});

		enterChartingState(songData);
	}

	function enterPlayState(songData:SwagSong):Void
	{
		PlayState.SONG = songData;
		PlayState.isStoryMode = false;
		PlayState.chartingMode = false;
		PlayState.seenCutscene = true;
		PlayState.deathCounter = 0;
		StageData.loadDirectory(songData);
		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		FlxG.mouse.visible = false;
		LoadingState.loadAndSwitchState(new PlayState());
	}

	function enterChartingState(songData:SwagSong):Void
	{
		PlayState.SONG = songData;
		PlayState.isStoryMode = false;
		PlayState.chartingMode = true;
		StageData.loadDirectory(songData);
		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		LoadingState.loadAndSwitchState(new ChartingState(), false);
	}

	function handleNetMessage(msg:Dynamic):Void
	{
		if (transitioning) return;
		var t:String = Multiplayer.str(msg, 'type', '');
		if (t == 'start_play' || t == 'start_chart')
		{
			var modDir:String = Multiplayer.str(msg, 'modDir', '');
			var sName:String = Multiplayer.str(msg, 'song', Multiplayer.selectedSong);
			var diff:String = Multiplayer.str(msg, 'diff', Difficulty.getDefault());
			var rawDiffs:Array<Dynamic> = Reflect.field(msg, 'diffs');
			if (rawDiffs != null && rawDiffs.length > 0)
			{
				var dl:Array<String> = [for (d in rawDiffs) Std.string(d)];
				Difficulty.copyFrom(dl);
				var idx:Int = dl.indexOf(diff);
				PlayState.storyDifficulty = idx >= 0 ? idx : 0;
			}
			else
			{
				Difficulty.resetList();
				var idx:Int = Difficulty.list.indexOf(diff);
				PlayState.storyDifficulty = idx >= 0 ? idx : 0;
			}

			#if MODS_ALLOWED
			Mods.currentModDirectory = modDir;
			#end

			var songData:SwagSong = null;
			var chartStr:String = Multiplayer.str(msg, 'chart', '');
			if (chartStr.length > 0)
			{
				try songData = cast Json.parse(chartStr) catch (e:Dynamic) trace('MultiplayerLobby: chart parse failed: $e');
			}
			if (songData == null)
			{
				var folder:String = Paths.formatToSongPath(sName);
				var suffix:String = diff != Difficulty.getDefault() ? '-' + Paths.formatToSongPath(diff) : '';
				try songData = Song.loadFromJson(folder + suffix, folder) catch (_:Dynamic)
				{
					try songData = Song.loadFromJson(folder, folder) catch (e2:Dynamic)
					{
						EditorUI.error('Could not load song "$sName" ($diff):\n$e2', 'Sync Error');
						return;
					}
				}
			}

			transitioning = true;
			if (t == 'start_play')
			{
				Multiplayer.hostPlaysBF = Multiplayer.bool(msg, 'hostPlaysBF', true);
				Multiplayer.resetMatchStats();
				Multiplayer.activeMode = 'play';
				enterPlayState(songData);
			}
			else
			{
				Multiplayer.activeMode = 'chart';
				enterChartingState(songData);
			}
		}
	}

	function leaveLobby():Void
	{
		if (transitioning) return;
		transitioning = true;
		FlxG.sound.play(Paths.sound('cancelMenu'));
		MusicBeatState.switchState(new MainMenuState());
	}

	override function update(elapsed:Float)
	{
		Multiplayer.poll(elapsed);
		super.update(elapsed);

		var typing:Bool = EditorUI.isTyping();
		ClientPrefs.toggleVolumeKeys(!typing);
		if (typing && FlxG.keys.justPressed.ENTER)
		{
			sendCurrentChat();
		}
		else if (!typing && FlxG.keys.justPressed.ESCAPE)
		{
			leaveLobby();
		}
	}

	override function destroy()
	{
		EditorUI.notificationHost = null;
		if (Multiplayer.onMessage == handleNetMessage) Multiplayer.onMessage = null;
		if (Multiplayer.onLobbyUpdate == refreshUI) Multiplayer.onLobbyUpdate = null;
		Multiplayer.onChat = null;
		Multiplayer.onDisconnect = null;
		super.destroy();
	}
}
