package backend;

import haxe.Json;
import flixel.FlxG;
#if sys
import sys.net.Host;
import sys.net.Socket;
import sys.thread.Mutex;
import sys.thread.Thread;
#end

typedef ChatEntry =
{
	var sender:String;
	var text:String;
	var color:Int;
}

typedef MPPlayerStats =
{
	var score:Int;
	var misses:Int;
	var hits:Int;
	var combo:Int;
	var accuracy:Float;
	var fc:String;
	var finished:Bool;
}

/**
 * Lightweight LAN / Online TCP multiplayer manager for Friday Night Funkin': Idiots Galore.
 *
 * Uses built-in Haxe sockets (line-delimited JSON) with background accept/connect/read
 * threads and a mutex-guarded inbox drained safely on the main Flixel update thread.
 * Supports:
 *  - Lobby (song/difficulty/side selection, ready state, chat)
 *  - 1v1 Gameplay (Host picks BF or Opponent; live hits, misses, animations, score & health)
 *  - Collaborative Charting (real-time note/event/section/song sync, partner cursor, chat)
 */
class Multiplayer
{
	public static inline var DEFAULT_PORT:Int = 25566;
	public static inline var DEFAULT_RELAY_HOST:String = 'crossover.proxy.rlwy.net';
	public static inline var DEFAULT_RELAY_PORT:Int = 56555;
	public static inline var PROTOCOL_VERSION:Int = 1;
	public static inline var MAX_CHAT:Int = 80;

	public static var isHosting:Bool = false;
	public static var isConnected:Bool = false;
	public static var isConnecting:Bool = false;
	public static var isWaitingForClient:Bool = false;
	public static var isRelay:Bool = false;
	public static var relayConnected:Bool = false;

	public static var activeMode:String = 'lobby'; // 'lobby', 'play', 'chart'
	public static var inGameplay(get, never):Bool;
	public static var inCharting(get, never):Bool;

	static function get_inGameplay():Bool return isConnected && activeMode == 'play';
	static function get_inCharting():Bool return isConnected && activeMode == 'chart';

	public static var localName:String = 'Player 1';
	public static var remoteName:String = 'Partner';
	public static var lastIp:String = '127.0.0.1';
	public static var lastPort:Int = DEFAULT_PORT;
	public static var relayHost:String = DEFAULT_RELAY_HOST;
	public static var relayPort:Int = DEFAULT_RELAY_PORT;
	public static var roomCode:String = '';

	/** Host chooses whether host plays BF (true) or Opponent (false). Guest plays the opposite. */
	public static var hostPlaysBF:Bool = true;
	public static var localIsBF(get, never):Bool;
	static function get_localIsBF():Bool return isHosting ? hostPlaysBF : !hostPlaysBF;

	public static var localReady:Bool = false;
	public static var remoteReady:Bool = false;

	public static var selectedSong:String = '';
	public static var selectedDifficulty:String = '';
	public static var selectedModDir:String = '';

	public static var statusText:String = 'Offline';
	public static var lastError:String = '';
	public static var pingMs:Int = 0;

	public static var chatLog:Array<ChatEntry> = [];
	public static var chatVersion:Int = 0;

	/** Optional state-specific message hook. Receives parsed JSON message with `type` field. */
	public static var onMessage:Dynamic->Void = null;
	/** Optional callback fired when a chat or system line is appended. */
	public static var onChat:String->String->Int->Void = null;
	/** Optional callback fired when connection drops or fails. */
	public static var onDisconnect:String->Void = null;
	/** Optional callback fired when lobby metadata updates (ready/song/side/names). */
	public static var onLobbyUpdate:Void->Void = null;

	public static var localStats:MPPlayerStats = emptyStats();
	public static var remoteStats:MPPlayerStats = emptyStats();

	/** Pending song JSON passed by host when entering PlayState or ChartingState. */
	public static var pendingChartJson:String = null;

	static var pingTimer:Float = 0;
	static var pingSentAt:Float = 0;
	static var savedAutoPause:Null<Bool> = null;
	static var prefsLoaded:Bool = false;

	#if sys
	static var serverSocket:Socket = null;
	static var clientSocket:Socket = null;
	static var sendMutex:Mutex = new Mutex();
	static var inboxMutex:Mutex = new Mutex();
	static var inbox:Array<Dynamic> = [];
	static var sessionId:Int = 0;
	#end

