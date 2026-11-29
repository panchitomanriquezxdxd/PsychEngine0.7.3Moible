package online;

import haxe.Json;
import flixel.util.FlxSave;
import openfl.net.URLLoader;
import openfl.net.URLRequest;

/**
 * Network layer of FNF Online (port of the V-Slice "FNFOnline" module).
 *
 * The server talks plain HTTP + JSON ("long polling"): every request to /poll carries
 * our outgoing messages and brings back the incoming ones, so it works on any web host.
 * Everything here is static, call `OnlineClient.update(elapsed)` every frame (it hooks itself
 * on FlxG.signals.preUpdate the first time you connect).
 */
class OnlineClient
{
	/** The online server everyone connects to. For testing at home use e.g. "http://127.0.0.1:7777" */
	public static var HOST:String = "https://fnfvsliceserver.onrender.com";

	public static inline var PROTOCOL:Int = 24;
	public static inline var SERVER_DOWN:String = "Server Is Down. Be Back Soon!";
	static inline var CONNECT_TIMEOUT:Float = 75; // free hosts can take ~1 min to wake up
	static inline var RECONNECT_TRIES:Int = 12;

	public static inline var NAME_MIN:Int = 3;
	public static inline var NAME_MAX:Int = 16;
	public static inline var PASS_MIN:Int = 6;
	public static inline var PASS_MAX:Int = 64;

	// state
	public static var sid:String = null;
	public static var connected:Bool = false;
	public static var connecting:Bool = false;
	public static var reconnecting:Bool = false;
	public static var serverDown:Bool = false;
	public static var wakingUp:Bool = false; // connecting for more than a few seconds (sleeping free server)
	public static var lastPing:Int = 0;
	public static var serverName:String = ""; // the name the server knows us by (after "welcome")
	public static var amOwner:Bool = false;

	/** every message from the server goes here (set by OnlineMatch) */
	public static var onMessage:Dynamic->Void = null;
	/** called when the connection is lost for good */
	public static var onLost:Void->Void = null;
	/** true while in a match: polls faster */
	public static var fastPolling:Bool = false;
	public static var mediumPolling:Bool = false;

	static var outbox:Array<Dynamic> = [];
	static var polling:Bool = false;
	static var pollTimer:Float = 0;
	static var pollSoon:Bool = false;
	static var netGen:Int = 0; // bumps on every connect so old requests get ignored
	static var failCount:Int = 0;
	static var retryAt:Float = -1;
	static var connectTimer:Float = 0;
	static var hooked:Bool = false;
	static var save:FlxSave = null;

	// ------------------------------------------------------------------ save

	static function bindSave():Void
	{
		if (save == null)
		{
			save = new FlxSave();
			save.bind("fnfonline", "fnfonline");
		}
	}

	public static function getName():String
	{
		bindSave();
		var n:String = save.data.username;
		return n == null ? "" : n;
	}

	public static function setName(n:String):Void
	{
		bindSave();
		save.data.username = n;
		save.flush();
	}

	/** login token from the server (the password itself is never saved) */
	public static function getToken():String
	{
		bindSave();
		var t:String = save.data.token3;
		return t == null ? "" : t;
	}

	public static function setToken(t:String):Void
	{
		bindSave();
		save.data.token3 = t;
		save.flush();
	}

	public static function isLoggedIn():Bool
	{
		return nameIsValid(getName()) && getToken().length > 0;
	}

	/** "normal" = 1 round, anything else = best of 3 (like the original) */
	public static function getQueueMode():String
	{
		bindSave();
		return save.data.queueMode == "normal" ? "normal" : "bo3";
	}

	public static function setQueueMode(m:String):Void
	{
		bindSave();
		save.data.queueMode = m;
		save.flush();
	}

	public static function getDevice():String
	{
		#if android
		return "android";
		#elseif ios
		return "iphone";
		#else
		return "pc";
		#end
	}

	public static function nameIsValid(n:String):Bool
	{
		if (n == null || n.length < NAME_MIN || n.length > NAME_MAX)
			return false;
		for (i in 0...n.length)
		{
			var c = n.charCodeAt(i);
			if (c < 33 || c > 126)
				return false; // no spaces or weird characters
		}
		return true;
	}

