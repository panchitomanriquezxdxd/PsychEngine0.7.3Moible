package online;

import backend.Highscore;
import backend.Section;
import backend.Song;
import backend.WeekData;
import flixel.util.FlxTimer;
import states.FreeplayState;
import states.PlayState;

/**
 * FNF Online match logic: matchmaking, song picking, the "both ready" handshake, score syncing and results.
 * Port of the V-Slice module, adapted to Psych Engine's PlayState (see the `OnlineMatch.*` calls in PlayState.hx).
 *
 * The screens (OnlineState) listen to this class with `OnlineMatch.listener`.
 */
class OnlineMatch
{
	public static inline var PICK_TIME:Float = 90; // 1m 30s to choose a song

	/** screens set this to hear about things: (event, data) */
	public static var listener:String->Dynamic->Void = null;

	// ---- flow
	public static var searching:Bool = false;
	public static var roomMode:Bool = false; // in the ROOMS screen: a "match" message from start_room is accepted
	public static var matched:Bool = false;
	public static var matchActive:Bool = false; // from "match" until we leave the room
	public static var picking:Bool = false; // we are in freeplay choosing the song
	public static var inMatch:Bool = false; // a song of this match is being played
	public static var swapped:Bool = false; // we sing dad's notes
	public static var side:String = "bf"; // "bf" picks the song, "dad" waits
	public static var opponent:String = "";
	public static var bestOf:Int = 3;
	public static var ranked:Bool = false;
	public static var oppProfile:Dynamic = null;
	public static var myProfile:Dynamic = null;
	public static var matchRules:Dynamic = null;
	public static var pick:Dynamic = null; // {song, diff, variation, name, idx}
	public static var pickNote:String = "";
	public static var pickTimeLeft:Float = -1;
	public static var notice:String = ""; // shown on the online menu once
	public static var waitText:String = "";

	// ---- playing
	public static var localReady:Bool = false;
	public static var opponentReady:Bool = false;
	public static var allowedToStart:Bool = false;
	public static var wantReady:Bool = false;
	static var startPending:Bool = false;
	static var earlyReady:Bool = false; // their "ready" can arrive while our song is still loading
	static var holdAge:Float = 0;
	public static var goingToResults:Bool = false;
	static var sendTimer:Float = 0;
	static var vsTimer:Float = 0;
	static var shownShare:Float = 1.0;
	public static var opponentScore:Int = 0;
	public static var opponentMisses:Int = 0;
	public static var opponentAcc:String = "100";
	public static var opponentCombo:Int = 0;
	public static var opponentFinished:Bool = false;
	public static var opponentLeft:Bool = false;
	public static var finalScore:Int = 0;
	public static var finalMisses:Int = 0;
	static var vsText:FlxText = null;
	static var hudWait:FlxText = null;
	static var leaveParts:Array<FlxSprite> = [];
	static var leaveYes:OnlineButton = null;
	static var leaveNo:OnlineButton = null;
	public static var leaveAsk:Bool = false;

	// ---- results
	public static var lastRound:Dynamic = null;
	public static var rankLine:String = "";
	public static var rematchMe:Bool = false;
	public static var rematchOpp:Bool = false;

	// ------------------------------------------------------------------ search

	public static function startSearch():Void
	{
		reset();
		pendingExit = null;
		searching = true;
		OnlineClient.onMessage = handle;
		OnlineClient.onLost = onLost;
		OnlineClient.mediumPolling = false;
		OnlineClient.fastPolling = false;
		if (OnlineClient.connected)
			OnlineClient.send(queueMsg());
		else
			OnlineClient.connect();
	}

	/** nothing is going on: forget everything (no messages to the server) */
	public static function reset():Void
	{
		searching = false;
		roomMode = false;
		matched = false;
		matchActive = false;
		picking = false;
		inMatch = false;
		swapped = false;
		pick = null;
		pickNote = "";
		pickTimeLeft = -1;
		earlyReady = false;
		waitText = "";
		goingToResults = false;
		lastRound = null;
		rankLine = "";
		rematchMe = false;
		rematchOpp = false;
		resetPlay();
		OnlineClient.mediumPolling = false;
		OnlineClient.fastPolling = false;
	}