	public static function emptyStats():MPPlayerStats
	{
		return {
			score: 0,
			misses: 0,
			hits: 0,
			combo: 0,
			accuracy: 0,
			fc: '',
			finished: false
		};
	}

	public static function resetMatchStats():Void
	{
		localStats = emptyStats();
		remoteStats = emptyStats();
	}

	public static function loadPrefs():Void
	{
		if (prefsLoaded) return;
		prefsLoaded = true;
		if (FlxG.save != null && FlxG.save.data != null)
		{
			if (FlxG.save.data.mp_name != null && Std.string(FlxG.save.data.mp_name).length > 0)
				localName = Std.string(FlxG.save.data.mp_name);
			if (FlxG.save.data.mp_ip != null && Std.string(FlxG.save.data.mp_ip).length > 0)
				lastIp = Std.string(FlxG.save.data.mp_ip);
			if (FlxG.save.data.mp_port != null)
			{
				var p:Int = Std.parseInt(Std.string(FlxG.save.data.mp_port));
				if (p > 0 && p <= 65535) lastPort = p;
			}
			if (FlxG.save.data.mp_relay_host != null && Std.string(FlxG.save.data.mp_relay_host).length > 0)
				relayHost = Std.string(FlxG.save.data.mp_relay_host);
			if (FlxG.save.data.mp_relay_port != null)
			{
				var rp:Int = Std.parseInt(Std.string(FlxG.save.data.mp_relay_port));
				if (rp > 0 && rp <= 65535) relayPort = rp;
			}
			if (FlxG.save.data.mp_room != null)
				roomCode = Std.string(FlxG.save.data.mp_room);
		}
	}

	public static function savePrefs():Void
	{
		if (FlxG.save != null && FlxG.save.data != null)
		{
			FlxG.save.data.mp_name = localName;
			FlxG.save.data.mp_ip = lastIp;
			FlxG.save.data.mp_port = lastPort;
			FlxG.save.data.mp_relay_host = relayHost;
			FlxG.save.data.mp_relay_port = relayPort;
			FlxG.save.data.mp_room = roomCode;
			FlxG.save.flush();
		}
	}

	static function disableAutoPause():Void
	{
		#if (!html5 && !switch)
		if (savedAutoPause == null)
		{
			savedAutoPause = FlxG.autoPause;
			FlxG.autoPause = false;
		}
		#end
	}

	static function restoreAutoPause():Void
	{
		#if (!html5 && !switch)
		if (savedAutoPause != null)
		{
			FlxG.autoPause = savedAutoPause;
			savedAutoPause = null;
		}
		#end
	}

	public static function addChatEntry(sender:String, text:String, color:Int = 0xFFFFFFFF):Void
	{
		if (text == null) return;
		var clean:String = StringTools.trim(text);
		if (clean.length == 0) return;
		chatLog.push({sender: sender, text: clean, color: color});
		if (chatLog.length > MAX_CHAT)
			chatLog.shift();
		chatVersion++;
		if (onChat != null)
			onChat(sender, clean, color);
	}

	public static function addSystemLog(text:String, isError:Bool = false):Void
	{
		addChatEntry('SYSTEM', text, isError ? 0xFFFF7A7A : 0xFFFFE97F);
	}

	public static function sendChat(text:String):Void
	{
		var clean:String = StringTools.trim(text == null ? '' : text);
		if (clean.length == 0) return;
		if (clean.length > 240) clean = clean.substr(0, 240);
		addChatEntry(localName, clean, localIsBF ? 0xFF66CCFF : 0xFFFF88AA);
		if (isConnected)
		{
			send('chat', {sender: localName, text: clean, bf: localIsBF});
		}
	}

	public static function getLocalIP():String
	{
		#if sys
		try
		{
			var h:Host = new Host(Host.localhost());
			var s:String = h.toString();
			if (s != null && s.length > 0) return s;
		}
		catch (e:Dynamic) {}
		#end
		return '127.0.0.1';
	}

