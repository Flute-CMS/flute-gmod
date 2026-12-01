# FluteGModConnect

[Русский](README.ru.md)

Garry's Mod addon that connects a server to a [Flute CMS](https://flute-cms.com) site over the GameLink v1 protocol. Pure GLua, no binary modules, no open ports: the server calls the site over HTTPS and the site never calls the server.

Version 1.0.0. It has not been run on a live Garry's Mod server with players yet, and on a real srcds only the `x86-64` branch was tried.

## What it does

- Reports the server to the site: online players with their user group, map, gamemode, tickrate.
- Runs what the site sends: console commands, kick, chat messages, on-screen titles, notifications, user groups, bans, chat and voice blocks, game money, Pointshop items. Every command gets an answer and never runs twice, even after a map change or a restart.
- Tells the site what happens: joins, quits, deaths, TTT round ends, bans and unbans made on the server through ULX or FAdmin.
- Sends `player.stats` with what deaths do not say: `shots` (one per trigger pull, not per pellet), `hits` (bullets that hit another player, one per shot and victim), `damage` dealt to other players, `npcs` killed, `built` (props, ragdolls, effects, entities, NPCs, vehicles and weapons spawned from the spawn menu), `suicides`, and `teamkills` in TTT, TTT2 and team-based gamemodes (never in Sandbox or DarkRP, where jobs are not sides). Each event holds what changed since the previous one for that player, goes once a minute, when the player leaves and before a map change, and carries an id that a repeated batch cannot count twice. Nothing for bots, nothing outside an active TTT round; while the site is unreachable the numbers wait in memory and leave in one event. In TTT the first kill of a round has the tag `first_blood` in its `player.death`.
- `!link CODE` attaches the Steam account to a site account, `!login` gives a one-time sign-in link, `!balance` shows the site balance.
- `!report` (or `!report name`) files a report: the player picks another player and a reason in the same Derma window, and the site gets `chat.report` with the map, the target's kills and deaths and their last chat lines (up to 10 from the last 5 minutes, kept in memory only and dropped when they leave). One report per target per 5 minutes and 3 per 10 minutes for each player.
- `!flute` opens the site's menu in a Derma window (`!settings` opens its settings page): pages, images, descriptions, buttons with prices, switches, confirmations, links.
- Keeps the token on the server and checks that every answer came from the site (signed answers): nobody has confirmed that the engine's HTTP checks TLS certificates on every branch, and it accepts `http://`.

| Site action | On the server |
|---|---|
| `raw` | the console command, split into arguments and run with `RunConsoleCommand`. Off by default (`allow_raw`). Lines with `;`, a line break or any other control character are refused, the command name must be one plain word, and a blocklist applies (built in, plus `blocked_commands`) |
| `player.kick` | kick with the reason |
| `message.player`, `message.broadcast` | chat |
| `message.title` | large text in the middle of the screen for `stay` seconds |
| `notify.player` | sandbox notification with a sound, and the same text in chat |
| `group.add`, `group.remove` | the user group through ULX/ULib, FAdmin or the engine's own groups (see Groups) |
| `ban.apply`, `ban.lift` | ULX ban when ULib is installed, otherwise the addon's own ban list (refused at connect, the player is kicked) |
| `comms.gag`, `comms.mute`, `comms.unblock` | the addon's own chat and voice block, with duration, kept across reconnects and map changes |
| `economy.deposit`, `economy.withdraw` | DarkRP money, Pointshop points, Pointshop 2 points or premium points (`currency`: `darkrp`, `pointshop`, `ps2`, `ps2_premium`). Whole amounts only, player must be online |
| `gmod.ps.item.give` | gives a Pointshop item (`item` = item id). An item the player already owns is `done` without a second copy |
| `gmod.ps2.item.give` | gives a Pointshop 2 item (`item` = item class). With a full inventory the delivery waits and the player is asked to free a slot |
| `menu.refresh` | drops the cached menu of one player or of everyone |

The addon reports to the site exactly the actions it can run right now: economy and Pointshop actions appear only when that addon is loaded. Any other action is answered `unsupported_action`.

## What it does not do yet

- `admin.reload` and `vip.reload` are not supported: there is no cache to reload.
- SAM, sAdmin, ServerGuard and xAdmin are not integrated. With them installed, groups fall back to the engine's user group, which those admin mods may overwrite.
- FAdmin bans from the site go to the addon's own ban list (calling FAdmin's ban from code without an admin player is unconfirmed). Bans made in FAdmin are reported to the site.
- Chat and voice blocks issued by ULX (`ulx mute`, `ulx gag`) are not reported: ULX has no event for them.
- Offline money (DarkRP and Pointshop 2 can store it, both ways are risky): the delivery waits until the player is online.
- The menu has no QR codes and no text input; links open through the game's browser prompt or are copied.

## Install