	static function resetPlay():Void
	{
		localReady = false;
		opponentReady = false;
		allowedToStart = false;
		wantReady = false;
		startPending = false;
		holdAge = 0;
		goingToResults = false;
		sendTimer = 0;
		vsTimer = 0;
		shownShare = 1.0;
		opponentScore = 0;
		opponentMisses = 0;
		opponentAcc = "100";
		opponentCombo = 0;
		opponentFinished = false;
		opponentLeft = false;
		finalScore = 0;
		finalMisses = 0;
		vsText = null;
		hudWait = null;
		leaveAsk = false;
		leaveParts = [];
		leaveYes = null;
		leaveNo = null;
	}

	static function queueMsg():Dynamic
	{
		return {t: "queue", mode: OnlineClient.getQueueMode(), matchMods: false, mods: []};
	}

	/** leave the match / queue and go offline */
	public static function leave():Void
	{
		if (OnlineClient.connected)
			OnlineClient.send({t: (matched || matchActive) ? "leave" : "cancel"});
		OnlineClient.disconnect();
		reset();
	}

	static function fire(ev:String, ?data:Dynamic):Void
	{
		if (listener != null)
			listener(ev, data);
	}

	// ------------------------------------------------------------------ server messages

	public static function handle(msg:Dynamic):Void
	{
		var t:String = msg.t;
		switch (t)
		{
			case "welcome":
				fire("welcome", msg);
				if (searching && !roomMode && !matched)
					OnlineClient.send(queueMsg());
			case "queued":
				fire("queued", msg);
			case "match":
				onMatched(msg);
			case "relay":
				onRelay(msg.data);
			case "opponent_left":
				onOpponentLeft();
			case "round":
				lastRound = msg;
				if (msg.change != null)
				{
					var ch:Int = Std.int(msg.change);
					rankLine = "rank: " + msg.rank + " " + msg.rating + " (" + (ch >= 0 ? "+" : "") + ch + ")";
				}
				fire("round", msg);
			case "rank_update":
				var ch2:Int = Std.int(msg.change);
				rankLine = "rank: " + msg.rank + " " + msg.rating + " (" + (ch2 >= 0 ? "+" : "") + ch2 + ")";
				fire("rank", msg);
			case "kicked":
				gotKicked("" + msg.msg);
			case "timed_out":
				if (matchActive || searching || inMatch)
					gotKicked("" + msg.msg);
			case "announce":
				fire("announce", msg.msg);
			case "pick_blocked":
				if (side == "bf" && matchActive && !inMatch)
				{
					pick = null;
					pickNote = msg.name + " is blocked online. pick another song!";
					backToPicking();
				}
			case "server_down":
				onLost();
			case "error":
				if (msg.code == "banned")
				{
					gotKicked("" + msg.msg);
					return;
				}
				if (msg.code == "room")
				{
					fire("roomError", "" + msg.msg);
					return;
				}
				if (msg.code == "auth")
				{
					fire("error", "u got logged out, go back and LOGIN again");
					return;
				}
				fire("error", "error: " + msg.msg);
			default:
				// friends, chat, rooms, profile...: the screen that is open handles them
				fire("net", msg);
		}
	}

	static function gotKicked(msg:String):Void
	{
		var wasInMatch = inMatch;
		OnlineClient.disconnect();
		reset();
		notice = msg;
		FlxG.sound.play(Paths.sound("cancelMenu"));
		if (wasInMatch || listener == null)
			exitToMenu();
		else
			fire("kicked", msg);
	}

	public static function onLost():Void
	{
		if (inMatch)
		{
			// dont block the screen, the vs text shows "server down"
			if (!allowedToStart && localReady)
				startPending = true;
			refreshVs();
			return;
		}
		fire("lost", null);
	}

	static function onMatched(msg:Dynamic):Void
	{
		if (!(searching || roomMode) || matched)
			return;
		matched = true;
		searching = false;
		roomMode = false;
		matchActive = true;
		side = "" + msg.side;
		opponent = "" + msg.opponent;
		bestOf = msg.bestOf == 1 ? 1 : 3;
		ranked = msg.ranked == true;
		oppProfile = msg.opp;
		myProfile = msg.me;
		matchRules = msg.rules;
		pick = null;
		pickNote = "";
		rematchMe = false;
		rematchOpp = false;
		lastRound = null;
		rankLine = "";
		OnlineClient.mediumPolling = true;
		FlxG.sound.play(Paths.sound("confirmMenu"));
		fire("matched", msg);
	}