	public static function host(port:Int = DEFAULT_PORT):Void
	{
		#if sys
		loadPrefs();
		disconnect();
		if (port <= 0 || port > 65535) port = DEFAULT_PORT;
		lastPort = port;
		savePrefs();

		isHosting = true;
		isWaitingForClient = true;
		isConnecting = false;
		isConnected = false;
		lastError = '';
		statusText = 'Hosting on port $port...';
		addSystemLog('Hosting on port $port (LAN IP: ${getLocalIP()}). Waiting for partner...');
		disableAutoPause();

		final sid:Int = ++sessionId;
		Thread.create(function()
		{
			var srv:Socket = null;
			try
			{
				srv = new Socket();
				srv.bind(new Host('0.0.0.0'), port);
				srv.listen(1);
				srv.setTimeout(0.5);
				if (sid != sessionId)
				{
					try srv.close() catch (_:Dynamic) {}
					return;
				}
				serverSocket = srv;

				while (sid == sessionId)
				{
					var accepted:Socket = null;
					try
					{
						accepted = srv.accept();
					}
					catch (err:Dynamic)
					{
						var msg:String = Std.string(err);
						if (msg.indexOf('Blocked') >= 0 || msg.indexOf('Timeout') >= 0 || msg.indexOf('timeout') >= 0)
							continue;
						if (sid != sessionId) break;
						pushInbox({type: '_error', error: 'Host accept failed: $msg'});
						break;
					}

					if (accepted != null)
					{
						if (sid != sessionId)
						{
							try accepted.close() catch (_:Dynamic) {}
							break;
						}
						try accepted.setFastSend(true) catch (_:Dynamic) {}
						try accepted.setBlocking(true) catch (_:Dynamic) {}
						clientSocket = accepted;
						try srv.close() catch (_:Dynamic) {}
						serverSocket = null;
						pushInbox({type: '_connected', host: true});
						readLoop(accepted, sid);
						break;
					}
				}
			}
			catch (e:Dynamic)
			{
				if (sid == sessionId)
					pushInbox({type: '_error', error: 'Could not host on port $port: $e'});
				try if (srv != null) srv.close() catch (_:Dynamic) {}
			}
		});
		#else
		lastError = 'Multiplayer requires desktop build (#if sys).';
		statusText = lastError;
		#end
	}

	public static function join(ip:String, port:Int = DEFAULT_PORT):Void
	{
		#if sys
		loadPrefs();
		disconnect();
		ip = StringTools.trim(ip == null ? '' : ip);
		if (ip.length == 0) ip = '127.0.0.1';
		if (port <= 0 || port > 65535) port = DEFAULT_PORT;
		lastIp = ip;
		lastPort = port;
		savePrefs();

		isHosting = false;
		isConnecting = true;
		isWaitingForClient = false;
		isConnected = false;
		isRelay = false;
		relayConnected = false;
		lastError = '';
		statusText = 'Connecting to $ip:$port...';
		addSystemLog('Connecting to $ip:$port...');
		disableAutoPause();

		final sid:Int = ++sessionId;
		Thread.create(function()
		{
			var sock:Socket = null;
			try
			{
				sock = new Socket();
				sock.setTimeout(6);
				sock.connect(new Host(ip), port);
				if (sid != sessionId)
				{
					try sock.close() catch (_:Dynamic) {}
					return;
				}
				try sock.setFastSend(true) catch (_:Dynamic) {}
				try sock.setBlocking(true) catch (_:Dynamic) {}
				clientSocket = sock;
				pushInbox({type: '_connected', host: false});
				readLoop(sock, sid);
			}
			catch (e:Dynamic)
			{
				if (sid == sessionId)
					pushInbox({type: '_error', error: 'Connection failed ($ip:$port): $e'});
				try if (sock != null) sock.close() catch (_:Dynamic) {}
			}
		});
		#else
		lastError = 'Multiplayer requires desktop build (#if sys).';
		statusText = lastError;
		#end
	}

	/** Connects to a Railway/remote TCP relay server and creates a room (as Host). */
	public static function createRoom(hostAddr:String, port:Int = DEFAULT_PORT, ?desiredCode:String = ''):Void
	{
		connectRelay(hostAddr, port, true, desiredCode);
	}

	/** Connects to a Railway/remote TCP relay server and joins an existing room (as Guest). */
	public static function joinRoom(hostAddr:String, port:Int = DEFAULT_PORT, code:String = ''):Void
	{
		var cleanCode:String = StringTools.trim(code == null ? '' : code).toUpperCase();
		if (cleanCode.length == 0)
		{
			lastError = 'Enter a room code to join.';
			statusText = lastError;
			addSystemLog(lastError, true);
			if (onLobbyUpdate != null) onLobbyUpdate();
			return;
		}
		connectRelay(hostAddr, port, false, cleanCode);
	}

