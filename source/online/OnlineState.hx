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

		bg = new FlxSprite().loadGraphic(Paths.image("menuDesat"));
		bg.antialiasing = ClientPrefs.data.antialiasing;
		bg.color = 0xFF22306B;
		bg.screenCenter();
		bg.scrollFactor.set();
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

		addTouchPad("NONE", "A_B");
		super.create();
	}

	override function destroy()
	{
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
					new FlxTimer().start(2, function(_) switchTo("menu"));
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

	function switchTo(name:String):Void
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

	// ------------------------------------------------------------------ menu

	var menuButtons:Array<OnlineButton> = [];
	var menuIds:Array<String> = [];
	var menuSel:Int = 0;
	var userText:FlxText;
	var noticeText:FlxText;

	function buildMenu():Void
	{
		OnlineMatch.reset();
		title("FNF ONLINE");
		userText = OnlineUI.centered(112, "", 26);
		add(userText);

		menuButtons = [];
		menuIds = [];
		var ids = ["play", "mode", "account"];
		for (i in 0...ids.length)
		{
			var b = OnlineUI.button(560, 104, OnlineUI.COL_BLUE, "", 40);
			b.setPosition((FlxG.width - 560) / 2, 190 + i * 140);
			add(b);
			menuButtons.push(b);
			menuIds.push(ids[i]);
		}
		noticeText = OnlineUI.centered(FlxG.height - 120, OnlineMatch.notice, 28);
		noticeText.color = 0xFFFFD84A;
		add(noticeText);
		OnlineMatch.notice = "";
		var server = OnlineUI.text(12, FlxG.height - 30, 0, "server: " + OnlineClient.HOST, 16, FlxTextAlign.LEFT);
		server.color = 0xFFAAAAAA;
		add(server);
		refreshMenu();
		changeSel(0);
	}

	function refreshMenu():Void
	{
		var logged = OnlineClient.isLoggedIn();
		userText.text = logged ? "logged in as " + OnlineClient.getName() : "not logged in";
		menuButtons[0].setText("PLAY");
		menuButtons[0].bg.color = OnlineUI.COL_GREEN;
		menuButtons[1].setText(OnlineClient.getQueueMode() == "normal" ? "MODE: 1 ROUND" : "MODE: BEST OF 3");
		menuButtons[2].setText(logged ? "LOGOUT" : "LOGIN");
		menuButtons[2].bg.color = logged ? OnlineUI.COL_RED : OnlineUI.COL_GRAY;
	}

	function changeSel(d:Int):Void
	{
		menuSel = (menuSel + d + menuButtons.length) % menuButtons.length;
		if (d != 0)
			OnlineUI.sound("scrollMenu");
		for (i in 0...menuButtons.length)
			menuButtons[i].alpha = i == menuSel ? 1.0 : 0.6;
	}

	function updateMenu(elapsed:Float):Void
	{
		if (loginOpen)
		{
			updateLogin(elapsed);
			return;
		}
		if (controls.UI_UP_P)
			changeSel(-1);
		if (controls.UI_DOWN_P)
			changeSel(1);
		var hit = -1;
		for (i in 0...menuButtons.length)
			if (OnlineUI.tapped(menuButtons[i]))
				hit = i;
		if (hit >= 0)
		{
			menuSel = hit;
			changeSel(0);
			pressMenu(menuIds[hit]);
		}
		else if (controls.ACCEPT)
			pressMenu(menuIds[menuSel]);
		else if (controls.BACK)
			goMainMenu();
	}

	function pressMenu(id:String):Void
	{
		switch (id)
		{
			case "mode":
				OnlineUI.sound("scrollMenu");
				OnlineClient.setQueueMode(OnlineClient.getQueueMode() == "normal" ? "bo3" : "normal");
				refreshMenu();
			case "account":
				if (OnlineClient.isLoggedIn())
				{
					OnlineClient.logout();
					OnlineUI.sound("cancelMenu");
					noticeText.text = "logged out";
					refreshMenu();
				}
				else
					openLogin(false);
			default:
				if (!OnlineClient.isLoggedIn())
				{
					openLogin(true);
					return;
				}
				OnlineUI.sound("confirmMenu");
				switchTo("search");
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
					switchTo("search");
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
			switchTo("menu");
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
				switchTo("wait");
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