	public static function passIsValid(v:String):Bool
	{
		if (v == null || v.length < PASS_MIN || v.length > PASS_MAX)
			return false;
		for (i in 0...v.length)
		{
			var c = v.charCodeAt(i);
			if (c < 33 || c > 126)
				return false;
		}
		return true;
	}

	public static function serverUrl(path:String):String
	{
		var a = HOST;
		if (a.indexOf("://") < 0)
			a = "http://" + a;
		while (a.length > 0 && a.charAt(a.length - 1) == "/")
			a = a.substr(0, a.length - 1);
		return a + path;
	}

	// ------------------------------------------------------------------ network

	public static function connect():Void
	{
		if (connected || connecting)
			return;
		hook();
		netGen++;
		connecting = true;
		connectTimer = 0;
		wakingUp = false;
		serverDown = false;
		failCount = 0;
		retryAt = -1;
		sid = null;
		polling = false;
		reconnecting = false;
		outbox = [{t: "hello", protocol: PROTOCOL, name: getName(), token: getToken(), device: getDevice()}];
		doPoll();
	}

	static function hook():Void
	{
		if (hooked)
			return;
		hooked = true;
		FlxG.signals.preUpdate.add(function() update(FlxG.elapsed));
	}

	public static function send(msg:Dynamic):Void
	{
		if (!connected && !connecting)
			return;
		outbox.push(msg);
		pollSoon = true;
	}

	public static function relay(data:Dynamic):Void
	{
		send({t: "relay", data: data});
	}

	/** GET json from the server (path like "/leaderboard"). */
	public static function getJson(path:String, onDone:Dynamic->Void, onFail:Void->Void):Void
	{
		var loader = new URLLoader();
		loader.addEventListener("complete", function(e)
		{
			var res:Dynamic = null;
			try
			{
				res = Json.parse(loader.data);
			}
			catch (err:Dynamic) {}
			if (res == null)
			{
				if (onFail != null)
					onFail();
			}
			else if (onDone != null)
				onDone(res);
		});
		loader.addEventListener("ioError", function(e)
		{
			if (onFail != null)
				onFail();
		});
		loader.addEventListener("securityError", function(e)
		{
			if (onFail != null)
				onFail();
		});
		try
		{
			loader.load(new URLRequest(serverUrl(path)));
		}
		catch (e:Dynamic)
		{
			if (onFail != null)
				onFail();
		}
	}

	/** POST json, onDone gets the parsed answer. */
	public static function postJson(path:String, body:Dynamic, onDone:Dynamic->Void, onFail:Void->Void, timeoutMs:Int):Void
	{
		var loader = new URLLoader();
		var req = new URLRequest(serverUrl(path));
		req.method = "POST";
		req.contentType = "application/json";
		req.data = Json.stringify(body);
		try
		{
			Reflect.setProperty(req, "idleTimeout", timeoutMs); // not on every openfl version
		}
		catch (e:Dynamic) {}
		loader.addEventListener("complete", function(e)
		{
			var res:Dynamic = null;
			try
			{
				res = Json.parse(loader.data);
			}
			catch (err:Dynamic)
			{
				res = null;
			}
			if (res == null)
			{
				if (onFail != null)
					onFail();
			}
			else if (onDone != null)
				onDone(res);
		});
		loader.addEventListener("ioError", function(e)
		{
			if (onFail != null)
				onFail();
		});
		loader.addEventListener("securityError", function(e)
		{
			if (onFail != null)
				onFail();
		});
		try
		{
			loader.load(req);
		}
		catch (e:Dynamic)
		{
			if (onFail != null)
				onFail();
		}
	}

	/** log in / create the account. onResult(ok, errorText) */
	public static function login(name:String, password:String, onResult:Bool->String->Void):Void
	{
		postJson("/auth", {protocol: PROTOCOL, name: name, password: password}, function(res:Dynamic)
		{
			if (res.ok == true)
			{
				setName(res.name);
				setToken(res.token);
				disconnect(); // reconnect with the new login next time
				onResult(true, "");
			}
			else
				onResult(false, res.error == null ? "couldnt log in" : "" + res.error);
		}, function()
		{
			onResult(false, SERVER_DOWN);
		}, 80000);
	}

	public static function logout():Void
	{
		disconnect();
		setToken("");
	}