	static function connectRelay(hostAddr:String, port:Int, create:Bool, code:String):Void
	{
		#if sys
		loadPrefs();
		disconnect();
		hostAddr = StringTools.trim(hostAddr == null ? '' : hostAddr);
		if (hostAddr.length == 0)
		{
			lastError = 'Enter your Railway TCP Proxy host (e.g. xxx.proxy.rlwy.net).';
			statusText = lastError;
			addSystemLog(lastError, true);
			if (onLobbyUpdate != null) onLobbyUpdate();
			return;
		}
		// Strip accidental protocol prefix or trailing slash
		if (StringTools.startsWith(hostAddr, 'tcp://')) hostAddr = hostAddr.substr(6);
		if (StringTools.startsWith(hostAddr, 'http://')) hostAddr = hostAddr.substr(7);
		if (StringTools.startsWith(hostAddr, 'https://')) hostAddr = hostAddr.substr(8);
		var slashIdx:Int = hostAddr.indexOf('/');
		if (slashIdx >= 0) hostAddr = hostAddr.substr(0, slashIdx);
		// Allow pasting host:port straight into the host box
		var colonIdx:Int = hostAddr.indexOf(':');
		if (colonIdx > 0)
		{
			var parsedPort:Int = Std.parseInt(hostAddr.substr(colonIdx + 1));
			if (parsedPort > 0 && parsedPort <= 65535) port = parsedPort;
			hostAddr = hostAddr.substr(0, colonIdx);
		}
		if (port <= 0 || port > 65535) port = DEFAULT_PORT;

		var cleanCode:String = StringTools.trim(code == null ? '' : code).toUpperCase();
		relayHost = hostAddr;
		relayPort = port;
		roomCode = cleanCode;
		savePrefs();

		isRelay = true;
		relayConnected = false;
		isHosting = create;
		isConnecting = true;
		isWaitingForClient = false;
		isConnected = false;
		lastError = '';
		statusText = 'Connecting to relay $hostAddr:$port...';
		addSystemLog('Connecting to relay $hostAddr:$port...');
		disableAutoPause();

		final sid:Int = ++sessionId;
		Thread.create(function()
		{
			var sock:Socket = null;
			try
			{
				sock = new Socket();
				sock.setTimeout(8);
				sock.connect(new Host(hostAddr), port);
				if (sid != sessionId)
				{
					try sock.close() catch (_:Dynamic) {}
					return;
				}
				try sock.setFastSend(true) catch (_:Dynamic) {}
				try sock.setBlocking(true) catch (_:Dynamic) {}
				clientSocket = sock;
				pushInbox({type: '_relay_open', create: create, room: cleanCode});
				readLoop(sock, sid);
			}
			catch (e:Dynamic)
			{
				if (sid == sessionId)
					pushInbox({type: '_error', error: 'Relay connection failed ($hostAddr:$port): $e'});
				try if (sock != null) sock.close() catch (_:Dynamic) {}
			}
		});
		#else
		lastError = 'Multiplayer requires desktop build (#if sys).';
		statusText = lastError;
		#end
	}

	public static function disconnect(?reason:String):Void
	{
		#if sys
		var wasActive:Bool = isConnected || isConnecting || isWaitingForClient || relayConnected;
		if (isConnected)
		{
			try sendRaw({type: 'bye', reason: reason != null ? reason : 'left'}) catch (_:Dynamic) {}
		}

		sessionId++;
		var c:Socket = clientSocket;
		var s:Socket = serverSocket;
		clientSocket = null;
		serverSocket = null;
		if (c != null)
		{
			try c.shutdown(true, true) catch (_:Dynamic) {}
			try c.close() catch (_:Dynamic) {}
		}
		if (s != null)
		{
			try s.close() catch (_:Dynamic) {}
		}

		inboxMutex.acquire();
		inbox = [];
		inboxMutex.release();

		isConnected = false;
		isConnecting = false;
		isWaitingForClient = false;
		isRelay = false;
		relayConnected = false;
		localReady = false;
		remoteReady = false;
		activeMode = 'lobby';
		pendingChartJson = null;
		pingMs = 0;
		statusText = reason != null ? reason : 'Offline';
		restoreAutoPause();

		if (wasActive && reason != null)
			addSystemLog(reason, true);
		#end
	}

