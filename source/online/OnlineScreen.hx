package online;

/**
 * The extra screens of the FNF Online home, all drawn inside the monitor:
 * ranks (LEADERBOARDS), chat (GLOBAL CHAT / a friend's chat), friends, rooms (ROOMS) and profile.
 * One state class, `kind` tells which one it shows.
 */
class OnlineScreen extends MusicBeatState
{
	/** rooms: make a room, then invite this friend */
	public static var inviteTarget:String = null;
	/** rooms: join this friend's room */
	public static var joinFriend:String = null;
	/** chat: null = global chat, otherwise the friend we talk to */
	public static var chatWith:String = null;

	public static var PFP_LIST:Array<String> = [
		"default1", "default2", "default3", "boyfriend", "girlfriend", "dad", "mom", "pico", "darnell", "nene", "tankman", "otis", "sky", "bambi", "beta",
		"bob", "carol", "dave", "garcello", "hex", "jads", "kids", "nonsense", "pink", "qt", "red", "ron", "servente", "sunky", "whitty"
	];

	var kind:String;
	var ox:Float = 0;
	var leaving:Bool = false;
	var ready:Bool = false;
	var bg:FlxSprite;
	var titleText:FlxText;
	var status:FlxText;
	var backBtn:FlxSprite;
	var dyn:Array<FlxSprite> = [];

	public function new(kind:String)
	{
		super();
		this.kind = kind;
	}

	// ------------------------------------------------------------------ base

	override function create()
	{
		persistentUpdate = true;
		Mods.loadTopMod();
		ox = Math.max(0, Math.round((FlxG.width - 1280) / 2));
		OnlineMatch.listener = onEvent;
		OnlineClient.onMessage = OnlineMatch.handle;
		OnlineClient.onLost = OnlineMatch.onLost;

		bg = new FlxSprite().loadGraphic(Paths.image("online/home/bg"));
		bg.antialiasing = true;
		bg.setGraphicSize(0, FlxG.height);
		bg.updateHitbox();
		if (bg.width < FlxG.width)
		{
			bg.setGraphicSize(FlxG.width);
			bg.updateHitbox();
		}
		bg.screenCenter();
		bg.scrollFactor.set();
		add(bg);

		var mon = new FlxSprite(112 + ox, -18).loadGraphic(Paths.image("online/home/screen"));
		mon.antialiasing = true;
		mon.scrollFactor.set();
		add(mon);

		titleText = mk(ox + 170, 14, 940, "", 44, 0xFF7CFF3C, FlxTextAlign.CENTER);
		status = mk(ox + 170, 506, 940, "", 24, 0xFFFFFFFF, FlxTextAlign.CENTER);

		backBtn = new FlxSprite().loadGraphic(Paths.image("online/back"));
		backBtn.antialiasing = true;
		backBtn.scrollFactor.set();
		backBtn.x = FlxG.width - backBtn.width - 20;
		backBtn.y = FlxG.height - backBtn.height - 15;
		add(backBtn);

		#if desktop
		FlxG.mouse.visible = true;
		#end
		addTouchPad("NONE", "NONE");

		switch (kind)
		{
			case "ranks":
				buildRanks();
			case "chat":
				buildChat();
			case "friends":
				buildFriends();
			case "rooms":
				buildRooms();
			case "profile":
				buildProfile();
		}
		super.create();

		if (kind != "ranks")
		{
			if (!OnlineClient.isLoggedIn())
				status.text = "LOGIN FIRST (go back and press LOGIN)";
			else if (OnlineClient.connected)
				onReady();
			else
			{
				status.text = "connecting...";
				OnlineClient.connect();
			}
		}
	}

	override function destroy()
	{
		closeInput();
		if (inputHooked)
		{
			try
			{
				FlxG.stage.window.onTextInput.remove(onTextInput);
			}
			catch (e:Dynamic) {}
			inputHooked = false;
		}
		if (OnlineMatch.listener == onEvent)
			OnlineMatch.listener = null;
		#if desktop
		FlxG.mouse.visible = false;
		#end
		super.destroy();
	}