	static function onOpponentLeft():Void
	{
		if (!matchActive)
			return;
		if (inMatch)
		{
			opponentLeft = true;
			if (goingToResults)
			{
				fire("opponentLeft", null);
				return;
			}
			if (hudWait != null)
			{
				hudWait.text = "OPPONENT LEFT\nYOU WIN";
				hudWait.visible = true;
			}
			refreshVs();
			FlxG.sound.play(Paths.sound("confirmMenu"));
			if (!allowedToStart)
				startPending = true;
			new FlxTimer().start(2, function(_) forfeitWin());
			return;
		}
		// still choosing the song: the room is over
		leave();
		notice = "OPPONENT LEFT";
		pendingExit = "OPPONENT LEFT";
		fire("opponentGone", null);
	}

	/** the room is over (before the song started): back to the online menu with a message */
	static function endMatch(msg:String):Void
	{
		leave();
		notice = msg;
		pendingExit = msg;
		fire("kicked", msg);
	}

	/** FreeplayState (pick mode) looks at this to know it must leave */
	public static var pendingExit:String = null;

	// ------------------------------------------------------------------ choosing the song

	/** bf side: open freeplay to choose the song */
	public static function beginPick(keepTimer:Bool = false):Void
	{
		picking = true;
		pendingExit = null;
		if (!keepTimer)
			pickTimeLeft = PICK_TIME;
		MusicBeatState.switchState(new FreeplayState());
	}

	static function backToPicking():Void
	{
		FlxG.sound.play(Paths.sound("cancelMenu"));
		pickTimeLeft = Math.max(pickTimeLeft, 20);
		beginPick(true);
	}

	/** called by FreeplayState when the player accepts a song in pick mode */
	public static function onSongPicked(songPath:String, diffName:String, displayName:String):Void
	{
		picking = false;
		pick = {song: songPath, diff: diffName.toLowerCase(), variation: "default", name: displayName};
		OnlineClient.relay({
			type: "pick",
			song: pick.song,
			diff: pick.diff,
			variation: pick.variation,
			mod: null,
			name: pick.name
		});
		waitText = "u picked " + displayName + " (" + pick.diff + ")\nwaiting for " + opponent + "...";
		MusicBeatState.switchState(new OnlineState("wait"));
	}

	static function onOpponentPicked(data:Dynamic):Void
	{
		pickTimeLeft = -1;
		pick = {
			song: "" + data.song,
			diff: ("" + data.diff).toLowerCase(),
			variation: data.variation == null ? "default" : "" + data.variation,
			name: data.name != null ? "" + data.name : "" + data.song
		};
		var idx = prepareSong(pick);
		if (idx >= 0)
		{
			pick.idx = idx;
			OnlineClient.relay({type: "pick_ok"});
			waitText = opponent + " picked " + pick.name + "!";
			fire("wait", null);
			var chosen = pick;
			new FlxTimer().start(1, function(_)
			{
				if (matchActive && !inMatch && pick == chosen)
					startSong();
			});
			return;
		}
		// we dont have that song (a mod, or another game version): they must pick again
		var nm:String = pick.name;
		OnlineClient.relay({type: "pick_missing", name: nm + " (" + pick.diff + ")", reason: data.mod != null ? "install" : null});
		pick = null;
		pickTimeLeft = PICK_TIME + 5;
		waitText = "u don't have " + nm + " (" + ("" + data.diff) + ")\n" + opponent + " is picking another song...";
		fire("wait", null);
	}

	/** finds the song in our weeks list, sets the mod folder + difficulties. returns the difficulty index or -1 */
	public static function prepareSong(p:Dynamic):Int
	{
		var found:Int = -1;
		try
		{
			WeekData.reloadWeekFiles(false);
			for (wname in WeekData.weeksList)
			{
				var week:WeekData = WeekData.weeksLoaded.get(wname);
				if (week == null)
					continue;
				for (s in week.songs)
				{
					if (Paths.formatToSongPath("" + s[0]) != "" + p.song)
						continue;
					WeekData.setDirectoryFromWeek(week);
					Difficulty.loadFromWeek(week);
					var idx = -1;
					for (i in 0...Difficulty.list.length)
						if (Difficulty.list[i].toLowerCase() == ("" + p.diff).toLowerCase())
							idx = i;
					if (idx < 0)
						continue;
					var chart:Dynamic = null;
					try
					{
						chart = Song.loadFromJson(Highscore.formatSong("" + p.song, idx), "" + p.song);
					}
					catch (e:Dynamic)
					{
						chart = null;
					}
					if (chart != null)
					{
						found = idx;
						break;
					}
				}
				if (found >= 0)
					break;
			}
		}
		catch (e:Dynamic)
		{
			trace("OnlineMatch.prepareSong: " + e);
			found = -1;
		}
		return found;
	}

