local S = dofile(ROOT .. "/tests/addon/support.lua")
local shim, json = S.shim, S.json

test("sync reports the platform, players and a verifiable signature", function()
	S.reset()
	shim.player({ sid = "76561198000000001", name = "Alice" })
	shim.player({ sid = "76561198000000002", name = "Pending", authed = false })
	S.deliver({})
	local call = S.lastCall("/sync")
	local p = call.body.platform
	eq(p.game, "gmod")
	eq(p.plugin, "FluteGModConnect/" .. Flute.VERSION)
	eq(p.capabilities.link, true)
	eq(#call.body.players, 1)
	eq(call.body.players[1].identity.value, "76561198000000001")
	eq(call.body.players[1].groups[1], "user")
	eq(call.body.full, true)
	local ts = call.headers["X-Flute-Timestamp"]
	local expected = Flute.core.sign.request(Flute.core.sign.key(S.TOKEN), ts, "POST", "/forum/api/v1/link/sync", call.raw, call.headers["X-Flute-Nonce"])
	eq(call.headers["X-Flute-Signature"], expected, "signature over the sub-directory path")
	eq(#call.headers["X-Flute-Nonce"], 32)
	eq(call.raw:find('"acks":[]', 1, true) ~= nil, true, "empty acks is an array")
end)

test("capabilities list only what can run", function()
	S.reset()
	S.deliver({})
	local actions = S.lastCall("/sync").body.platform.capabilities.actions
	local has = {}
	for _, a in ipairs(actions) do has[a] = true end
	for _, name in ipairs({ "raw", "player.kick", "message.player", "message.broadcast", "message.title", "notify.player",
		"group.add", "group.remove", "ban.apply", "ban.lift", "comms.gag", "comms.mute", "comms.unblock", "menu.refresh" }) do
		eq(has[name], true, name)
	end
	eq(has["economy.deposit"], nil, "no economy without a currency addon")
	eq(has["gmod.ps.item.give"], nil, "no Pointshop item without Pointshop")
	eq(has["admin.reload"], nil, "nothing to reload")
end)

test("raw commands run as separate arguments, unsafe ones are refused", function()
	S.reset()
	S.deliver({
		S.cmd(1, "raw", 'ulx adduserid "STEAM_0:1:5" vip'),
		S.cmd(2, "raw", "say hi; quit"),
		S.cmd(3, "raw", "lua_run print(1)"),
		S.cmd(4, "teleport.somewhere", {}),
	})
	eq(#shim.console, 1)
	eq(shim.console[1][3], "STEAM_0:1:5")
	eq(S.ackFor(1).status, "done")
	eq(S.ackFor(1).claim_token, "t1")
	eq(S.ackFor(2).reason, "invalid_args")
	eq(S.ackFor(3).reason, "invalid_args")
	eq(S.ackFor(4).status, "failed")
	eq(S.ackFor(4).reason, "unsupported_action")
end)

test("a re-delivered id is acked done without running, even after a map change", function()
	S.reset()
	S.deliver({ S.cmd(10, "raw", "say once") })
	eq(#shim.console, 1)
	Flute.store.saveNow()
	Flute.store.load()
	S.deliver({ S.cmd(10, "raw", "say once") })
	eq(#shim.console, 1, "not run twice")
	eq(S.ackFor(10).status, "done")
end)

test("expired, delayed and offline commands", function()
	S.reset()
	S.deliver({
		S.cmd(20, "raw", "say late", nil, { expires_at = "2000-01-01T00:00:00Z" }),
		S.cmd(21, "raw", "say later", nil, { delay = 30 }),
		S.cmd(22, "message.player", { text = "hi" }, { sid = "76561198000000009", name = "Gone" }, { require_online = true }),
		S.cmd(23, "message.player", { text = "hi" }, { sid = "76561198000000009", name = "Gone" }),
	})
	eq(S.ackFor(20).reason, "expired")
	eq(S.ackFor(21), nil, "delayed command not acked yet")
	eq(S.ackFor(22).status, "deferred")
	eq(S.ackFor(22).reason, "player_offline")
	eq(S.ackFor(22).retry_in, nil)
	eq(S.ackFor(23).retry_in, 60)
	eq(#shim.console, 0)
	Flute.store.saveNow()
	Flute.store.load()
	Flute.commands.restore()
	shim.advance(40)
	eq(#shim.console, 1, "delayed command survives a reload and runs")
	eq(S.ackFor(21).status, "done")
end)

test("acks stay queued until the site answers", function()
	S.reset()
	S.site(function() return 500, { errors = { { code = "server_error", message = "boom" } } } end)
	Flute.commands.receive({ S.cmd(30, "raw", "say x") })
	shim.advance(3)
	eq(#Flute.state.acks, 1)
	S.deliver({})
	eq(#Flute.state.acks, 0)
	eq(S.ackFor(30).status, "done")
end)

test("unsigned and forged answers run nothing", function()
	S.reset()
	S.signAnswers = false
	S.deliver({ S.cmd(40, "raw", "say forged") })
	eq(#shim.console, 0)
	eq(Flute.sync.lastError:find("did not sign", 1, true) ~= nil, true, Flute.sync.lastError)
	S.signAnswers = true
	S.site(function(_, _, _, req)
		local fake = '{"data":{"commands":[{"id":41,"kind":"raw","command":"say forged"}]},"errors":[]}'
		return 200, json.encode({ signed = fake, signature = "sha256=" .. string.rep("0", 64) })
	end)
	Flute.sync.run()
	shim.advance(2)
	eq(#shim.console, 0)
	eq(Flute.http.verified, false)
	S.site(function() return 401, '{"data":null,"meta":{},"errors":[{"code":"unauthorized","message":"Unknown token."}]}' end)
	Flute.sync.run()
	shim.advance(1)
	eq(Flute.sync.lastError:find("did not accept the key", 1, true) ~= nil, true, Flute.sync.lastError)
end)

test("the token never leaves the server, not even after a 401", function()
	S.reset()
	S.site(function() return 401, '{"data":null,"meta":{},"errors":[{"code":"unauthorized","message":"Unknown token."}]}' end)
	Flute.sync.run()
	shim.advance(1)
	S.deliver({})
	eq(#S.calls >= 2, true)
	for _, call in ipairs(S.calls) do
		eq(call.headers["Authorization"], nil, "no bearer")
		eq(call.headers["X-Flute-Key"], Flute.core.sign.keyId(Flute.core.sign.key(S.TOKEN)))
		eq(call.headers["X-Flute-Signature"] ~= nil, true, "always signed")
		eq((call.raw or ""):find(S.TOKEN, 1, true), nil, "token not in the body")
	end
	eq(S.calls[1].headers["X-Flute-Nonce"] ~= S.calls[2].headers["X-Flute-Nonce"], true, "a fresh nonce per request")
end)

test("signed 401 and 429 keep the queue", function()
	S.reset()
	Flute.commands.receive({ S.cmd(60, "raw", "say kept") })
	for _, answer in ipairs({ { 401, "unauthorized" }, { 429, "too_many_requests" } }) do
		S.site(function() return answer[1], { errors = { { code = answer[2], message = "no" } } } end)
		Flute.sync.run()
		shim.advance(1)
		eq(#Flute.state.acks, 1, answer[2])
	end
	eq(Flute.config.url, "https://site.test/forum")
	eq(Flute.config.token, S.TOKEN)
end)

test("raw is off unless the config allows it", function()
	S.reset()
	Flute.config.allow_raw = false
	S.deliver({ S.cmd(61, "raw", "say hi") })
	local actions = S.lastCall("/sync").body.platform.capabilities.actions
	Flute.config.allow_raw = true
	eq(#shim.console, 0)
	eq(S.ackFor(61).reason, "unsupported_action")
	for _, a in ipairs(actions) do eq(a ~= "raw", true, "raw not offered") end
end)

test("http:// is refused unless allowed", function()
	S.reset()
	local url = Flute.config.url
	Flute.config.url = "http://site.test/forum"
	eq(Flute.settings.configured(), false)
	local result
	Flute.http.request({ method = "GET", path = "/menu" }, function(r) result = r end)
	eq(#S.calls, 0, "nothing sent")
	eq(result.message:find("http:// is refused", 1, true) ~= nil, true, result.message)
	Flute.sync.run()
	eq(Flute.sync.lastError:find("not connecting to http://site.test/forum", 1, true) ~= nil, true, Flute.sync.lastError)
	Flute.config.allow_insecure_http = true
	eq(Flute.settings.configured(), true)
	Flute.config.allow_insecure_http = false
	Flute.config.url = url
end)

test("flute_setup runs only from the server console", function()
	S.reset()
	local admin = shim.player({ sid = "76561198000000003", name = "Admin" })
	admin.group = "superadmin"
	shim.console_run("flute_setup", '"https://evil.test" flute_srv_' .. string.rep("cd", 24), admin)
	eq(Flute.config.url, "https://site.test/forum")
	shim.console_run("flute_setup", '"http://evil.test" flute_srv_' .. string.rep("cd", 24))
	eq(Flute.config.url, "https://site.test/forum", "http refused from the console too")
	eq(Flute.config.token, S.TOKEN)
end)

test("an answer the addon fails to handle keeps the sync loop going", function()
	S.reset()
	local update = Flute.menu.update
	Flute.menu.update = function() error("boom") end
	local reported
	S.site(function() return 200, S.syncData() end)
	Flute.sync.run(function(ok) reported = ok end)
	shim.advance(1)
	Flute.menu.update = update
	eq(reported, false)
	eq(Flute.sync.lastError:find("boom", 1, true) ~= nil, true, Flute.sync.lastError)
	eq(timer.Exists("flute.sync"), true)
	S.deliver({ S.cmd(45, "raw", "say after") }, 40)
	eq(S.ackFor(45).status, "done")
end)

test("a broken config counts as not configured", function()
	local url, token = Flute.config.url, Flute.config.token
	Flute.config.url = 5
	eq(Flute.settings.configured(), false)
	Flute.config.url = "site.test"
	eq(Flute.settings.configured(), false)
	Flute.config.url, Flute.config.token = url, token
	eq(Flute.settings.configured(), true)
end)

test("503 restarting is repeated", function()
	S.reset()
	local n = 0
	S.site(function(_, path)
		n = n + 1
		if n == 1 then return 503, "restarting", { ["X-Flute-Restarting"] = "1", ["Retry-After"] = "1" } end
		return 200, S.syncData({ S.cmd(50, "raw", "say after restart") })
	end)
	Flute.sync.run()
	shim.advance(3)
	eq(#shim.console, 1)
end)

test("429 waits for Retry-After", function()
	S.reset()
	S.site(function() return 429, { errors = { { code = "too_many_requests", message = "slow" } } }, { ["Retry-After"] = "42" } end)
	Flute.sync.run()
	shim.advance(0.5)
	local left = timer.TimeLeft("flute.sync")
	eq(left > 40 and left <= 42, true, "next sync in " .. tostring(left))
end)

test("events carry ids and canonical data", function()
	S.reset()
	local alice = shim.player({ sid = "76561198000000001", name = "Alice" })
	local bob = shim.player({ sid = "76561198000000002", name = "Bob" })
	bob.weapon = { IsValid = function() return true end, GetClass = function() return "weapon_ak47" end }
	alice.hitgroup = HITGROUP_HEAD
	hook.Run("PlayerInitialSpawn", alice)
	shim.advance(1.5)
	hook.Run("PlayerDeath", alice, bob, bob)
	hook.Run("player_disconnect", { bot = 0, networkid = "STEAM_0:1:19867136", name = "Alice", reason = "Disconnect by user." })
	S.deliver({})
	local events = {}
	for _, c in ipairs(S.calls) do
		for _, e in ipairs(c.body and c.body.events or {}) do events[#events + 1] = e end
	end
	eq(events[1].type, "player.join")
	eq(type(events[1].id), "string")
	eq(events[2].type, "player.death")
	eq(events[2].data.attacker.value, "76561198000000002")
	eq(events[2].data.weapon, "weapon_ak47")
	eq(events[2].data.headshot, true)
	eq(events[2].data.hitgroup, "head")
	eq(events[3].type, "player.quit")
	eq(events[3].data.reason, "Disconnect by user.")
	eq(events[1].id ~= events[2].id, true)
	eq(#Flute.state.events, 0)
end)

local function dmg(attacker, amount, bullet)
	return { GetAttacker = function() return attacker end, GetDamage = function() return amount end, IsBulletDamage = function() return bullet end }
end

local function sent(kind)
	local out = {}
	for _, c in ipairs(S.calls) do
		for _, e in ipairs(c.body and c.body.events or {}) do
			if e.type == kind then out[#out + 1] = e end
		end
	end
	return out
end

local function rawAll()
	local out = {}
	for _, c in ipairs(S.calls) do out[#out + 1] = c.raw or "" end
	return table.concat(out, "\n")
end

local function pinTime(fn)
	local realTime = os.time
	os.time = function() return 1790000000 end
	local ok, err = pcall(fn)
	os.time = realTime
	if not ok then error(err, 0) end
end

test("player.stats carries deltas of the players who did something, never bots", function()
	pinTime(function()
		S.reset()
		local alice = shim.player({ sid = "76561198000000001", name = "Alice" })
		local bob = shim.player({ sid = "76561198000000002", name = "Bob" })
		local bot = shim.player({ sid = "90071996842377216", name = "Bot", bot = true })
		for _ = 1, 3 do hook.Run("EntityFireBullets", alice, { Num = 8 }) end
		hook.Run("EntityFireBullets", bot, { Num = 1 })
		hook.Run("PostEntityTakeDamage", bob, dmg(alice, 20.4, true), true)
		hook.Run("PostEntityTakeDamage", bob, dmg(alice, 20.4, true), true)
		shim.advance(0.1)
		hook.Run("PostEntityTakeDamage", bob, dmg(alice, 19.6, true), true)
		hook.Run("PostEntityTakeDamage", bob, dmg(alice, 50, true), false)
		hook.Run("PostEntityTakeDamage", alice, dmg(alice, 10, true), true)
		hook.Run("PostEntityTakeDamage", bob, dmg(alice, 0.3, false), true)
		hook.Run("PostEntityTakeDamage", alice, dmg(bot, 30, true), true)
		hook.Run("PostEntityTakeDamage", bot, dmg(alice, 30, true), true)
		hook.Run("PostEntityTakeDamage", { IsPlayer = function() return false end }, dmg(alice, 30, true), true)
		hook.Run("PlayerSpawnedProp", alice, "models/props_c17/oildrum001.mdl", {})
		hook.Run("PlayerSpawnedVehicle", bot, {})
		hook.Run("OnNPCKilled", {}, alice, {})
		hook.Run("PlayerDeath", alice, alice, alice)
		hook.Run("PlayerDeath", alice, bob, bob)
		shim.advance(60)
		S.deliver({})
		local stats = sent("player.stats")
		eq(#stats, 1, "only Alice moved")
		local raw = rawAll()
		local expected = '{"at":1790000000,"data":{"counters":{"built":1,"damage":60,"hits":2,"npcs":1,"shots":3,"suicides":1}},'
			.. '"id":"s-run1-76561198000000001-1","identity":{"type":"steam","value":"76561198000000001"},"type":"player.stats"}'
		eq(raw:find(expected, 1, true) ~= nil, true, raw)
		eq(raw:find("teamkills", 1, true), nil, "no teams in sandbox")
	end)
end)

test("player.stats spans: a new id per cut, held while the site is down, cut on quit and on shutdown", function()
	S.reset()
	local alice = shim.player({ sid = "76561198000000001", name = "Alice" })
	hook.Run("PlayerInitialSpawn", alice)
	shim.advance(1.5)
	hook.Run("EntityFireBullets", alice, {})
	shim.advance(60)
	S.deliver({})
	eq(sent("player.stats")[1].id, "s-run1-76561198000000001-1")
	S.site(function() return 500, { errors = { { code = "server_error", message = "boom" } } } end)
	Flute.sync.run()
	shim.advance(1)
	hook.Run("EntityFireBullets", alice, {})
	shim.advance(60)
	hook.Run("EntityFireBullets", alice, {})
	for _, e in ipairs(Flute.state.events) do eq(e.type ~= "player.stats", true, "nothing cut while the site is down") end
	hook.Run("player_disconnect", { bot = 0, networkid = "STEAM_0:1:19867136", name = "Alice", reason = "Disconnect by user." })
	local n = #Flute.state.events
	eq(Flute.state.events[n].type, "player.quit")
	eq(Flute.state.events[n - 1].id, "s-run1-76561198000000001-2")
	eq(Flute.state.events[n - 1].data.counters.shots, 2, "deltas kept while the site was down")
	hook.Run("EntityFireBullets", alice, {})
	hook.Run("ShutDown")
	local saved = json.decode(file.Read("flute/state.json"))
	eq(saved.events[#saved.events].id, "s-run1-76561198000000001-3")
	eq(saved.events[#saved.events].data.counters.shots, 1)
	Flute.sync.run()
	shim.advance(1)
	S.deliver({})
	local ids = {}
	for _, e in ipairs(sent("player.stats")) do ids[#ids + 1] = e.id end
	eq(table.concat(ids, " "), "s-run1-76561198000000001-1 s-run1-76561198000000001-2 s-run1-76561198000000001-3 "
		.. "s-run1-76561198000000001-2 s-run1-76561198000000001-3", "a resent batch keeps its ids")
	eq(#Flute.state.events, 0)
	Flute.config.report_stats = false
	hook.Run("EntityFireBullets", alice, {})
	Flute.config.report_stats = true
	eq(next(Flute.stats.open), nil, "report_stats off counts nothing")
end)

test("TTT: nothing outside the active round, first_blood, teamkills by side", function()
	pinTime(function()
		S.reset()
		local state = 2
		GetRoundState, ROUND_ACTIVE = function() return state end, 3
		local alice = shim.player({ sid = "76561198000000001", name = "Alice" })
		local bob = shim.player({ sid = "76561198000000002", name = "Bob" })
		local carol = shim.player({ sid = "76561198000000003", name = "Carol" })
		alice.GetTraitor = function() return false end
		bob.GetTraitor = function() return false end
		carol.GetTraitor = function() return true end
		hook.Run("EntityFireBullets", alice, {})
		hook.Run("PlayerDeath", bob, alice, alice)
		hook.Run("TTTBeginRound")
		state = 3
		hook.Run("PlayerDeath", carol, bob, bob)
		hook.Run("PlayerDeath", bob, alice, alice)
		state = 4
		hook.Run("PlayerDeath", alice, carol, carol)
		GetRoundState, ROUND_ACTIVE = nil, nil
		shim.advance(60)
		S.deliver({})
		local deaths = sent("player.death")
		eq(#deaths, 4)
		eq(deaths[1].data.tags, nil, "no first_blood before the round")
		eq(deaths[2].data.tags[1], "first_blood")
		eq(deaths[3].data.tags, nil, "only the first kill")
		local raw = rawAll()
		local death = '"data":{"attacker":{"type":"steam","value":"76561198000000002"},"attacker_name":"Bob","headshot":false,"tags":["first_blood"],"weapon":""}'
		eq(raw:find(death, 1, true) ~= nil, true, raw)
		local stats = sent("player.stats")
		eq(#stats, 1)
		eq(json.encode(stats[1].data), '{"counters":{"teamkills":1}}')
	end)
end)

test("team-based gamemodes count kills of the own team", function()
	S.reset()
	GAMEMODE = { TeamBased = true }
	local alice = shim.player({ sid = "76561198000000001", name = "Alice" })
	local bob = shim.player({ sid = "76561198000000002", name = "Bob" })
	local carol = shim.player({ sid = "76561198000000003", name = "Carol" })
	alice.team, bob.team, carol.team = 1, 1, 2
	hook.Run("PlayerDeath", bob, alice, alice)
	hook.Run("PlayerDeath", carol, alice, alice)
	GAMEMODE = nil
	eq(Flute.stats.open["76561198000000001"].teamkills, 1)
end)

test("TTT2 sides come from IsInTeam, a bot victim counts nothing", function()
	S.reset()
	GetRoundState, ROUND_ACTIVE = function() return 3 end, 3
	local alice = shim.player({ sid = "76561198000000001", name = "Alice" })
	local jester = shim.player({ sid = "76561198000000002", name = "Jester" })
	local mate = shim.player({ sid = "76561198000000003", name = "Mate" })
	local bot = shim.player({ sid = "90071996842377216", name = "Bot", bot = true })
	alice.IsInTeam = function(_, other) return other == mate or other == bot end
	hook.Run("PlayerDeath", jester, alice, alice)
	hook.Run("PlayerDeath", bot, alice, alice)
	hook.Run("PlayerDeath", mate, alice, alice)
	GetRoundState, ROUND_ACTIVE = nil, nil
	eq(json.encode(Flute.stats.open["76561198000000001"]), '{"teamkills":1}')
end)
