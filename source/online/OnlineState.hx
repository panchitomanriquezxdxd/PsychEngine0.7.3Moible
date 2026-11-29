package online;

import flixel.util.FlxSpriteUtil;

/**
 * The ONLINE screens: menu (PLAY / mode / login), searching, waiting for the song pick and results.
 * One state class, `screen` tells which one it shows.
 */
class OnlineState extends MusicBeatState
{
	var screen:String;

	public function new(screen:String = "menu")
	{
		super();
		this.screen = screen;
	}

	static var musicStarted:Bool = false;

	var bg:FlxSprite;
	var statusText:FlxText;
	var timerText:FlxText;
	var leaving:Bool = false;

	override function create()
	{
		persistentUpdate = true;
		Mods.loadTopMod();
		OnlineMatch.listener = onEvent;
		OnlineClient.onMessage = OnlineMatch.handle;
		OnlineClient.onLost = OnlineMatch.onLost;

		if (FlxG.sound.music == null || !FlxG.sound.music.playing || !musicStarted)
		{
			FlxG.sound.playMusic(Paths.music("onlineMenu"), 0.8);
			musicStarted = true;
		}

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
		if (screen != "menu")
			bg.color = 0xFF6C7396; // the other screens have no monitor: a darker room so the white text reads
		add(bg);

		switch (screen)
		{
			case "search":
				buildSearch();
			case "wait":
				buildWait();
			case "results":
				buildResults();
			default:
				screen = "menu";
				buildMenu();
		}

		if (screen == "menu")
			addTouchPad("NONE", "NONE"); // the home has its own back button
		else
			addTouchPad("NONE", "A_B");
		#if desktop
		FlxG.mouse.visible = true;
		#end
		super.create();
	}

	override function destroy()
	{
		killHomeTweens();
		#if desktop
		FlxG.mouse.visible = false;
		#end
		closePopup();
		if (OnlineMatch.listener == onEvent)
			OnlineMatch.listener = null;
		super.destroy();
	}

	// ------------------------------------------------------------------ events from OnlineMatch

	function onEvent(ev:String, data:Dynamic):Void
	{
		if (leaving)
			return;
		switch (ev)
		{
			case "goMenu":
				goMenu();
			case "kicked":
				goMenu();
			case "lost":
				if (screen == "search" && !OnlineMatch.matched)
					setStatus(OnlineClient.SERVER_DOWN + "\npress ENTER or tap to try again");
				else if (screen == "wait")
					setStatus(OnlineClient.SERVER_DOWN + "\npress BACK to leave");
			case "error":
				setStatus("" + data);
			case "welcome":
				if (screen == "search" && !OnlineMatch.matched)
					setStatus("connected as " + data.name + ", finding someone...");
			case "queued":
				if (screen == "search" && !OnlineMatch.matched)
				{
					var c:Int = data.count;
					setStatus(c <= 1 ? "waiting for someone to join..." : c + " people searching...");
				}
			case "matched":
				if (screen == "search")
					showFound();
			case "wait":
				if (screen == "wait")
					setStatus(OnlineMatch.waitText);
				else if (screen == "results")
					nextRoundTime = -1; // their pick for the next round is already here
			case "pickAgain":
				if (screen == "wait")
				{
					leaving = true;
					OnlineMatch.beginPick(true);
				}
			case "opponentGone":
				if (screen == "wait" || screen == "search")
				{
					setStatus("OPPONENT LEFT\ngoing back...");
					leaving = true;
					new FlxTimer().start(2, function(_) goTo("menu"));
				}
			case "round":
				if (screen == "results" && resultsShown)
					applyRound();
			case "rank":
				if (screen == "results" && resultsShown && statusText != null)
					statusText.text = resultsBody + "\n\n" + OnlineMatch.rankLine;
			case "rematchOpp":
				if (screen == "results" && resultsShown && statusText != null)
					statusText.text = resultsBody + "\n\n" + OnlineMatch.opponent + " wants a rematch!";
			case "opponentLeft", "opponentDone":
			// the results screen looks at OnlineMatch every frame
		}
	}

	function setStatus(s:String):Void
	{
		if (statusText != null)
			statusText.text = s;
	}

	function goTo(name:String):Void
	{
		leaving = true;
		MusicBeatState.switchState(new OnlineState(name));
	}

	function goMenu():Void
	{
		leaving = true;
		MusicBeatState.switchState(new OnlineState("menu"));
	}

	/** back out of everything to the game's main menu */
	function goMainMenu():Void
	{
		leaving = true;
		OnlineMatch.leave();
		OnlineMatch.listener = null;
		FlxG.sound.play(Paths.sound("cancelMenu"));
		FlxG.sound.playMusic(Paths.music("freakyMenu"));
		musicStarted = false;
		MusicBeatState.switchState(new states.MainMenuState());
	}

	override function update(elapsed:Float)
	{
		if (!leaving)
		{
			switch (screen)
			{
				case "search":
					updateSearch(elapsed);
				case "wait":
					updateWait(elapsed);
				case "results":
					updateResults(elapsed);
				default:
					updateMenu(elapsed);
			}
		}
		super.update(elapsed);
	}

	// ------------------------------------------------------------------ pieces

	function pfpCard(x:Float, y:Float, size:Float, pfpId:String, name:String, sub:String = ""):Void
	{
		add(OnlineUI.pfp(pfpId, x, y, size));
		if (Paths.fileExists("images/online/frame.png", openfl.utils.AssetType.IMAGE))
		{
			var f = new FlxSprite(x, y).loadGraphic(Paths.image("online/frame"));
			f.setGraphicSize(Std.int(size), Std.int(size));
			f.updateHitbox();
			f.antialiasing = ClientPrefs.data.antialiasing;
			f.scrollFactor.set();
			add(f);
		}
		add(OnlineUI.text(x - 100, y + size + 8, size + 200, name, 28));
		if (sub != "")
		{
			var s = OnlineUI.text(x - 100, y + size + 42, size + 200, sub, 20);
			s.color = 0xFFCCCCCC;
			add(s);
		}
	}

	function title(str:String, y:Float = 24):Alphabet
	{
		var a = new Alphabet(0, y, str, true);
		a.screenCenter(X);
		a.scrollFactor.set();
		add(a);
		return a;
	}

	// ------------------------------------------------------------------ menu (the FNF Online home: monitor, wires, PLAY and the icons)