1. Download `flute-gmod-addon-<version>.zip` from [Releases](https://github.com/Flute-CMS/flute-gmod/releases) and unpack it into `garrysmod/addons/`. You get `garrysmod/addons/flute_connect/`.
2. Restart the server.
3. On the site: Admin → Servers → your server → **GameLink** → copy the token.
4. In the server console:

   ```
   flute_setup "https://your-site.example" flute_srv_xxxxxxxx
   ```

   Keep the quotes around the address: the Source console treats an unquoted `//` as the start of a comment. `Connected to … (server #N)` means it works. `flute_status` shows the state at any time.

The token is stored in `garrysmod/data/flute/config.json` and is never printed. The server console log records the command you typed, so if that log is shared, write the token into the config file instead and run `flute_reload`.

The addon sets `sv_hibernate_think 1`: an empty server sleeps otherwise, and the site would not hear from it until somebody joins. Switch it off with `hibernate_think: false`.

Admin commands: `flute_setup` only in the server console or over RCON (a superadmin in the game is refused: they could point the addon at a site of their own); `flute_status`, `flute_sync`, `flute_reload` also for a superadmin in the game console. Players: `!link CODE`, `!login`, `!balance`, `!flute`, `!settings`, `!report [name]` (also with `/`), console `flute_menu` and `report [name]`.

GameLink setup on the server page in the Flute admin (Servers → server → Plugins):

![GameLink setup in the Flute admin](../images/connect-en.webp)

Players link their game account in their profile: Settings → Linked accounts → Get code.

![Linking a game account in the profile](../images/profile-link-en.gif)

## Settings

`garrysmod/data/flute/config.json`, written with defaults on the first start. After editing run `flute_reload`.

| Key | Default | Meaning |
|---|---|---|
| `url` | `""` | site address, `https://`, without a trailing slash; a site in a sub-folder works |
| `token` | `""` | the server's token |
| `allow_insecure_http` | `false` | allow an `http://` site address; only for a site on the same machine |
| `allow_raw` | `false` | let the site run console commands (`raw`); otherwise only typed actions |
| `blocked_commands` | `[]` | commands to refuse on top of the built-in list (`quit`, `exec`, `alias`, `toggle`, `rcon_password`, `lua_run`, `ulx luarun`, …), matched against the leading words, case-insensitive |
| `managed_groups` | `["vip"]` | groups the site may give, lowest first; a higher one stays active over a lower one |
| `allow_admin_groups` | `false` | let the site give `superadmin`, `admin` or a group that inherits them (ULib) or has FAdmin admin level, even when it is in `managed_groups`. Refused otherwise: `failed: forbidden: … is an admin group` |
| `replaceable_groups` | `["user"]` | groups a managed group may replace. A player in any other group (an admin) is left alone and the site gets `group_conflict` |
| `currency` | `""` | economy used when the site names no currency; empty picks the first found: DarkRP, Pointshop, Pointshop 2 |
| `commands` | `link`, `login`, `balance`, `flute`, `settings`, `report` | chat command names; rename one when another addon already owns it (`!menu` belongs to ULX) |
| `report_deaths`, `report_rounds` | `true` | send `player.death` and TTT `round.end` |
| `report_stats` | `true` | send `player.stats` |
| `reports` | `true` | the `!report` chat and console command |
| `report_reasons` | `wallhack`, `aimbot`, `abuse`, `grief`, `other` | reasons offered, as codes the site receives; a code with a `reason_<code>` phrase in `lua/flute/lang/` shows that text, any other shows the code |
| `report_same_target_seconds` | `300` | one report on the same player per this many seconds |
| `report_max`, `report_window_seconds` | `3`, `600` | at most this many reports from one player per this many seconds |
| `menu` | `true` | offer the in-game menu to the site |
| `hibernate_think` | `true` | set `sv_hibernate_think 1` on start |
| `language` | `"en"` | messages for players whose game language is unknown; `en`, `ru`, `uk` are built in |
| `chat_prefix` | `"[Flute] "` | prefix of chat lines |
| `debug` | `false` | log every request and command |

Player messages follow the player's game language (`gmod_language`): English, Russian and Ukrainian, English for anything else. They live in `lua/flute/lang/`.

## Groups

ULX keeps one group per player, so `group.add vip` replaces the current group. The addon:

- gives only groups listed in `managed_groups`; anything else is `invalid_args`;
- replaces only `replaceable_groups` (by default `user`) or another managed group; an admin keeps their rank and the site gets `group_conflict`;
- remembers the group it replaced, and `group.remove` puts it back, but only if the player still has the removed group;
- removes a group with `expires_at` on time by itself, even while the site is down.

With ULib it works for offline players too and keeps the player's personal permissions. With FAdmin or without an admin mod the player must be online (the delivery waits otherwise) and the group is applied again on every join.

## Security

The token is never sent: each request names the server by a key id (the first 32 hex of `sha256(sha256(token))`), carries a fresh nonce and is signed together with it, and the site signs its answer with a key derived from the token. The addon runs nothing from an answer whose signature is missing or wrong, treats it as a network failure, keeps its queue and tries again later. A `401` or `429`, signed or not, never drops the queue or the settings. There is no setting to switch any of this off.

`http://` addresses are refused unless `allow_insecure_http` is on. Lua code from the site is never executed. `raw` is off by default; when on, commands are split into arguments, so `;` cannot chain a second command, and the blocklist is matched against every word the engine may see. Text from the site that goes into a ban list (reason, admin, player name) loses control characters, quotes and `;` and is cut to 128 or 64 bytes.

## Build from source

- `sh tests/run.sh` (LuaJIT): signature vectors, JSON, queue rules, and the server code under an engine shim (`tests/shim/gmod.lua`) with a scripted site.
- `sh tests/integration/run.sh` (LuaJIT, Python 3, curl): the addon against a stub site over real HTTP.
- `glualint lint lua` with `glualint.json`.
- `lua/tests/flute/`: [GLuaTest](https://github.com/CFC-Servers/GLuaTest) cases for a real srcds (engine SHA-256, number formatting, `data/` writes, the hooks behind `player.stats`).
- `sh tools/package.sh` builds `dist/FluteGModConnect-<version>.zip`.

## License

GPL-3.0, see [LICENSE](https://github.com/Flute-CMS/flute-gmod/blob/main/LICENSE).