	/** counts the pick timer down. returns true when the time ran out (the match is over) */
	public static function updatePickTimer(elapsed:Float):Bool
	{
		if (pickTimeLeft < 0 || !matchActive || inMatch)
			return false;
		pickTimeLeft -= elapsed;
		if (pickTimeLeft > 0)
			return false;
		pickTimeLeft = -1;
		if (side == "bf" && pick == null)
		{
			leave();
			notice = "u didnt choose a song in time";
			return true;
		}
		if (side != "bf" && pick == null)
		{
			var o = opponent;
			OnlineClient.relay({type: "pick_timeout"});
			leave();
			notice = o + " didnt choose a song in time";
			return true;
		}
		return false;
	}

	// ------------------------------------------------------------------ relay messages from the other player

	static function onRelay(data:Dynamic):Void
	{
		if (data == null || !matchActive)
			return;
		var type:String = data.type;
		switch (type)
		{
			case "pick":
				onOpponentPicked(data);
				return;
			case "pick_ok":
				if (pick != null && !inMatch)
					startSong();
				return;
			case "pick_missing":
				if (side == "bf" && !inMatch)
				{
					pick = null;
					var nm = data.name != null ? "" + data.name : "that song";
					if (data.reason == "install")
						pickNote = opponent + " doesn't have " + nm + " (mod). pick another song!";
					else
						pickNote = opponent + " doesn't have " + nm + " (different game version). pick another song!";
					beginPickFromWait();
				}
				return;
			case "pick_timeout":
				endMatch(opponent + " didnt choose a song in time");
				return;
			case "pick_no", "pick_fail":
				endMatch(opponent + " couldnt load that song");
				return;
			case "which_mod":
				// they dont have my song and ask which mod it is from: this port has no mods, so base song
				OnlineClient.relay({type: "mod_info", mod: null});
				return;
			case "rematch":
				rematchOpp = true;
				if (rematchMe)
					startRematch();
				else
					fire("rematchOpp", null);
				return;
			case "sticker", "installing", "sending", "mod_ready", "mod_send_fail", "need_mod", "mod_info", "n":
				return; // not part of this port
			default:
		}
		if (type == "ready" && !inMatch && pick != null)
		{
			earlyReady = true;
			return;
		}
		if (!inMatch)
			return;
		if (type == "ready")
		{
			opponentReady = true;
			tryStart();
		}
		else if (type == "score")
		{
			opponentScore = Std.int(data.score);
			opponentMisses = Std.int(data.misses);
			if (data.acc != null)
				opponentAcc = "" + data.acc;
			if (data.combo != null)
				opponentCombo = Std.int(data.combo);
			refreshVs();
		}
		else if (type == "done")
		{
			opponentScore = Std.int(data.score);
			opponentMisses = Std.int(data.misses);
			opponentFinished = true;
			refreshVs();
			fire("opponentDone", null);
		}
	}

	/** the opponent doesnt have the song: back to freeplay (we were on the wait screen) */
	static function beginPickFromWait():Void
	{
		FlxG.sound.play(Paths.sound("cancelMenu"));
		pickTimeLeft = Math.max(pickTimeLeft, 20);
		fire("pickAgain", null);
	}

	// ------------------------------------------------------------------ starting the song

	public static function startSong():Void
	{
		if (pick == null)
			return;
		var idx = prepareSong(pick);
		if (idx < 0)
		{
			fire("error", "couldnt load " + pick.name + "\npress BACK");
			return;
		}
		resetPlay();
		opponentReady = earlyReady;
		earlyReady = false;
		inMatch = true;
		matchActive = true;
		swapped = side == "dad";
		OnlineClient.fastPolling = true;
		OnlineClient.mediumPolling = false;
		picking = false;

		PlayState.SONG = Song.loadFromJson(Highscore.formatSong("" + pick.song, idx), "" + pick.song);
		PlayState.isStoryMode = false;
		PlayState.storyDifficulty = idx;
		PlayState.changedDifficulty = false;
		PlayState.chartingMode = false;
		if (swapped)
			flipChart(PlayState.SONG);

		listener = null;
		if (FlxG.sound.music != null)
			FlxG.sound.music.volume = 0;
		LoadingState.loadAndSwitchState(new PlayState());
	}

	/** dad side: dad's notes become ours. players swap characters so each one still sings its own notes */
	static function flipChart(s:SwagSong):Void
	{
		var tmp = s.player1;
		s.player1 = s.player2;
		s.player2 = tmp;
		for (sec in s.notes)
			sec.mustHitSection = !sec.mustHitSection;
	}