	static inline var DISCORD_URL:String = "https://discord.gg/vNxKJyk6w";
	static inline var NAV_COUNT:Int = 7; // play, mode, friends, global chat, rooms, leaderboards, login (the keyboard / dpad can reach these)

	var HX:Float = 0; // extra left margin when the game is wider than 1280
	var homeAlive:Bool = false;
	var homeSprites:Array<FlxSprite> = [];
	var homeBase:Map<FlxSprite, Float> = new Map<FlxSprite, Float>();
	var homeBtns:Array<Dynamic> = [];
	var homeSel:Int = 0;
	var kbNav:Bool = false; // arrow keys were used: show which button is selected
	var pressId:String = "";

	var homeScreen:FlxSprite;
	var playBox:FlxSprite;
	var playPressed:FlxSprite;
	var modeText:FlxText;
	var friendsCircle:FlxSprite;
	var friendsTab:FlxSprite;
	var loginBtn:FlxSprite;
	var logoutBtn:FlxSprite;
	var backBtn:FlxSprite;
	var discordBtn:FlxSprite;
	var frameBez:FlxSprite;
	var framePic:FlxSprite;
	var frameBack:FlxSprite;
	var frameWin:FlxSprite;
	var frameLabel:FlxText;
	var userText:FlxText;
	var noticeText:FlxText;
	var noticeTime:Float = 0;

	function digitFont():String
	{
		return Paths.font("dsdigit.ttf");
	}

	/** remembers the sprite and the scale it has when nothing is happening to it (2/3 art, login button... are not at 1.0) */
	function remember(s:FlxSprite):Void
	{
		if (s == null || homeBase.exists(s))
			return;
		homeBase.set(s, s.scale.x);
		homeSprites.push(s);
	}

	function baseOf(s:FlxSprite):Float
	{
		remember(s);
		return homeBase.get(s);
	}

	function setMul(s:FlxSprite, mult:Float):Void
	{
		var b = baseOf(s);
		s.scale.set(b * mult, b * mult);
	}

	function tw(s:FlxSprite, vals:Dynamic, dur:Float, ease:Float->Float, delay:Float = 0):Void
	{
		if (s == null)
			return;
		remember(s);
		FlxTween.tween(s, vals, dur, {ease: ease, startDelay: delay});
	}

	function twScale(s:FlxSprite, mult:Float, dur:Float, ease:Float->Float, delay:Float = 0):Void
	{
		if (s == null)
			return;
		var to = baseOf(s) * mult;
		FlxTween.cancelTweensOf(s.scale);
		FlxTween.tween(s.scale, {x: to, y: to}, dur, {ease: ease, startDelay: delay});
	}

	/** every tween has to stop before the screen goes away (a tween running on a destroyed sprite = crash) */
	function killHomeTweens():Void
	{
		homeAlive = false;
		for (s in homeSprites)
		{
			if (s == null)
				continue;
			FlxTween.cancelTweensOf(s);
			if (s.scale != null)
				FlxTween.cancelTweensOf(s.scale);
		}
		homeSprites = [];
		homeBase = new Map<FlxSprite, Float>();
	}

	function popIn(s:FlxSprite, delay:Float):Void
	{
		if (s == null)
			return;
		s.alpha = 0;
		setMul(s, 0.2);
		tw(s, {alpha: 1}, 0.2, FlxEase.quadOut, delay);
		twScale(s, 1.0, 0.45, FlxEase.backOut, delay);
	}

	function slideIn(s:FlxSprite, fromX:Float, fromY:Float, delay:Float, dur:Float):Void
	{
		if (s == null)
			return;
		var tx = s.x;
		var ty = s.y;
		s.x = fromX;
		s.y = fromY;
		s.alpha = 0;
		tw(s, {x: tx, y: ty}, dur, FlxEase.backOut, delay);
		tw(s, {alpha: 1}, 0.2, FlxEase.quadOut, delay);
	}

	/** the back wires drift up and down very slowly */
	function swayWire(s:FlxSprite, baseY:Float, amp:Float, dur:Float, up:Bool):Void
	{
		if (!homeAlive || s == null)
			return;
		FlxTween.tween(s, {y: up ? baseY - amp : baseY + amp}, dur, {
			ease: FlxEase.sineInOut,
			onComplete: function(_)
			{
				if (homeAlive)
					swayWire(s, baseY, amp, dur, !up);
			}
		});
	}

	/** art of the home screen. px = it was drawn at the concept picture's size (2392x1080), the game is smaller: shrunk to 2/3 */
	function homeImg(key:String, x:Float, y:Float, px:Bool = false):FlxSprite
	{
		var spr = new FlxSprite(x, y);
		spr.loadGraphic(Paths.image("online/home/" + key));
		spr.antialiasing = true;
		spr.scrollFactor.set();
		if (px)
		{
			spr.setGraphicSize(Std.int(Math.round(spr.width * 2 / 3)));
			spr.updateHitbox();
			spr.x = x;
			spr.y = y;
		}
		add(spr);
		return spr;
	}

