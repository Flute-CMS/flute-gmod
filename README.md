<a href="https://flute-cms.com">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/banner-dark.png">
    <img alt="flute-gmod, plugin for Flute CMS" src=".github/banner-light.png">
  </picture>
</a>

<p align="center">
  Connects a Garry's Mod server to a Flute CMS site. Pure GLua, no binary modules, no open ports.
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-blue"></a>
  <a href="https://gmod.facepunch.com"><img alt="Garry's Mod" src="https://img.shields.io/badge/Garry's%20Mod-GLua-555"></a>
</p>

<p align="center"><b>English</b> · <a href="README.ru.md">Русский</a></p>

<p align="center">
  <img src=".github/demo.gif" width="720" alt="Linking a game account in the profile of a Flute CMS site">
</p>

> Not run on a live Garry's Mod server with players yet.

## Features

- <img src=".github/icons/server-square.svg" width="18" height="18" align="top"> Sends the site the online players with their user group, the map, gamemode and tickrate.
- <img src=".github/icons/programming.svg" width="18" height="18" align="top"> Runs site commands: console commands, kick, messages, user groups, bans, chat and voice blocks, DarkRP and Pointshop money, Pointshop items. Each one is answered and never runs twice.
- <img src=".github/icons/bell.svg" width="18" height="18" align="top"> Reports joins, quits, deaths, TTT round ends, ULX and FAdmin bans, and `player.stats`.
- <img src=".github/icons/link-round.svg" width="18" height="18" align="top"> `!link CODE` links the Steam account to the site, `!login` gives a one-time sign-in link, `!balance` shows the site balance.
- <img src=".github/icons/flag.svg" width="18" height="18" align="top"> `!report` sends a report with the target's kills, deaths and last chat lines.
- <img src=".github/icons/widget.svg" width="18" height="18" align="top"> `!flute` opens the site menu in a Derma window.

## What the site needs

| Plugin feature | Site module | Price |
|---|---|---|
| Account linking, sign-in link, site balance, site menu, online players | Flute core | free |
| Bans, mutes and gags | [Sentinel](https://flute-cms.com) | paid |
| Player statistics | [Stats](https://flute-cms.com) | free |
| Player reports | [Reports](https://flute-cms.com) | paid |
| Granting groups and privileges | [GiveCore](https://flute-cms.com) | free |

## Install

1. Download `flute-gmod-addon-1.0.0.zip` from [Releases](https://github.com/Flute-CMS/flute-gmod/releases) and unpack it into `garrysmod/addons/`. You get `garrysmod/addons/flute_connect/`.
2. Restart the server.
3. On the site: Admin → Servers → your server → **GameLink** → copy the token.
4. In the server console:

   ```
   flute_setup "https://your-site.example" flute_srv_xxxxxxxx
   ```

   Keep the quotes: the Source console reads an unquoted `//` as a comment. `Connected to … (server #N)` means it works, `flute_status` shows the state at any time.

## Settings

`garrysmod/data/flute/config.json`, written with defaults on the first start. Run `flute_reload` after editing. The keys you change first:

| Key | Default | Meaning |
|---|---|---|
| `managed_groups` | `["vip"]` | groups the site may give, lowest first |
| `replaceable_groups` | `["user"]` | groups a managed group may replace; an admin keeps their rank |
| `currency` | `""` | economy used when the site names none; empty picks the first found: DarkRP, Pointshop, Pointshop 2 |
| `allow_raw` | `false` | run console commands from the site; off leaves only typed actions |
| `allow_insecure_http` | `false` | allow an `http://` site address (only for a site on this machine) |
| `allow_admin_groups` | `false` | let the site grant admin groups |
| `commands` | `link`, `login`, `balance`, `flute`, `settings`, `report` | rename one when another addon owns it (`!menu` belongs to ULX) |

The token never leaves the server: every request carries the key id and a signature, and the plugin runs nothing from an unsigned answer. `flute_setup` works only in the server console.

Every key, every site action, groups, security and what is not supported yet: [docs/connect](docs/connect/README.md).

## Links

[Flute CMS](https://flute-cms.com) · [All plugins](https://github.com/Flute-CMS) · [Full documentation](docs/connect/README.md) · License: [GPL-3.0](LICENSE)