	public static function startRematch():Void
	{
		// same room, new song pick
		lastRound = null;
		rematchMe = false;
		rematchOpp = false;
		goingToResults = false;
		inMatch = false;
		matched = true;
		pick = null;
		OnlineClient.mediumPolling = true;
		OnlineClient.fastPolling = false;
		FlxG.sound.play(Paths.sound("confirmMenu"));
		if (side == "bf")
			beginPick();
		else
		{
			pickTimeLeft = PICK_TIME + 5;
			waitText = opponent + " is picking a song...";
			MusicBeatState.switchState(new OnlineState("wait"));
		}
	}

	public static function exitToMenu():Void
	{
		Mods.loadTopMod();
		if (listener == null)
			MusicBeatState.switchState(new OnlineState("menu"));
		else
			fire("goMenu", null);
	}

	// ------------------------------------------------------------------ PlayState hooks

	/** PlayState.create, just before the countdown is requested */
	public static function onCreatePost(game:PlayState):Void
	{
		if (!inMatch)
			return;
		game.practiceMode = true; // no game over online, the score decides
		game.cpuControlled = false;

		vsText = OnlineUI.text(10, 8, 640, "", 22, FlxTextAlign.LEFT);
		vsText.cameras = [game.camHUD];
		game.add(vsText);
		hudWait = OnlineUI.text(0, FlxG.height / 2 - 60, FlxG.width, "WAITING FOR " + opponent.toUpperCase() + "...\n(tap here or press BACK to leave)", 36);
		hudWait.cameras = [game.camHUD];
		game.add(hudWait);
		refreshVs();
	}

	/** PlayState.startCountdown: true = dont start yet (we wait for the other player) */
	public static function holdCountdown(game:PlayState):Bool
	{
		if (!inMatch || allowedToStart)
			return false;
		wantReady = true;
		holdAge = 0;
		return true;
	}

	static function tryStart():Void
	{
		if (allowedToStart || !localReady)
			return;
		if (opponentReady || opponentLeft)
			startPending = true;
	}

	/** every frame of PlayState (after the normal update) */
	public static function update(game:PlayState, elapsed:Float):Void
	{
		if (!inMatch)
			return;

		// say "ready" once the song is really about to start (no cutscene running)
		if (wantReady && !localReady)
		{
			holdAge += elapsed;
			if (holdAge >= 0.4 && !game.inCutscene)
			{
				localReady = true;
				OnlineClient.relay({type: "ready"});
				tryStart();
			}
		}
		if (startPending && !game.inCutscene)
		{
			startPending = false;
			allowedToStart = true;
			if (hudWait != null && !opponentLeft)
				hudWait.visible = false;
			game.startCountdown();
		}

		updateMatchHealth(game, elapsed);
		updateLeaveAsk(game);

		if (!allowedToStart)
		{
			if (!leaveAsk && hudWait != null && hudWait.visible && (OnlineUI.tapped(hudWait) || game.controls.BACK))
				openLeaveAsk(game);
			return;
		}
		if (opponentLeft)
			return;
		sendTimer += elapsed;
		if (sendTimer >= 0.4)
		{
			sendTimer = 0;
			OnlineClient.relay({
				type: "score",
				score: game.songScore,
				misses: game.songMisses,
				acc: myAcc(game),
				combo: game.combo
			});
		}
		vsTimer += elapsed;
		if (vsTimer >= 0.1)
		{
			vsTimer = 0;
			refreshVs(game);
		}
	}

	static function myAcc(game:PlayState):Float
	{
		if (game == null || game.totalPlayed <= 0 || Math.isNaN(game.ratingPercent))
			return 100;
		return Math.round(game.ratingPercent * 1000) / 10;
	}

	/** health bar = share of the points. bigger side = whos winning right now (like the V-Slice version) */
	static function updateMatchHealth(game:PlayState, elapsed:Float):Void
	{
		var mine:Float = Math.max(0, game.songScore);
		var theirs:Float = Math.max(0, opponentScore);
		var share:Float = (mine + theirs) > 0 ? 2 * mine / (mine + theirs) : 1.0;
		if (opponentLeft && !opponentFinished)
			share = 2.0;
		share = Math.min(1.95, Math.max(0.05, share));
		shownShare += (share - shownShare) * Math.min(1, elapsed * 6);
		game.health = shownShare;
	}

