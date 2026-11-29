# FNF Online (port to Psych Engine)

Native Haxe port of the **FNF Online** mod (originally a V-Slice / Funkin 0.8 `FNFOnline.hxc` module,
Apache-2.0, by the FNF Online team). It talks to the same server (`OnlineClient.HOST`, protocol 24),
so players on this build can be matched with players of the original mod.

The original is a Polymod module (`funkin.*` API), which Psych Engine 0.7.3 cannot load as a mods-folder mod,
so it lives in the source code instead.

## Where things are

| File | What it does |
| --- | --- |
| `source/online/OnlineClient.hx` | HTTP long-poll connection to the server, login token/save, `hello`/`poll`/`relay` |
| `source/online/OnlineMatch.hx` | matchmaking, song pick, ready handshake, score sync, results/rounds, PlayState hooks |
| `source/online/OnlineState.hx` | the screens: menu (PLAY / mode / login), searching + FOUND, wait, results |
| `source/online/OnlineUI.hx`, `OnlineButton.hx` | small UI helpers |
| `assets/shared/images/online/`, `mainmenu/menu_online.*`, `music/onlineMenu.ogg` | art + music taken from the original mod |

Patched engine files (search for `online.`): `MainMenuState` (ONLINE button), `FreeplayState` (pick mode),
`PlayState` (hold the countdown until both are ready, score relay, leave prompt instead of pause, online results).

## How a match works

1. ONLINE > PLAY (login with name + password the first time, new name = new account).
2. The server pairs two players. One side (`bf`) picks a song in Freeplay, the other waits.
3. The song must exist on both sides (same song folder name + difficulty name). If not, the picker is asked to choose another.
4. Both load the song and say `ready`, then the countdown starts together.
5. Scores are sent every 0.4s; the health bar shows who is ahead. Highest score wins, best of 3 or single round.
6. The player on the `dad` side sings the opponent's notes (the chart is flipped and the two characters swap).

## Not ported (yet)

Friends, chat, private rooms / invites, 3-4 player party, spectating, leaderboards, profile / profile pictures
editor, stickers, owner/admin tools, installing mods from GameBanana or from the other player,
the "real opponent arrows" (the opponent's side is played by the normal bot here; only the score is synced),
and the fancy animated home screen.
Messages for those features are ignored if the server sends them.

## Notes

* Online matches force: no botplay, no song speed change, practice mode (no game over).
* Testing locally: set `OnlineClient.HOST` to your own server, e.g. `http://127.0.0.1:7777`.