	function homeLabel(str:String, centerX:Float, y:Float):FlxText
	{
		var t = new FlxText(0, y, 0, str, 32);
		t.setFormat(digitFont(), 32, FlxColor.WHITE, FlxTextAlign.CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		t.borderSize = 3;
		t.scrollFactor.set();
		t.x = centerX - t.width / 2;
		add(t);
		return t;
	}

	function addBtn(id:String, parts:Array<FlxSprite>, hit:FlxSprite, ?hit2:FlxSprite):Void
	{
		homeBtns.push({id: id, parts: parts, hit: hit, hit2: hit2});
	}

	function addHomeWires():Void
	{
		var defs:Array<Dynamic> = [
			{key: "wire2", right: false, bottom: false, dx: -90, dy: 0, amp: 7, dur: 3.2},
			{key: "wire1", right: true, bottom: false, dx: 90, dy: -50, amp: 6, dur: 2.7},
			{key: "wire3", right: true, bottom: true, dx: 90, dy: 70, amp: 8, dur: 3.6}
		];
		for (d in defs)
		{
			var w = homeImg(d.key, 0, 0, true);
			var tx:Float = d.right ? FlxG.width - w.width : 0;
			var ty:Float = d.bottom ? FlxG.height - w.height : 0;
			w.x = tx + d.dx;
			w.y = ty + d.dy;
			w.alpha = 0;
			remember(w);
			var wire = w;
			var amp:Float = d.amp;
			var dur:Float = d.dur;
			FlxTween.tween(w, {x: tx, y: ty, alpha: 1}, 0.6, {
				ease: FlxEase.quartOut,
				onComplete: function(_)
				{
					swayWire(wire, ty, amp, dur, true);
				}
			});
		}
	}

	/** the picture panel top left (tap = login) */
	function addMenuFrame():Void
	{
		var wx:Float = 13;
		var wy:Float = 7;
		var ws:Int = 134;
		var bw:Int = 7;
		var inner:Int = ws - bw * 2;
		frameBez = homeImg("profilebox", 0, 0);

		frameBack = new FlxSprite(wx + bw, wy + bw);
		frameBack.makeGraphic(inner, inner, 0xFF4F6B73);
		frameBack.scrollFactor.set();
		add(frameBack);

		framePic = new FlxSprite();
		framePic.antialiasing = true;
		framePic.scrollFactor.set();
		add(framePic);
		setFramePic(OnlineUI.myPfp);

		frameWin = new FlxSprite(wx, wy);
		frameWin.makeGraphic(ws, ws, FlxColor.TRANSPARENT, true);
		FlxSpriteUtil.drawRoundRect(frameWin, bw / 2, bw / 2, ws - bw, ws - bw, 18, 18, FlxColor.TRANSPARENT, {thickness: bw, color: FlxColor.BLACK});
		frameWin.antialiasing = true;
		frameWin.scrollFactor.set();
		add(frameWin);

		frameLabel = new FlxText(wx, wy + ws / 2 - 18, ws, "LOG IN", 30);
		frameLabel.setFormat(digitFont(), 30, FlxColor.WHITE, FlxTextAlign.CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		frameLabel.borderSize = 2;
		frameLabel.scrollFactor.set();
		add(frameLabel);
	}

	function setFramePic(id:String):Void
	{
		var key = "online/pfp/profilePicture-" + id;
		if (!Paths.fileExists('images/$key.png', openfl.utils.AssetType.IMAGE))
			key = "online/pfp/profilePicture-default1";
		framePic.loadGraphic(Paths.image(key));
		framePic.setGraphicSize(120, 120);
		framePic.updateHitbox();
		framePic.x = 13 + 7;
		framePic.y = 7 + 7;
	}

	function buildMenu():Void
	{
		OnlineMatch.reset();
		killHomeTweens();
		homeAlive = true;
		HX = Math.max(0, Math.round((FlxG.width - 1280) / 2));
		homeBtns = [];
		pressId = "";
		kbNav = false;
		homeSel = 0;

		// back wires, then the big monitor on top of them
		addHomeWires();
		homeScreen = homeImg("screen", 112 + HX, -18);

		addMenuFrame();

		// PLAY
		playBox = homeImg("play", 386 + HX, 39);
		playPressed = homeImg("playPressed", 0, 0);
		playPressed.x = playBox.x + (playBox.width - playPressed.width) / 2;
		playPressed.y = playBox.y + (playBox.height - playPressed.height) / 2;
		playPressed.visible = false;
		addBtn("play", [playBox], playBox);

		// 1 round / best of 3 (under PLAY)
		modeText = new FlxText(playBox.x + playBox.width / 2 - 200, 282, 400, "", 30);
		modeText.setFormat(digitFont(), 30, 0xFF7CFF3C, FlxTextAlign.CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		modeText.borderSize = 2;
		modeText.scrollFactor.set();
		add(modeText);
		addBtn("mode", [modeText], modeText);

		// the 4 icons
		var cx:Float = 174 + HX;
		var cy:Float = 304;
		friendsTab = homeImg("boxIn", cx + 112, cy + 31, true); // the arrow tab sits behind the circle
		friendsCircle = homeImg("friends", cx, cy, true);
		var frL = homeLabel("FRIENDS", cx + 103, 478);
		frL.x = (cx + (friendsTab.x + friendsTab.width)) / 2 - frL.width / 2;
		addBtn("friends", [friendsTab, friendsCircle, frL], friendsCircle, frL);

		var gc = homeImg("globalchat", 453 + HX, 319);
		var gcL = homeLabel("GLOBAL CHAT", 526 + HX, 478);
		addBtn("global", [gc, gcL], gc, gcL);
		var rm = homeImg("rooms", 693 + HX, 318);
		var rmL = homeLabel("ROOMS", 765 + HX, 478);
		addBtn("private", [rm, rmL], rm, rmL);
		var lb = homeImg("leaderboards", 908 + HX, 310);
		var lbL = homeLabel("LEADERBOARDS", 1004 + HX, 478);
		addBtn("ranks", [lb, lbL], lb, lbL);

		// LOGIN / LOGOUT: bottom left corner
		loginBtn = homeImg("login", 0, 0);
		logoutBtn = homeImg("logout", 0, 0);
		for (b in [loginBtn, logoutBtn])
		{
			b.setGraphicSize(Std.int(Math.round(b.width * 0.827)));
			b.updateHitbox();
			b.x = 48;
			b.y = FlxG.height - b.height - 12;
		}
		addBtn("login", [loginBtn, logoutBtn], loginBtn, logoutBtn);

		// (from here on: things the keyboard doesn't select)
		addBtn("frame", [], frameBez, frameLabel);

		backBtn = new FlxSprite();
		backBtn.loadGraphic(Paths.image("online/back"));
		backBtn.antialiasing = true;
		backBtn.scrollFactor.set();
		backBtn.x = FlxG.width - backBtn.width - 20;
		backBtn.y = FlxG.height - backBtn.height - 15;
		add(backBtn);
		addBtn("back", [backBtn], backBtn);

		userText = new FlxText(0, FlxG.height - 70, 0, "", 40);
		userText.setFormat(digitFont(), 40, FlxColor.WHITE, FlxTextAlign.LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		userText.borderSize = 3;
		userText.scrollFactor.set();
		add(userText);

		discordBtn = new FlxSprite();
		discordBtn.loadGraphic(Paths.image("online/discord"));
		discordBtn.setGraphicSize(90, 90);
		discordBtn.updateHitbox();
		discordBtn.antialiasing = true;
		discordBtn.scrollFactor.set();
		discordBtn.x = FlxG.width - discordBtn.width - 14;
		discordBtn.y = 12;
		add(discordBtn);
		addBtn("discord", [discordBtn], discordBtn);

		noticeText = new FlxText(0, 540, FlxG.width, OnlineMatch.notice, 26);
		noticeText.setFormat(digitFont(), 26, 0xFFFF6666, FlxTextAlign.CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		noticeText.borderSize = 2;
		noticeText.scrollFactor.set();
		add(noticeText);
		noticeTime = OnlineMatch.notice != "" ? 3 : 0;
		OnlineMatch.notice = "";

		refreshMenu();
		playHomeIntro();
	}

	/** everything comes in with a short stagger instead of just being there */
	function playHomeIntro():Void
	{
		homeScreen.alpha = 0;
		tw(homeScreen, {alpha: 1}, 0.3, FlxEase.quadOut);
		for (p in [frameBez, frameBack, framePic, frameWin, frameLabel])
			slideIn(p, p.x - 150, p.y, 0.05, 0.5);
		popIn(playBox, 0.12);
		modeText.alpha = 0;
		tw(modeText, {alpha: 1}, 0.4, FlxEase.quadOut, 0.3);
		var n:Int = 0;
		for (b in homeBtns)
		{
			var parts:Array<FlxSprite> = b.parts;
			if (b.id == "friends")
			{
				slideIn(friendsTab, friendsCircle.x + 40, friendsTab.y, 0.3, 0.45);
				popIn(friendsCircle, 0.22);
				popIn(parts[2], 0.22);
				n++;
			}
			else if (b.id == "global" || b.id == "private" || b.id == "ranks")
			{
				for (p in parts)
					popIn(p, 0.22 + 0.07 * n);
				n++;
			}
		}
		for (b in [loginBtn, logoutBtn])
			slideIn(b, -b.width, b.y, 0.3, 0.45);
		popIn(discordBtn, 0.5);
	}

	/** texts + which of LOGIN / LOGOUT shows + the picture panel, after the login state changed */
	function refreshMenu():Void
	{
		if (userText == null || loginBtn == null)
			return;
		var logged = OnlineClient.isLoggedIn();
		loginBtn.visible = !logged;
		logoutBtn.visible = logged;
		frameLabel.visible = !logged;
		framePic.visible = logged;
		if (logged)
			setFramePic(OnlineUI.myPfp);
		frameBack.visible = !logged;
		userText.visible = logged;
		userText.text = "LOGGED IN AS " + OnlineClient.getName().toUpperCase();
		placeUserRow();
		modeText.text = OnlineClient.getQueueMode() == "normal" ? "MODE: 1 ROUND" : "MODE: BEST OF 3";
	}

	/** the "logged in as" text sits between the LOGOUT button and the back button; it shrinks if the name is long */
	function placeUserRow():Void
	{
		var left:Float = logoutBtn.x + logoutBtn.width + 24;
		var avail:Float = backBtn.x - 20 - left;
		var size:Int = 40;
		userText.size = size;
		while (userText.width > avail && size > 16)
		{
			size -= 2;
			userText.size = size;
		}
		userText.x = left + (avail - userText.width) / 2;
		userText.y = logoutBtn.y + (logoutBtn.height - userText.height) / 2;
	}

	function showNotice(s:String):Void
	{
		noticeText.text = s;
		noticeTime = 3;
	}

	function refreshSel():Void
	{
		for (i in 0...NAV_COUNT)
		{
			var parts:Array<FlxSprite> = homeBtns[i].parts;
			var to:Float = (kbNav && i == homeSel) ? 1.06 : 1.0;
			for (p in parts)
				twScale(p, to, 0.15, FlxEase.quadOut);
		}
	}

	function navUp(i:Int):Int
	{
		if (i == 1)
			return 0;
		if (i >= 2 && i <= 5)
			return 1;
		if (i == 6)
			return 2;
		return i;
	}

	function navDown(i:Int):Int
	{
		if (i == 0)
			return 1;
		if (i == 1)
			return 3;
		if (i >= 2 && i <= 5)
			return 6;
		return i;
	}

	function btnHit(b:Dynamic):Bool
	{
		return OnlineUI.heldOver(b.hit) || (b.hit2 != null && OnlineUI.heldOver(b.hit2));
	}

	function pointerTarget():String
	{
		// the open things on top first: discord, the picture panel, back, then the buttons
		for (i in 0...homeBtns.length)
		{
			var b = homeBtns[i];
			if (btnHit(b))
				return b.id;
		}
		return "";
	}

	function idHit(id:String):Bool
	{
		for (b in homeBtns)
			if (b.id == id)
				return btnHit(b);
		return false;
	}

	/** show / hide the "being pressed" look of a button */
	function setPressLook(id:String, down:Bool):Void
	{
		for (b in homeBtns)
		{
			if (b.id != id)
				continue;
			if (id == "play")
			{
				// the PLAY button has its own pressed picture. alpha 0 instead of invisible so taps still count
				playBox.alpha = down ? 0 : 1;
				playPressed.visible = down;
				if (down)
				{
					playPressed.alpha = 1;
					setMul(playPressed, 1.05);
					twScale(playPressed, 1.0, 0.12, FlxEase.quadOut);
				}
			}
			else if (id == "frame")
			{
				frameBez.color = down ? 0xFFBBBBBB : 0xFFFFFFFF;
				framePic.color = frameBez.color;
			}
			else
			{
				var parts:Array<FlxSprite> = b.parts;
				var to:Float = down ? 0.9 : 1.0;
				for (p in parts)
					twScale(p, to, down ? 0.07 : 0.2, down ? FlxEase.quadOut : FlxEase.backOut);
			}
		}
	}

	function clearPress():Void
	{
		if (pressId != "")
			setPressLook(pressId, false);
		pressId = "";
	}

	function updateMenu(elapsed:Float):Void
	{
		if (loginOpen)
		{
			updateLogin(elapsed);
			return;
		}
		if (noticeTime > 0)
		{
			noticeTime -= elapsed;
			if (noticeTime <= 0)
				noticeText.text = "";
		}

		// keyboard / dpad
		var moved = false;
		if (controls.UI_LEFT_P)
		{
			homeSel = (homeSel + NAV_COUNT - 1) % NAV_COUNT;
			moved = true;
		}
		else if (controls.UI_RIGHT_P)
		{
			homeSel = (homeSel + 1) % NAV_COUNT;
			moved = true;
		}
		else if (controls.UI_UP_P)
		{
			homeSel = navUp(homeSel);
			moved = true;
		}
		else if (controls.UI_DOWN_P)
		{
			homeSel = navDown(homeSel);
			moved = true;
		}
		if (moved)
		{
			kbNav = true;
			OnlineUI.sound("scrollMenu");
			refreshSel();
		}

		// finger / mouse: pressed look while held, the action happens when it is lifted over the same button
		if (OnlineUI.pointerJustPressed())
		{
			clearPress();
			pressId = pointerTarget();
			if (pressId != "")
			{
				if (kbNav)
				{
					kbNav = false;
					refreshSel();
				}
				setPressLook(pressId, true);
			}
		}
		else if (pressId != "")
		{
			if (OnlineUI.pointerJustReleased())
			{
				var id = pressId;
				var same = idHit(id);
				clearPress();
				if (same)
				{
					activate(id);
					return;
				}
			}
			else if (!idHit(pressId))
				clearPress(); // the finger slid off: cancelled
		}

		if (controls.ACCEPT)
			activate(homeBtns[homeSel].id);
		else if (controls.BACK)
			goMainMenu();
	}

	function activate(id:String):Void
	{
		switch (id)
		{
			case "play":
				if (!OnlineClient.isLoggedIn())
				{
					openLogin(true);
					return;
				}
				OnlineUI.sound("confirmMenu");
				goTo("search");
			case "mode":
				OnlineUI.sound("scrollMenu");
				OnlineClient.setQueueMode(OnlineClient.getQueueMode() == "normal" ? "bo3" : "normal");
				refreshMenu();
			case "login":
				if (OnlineClient.isLoggedIn())
				{
					OnlineClient.logout();
					OnlineUI.sound("cancelMenu");
					showNotice("LOGGED OUT");
					refreshMenu();
				}
				else
					openLogin(false);
			case "frame":
				if (OnlineClient.isLoggedIn())
				{
					OnlineUI.sound("confirmMenu");
					leaving = true;
					MusicBeatState.switchState(new OnlineScreen("profile"));
				}
				else
					openLogin(false);
			case "friends", "global", "private", "ranks":
				if (id != "ranks" && !OnlineClient.isLoggedIn())
				{
					OnlineUI.sound("cancelMenu");
					showNotice("LOGIN FIRST");
					openLogin(false);
					return;
				}
				OnlineUI.sound("confirmMenu");
				leaving = true;
				OnlineScreen.chatWith = null;
				switch (id)
				{
					case "friends":
						MusicBeatState.switchState(new OnlineScreen("friends"));
					case "global":
						MusicBeatState.switchState(new OnlineScreen("chat"));
					case "private":
						MusicBeatState.switchState(new OnlineScreen("rooms"));
					default:
						MusicBeatState.switchState(new OnlineScreen("ranks"));
				}
			case "discord":
				OnlineUI.sound("confirmMenu");
				CoolUtil.browserLoad(DISCORD_URL);
			case "back":
				goMainMenu();
		}
	}

	// ------------------------------------------------------------------ login popup (name, then password)

	var loginOpen:Bool = false;
	var loginParts:Array<FlxSprite> = [];
	var loginTitle:FlxText;
	var loginField:FlxText;
	var loginHint:FlxText;
	var loginOk:OnlineButton;
	var loginCancel:OnlineButton;
	var loginMode:String = "name";
	var loginPlayAfter:Bool = false;
	var nameInput:String = "";
	var pendingName:String = "";
	var authBusy:Bool = false;
	var authGen:Int = 0;
	var authTime:Float = 0;
	var cursorTime:Float = 0;
	var hintFlash:Float = 0;
	var backHold:Float = 0;

	function openLogin(playAfter:Bool):Void
	{
		closePopup();
		loginOpen = true;
		loginPlayAfter = playAfter;
		loginMode = "name";
		nameInput = "";
		pendingName = "";
		authBusy = false;
		hintFlash = 0;

		var dim = new FlxSprite();
		dim.makeGraphic(FlxG.width, FlxG.height, 0xCC000000);
		dim.scrollFactor.set();
		var panel = OnlineUI.box(900, 440, 0xFF1B1F3B, 40);
		panel.screenCenter();
		loginTitle = OnlineUI.centered(panel.y + 24, "USERNAME", 44);
		var fieldBg = OnlineUI.box(700, 80, 0xFF0B0D1E, 20);
		fieldBg.setPosition((FlxG.width - 700) / 2, panel.y + 120);
		loginField = OnlineUI.text(fieldBg.x, fieldBg.y + 16, 700, "", 38);
		loginHint = OnlineUI.centered(panel.y + 220, "", 22);
		loginOk = OnlineUI.button(280, 84, OnlineUI.COL_GREEN, "OK", 40);
		loginOk.setPosition(FlxG.width / 2 - 280 - 20, panel.y + 310);
		loginCancel = OnlineUI.button(280, 84, OnlineUI.COL_RED, "CANCEL", 40);
		loginCancel.setPosition(FlxG.width / 2 + 20, panel.y + 310);
		loginParts = [dim, panel, loginTitle, fieldBg, loginField, loginHint, loginOk, loginCancel];
		for (p in loginParts)
			add(p);

		ClientPrefs.toggleVolumeKeys(false);
		FlxG.stage.window.textInputEnabled = true;
		FlxG.stage.window.onTextInput.add(onTextInput);
	}

	function closePopup():Void
	{
		if (!loginOpen)
			return;
		loginOpen = false;
		authGen++;
		authBusy = false;
		try
		{
			FlxG.stage.window.onTextInput.remove(onTextInput);
			FlxG.stage.window.textInputEnabled = false;
		}
		catch (e:Dynamic) {}
		ClientPrefs.toggleVolumeKeys(true);
		for (p in loginParts)
		{
			remove(p, true);
			p.destroy();
		}
		loginParts = [];
	}

	function onTextInput(s:String):Void
	{
		if (!loginOpen || authBusy)
			return;
		var max = loginMode == "password" ? OnlineClient.PASS_MAX : OnlineClient.NAME_MAX;
		for (i in 0...s.length)
		{
			var c = s.charCodeAt(i);
			if (c >= 33 && c <= 126 && nameInput.length < max)
				nameInput += s.charAt(i);
		}
	}

	function showHintError(s:String):Void
	{
		loginHint.text = s;
		loginHint.color = 0xFFFF6666;
		hintFlash = 2.5;
	}

	function inputValid():Bool
	{
		return loginMode == "password" ? OnlineClient.passIsValid(nameInput) : OnlineClient.nameIsValid(nameInput);
	}

	function updateLogin(elapsed:Float):Void
	{
		cursorTime += elapsed;
		if (hintFlash > 0)
			hintFlash -= elapsed;
		var shown = nameInput;
		if (loginMode == "password")
		{
			shown = "";
			for (i in 0...nameInput.length)
				shown += "*";
		}
		var cursor = (!authBusy && Std.int(cursorTime * 2) % 2 == 0) ? "|" : " ";
		loginField.text = shown + cursor;
		loginOk.alpha = (!authBusy && inputValid()) ? 1.0 : 0.4;

		if (authBusy)
		{
			authTime += elapsed;
			loginHint.text = authTime > 4 ? "waking up the server, can take a minute..." : "logging in...";
			loginHint.color = 0xFFFFFFFF;
		}
		else if (hintFlash <= 0)
		{
			loginHint.text = loginMode == "password" ? OnlineClient.PASS_MIN + "+ characters. new name = new account" : OnlineClient.NAME_MIN + "-"
				+ OnlineClient.NAME_MAX + " letters, numbers or symbols, no spaces";
			loginHint.color = 0xFFAAAAAA;
		}
		if (authBusy)
		{
			if (FlxG.keys.justPressed.ESCAPE || OnlineUI.tapped(loginCancel))
				closePopup();
			return;
		}

		// the field was tapped: bring the phone keyboard back
		if (OnlineUI.tapped(loginField))
			FlxG.stage.window.textInputEnabled = true;

		// backspace (hold to repeat)
		if (FlxG.keys.justPressed.BACKSPACE)
		{
			backHold = 0;
			if (nameInput.length > 0)
				nameInput = nameInput.substr(0, nameInput.length - 1);
		}
		else if (FlxG.keys.pressed.BACKSPACE)
		{
			backHold += elapsed;
			if (backHold > 0.5 && nameInput.length > 0 && Std.int(backHold * 20) != Std.int((backHold - elapsed) * 20))
				nameInput = nameInput.substr(0, nameInput.length - 1);
		}

		if (FlxG.keys.justPressed.ENTER || OnlineUI.tapped(loginOk))
			submitLogin();
		else if (FlxG.keys.justPressed.ESCAPE || OnlineUI.tapped(loginCancel))
		{
			OnlineUI.sound("cancelMenu");
			closePopup();
		}
	}

	function submitLogin():Void
	{
		if (!inputValid())
		{
			OnlineUI.sound("cancelMenu");
			showHintError(loginMode == "password" ? "needs at least " + OnlineClient.PASS_MIN + " characters, no spaces" : "3-16 letters, no spaces");
			return;
		}
		if (loginMode == "name")
		{
			pendingName = nameInput;
			loginMode = "password";
			nameInput = "";
			hintFlash = 0;
			loginTitle.text = "PASSWORD";
			OnlineUI.sound("scrollMenu");
			return;
		}
		authBusy = true;
		authTime = 0;
		authGen++;
		var gen = authGen;
		OnlineClient.login(pendingName, nameInput, function(ok:Bool, err:String)
		{
			if (gen != authGen || !loginOpen)
				return;
			authBusy = false;
			if (ok)
			{
				OnlineUI.sound("confirmMenu");
				var play = loginPlayAfter;
				closePopup();
				refreshMenu();
				if (play)
					goTo("search");
			}
			else
			{
				OnlineUI.sound("cancelMenu");
				showHintError(err);
				nameInput = "";
			}
		});
	}

	// ------------------------------------------------------------------ search

	var rings:Array<FlxSprite> = [];
	var ringTime:Float = 0;
	var banner:FlxSprite;
	var searchTime:Float = 0;
	var foundShown:Bool = false;

	function buildSearch():Void
	{
		foundShown = false;
		rings = [];
		ringTime = 0;
		var size = 460;
		for (i in 0...4)
		{
			var ring = new FlxSprite();
			ring.makeGraphic(size, size, FlxColor.TRANSPARENT, true);
			FlxSpriteUtil.drawCircle(ring, -1, -1, size / 2 - 12, FlxColor.TRANSPARENT, {thickness: 22, color: 0xFF66FFFF});
			ring.screenCenter();
			ring.y += 70;
			ring.antialiasing = ClientPrefs.data.antialiasing;
			ring.scrollFactor.set();
			add(ring);
			rings.push(ring);
		}
		banner = new FlxSprite().loadGraphic(Paths.image("online/searching"));
		banner.antialiasing = ClientPrefs.data.antialiasing;
		banner.setGraphicSize(Std.int(banner.width * 0.7));
		banner.updateHitbox();
		banner.screenCenter(X);
		banner.y = 24;
		banner.scrollFactor.set();
		add(banner);

		statusText = OnlineUI.centered(FlxG.height - 100, "connecting...", 30);
		add(statusText);
		searchTime = 0;
		if (OnlineMatch.matched)
			showFound(); // came from a ROOM: the other player is already here
		else
			OnlineMatch.startSearch();
	}

	function updateSearch(elapsed:Float):Void
	{
		if (!OnlineMatch.matched)
		{
			searchTime += elapsed;
			ringTime += elapsed;
			for (i in 0...rings.length)
			{
				var t = ((ringTime / 2.0) + i / rings.length) % 1.0;
				var s = 0.15 + t * 0.85;
				rings[i].scale.set(s, s);
				rings[i].alpha = t < 0.15 ? t / 0.15 : 1 - (t - 0.15) / 0.85;
			}
			if (OnlineClient.connecting && OnlineClient.wakingUp && statusText.text == "connecting...")
				statusText.text = "waking up the server...\nthis can take up to a minute";
		}

		if (controls.BACK)
		{
			OnlineUI.sound("cancelMenu");
			OnlineMatch.leave();
			goTo("menu");
			return;
		}

		if (!OnlineMatch.matched && !OnlineClient.connected && !OnlineClient.connecting && (controls.ACCEPT || (OnlineUI.tapped(bg) && searchTime > 0.5)))
		{
			statusText.text = "connecting...";
			OnlineMatch.startSearch();
		}
	}

	/** "FOUND": both players, then the song pick starts */
	function showFound():Void
	{
		if (foundShown)
			return;
		foundShown = true;
		for (r in rings)
			FlxTween.tween(r, {alpha: 0}, 0.3);
		if (banner != null)
			FlxTween.tween(banner, {alpha: 0}, 0.3);

		var cover = new FlxSprite();
		cover.makeGraphic(FlxG.width, FlxG.height, 0xF014172A);
		cover.scrollFactor.set();
		add(cover);
		remove(statusText, true);
		add(statusText);

		var foundBox = OnlineUI.box(560, 100, OnlineUI.COL_GREEN, 28);
		foundBox.screenCenter(X);
		foundBox.y = 18;
		add(foundBox);
		var found = OnlineUI.text(0, 36, FlxG.width, "FOUND", 56);
		add(found);

		var rankedLine = OnlineMatch.ranked ? "RANKED" : "PRIVATE (no rank)";
		var mode = OnlineUI.centered(128, rankedLine + "  |  " + (OnlineMatch.bestOf == 1 ? "1 round" : "best of 3"), 26);
		mode.color = OnlineMatch.ranked ? 0xFFFFD84A : 0xFFAAAAAA;
		add(mode);

		var size:Float = 210;
		var gap:Float = 260;
		var fx = (FlxG.width - (size * 2 + gap)) / 2;
		var me:Dynamic = OnlineMatch.myProfile;
		var opp:Dynamic = OnlineMatch.oppProfile;
		pfpCard(fx, 185, size, OnlineUI.pfpOf(me), "YOU", profileLine(me));
		pfpCard(fx + size + gap, 185, size, OnlineUI.pfpOf(opp), OnlineMatch.opponent + badge(opp), profileLine(opp));
		var vs = OnlineUI.text(0, 185 + size / 2 - 40, FlxG.width, "VS", 72);
		add(vs);

		statusText.text = OnlineMatch.side == "bf" ? "u pick the song" : OnlineMatch.opponent + " picks the song";

		new FlxTimer().start(1.8, function(_)
		{
			if (leaving || !OnlineMatch.matched || OnlineMatch.inMatch)
				return;
			if (OnlineMatch.side == "bf")
			{
				leaving = true;
				OnlineMatch.beginPick();
			}
			else
			{
				OnlineMatch.pickTimeLeft = OnlineMatch.PICK_TIME + 5;
				OnlineMatch.waitText = OnlineMatch.opponent + " is picking a song...";
				goTo("wait");
			}
		});
	}

	function badge(p:Dynamic):String
	{
		try
		{
			if (p != null && p.badge != null && ("" + p.badge) != "")
				return " [" + p.badge + "]";
		}
		catch (e:Dynamic) {}
		return "";
	}

	function profileLine(p:Dynamic):String
	{
		if (p == null)
			return "";
		try
		{
			return p.rank + " " + p.rating + (p.w != null ? "  |  " + p.w + "W " + p.l + "L" : "");
		}
		catch (e:Dynamic) {}
		return "";
	}

	// ------------------------------------------------------------------ wait (the other player picks)

	function buildWait():Void
	{
		title("FNF ONLINE");
		statusText = OnlineUI.centered(FlxG.height * 0.4, OnlineMatch.waitText, 34);
		add(statusText);
		timerText = OnlineUI.centered(120, "", 32);
		add(timerText);
		var hint = OnlineUI.centered(FlxG.height - 70, "BACK = leave the match", 22);
		hint.color = 0xFFAAAAAA;
		add(hint);
	}

	function updateWait(elapsed:Float):Void
	{
		if (OnlineMatch.updatePickTimer(elapsed))
		{
			OnlineUI.sound("cancelMenu");
			goMenu();
			return;
		}
		if (OnlineMatch.pickTimeLeft > 0)
		{
			var s = Std.int(Math.ceil(OnlineMatch.pickTimeLeft));
			var sec = s % 60;
			timerText.text = Std.int(s / 60) + ":" + (sec < 10 ? "0" : "") + sec;
		}
		else
			timerText.text = "";
		if (controls.BACK)
		{
			OnlineUI.sound("cancelMenu");
			OnlineMatch.leave();
			OnlineMatch.notice = "u left the match";
			goMenu();
		}
	}

	// ------------------------------------------------------------------ results

	var resultsShown:Bool = false;
	var resultsWait:Float = 0;
	var resultsBody:String = "";
	var resultsTitleBox:FlxSprite;
	var resultsTitle:FlxText;
	var rematchBtn:OnlineButton;
	var leaveBtn:OnlineButton;
	var canRematch:Bool = false;
	var nextRoundTime:Float = -1;

	function buildResults():Void
	{
		resultsShown = false;
		resultsWait = 0;
		nextRoundTime = -1;
		OnlineMatch.rematchMe = false;
		OnlineMatch.rematchOpp = false;
		statusText = OnlineUI.centered(FlxG.height / 2 - 20, "waiting for " + OnlineMatch.opponent + " to finish...", 34);
		add(statusText);
		var hint = OnlineUI.centered(FlxG.height - 60, "BACK = leave the match", 22);
		hint.color = 0xFFAAAAAA;
		add(hint);
	}

	function showResults():Void
	{
		resultsShown = true;
		var forfeit = OnlineMatch.opponentLeft && !OnlineMatch.opponentFinished;
		var noContest = OnlineClient.serverDown && !OnlineMatch.opponentFinished && !forfeit;
		var res = "TIE";
		if (noContest)
			res = "NO CONTEST";
		else if (forfeit || OnlineMatch.finalScore > OnlineMatch.opponentScore)
			res = "YOU WIN";
		else if (OnlineMatch.finalScore < OnlineMatch.opponentScore)
			res = "YOU LOSE";
		OnlineUI.sound((res == "YOU LOSE" || noContest) ? "cancelMenu" : "confirmMenu");

		resultsTitleBox = OnlineUI.box(880, 104, OnlineUI.COL_GRAY, 28);
		resultsTitleBox.screenCenter(X);
		resultsTitleBox.y = 16;
		add(resultsTitleBox);
		resultsTitle = OnlineUI.text(0, 36, FlxG.width, res, 56);
		add(resultsTitle);
		colorTitle(res);

		var size:Float = 140;
		var gap:Float = 220;
		var fx = (FlxG.width - (size * 2 + gap)) / 2;
		pfpCard(fx, 140, size, OnlineUI.pfpOf(OnlineMatch.myProfile), "you", OnlineMatch.finalScore + " (" + OnlineMatch.finalMisses + " misses)");
		pfpCard(fx + size + gap, 140, size, OnlineUI.pfpOf(OnlineMatch.oppProfile), "" + OnlineMatch.opponent,
			forfeit ? "left the match" : OnlineMatch.opponentScore + " (" + OnlineMatch.opponentMisses + " misses)");

		resultsBody = noContest ? OnlineClient.SERVER_DOWN : "";
		statusText.size = 26;
		statusText.text = resultsBody;
		if (OnlineMatch.rematchOpp)
			statusText.text += (statusText.text != "" ? "\n\n" : "") + OnlineMatch.opponent + " wants a rematch!";
		statusText.y = 372;

		canRematch = !OnlineMatch.opponentLeft && !OnlineClient.serverDown;
		rematchBtn = OnlineUI.button(420, 96, OnlineUI.COL_GREEN, "REMATCH", 44);
		rematchBtn.setPosition(FlxG.width / 2 - 420 - 30, FlxG.height * 0.72);
		rematchBtn.alpha = canRematch ? 1.0 : 0.3;
		add(rematchBtn);
		leaveBtn = OnlineUI.button(320, 96, OnlineUI.COL_RED, "LEAVE", 44);
		leaveBtn.setPosition(FlxG.width / 2 + 30, FlxG.height * 0.72);
		add(leaveBtn);

		if (OnlineMatch.lastRound != null)
			applyRound();
		else if (forfeit && OnlineMatch.rankLine != "")
			statusText.text = resultsBody + "\n\n" + OnlineMatch.rankLine;
	}

	function colorTitle(t:String):Void
	{
		if (resultsTitle == null || resultsTitleBox == null)
			return;
		var c = OnlineUI.COL_GRAY;
		if (t.indexOf("WIN") >= 0 || t.indexOf("WON") >= 0)
			c = OnlineUI.COL_GREEN;
		else if (t.indexOf("LOSE") >= 0 || t.indexOf("LOST") >= 0)
			c = OnlineUI.COL_RED;
		else if (t.indexOf("TIE") >= 0)
			c = OnlineUI.COL_ORANGE;
		resultsTitleBox.color = c;
		resultsTitle.text = t;
	}

	/** the server says how the round went + the best of 3 score */
	function applyRound():Void
	{
		var r:Dynamic = OnlineMatch.lastRound;
		if (r == null || statusText == null || resultsTitle == null)
			return;
		var series = OnlineMatch.bestOf == 1 ? "" : "best of 3:  you " + r.me + " - " + r.them + " " + OnlineMatch.opponent;
		if (r.over != true)
		{
			var t = r.won == true ? "ROUND WON" : (r.won == false ? "ROUND LOST" : "ROUND TIED");
			colorTitle(t);
			resultsBody = resultsBody + (resultsBody != "" ? "\n\n" : "") + series;
			canRematch = false;
			if (rematchBtn != null)
				rematchBtn.visible = false;
			nextRoundTime = 6;
			statusText.text = resultsBody + "\nnext round in 6...";
		}
		else
		{
			var t2 = r.seriesWon == true ? "YOU WON THE MATCH" : (r.seriesWon == false ? "YOU LOST THE MATCH" : "MATCH TIED");
			if (OnlineMatch.bestOf == 1)
				t2 = r.seriesWon == true ? "YOU WIN" : (r.seriesWon == false ? "YOU LOSE" : "TIE");
			colorTitle(t2);
			OnlineUI.sound(r.seriesWon == false ? "cancelMenu" : "confirmMenu");
			resultsBody = resultsBody + (resultsBody != "" ? "\n\n" : "") + series + (OnlineMatch.rankLine != "" ? "\n" + OnlineMatch.rankLine : "");
			statusText.text = resultsBody + (OnlineMatch.rematchOpp ? "\n\n" + OnlineMatch.opponent + " wants a rematch!" : "");
		}
	}

	function leaveResults():Void
	{
		OnlineUI.sound("cancelMenu");
		OnlineMatch.leave();
		goMenu();
	}

	function updateResults(elapsed:Float):Void
	{
		if (!resultsShown)
		{
			resultsWait += elapsed;
			if (OnlineMatch.opponentFinished || OnlineMatch.opponentLeft || OnlineClient.serverDown || resultsWait > 30)
				showResults();
			else if (controls.BACK)
				leaveResults();
			return;
		}

		// best of 3: the next round starts by itself
		if (nextRoundTime > 0)
		{
			if (OnlineMatch.opponentLeft || OnlineClient.serverDown)
			{
				nextRoundTime = -1;
				colorTitle(OnlineMatch.opponentLeft ? "YOU WIN" : "NO CONTEST");
			}
			else
			{
				var before = Math.ceil(nextRoundTime);
				nextRoundTime -= elapsed;
				if (Math.ceil(nextRoundTime) != before)
					statusText.text = resultsBody + "\nnext round in " + Math.ceil(Math.max(0, nextRoundTime)) + "...";
				if (nextRoundTime <= 0)
				{
					nextRoundTime = -1;
					leaving = true;
					OnlineMatch.startRematch();
					return;
				}
			}
		}

		if (canRematch && (OnlineMatch.opponentLeft || OnlineClient.serverDown))
		{
			canRematch = false;
			rematchBtn.alpha = 0.3;
			statusText.text = resultsBody + "\n\n" + (OnlineClient.serverDown ? OnlineClient.SERVER_DOWN : OnlineMatch.opponent + " left");
		}
		if (canRematch && !OnlineMatch.rematchMe && (OnlineUI.tapped(rematchBtn) || FlxG.keys.justPressed.R || controls.ACCEPT))
		{
			OnlineMatch.rematchMe = true;
			OnlineUI.sound("scrollMenu");
			OnlineClient.relay({type: "rematch"});
			rematchBtn.alpha = 0.5;
			if (OnlineMatch.rematchOpp)
			{
				leaving = true;
				OnlineMatch.startRematch();
			}
			else
				statusText.text = resultsBody + "\n\nwaiting for " + OnlineMatch.opponent + " to rematch...";
			return;
		}
		if (controls.BACK || OnlineUI.tapped(leaveBtn))
			leaveResults();
	}
}