	public static function send(type:String, ?data:Dynamic):Void
	{
		#if sys
		if (!isConnected || clientSocket == null) return;
		var msg:Dynamic = data != null ? data : {};
		Reflect.setField(msg, 'type', type);
		sendRaw(msg);
		#end
	}

	#if sys
	static function sendRaw(msg:Dynamic):Void
	{
		var sock:Socket = clientSocket;
		if (sock == null) return;
		var line:String = '';
		try
		{
			line = Json.stringify(msg) + '\n';
		}
		catch (e:Dynamic)
		{
			trace('Multiplayer stringify error: $e');
			return;
		}
		sendMutex.acquire();
		try
		{
			sock.output.writeString(line);
			sock.output.flush();
		}
		catch (e:Dynamic)
		{
			sendMutex.release();
			pushInbox({type: '_disconnected', reason: 'Connection lost'});
			return;
		}
		sendMutex.release();
	}

	static function pushInbox(msg:Dynamic):Void
	{
		inboxMutex.acquire();
		inbox.push(msg);
		inboxMutex.release();
	}

	static function readLoop(sock:Socket, sid:Int):Void
	{
		try
		{
			while (sid == sessionId)
			{
				var line:String = sock.input.readLine();
				if (sid != sessionId) break;
				if (line == null || line.length == 0) continue;
				var parsed:Dynamic = null;
				try
				{
					parsed = Json.parse(line);
				}
				catch (e:Dynamic)
				{
					trace('Multiplayer JSON parse error: $e');
					continue;
				}
				if (parsed != null && Reflect.field(parsed, 'type') != null)
					pushInbox(parsed);
			}
		}
		catch (e:Dynamic)
		{
			if (sid == sessionId)
				pushInbox({type: '_disconnected', reason: 'Partner disconnected'});
		}
	}
	#end

	public static function sendLobbyState():Void
	{
		if (!isConnected) return;
		send('lobby_state', {
			name: localName,
			ready: localReady,
			hostPlaysBF: hostPlaysBF,
			song: selectedSong,
			diff: selectedDifficulty,
			modDir: selectedModDir
		});
	}