	static function doPoll():Void
	{
		if (polling)
			return;
		polling = true;
		pollSoon = false;
		pollTimer = 0;
		var gen = netGen;
		var sending = outbox;
		outbox = [];
		// first contact gets a long timeout so a sleeping free server can wake up
		var timeout = connecting ? 80000 : 10000;
		var startedAt = connectTimer;
		var sentAt = Std.int(haxe.Timer.stamp() * 1000);
		postJson("/poll", {sid: sid, out: sending}, function(res:Dynamic)
		{
			if (gen != netGen)
				return;
			polling = false;
			failCount = 0;
			if (reconnecting)
				reconnecting = false;
			if (res.sid != null)
				sid = res.sid;
			lastPing = Std.int(haxe.Timer.stamp() * 1000) - sentAt;
			if (connecting && sid != null)
			{
				connecting = false;
				connected = true;
			}
			var inbox:Array<Dynamic> = res.msgs;
			if (inbox != null)
			{
				for (m in inbox)
				{
					if (gen != netGen)
						return;
					handle(m);
				}
			}
			if (gen == netGen && res.error == "bad_session")
			{
				// game paused / phone in the background too long: just reconnect
				var wasMatch = fastPolling || mediumPolling;
				disconnect();
				if (!wasMatch)
					connect();
				else
					lost();
			}
			else if (gen == netGen && connecting && sid == null)
				disconnect(); // server said no (outdated etc)
		}, function()
		{
			if (gen != netGen)
				return;
			polling = false;
			failCount++;
			if (connecting)
			{
				// local/wifi server (http) failing fast = its just off
				// online host (https) or slow fail = probably a free server waking up, keep trying
				var isOnlineHost = HOST.indexOf("https") == 0;
				var fastFail = connectTimer - startedAt < 8;
				if (connectTimer > CONNECT_TIMEOUT || (fastFail && !isOnlineHost))
					lost();
				else
				{
					for (m in sending)
						outbox.push(m);
					retryAt = connectTimer + 2;
				}
				return;
			}
			// one hiccup is fine. in a match keep trying for a while (wifi drop), the server keeps our spot ~90 sec
			var inMatch = fastPolling || mediumPolling;
			var limit = inMatch ? RECONNECT_TRIES : 3;
			if (failCount >= limit)
			{
				reconnecting = false;
				lost();
			}
			else
			{
				for (m in sending)
					outbox.push(m); // put the messages back so they go next time
				if (failCount >= 2 && inMatch)
				{
					reconnecting = true;
					pollTimer = -3; // wait a bit between tries
				}
				else
					pollSoon = true;
			}
		}, timeout);
	}

	static function handle(msg:Dynamic):Void
	{
		var t:String = msg.t;
		if (t == "welcome")
		{
			if (msg.name != null)
				serverName = "" + msg.name;
			amOwner = msg.owner == true;
		}
		else if (t == "error" && msg.code == "auth")
		{
			// token no longer valid, make them log in again
			setToken("");
		}
		if (onMessage != null)
			onMessage(msg);
	}

	/** runs every frame, keeps asking the server for new messages */
	public static function update(elapsed:Float):Void
	{
		if (connecting)
		{
			connectTimer += elapsed;
			if (!wakingUp && connectTimer > 4)
				wakingUp = true;
			if (connectTimer > CONNECT_TIMEOUT)
				lost();
			else if (!polling && retryAt >= 0 && connectTimer >= retryAt)
			{
				retryAt = -1;
				doPoll();
			}
			return;
		}
		if (!connected || polling)
			return;
		pollTimer += elapsed;
		var interval = fastPolling ? 0.35 : (mediumPolling ? 0.5 : 1.0);
		if (pollSoon || pollTimer >= interval)
			doPoll();
	}

	public static function disconnect():Void
	{
		// send whatever is left (leave, cancel) plus a goodbye, dont wait for the answer
		if (connected && sid != null)
		{
			var last = outbox;
			last.push({t: "bye"});
			postJson("/poll", {sid: sid, out: last}, null, null, 5000);
		}
		netGen++;
		sid = null;
		connected = false;
		connecting = false;
		polling = false;
		reconnecting = false;
		outbox = [];
	}

	static function lost():Void
	{
		disconnect();
		serverDown = true;
		if (onLost != null)
			onLost();
	}
}