	public static function refreshVs(?game:PlayState):Void
	{
		if (vsText == null)
			return;
		if (game == null)
			game = PlayState.instance;
		if (game == null)
			return;
		var opp = opponentLeft ? "LEFT" : opponentScore + "  " + opponentAcc + "%  " + opponentCombo + "x";
		if (OnlineClient.serverDown && !opponentFinished)
			opp = "??? (server down)";
		vsText.text = "YOU " + game.songScore + "  " + myAcc(game) + "%  " + game.combo + "x\n" + opponent + " " + opp;
		if (OnlineClient.reconnecting)
			vsText.text += "\nreconnecting...";
	}

	/** PlayState pause button: online it asks to leave instead (pausing would freeze only our song). true = handled */
	public static function onPause(game:PlayState):Bool
	{
		if (!inMatch || goingToResults)
			return false;
		if (leaveAsk)
			closeLeaveAsk(game);
		else
			openLeaveAsk(game);
		return true;
	}

	static function openLeaveAsk(game:PlayState):Void
	{
		if (leaveAsk)
			return;
		leaveAsk = true;
		var dim = new FlxSprite();
		dim.makeGraphic(FlxG.width, FlxG.height, 0x99000000);
		dim.scrollFactor.set();
		var q = OnlineUI.centered(FlxG.height * 0.28, "LEAVE THE MATCH?\n(u lose)", 44);
		leaveYes = OnlineUI.button(260, 90, OnlineUI.COL_RED, "YES");
		leaveYes.setPosition(FlxG.width / 2 - 260 - 40, FlxG.height * 0.55);
		leaveNo = OnlineUI.button(260, 90, OnlineUI.COL_GREEN, "NO");
		leaveNo.setPosition(FlxG.width / 2 + 40, FlxG.height * 0.55);
		leaveParts = [dim, q, leaveYes, leaveNo];
		for (p in leaveParts)
		{
			p.cameras = [game.camHUD];
			game.add(p);
		}
		// buttons are groups: their members need the camera too
		leaveYes.cameras = [game.camHUD];
		leaveNo.cameras = [game.camHUD];
	}

	static function closeLeaveAsk(game:PlayState):Void
	{
		leaveAsk = false;
		for (p in leaveParts)
		{
			if (game != null)
				game.remove(p, true);
			p.destroy();
		}
		leaveParts = [];
		leaveYes = null;
		leaveNo = null;
	}

	static function updateLeaveAsk(game:PlayState):Void
	{
		if (!leaveAsk)
			return;
		if (OnlineUI.tapped(leaveYes) || FlxG.keys.justPressed.Y)
		{
			closeLeaveAsk(game);
			FlxG.sound.play(Paths.sound("cancelMenu"));
			leaveFromGame();
		}
		else if (OnlineUI.tapped(leaveNo) || FlxG.keys.justPressed.N)
			closeLeaveAsk(game);
	}

	/** quit the match from inside the song */
	static function leaveFromGame():Void
	{
		leave();
		notice = "u left the match";
		cleanPlayState();
		MusicBeatState.switchState(new OnlineState("menu"));
	}

	static function cleanPlayState():Void
	{
		PlayState.deathCounter = 0;
		PlayState.seenCutscene = false;
		PlayState.changedDifficulty = false;
		PlayState.chartingMode = false;
		Mods.loadTopMod();
		FlxG.camera.followLerp = 0;
	}

	/** PlayState.endSong: true = we took over (no normal results / highscore) */
	public static function onSongEnd(game:PlayState):Bool
	{
		if (!inMatch)
			return false;
		if (goingToResults)
			return true;
		goingToResults = true;
		finalScore = game.songScore;
		finalMisses = game.songMisses;
		OnlineClient.relay({type: "done", score: finalScore, misses: finalMisses, acc: myAcc(game), combo: game.combo});
		OnlineClient.send({t: "result", score: finalScore, misses: finalMisses, acc: myAcc(game)}); // server keeps the best of 3 score
		goToResults();
		return true;
	}

	/** the other player quit mid match: straight to results as the winner */
	static function forfeitWin():Void
	{
		if (!inMatch || goingToResults)
			return;
		goingToResults = true;
		var game = PlayState.instance;
		finalScore = game != null ? game.songScore : 0;
		finalMisses = game != null ? game.songMisses : 0;
		goToResults();
	}

	static function goToResults():Void
	{
		cleanPlayState();
		if (FlxG.sound.music != null)
			FlxG.sound.music.stop();
		MusicBeatState.switchState(new OnlineState("results"));
	}
}