	public static function poll(elapsed:Float):Void
	{
		#if sys
		if (isConnected)
		{
			pingTimer += elapsed;
			if (pingTimer >= 2.0)
			{
				pingTimer = 0;
				pingSentAt = haxe.Timer.stamp();
				send('ping', {t: pingSentAt});
			}
		}

		var batch:Array<Dynamic> = null;
		inboxMutex.acquire();
		if (inbox.length > 0)
		{
			batch = inbox;
			inbox = [];
		}
		inboxMutex.release();

		if (batch == null) return;

		for (msg in batch)
		{
			var t:String = str(msg, 'type', '');
			switch (t)
			{
				case '_relay_open':
					relayConnected = true;
					var doCreate:Bool = bool(msg, 'create', true);
					var rCode:String = str(msg, 'room', '');
					if (doCreate)
					{
						statusText = 'Creating room on relay...';
						sendRaw({type: 'relay_create', room: rCode});
					}
					else
					{
						statusText = 'Joining room $rCode...';
						sendRaw({type: 'relay_join', room: rCode});
					}
					if (onLobbyUpdate != null) onLobbyUpdate();

				case 'relay_created':
					roomCode = str(msg, 'room', roomCode);
					savePrefs();
					isConnecting = false;
					isWaitingForClient = true;
					statusText = 'Room $roomCode — Waiting for partner...';
					addSystemLog('Room created! Share code: $roomCode');
					if (onLobbyUpdate != null) onLobbyUpdate();

				case 'relay_paired':
					roomCode = str(msg, 'room', roomCode);
					isHosting = bool(msg, 'host', isHosting);
					isConnected = true;
					isConnecting = false;
					isWaitingForClient = false;
					localReady = false;
					remoteReady = false;
					pingTimer = 0;
					statusText = isHosting ? 'Room $roomCode (Host)' : 'Room $roomCode (Guest)';
					addSystemLog('Paired in room $roomCode! Exchanging hello...');
					send('hello', {name: localName, v: PROTOCOL_VERSION});
					if (isHosting) sendLobbyState();
					if (onLobbyUpdate != null) onLobbyUpdate();

				case 'relay_error':
					var err:String = str(msg, 'error', 'Relay error');
					lastError = err;
					disconnect(err);
					if (onDisconnect != null) onDisconnect(err);

				case 'relay_peer_left':
					var reason:String = str(msg, 'reason', 'Partner left');
					disconnect(reason);
					if (onDisconnect != null) onDisconnect(reason);

				case '_connected':
					isConnected = true;
					isConnecting = false;
					isWaitingForClient = false;
					localReady = false;
					remoteReady = false;
					pingTimer = 0;
					statusText = isHosting ? 'Connected (Host)' : 'Connected (Guest)';
					addSystemLog('Connected! Exchanging hello...');
					send('hello', {name: localName, v: PROTOCOL_VERSION});
					if (isHosting) sendLobbyState();
					if (onLobbyUpdate != null) onLobbyUpdate();

				case '_error':
					var err:String = str(msg, 'error', 'Connection error');
					lastError = err;
					disconnect(err);
					if (onDisconnect != null) onDisconnect(err);

				case '_disconnected':
					var reason:String = str(msg, 'reason', 'Disconnected');
					disconnect(reason);
					if (onDisconnect != null) onDisconnect(reason);

				case 'bye':
					var reason:String = str(msg, 'reason', 'Partner left');
					disconnect('Partner left ($reason)');
					if (onDisconnect != null) onDisconnect('Partner left');

				case 'hello':
					var rName:String = str(msg, 'name', 'Partner');
					remoteName = rName;
					statusText = 'Connected to $remoteName';
					addSystemLog('$remoteName joined the session!');
					if (isHosting) sendLobbyState();
					if (onLobbyUpdate != null) onLobbyUpdate();

				case 'ping':
					send('pong', {t: num(msg, 't', 0)});

				case 'pong':
					var sent:Float = num(msg, 't', 0);
					if (sent > 0)
						pingMs = Std.int(Math.max(0, Math.round((haxe.Timer.stamp() - sent) * 1000)));

				case 'chat':
					var sender:String = str(msg, 'sender', remoteName);
					var text:String = str(msg, 'text', '');
					var bf:Bool = bool(msg, 'bf', false);
					addChatEntry(sender, text, bf ? 0xFF66CCFF : 0xFFFF88AA);
					if (onMessage != null) onMessage(msg);

				case 'lobby_state':
					var rName:String = str(msg, 'name', remoteName);
					remoteName = rName;
					remoteReady = bool(msg, 'ready', false);
					if (!isHosting)
					{
						hostPlaysBF = bool(msg, 'hostPlaysBF', hostPlaysBF);
						selectedSong = str(msg, 'song', selectedSong);
						selectedDifficulty = str(msg, 'diff', selectedDifficulty);
						selectedModDir = str(msg, 'modDir', selectedModDir);
					}
					if (onLobbyUpdate != null) onLobbyUpdate();
					if (onMessage != null) onMessage(msg);

				default:
					if (onMessage != null) onMessage(msg);
			}
		}
		#end
	}

	// ---- safe Dynamic JSON readers for static C++ targets ----

	public static function str(o:Dynamic, key:String, def:String = ''):String
	{
		if (o == null) return def;
		var v:Dynamic = Reflect.field(o, key);
		return v == null ? def : Std.string(v);
	}

	public static function num(o:Dynamic, key:String, def:Float = 0):Float
	{
		if (o == null) return def;
		var v:Dynamic = Reflect.field(o, key);
		if (v == null) return def;
		if (Std.isOfType(v, Float) || Std.isOfType(v, Int)) return cast v;
		var f:Float = Std.parseFloat(Std.string(v));
		return Math.isNaN(f) ? def : f;
	}

	public static function int(o:Dynamic, key:String, def:Int = 0):Int
	{
		return Std.int(Math.round(num(o, key, def)));
	}

	public static function bool(o:Dynamic, key:String, def:Bool = false):Bool
	{
		if (o == null) return def;
		var v:Dynamic = Reflect.field(o, key);
		if (v == null) return def;
		if (Std.isOfType(v, Bool)) return cast v;
		var s:String = Std.string(v).toLowerCase();
		if (s == 'true' || s == '1') return true;
		if (s == 'false' || s == '0') return false;
		return def;
	}
}