	function mk(x:Float, y:Float, w:Float, str:String, size:Int, color:Int = 0xFFFFFFFF, align:FlxTextAlign = FlxTextAlign.LEFT):FlxText
	{
		var t = new FlxText(x, y, w, str, size);
		t.setFormat(Paths.font("dsdigit.ttf"), size, color, align, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		t.borderSize = 2;
		t.scrollFactor.set();
		add(t);
		return t;
	}

	/** same, but it belongs to the part of the screen that gets redrawn (clearDyn removes it) */
	function mkDyn(x:Float, y:Float, w:Float, str:String, size:Int, color:Int = 0xFFFFFFFF, align:FlxTextAlign = FlxTextAlign.LEFT):FlxText
	{
		var t = mk(x, y, w, str, size, color, align);
		dyn.push(t);
		return t;
	}

	function rectDyn(x:Float, y:Float, w:Int, h:Int, color:Int):FlxSprite
	{
		var r = new FlxSprite(x, y);
		r.makeGraphic(w, h, color);
		r.scrollFactor.set();
		add(r);
		dyn.push(r);
		return r;
	}

	function clearDyn():Void
	{
		for (p in dyn)
		{
			remove(p, true);
			p.destroy();
		}
		dyn = [];
	}

	function btn(x:Float, y:Float, w:Int, h:Int, color:Int, label:String, size:Int = 26):OnlineButton
	{
		var b = OnlineUI.button(w, h, color, label, size);
		b.setPosition(x, y);
		add(b);
		return b;
	}

	function me():String
	{
		return OnlineClient.serverName != "" ? OnlineClient.serverName : OnlineClient.getName();
	}

	function badge(p:Dynamic):String
	{
		return p != null && p.owner == true ? " [OWNER]" : "";
	}

	function rankColor(rank:String):Int
	{
		switch (rank)
		{
			case "BRONZE":
				return 0xFFE0A060;
			case "SILVER":
				return 0xFFD8D8D8;
			case "GOLD":
				return 0xFFFFD84A;
			case "PLATINUM":
				return 0xFF7FE8D8;
			case "DIAMOND":
				return 0xFF7EC8FF;
			case "CHAMPION":
				return 0xFFFF7EE8;
		}
		return 0xFFFFFFFF;
	}

	function switchTo(s:MusicBeatState):Void
	{
		leaving = true;
		MusicBeatState.switchState(s);
	}

	function goHome():Void
	{
		if (kind == "chat" && OnlineClient.connected && chatWith == null)
			OnlineClient.send({t: "gchat_leave"});
		if (kind == "rooms")
		{
			if (OnlineClient.connected)
				OnlineClient.send({t: "cancel"});
			OnlineMatch.reset();
		}
		OnlineMatch.listener = null;
		if (kind == "chat" && chatWith != null)
			switchTo(new OnlineScreen("friends"));
		else
			switchTo(new OnlineState("menu"));
	}

	// ------------------------------------------------------------------ network events

	function onEvent(ev:String, data:Dynamic):Void
	{
		if (leaving)
			return;
		switch (ev)
		{
			case "welcome":
				if (!ready && OnlineClient.isLoggedIn())
					onReady();
			case "net":
				onNet(data);
			case "roomError":
				roomFailed("" + data);
			case "matched":
				if (kind == "rooms")
					switchTo(new OnlineState("search"));
			case "lost":
				status.text = OnlineClient.SERVER_DOWN;
			case "error":
				status.text = "" + data;
			case "kicked", "goMenu":
				switchTo(new OnlineState("menu"));
		}
	}

	function onReady():Void
	{
		ready = true;
		status.text = "";
		switch (kind)
		{
			case "chat":
				if (chatWith == null)
					OnlineClient.send({t: "gchat_join"});
				else
				{
					OnlineClient.send({t: "chat_history", with: chatWith});
					OnlineClient.send({t: "chat_read", with: chatWith});
				}
			case "friends":
				OnlineClient.send({t: "friends_list"});
				OnlineClient.send({t: "friend_requests"});
			case "rooms":
				roomsReady();
			case "profile":
				OnlineClient.send({t: "profile_get"});
		}
	}

	function onNet(msg:Dynamic):Void
	{
		var t:String = msg.t;
		switch (kind)
		{
			case "chat":
				chatNet(t, msg);
			case "friends":
				friendsNet(t, msg);
			case "rooms":
				roomsNet(t, msg);
			case "profile":
				profileNet(t, msg);
		}
	}

	override function update(elapsed:Float)
	{
		if (!leaving)
		{
			var back = OnlineUI.tapped(backBtn);
			if (inputOpen)
			{
				if (FlxG.keys.justPressed.ESCAPE)
				{
					if (inputAlways)
						back = true;
					else
						closeInput();
				}
			}
			else if (controls.BACK)
				back = true;
			if (back)
			{
				OnlineUI.sound("cancelMenu");
				goHome();
			}
			else
			{
				if (inputOpen)
					updateInput(elapsed);
				switch (kind)
				{
					case "ranks":
						updateRanks(elapsed);
					case "chat":
						updateChat(elapsed);
					case "friends":
						updateFriends(elapsed);
					case "rooms":
						updateRooms(elapsed);
					case "profile":
						updateProfile(elapsed);
				}
			}
		}
		super.update(elapsed);
	}

	// ------------------------------------------------------------------ text input (phone keyboard + pc keyboard)

	var inputOpen:Bool = false;
	var inputAlways:Bool = false;
	var inputHooked:Bool = false;
	var inputStr:String = "";
	var inputMax:Int = 40;
	var inputSpaces:Bool = true;
	var inputBox:FlxSprite;
	var inputText:FlxText;
	var inputHint:String = "";
	var inputOnEnter:String->Void = null;
	var cursorTime:Float = 0;
	var backHold:Float = 0;

	function makeInput(x:Float, y:Float, w:Int, hint:String, max:Int, spaces:Bool, onEnter:String->Void):Void
	{
		inputBox = OnlineUI.box(w, 52, 0xFF0B0D1E, 14);
		inputBox.setPosition(x, y);
		add(inputBox);
		inputText = mk(x + 12, y + 8, w - 24, "", 28);
		inputHint = hint;
		inputMax = max;
		inputSpaces = spaces;
		inputOnEnter = onEnter;
		inputStr = "";
		refreshInputText();
	}

	function refreshInputText():Void
	{
		if (inputText == null)
			return;
		if (inputStr == "" && !inputOpen)
		{
			inputText.text = inputHint;
			inputText.color = 0xFF777777;
			return;
		}
		var shown = inputStr;
		var cursor = (inputOpen && Std.int(cursorTime * 2) % 2 == 0) ? "|" : " ";
		// long text: show the end of it
		while (shown.length > 0 && shown.length > 58)
			shown = shown.substr(1);
		inputText.text = shown + cursor;
		inputText.color = 0xFFFFFFFF;
	}

	function openInput():Void
	{
		if (inputOpen || inputBox == null)
			return;
		inputOpen = true;
		if (!inputHooked)
		{
			FlxG.stage.window.onTextInput.add(onTextInput);
			inputHooked = true;
		}
		ClientPrefs.toggleVolumeKeys(false);
		FlxG.stage.window.textInputEnabled = true;
		refreshInputText();
	}

	function closeInput():Void
	{
		if (!inputOpen)
			return;
		inputOpen = false;
		try
		{
			FlxG.stage.window.textInputEnabled = false;
		}
		catch (e:Dynamic) {}
		ClientPrefs.toggleVolumeKeys(true);
		refreshInputText();
	}

	function onTextInput(s:String):Void
	{
		if (!inputOpen)
			return;
		for (i in 0...s.length)
		{
			var c = s.charCodeAt(i);
			var ok = inputSpaces ? c >= 32 : (c >= 33 && c <= 126);
			if (ok && inputStr.length < inputMax)
				inputStr += s.charAt(i);
		}
	}

	function updateInput(elapsed:Float):Void
	{
		cursorTime += elapsed;
		if (FlxG.keys.justPressed.BACKSPACE)
		{
			backHold = 0;
			if (inputStr.length > 0)
				inputStr = inputStr.substr(0, inputStr.length - 1);
		}
		else if (FlxG.keys.pressed.BACKSPACE)
		{
			backHold += elapsed;
			if (backHold > 0.5 && inputStr.length > 0 && Std.int(backHold * 20) != Std.int((backHold - elapsed) * 20))
				inputStr = inputStr.substr(0, inputStr.length - 1);
		}
		if (OnlineUI.tapped(inputBox))
			FlxG.stage.window.textInputEnabled = true; // bring the phone keyboard back
		if (FlxG.keys.justPressed.ENTER)
			submitInput();
		refreshInputText();
	}

	function submitInput():Void
	{
		var s = StringTools.trim(inputStr);
		if (s == "")
			return;
		inputStr = "";
		if (inputOnEnter != null)
			inputOnEnter(s);
		refreshInputText();
	}

	/** call every frame: a tap on the box opens the typing */
	function checkInputTap():Void
	{
		if (!inputOpen && inputBox != null && inputBox.visible && OnlineUI.tapped(inputBox))
			openInput();
	}

	// ------------------------------------------------------------------ list scrolling (mouse wheel, arrows, finger drag)

	var listOff:Int = 0;
	var dragY:Float = -1;

	function listScroll(count:Int, vis:Int, area:FlxSprite, rowH:Float, arrows:Bool = true):Bool
	{
		var old = listOff;
		if (FlxG.mouse.wheel != 0)
			listOff -= FlxG.mouse.wheel;
		if (arrows && !inputOpen)
		{
			if (controls.UI_UP_P)
				listOff--;
			if (controls.UI_DOWN_P)
				listOff++;
		}
		if (OnlineUI.pointerJustPressed() && OnlineUI.heldOver(area))
			dragY = OnlineUI.pointerY();
		else if (dragY >= 0)
		{
			if (OnlineUI.pointerPressed())
			{
				var dy = OnlineUI.pointerY() - dragY;
				if (Math.abs(dy) >= rowH)
				{
					var steps = Std.int(dy / rowH);
					listOff -= steps;
					dragY += steps * rowH;
				}
			}
			else
				dragY = -1;
		}
		var maxOff = Std.int(Math.max(0, count - vis));
		if (listOff > maxOff)
			listOff = maxOff;
		if (listOff < 0)
			listOff = 0;
		return old != listOff;
	}

	function areaSprite(x:Float, y:Float, w:Int, h:Int):FlxSprite
	{
		var a = new FlxSprite(x, y);
		a.makeGraphic(w, h, FlxColor.TRANSPARENT);
		a.scrollFactor.set();
		add(a);
		return a;
	}

	// ------------------------------------------------------------------ LEADERBOARDS

	var ranksData:Array<Dynamic> = [];
	var ranksArea:FlxSprite;
	var ranksBusy:Bool = false;
	var ranksTimer:Float = 0;
	var ranksMe:FlxText;

	function buildRanks():Void
	{
		titleText.text = "LEADERBOARDS";
		ranksArea = areaSprite(ox + 170, 80, 940, 400);
		ranksMe = mk(ox + 170, 478, 940, "", 24, 0xFFFFFFFF, FlxTextAlign.CENTER);
		status.text = "loading...";
		fetchRanks();
	}

	function fetchRanks():Void
	{
		if (ranksBusy)
			return;
		ranksBusy = true;
		ranksTimer = 0;
		OnlineClient.getJson("/leaderboard?me=" + StringTools.urlEncode(me()), function(res:Dynamic)
		{
			ranksBusy = false;
			if (leaving || !alive)
				return;
			var top:Array<Dynamic> = res.top;
			ranksData = top != null ? top : [];
			status.text = ranksData.length == 0 ? "nobody is ranked yet. win a match to be first!" : "";
			var mine:Dynamic = res.me;
			if (mine != null)
			{
				ranksMe.text = "YOU" + (mine.place != null ? " #" + mine.place : "") + ": " + mine.rank + " " + mine.rating + "  |  " + mine.w + "W " + mine.l
					+ "L  |  streak " + mine.streak + " (best " + mine.best + ")";
				ranksMe.color = rankColor("" + mine.rank);
			}
			renderRanks();
		}, function()
		{
			ranksBusy = false;
			if (!leaving && alive)
				status.text = "cant reach the server rn";
		});
	}

	function renderRanks():Void
	{
		clearDyn();
		var vis = 10;
		for (i in 0...vis)
		{
			var idx = listOff + i;
			if (idx >= ranksData.length)
				break;
			var p = ranksData[idx];
			var y = 84 + i * 39;
			mkDyn(ox + 190, y, 70, "#" + (idx + 1), 28, idx == 0 ? 0xFFFFE066 : 0xFFFFFFFF);
			mkDyn(ox + 260, y, 360, "" + p.name + badge(p), 28);
			mkDyn(ox + 630, y, 260, p.rank + " " + p.rating, 28, rankColor("" + p.rank));
			mkDyn(ox + 900, y, 190, p.w + "W " + p.l + "L", 28, 0xFFFFFFFF, FlxTextAlign.RIGHT);
		}
	}

	function updateRanks(elapsed:Float):Void
	{
		if (listScroll(ranksData.length, 10, ranksArea, 39))
			renderRanks();
		ranksTimer += elapsed;
		if (ranksTimer > 15)
			fetchRanks(); // keeps itself fresh while it is open
	}

	// ------------------------------------------------------------------ CHAT (global + a friend)

	var chatMsgs:Array<Dynamic> = [];
	var chatArea:FlxSprite;
	var chatSend:OnlineButton;
	var chatOff:Int = 0; // how many lines up from the newest

	function buildChat():Void
	{
		titleText.text = chatWith == null ? "GLOBAL CHAT" : "CHAT: " + chatWith.toUpperCase();
		chatArea = areaSprite(ox + 170, 70, 940, 380);
		makeInput(ox + 180, 452, 700, chatWith == null ? "say something to everyone..." : "message " + chatWith + "...", 200, true, sendChat);
		inputAlways = true;
		chatSend = btn(ox + 900, 452, 190, 52, OnlineUI.COL_GREEN, "SEND", 28);
		#if desktop
		openInput();
		#end
	}

	function chatNet(t:String, msg:Dynamic):Void
	{
		if (t == "gchat_history" && chatWith == null)
		{
			chatMsgs = msg.msgs != null ? msg.msgs : [];
			chatOff = 0;
			status.text = chatMsgs.length == 0 ? "no messages yet, say hi!" : "";
			renderChat();
		}
		else if (t == "gchat_msg" && chatWith == null)
		{
			chatMsgs.push(msg.msg);
			while (chatMsgs.length > 60)
				chatMsgs.shift();
			if (chatOff < 4)
				chatOff = 0;
			status.text = "";
			renderChat();
		}
		else if (t == "chat_history" && chatWith != null && ("" + msg.with).toLowerCase() == chatWith.toLowerCase())
		{
			chatMsgs = msg.msgs != null ? msg.msgs : [];
			chatOff = 0;
			status.text = chatMsgs.length == 0 ? "no messages yet, say hi!" : "";
			renderChat();
		}
		else if (t == "chat_msg" && chatWith != null)
		{
			var m:Dynamic = msg.msg;
			var from = "" + m.from;
			var other = from.toLowerCase() == me().toLowerCase() ? "" + m.to : from;
			if (other.toLowerCase() == chatWith.toLowerCase())
			{
				chatMsgs.push(m);
				while (chatMsgs.length > 50)
					chatMsgs.shift();
				chatOff = 0;
				status.text = "";
				renderChat();
				if (from.toLowerCase() != me().toLowerCase())
				{
					OnlineUI.sound("scrollMenu");
					OnlineClient.send({t: "chat_read", with: other});
				}
			}
		}
	}

	function renderChat():Void
	{
		clearDyn();
		// every message becomes 1+ lines of at most 74 characters
		var lines:Array<Dynamic> = [];
		var mine = me().toLowerCase();
		for (m in chatMsgs)
		{
			var from = "" + m.from;
			var txt:String = m.text != null && m.text != "" ? "" + m.text : "[sticker]";
			var full = from + ": " + txt;
			var color = from.toLowerCase() == mine ? 0xFF7CFF3C : (m.owner == true ? 0xFFFFD84A : 0xFFFFFFFF);
			while (full.length > 74)
			{
				lines.push({s: full.substr(0, 74), c: color});
				full = "   " + full.substr(74);
			}
			lines.push({s: full, c: color});
		}
		var vis = 12;
		var maxOff = Std.int(Math.max(0, lines.length - vis));
		if (chatOff > maxOff)
			chatOff = maxOff;
		var end = lines.length - chatOff;
		var start = Std.int(Math.max(0, end - vis));
		var y:Float = 74;
		for (i in start...end)
		{
			mkDyn(ox + 185, y, 910, lines[i].s, 26, lines[i].c);
			y += 31;
		}
		chatTotal = lines.length;
	}

	var chatTotal:Int = 0;

	function sendChat(text:String):Void
	{
		if (!ready || !OnlineClient.connected)
		{
			status.text = "not connected";
			return;
		}
		if (chatWith == null)
			OnlineClient.send({t: "gchat_send", text: text, sticker: null});
		else
			OnlineClient.send({t: "chat_send", to: chatWith, text: text, sticker: null});
		OnlineUI.sound("scrollMenu");
	}

	function updateChat(elapsed:Float):Void
	{
		checkInputTap();
		if (OnlineUI.tapped(chatSend))
		{
			submitInput();
			openInput();
		}
		var old = chatOff;
		if (FlxG.mouse.wheel != 0)
			chatOff += FlxG.mouse.wheel;
		if (controls.UI_UP_P)
			chatOff++;
		if (controls.UI_DOWN_P)
			chatOff--;
		if (OnlineUI.pointerJustPressed() && OnlineUI.heldOver(chatArea))
			dragY = OnlineUI.pointerY();
		else if (dragY >= 0)
		{
			if (OnlineUI.pointerPressed())
			{
				var dy = OnlineUI.pointerY() - dragY;
				if (Math.abs(dy) >= 31)
				{
					var steps = Std.int(dy / 31);
					chatOff += steps;
					dragY += steps * 31;
				}
			}
			else
				dragY = -1;
		}
		if (chatOff < 0)
			chatOff = 0;
		if (chatOff != old)
			renderChat();
	}

	// ------------------------------------------------------------------ FRIENDS

	var fView:String = "friends";
	var fList:Array<Dynamic> = [];
	var rList:Array<Dynamic> = [];
	var reqCount:Int = 0;
	var fSel:Int = 0;
	var fArea:FlxSprite;
	var tabFriends:OnlineButton;
	var tabRequests:OnlineButton;
	var fBtns:Array<OnlineButton> = [];
	var fIds:Array<String> = [];
	var addMode:Bool = false;

	function buildFriends():Void
	{
		titleText.text = "FRIENDS";
		fArea = areaSprite(ox + 170, 120, 940, 320);
		tabFriends = btn(ox + 180, 66, 230, 48, OnlineUI.COL_BLUE, "FRIENDS", 26);
		tabRequests = btn(ox + 420, 66, 230, 48, OnlineUI.COL_GRAY, "REQUESTS", 26);
		makeInput(ox + 180, 450, 700, "friend name (ENTER = send request)", 16, false, addFriend);
		inputBox.visible = false;
		inputText.visible = false;
		setFriendView("friends");
	}

	function curList():Array<Dynamic>
	{
		return fView == "friends" ? fList : rList;
	}

	function setFriendView(v:String):Void
	{
		fView = v;
		fSel = 0;
		listOff = 0;
		tabFriends.bg.color = v == "friends" ? OnlineUI.COL_BLUE : OnlineUI.COL_GRAY;
		tabRequests.bg.color = v == "requests" ? OnlineUI.COL_BLUE : OnlineUI.COL_GRAY;
		tabRequests.setText(reqCount > 0 ? "REQUESTS (" + reqCount + ")" : "REQUESTS");
		for (b in fBtns)
		{
			remove(b, true);
			b.destroy();
		}
		fBtns = [];
		fIds = [];
		if (addMode)
			stopAdd();
		var by:Float = 450;
		if (v == "friends")
		{
			var defs = [
				{id: "chat", s: "CHAT", c: OnlineUI.COL_BLUE},
				{id: "invite", s: "INVITE", c: OnlineUI.COL_GREEN},
				{id: "join", s: "JOIN", c: OnlineUI.COL_GREEN},
				{id: "remove", s: "REMOVE", c: OnlineUI.COL_RED},
				{id: "add", s: "ADD", c: OnlineUI.COL_ORANGE}
			];
			for (i in 0...defs.length)
			{
				var b = btn(ox + 180 + i * 188, by, 176, 48, defs[i].c, defs[i].s, 24);
				fBtns.push(b);
				fIds.push(defs[i].id);
			}
		}
		else
		{
			var defs2 = [{id: "accept", s: "ACCEPT", c: OnlineUI.COL_GREEN}, {id: "decline", s: "DECLINE", c: OnlineUI.COL_RED}];
			for (i in 0...defs2.length)
			{
				var b = btn(ox + 180 + i * 240, by, 228, 48, defs2[i].c, defs2[i].s, 24);
				fBtns.push(b);
				fIds.push(defs2[i].id);
			}
		}
		renderFriends();
	}

	function friendColor(st:String):Int
	{
		if (st == "offline")
			return 0xFF999999;
		if (st == "in a match")
			return 0xFFFFD84A;
		return 0xFF7CFF7C;
	}

	function renderFriends():Void
	{
		clearDyn();
		var list = curList();
		var vis = 8;
		for (i in 0...vis)
		{
			var idx = listOff + i;
			if (idx >= list.length)
				break;
			var f = list[idx];
			var y = 122 + i * 40;
			if (idx == fSel)
				rectDyn(ox + 176, y - 2, 928, 38, 0x553D7BFF);
			var unread:Int = f.unread != null ? Std.int(f.unread) : 0;
			mkDyn(ox + 190, y, 420, "" + f.name + badge(f), 30);
			if (fView == "friends")
			{
				mkDyn(ox + 620, y, 280, "" + f.status, 28, friendColor("" + f.status));
				if (unread > 0)
					mkDyn(ox + 900, y, 190, unread + " new", 28, 0xFFFFD84A, FlxTextAlign.RIGHT);
			}
			else
				mkDyn(ox + 620, y, 470, "wants to be your friend", 26, 0xFFCCCCCC);
		}
		if (list.length == 0)
			mkDyn(ox + 170, 250, 940, fView == "friends" ? "no friends yet, press ADD" : "no requests", 30, 0xFFCCCCCC, FlxTextAlign.CENTER);
	}

	function friendsNet(t:String, msg:Dynamic):Void
	{
		switch (t)
		{
			case "friends":
				if (msg.requests != null)
					reqCount = Std.int(msg.requests);
				var keep:String = (fView == "friends" && fSel < fList.length) ? "" + fList[fSel].name : null;
				fList = msg.list != null ? msg.list : [];
				if (fView == "friends")
				{
					fSel = 0;
					for (i in 0...fList.length)
						if (keep != null && fList[i].name == keep)
							fSel = i;
					var on = 0;
					for (f in fList)
						if (f.status != "offline")
							on++;
					if (status.text == "" || status.text.indexOf("online") >= 0)
						status.text = fList.length == 0 ? "" : on + " of " + fList.length + " online";
					renderFriends();
				}
				tabRequests.setText(reqCount > 0 ? "REQUESTS (" + reqCount + ")" : "REQUESTS");
			case "friend_requests":
				rList = msg.list != null ? msg.list : [];
				reqCount = rList.length;
				tabRequests.setText(reqCount > 0 ? "REQUESTS (" + reqCount + ")" : "REQUESTS");
				if (fView == "requests")
				{
					if (fSel >= rList.length)
						fSel = rList.length > 0 ? rList.length - 1 : 0;
					renderFriends();
				}
			case "friend_msg":
				status.text = "" + msg.msg;
				OnlineClient.send({t: "friends_list"});
				OnlineClient.send({t: "friend_requests"});
			case "friend_request":
				status.text = msg.from + " wants to be your friend!";
				OnlineUI.sound("scrollMenu");
				OnlineClient.send({t: "friend_requests"});
			case "chat_msg":
				var m:Dynamic = msg.msg;
				if (("" + m.from).toLowerCase() != me().toLowerCase())
				{
					status.text = m.from + ": " + (m.text != null && m.text != "" ? "" + m.text : "sent a sticker");
					OnlineUI.sound("scrollMenu");
					OnlineClient.send({t: "friends_list"});
				}
		}
	}

	function startAdd():Void
	{
		addMode = true;
		inputBox.visible = true;
		inputText.visible = true;
		for (b in fBtns)
			b.visible = false;
		openInput();
		status.text = "type the name and press ENTER (ESC = cancel)";
	}

	function stopAdd():Void
	{
		addMode = false;
		closeInput();
		inputBox.visible = false;
		inputText.visible = false;
		inputStr = "";
		for (b in fBtns)
			b.visible = true;
	}

	function addFriend(name:String):Void
	{
		if (OnlineClient.connected)
			OnlineClient.send({t: "friend_add", name: name});
		stopAdd();
		status.text = "sending request to " + name + "...";
	}

	function updateFriends(elapsed:Float):Void
	{
		if (addMode)
		{
			if (!inputOpen && FlxG.keys.justPressed.ESCAPE)
				stopAdd();
			checkInputTap();
			if (!inputOpen && OnlineUI.tapped(backBtn))
				stopAdd();
			return;
		}
		if (OnlineUI.tapped(tabFriends) && fView != "friends")
		{
			OnlineUI.sound("scrollMenu");
			setFriendView("friends");
			return;
		}
		if (OnlineUI.tapped(tabRequests) && fView != "requests")
		{
			OnlineUI.sound("scrollMenu");
			setFriendView("requests");
			return;
		}
		var list = curList();
		var oldOff = listOff;
		var changed = listScroll(list.length, 8, fArea, 40, false);
		// arrows move the selection too
		if (controls.UI_UP_P && fSel > 0)
		{
			fSel--;
			if (fSel < listOff)
				listOff = fSel;
			changed = true;
		}
		else if (controls.UI_DOWN_P && fSel < list.length - 1)
		{
			fSel++;
			if (fSel >= listOff + 8)
				listOff = fSel - 7;
			changed = true;
		}
		// tapping a row
		if (OnlineUI.pointerJustPressed() && OnlineUI.heldOver(fArea))
		{
			var py = OnlineUI.pointerY();
			var row = Std.int((py - 122) / 40);
			var idx = listOff + row;
			if (row >= 0 && row < 8 && idx < list.length)
			{
				fSel = idx;
				changed = true;
			}
		}
		if (changed || oldOff != listOff)
			renderFriends();

		var sel:Dynamic = fSel < list.length ? list[fSel] : null;
		for (i in 0...fBtns.length)
		{
			var ok = sel != null;
			if (ok && fIds[i] == "invite")
				ok = sel.status != "offline" && sel.status != "in a match";
			if (ok && fIds[i] == "join")
				ok = sel.status == "private room";
			if (fIds[i] == "add")
				ok = true;
			fBtns[i].alpha = ok ? 1.0 : 0.35;
			if (OnlineUI.tapped(fBtns[i]))
				friendAction(fIds[i], sel);
		}
	}

	function friendAction(id:String, sel:Dynamic):Void
	{
		if (id == "add")
		{
			OnlineUI.sound("scrollMenu");
			startAdd();
			return;
		}
		if (sel == null)
			return;
		var name:String = "" + sel.name;
		switch (id)
		{
			case "chat":
				OnlineUI.sound("confirmMenu");
				chatWith = name;
				switchTo(new OnlineScreen("chat"));
			case "invite":
				if (sel.status == "offline" || sel.status == "in a match")
				{
					status.text = name + " cant be invited rn (" + sel.status + ")";
					OnlineUI.sound("cancelMenu");
					return;
				}
				OnlineUI.sound("confirmMenu");
				inviteTarget = name;
				switchTo(new OnlineScreen("rooms"));
			case "join":
				if (sel.status != "private room")
				{
					status.text = name + " isnt in a private room rn";
					OnlineUI.sound("cancelMenu");
					return;
				}
				OnlineUI.sound("confirmMenu");
				joinFriend = name;
				switchTo(new OnlineScreen("rooms"));
			case "remove":
				OnlineClient.send({t: "friend_remove", name: name});
				status.text = "removing " + name + "...";
			case "accept":
				OnlineClient.send({t: "friend_accept", name: name});
				OnlineUI.sound("confirmMenu");
			case "decline":
				OnlineClient.send({t: "friend_decline", name: name});
				OnlineUI.sound("cancelMenu");
		}
	}

	// ------------------------------------------------------------------ ROOMS (private 1v1 with a code)

	var roomPhase:String = "idle"; // idle / hosting / joined
	var roomCode:String = "";
	var roomPlayers:Array<String> = [];
	var roomCreate:OnlineButton;
	var roomJoin:OnlineButton;
	var roomStart:OnlineButton;
	var roomCodeText:FlxText;
	var roomListText:FlxText;
	var roomHelp:FlxText;
	var roomIdle:Array<FlxSprite> = [];

	function buildRooms():Void
	{
		titleText.text = "ROOMS";
		OnlineMatch.reset();
		OnlineMatch.roomMode = true;
		roomHelp = mk(ox + 170, 80, 940, "make a room and send the code to a friend,\nor join theirs", 28, 0xFFCCCCCC, FlxTextAlign.CENTER);
		roomCreate = btn(ox + 400, 150, 480, 80, OnlineUI.COL_GREEN, "CREATE ROOM", 40);
		makeInput(ox + 330, 300, 380, "ROOM CODE", 8, false, null);
		inputBox.setPosition(ox + 330, 300);
		roomJoin = btn(ox + 730, 300, 220, 52, OnlineUI.COL_BLUE, "JOIN", 30);
		roomCodeText = mk(ox + 170, 150, 940, "", 110, 0xFF7CFF3C, FlxTextAlign.CENTER);
		roomCodeText.visible = false;
		roomListText = mk(ox + 170, 330, 940, "", 30, 0xFFFFFFFF, FlxTextAlign.CENTER);
		roomStart = btn(ox + 450, 420, 380, 70, OnlineUI.COL_GREEN, "START", 40);
		roomStart.visible = false;
		roomIdle = [roomCreate, roomJoin, inputBox, inputText, roomHelp];
	}

	function setIdle(v:Bool):Void
	{
		for (p in roomIdle)
			p.visible = v;
		if (!v)
			closeInput();
		roomCodeText.visible = !v && roomPhase == "hosting";
		if (v)
		{
			roomPhase = "idle";
			roomStart.visible = false;
			roomListText.text = "";
		}
	}

	function roomsReady():Void
	{
		OnlineMatch.roomMode = true;
		if (joinFriend != null)
		{
			var f = joinFriend;
			joinFriend = null;
			setIdle(false);
			roomPhase = "joined";
			status.text = "joining " + f + "s room...";
			OnlineClient.send({t: "join_friend", name: f});
		}
		else if (inviteTarget != null)
		{
			setIdle(false);
			roomPhase = "hosting";
			status.text = "making a room for " + inviteTarget + "...";
			OnlineClient.send({t: "create_room", rules: {sudden: false, fast: false, sick: false}});
		}
	}

	function roomFailed(msg:String):Void
	{
		if (kind != "rooms")
			return;
		setIdle(true);
		OnlineUI.sound("cancelMenu");
		status.text = msg;
	}

	function roomsNet(t:String, msg:Dynamic):Void
	{
		switch (t)
		{
			case "room_created":
				roomPhase = "hosting";
				roomCode = "" + msg.code;
				setIdle(false);
				roomPhase = "hosting";
				roomCodeText.text = roomCode;
				roomCodeText.visible = true;
				roomHelp.visible = true;
				roomHelp.text = "your room code. send it to your friend!";
				roomHelp.y = 90;
				status.text = "keep the game open, then press START";
				OnlineUI.sound("confirmMenu");
				if (inviteTarget != null)
				{
					OnlineClient.send({t: "invite", name: inviteTarget, code: roomCode});
					status.text = "inviting " + inviteTarget + "...";
					inviteTarget = null;
				}
			case "invite_sent":
				status.text = "invited " + msg.to + "! waiting for them to join...";
			case "lobby":
				var list:Array<Dynamic> = msg.players;
				roomPlayers = [];
				for (n in list)
					roomPlayers.push("" + n);
				var n = roomPlayers.length;
				roomListText.text = roomPlayers.join("   +   ");
				if (msg.you == "host")
				{
					roomStart.visible = n == 2;
					status.text = n < 2 ? "waiting for someone to join..." : (n == 2 ? "press START for a 1v1" : "party rooms (3+) dont work in this version, ask someone to leave");
					if (n >= 2)
						OnlineUI.sound("scrollMenu");
				}
				else
				{
					setIdle(false);
					roomPhase = "joined";
					roomHelp.visible = true;
					roomHelp.text = "in " + msg.host + "s room";
					roomHelp.y = 90;
					status.text = "waiting for " + msg.host + " to press START...";
				}
			case "lobby_closed":
				setIdle(true);
				OnlineUI.sound("cancelMenu");
				status.text = "" + msg.msg;
		}
	}

	function updateRooms(elapsed:Float):Void
	{
		if (roomPhase == "idle")
		{
			checkInputTap();
			if (!ready)
				return;
			if (OnlineUI.tapped(roomCreate))
			{
				OnlineUI.sound("confirmMenu");
				setIdle(false);
				roomPhase = "hosting";
				status.text = "making a room...";
				OnlineClient.send({t: "create_room", rules: {sudden: false, fast: false, sick: false}});
			}
			else if (OnlineUI.tapped(roomJoin) || (inputOpen && FlxG.keys.justPressed.ENTER))
			{
				var code = StringTools.trim(inputStr).toUpperCase();
				if (code == "")
				{
					status.text = "type the room code first";
					OnlineUI.sound("cancelMenu");
					openInput();
					return;
				}
				OnlineUI.sound("confirmMenu");
				inputStr = "";
				setIdle(false);
				roomPhase = "joined";
				status.text = "joining " + code + "...";
				OnlineClient.send({t: "join_room", code: code});
			}
		}
		else if (roomStart.visible && OnlineUI.tapped(roomStart))
		{
			OnlineUI.sound("confirmMenu");
			roomStart.visible = false;
			status.text = "starting...";
			OnlineClient.send({t: "start_room"});
		}
	}

	// ------------------------------------------------------------------ PROFILE

	var profPfp:String = "default1";
	var profNoFR:Bool = false;
	var profNoJoin:Bool = false;
	var profBig:FlxSprite;
	var profSelBox:FlxSprite;
	var profIcons:Array<FlxSprite> = [];
	var profFR:OnlineButton;
	var profJoin:OnlineButton;
	var profInfo:FlxText;

	function buildProfile():Void
	{
		titleText.text = "PROFILE";
		profPfp = OnlineUI.myPfp;
		var nm = mk(ox + 170, 66, 940, OnlineClient.getName().toUpperCase(), 40, 0xFFFFFFFF, FlxTextAlign.CENTER);
		profInfo = mk(ox + 170, 112, 940, "", 24, 0xFFCCCCCC, FlxTextAlign.CENTER);

		// the picture grid: 10 per row, 3 rows
		var size:Float = 62;
		var gap:Float = 12;
		var gx:Float = ox + 170 + (940 - (10 * size + 9 * gap)) / 2;
		var gy:Float = 148;
		profSelBox = OnlineUI.box(Std.int(size) + 10, Std.int(size) + 10, 0xFF7CFF3C, 14);
		add(profSelBox);
		for (i in 0...PFP_LIST.length)
		{
			var ic = OnlineUI.pfp(PFP_LIST[i], gx + (i % 10) * (size + gap), gy + Std.int(i / 10) * (size + gap), size);
			add(ic);
			profIcons.push(ic);
		}
		placeSelBox();

		profFR = btn(ox + 180, 440, 440, 50, OnlineUI.COL_BLUE, "", 22);
		profJoin = btn(ox + 640, 440, 460, 50, OnlineUI.COL_BLUE, "", 22);
		refreshProfileButtons();
	}

	function placeSelBox():Void
	{
		var i = PFP_LIST.indexOf(profPfp);
		if (i < 0)
		{
			profSelBox.visible = false;
			return;
		}
		profSelBox.visible = true;
		profSelBox.x = profIcons[i].x - 5;
		profSelBox.y = profIcons[i].y - 5;
	}

	function refreshProfileButtons():Void
	{
		profFR.setText("FRIEND REQUESTS: " + (profNoFR ? "OFF" : "ON"));
		profJoin.setText("FRIENDS CAN JOIN MY ROOM: " + (profNoJoin ? "OFF" : "ON"));
	}

	function profileNet(t:String, msg:Dynamic):Void
	{
		if (t != "profile")
			return;
		var p:Dynamic = msg.p;
		if (p == null)
			return;
		if (p.pfp != null && PFP_LIST.indexOf("" + p.pfp) >= 0)
		{
			profPfp = "" + p.pfp;
			OnlineUI.myPfp = profPfp;
			placeSelBox();
		}
		profNoFR = p.noFR == true;
		profNoJoin = p.noJoin == true;
		refreshProfileButtons();
		var rk = p.rank != null ? p.rank + " " + p.rating : "unranked";
		var wl = p.w != null ? "   |   " + p.w + "W " + p.l + "L" : "";
		profInfo.text = rk + wl + badge(p);
	}

	function updateProfile(elapsed:Float):Void
	{
		for (i in 0...profIcons.length)
		{
			if (OnlineUI.tapped(profIcons[i]))
			{
				profPfp = PFP_LIST[i];
				OnlineUI.myPfp = profPfp;
				placeSelBox();
				OnlineUI.sound("scrollMenu");
				if (OnlineClient.connected)
					OnlineClient.send({t: "profile_set", pfp: profPfp});
			}
		}
		if (OnlineUI.tapped(profFR))
		{
			profNoFR = !profNoFR;
			refreshProfileButtons();
			OnlineUI.sound("scrollMenu");
			if (OnlineClient.connected)
				OnlineClient.send({t: "profile_set", noFR: profNoFR});
		}
		else if (OnlineUI.tapped(profJoin))
		{
			profNoJoin = !profNoJoin;
			refreshProfileButtons();
			OnlineUI.sound("scrollMenu");
			if (OnlineClient.connected)
				OnlineClient.send({t: "profile_set", noJoin: profNoJoin});
		}
	}
}
