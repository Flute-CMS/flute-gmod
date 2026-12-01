local S = dofile(ROOT .. "/tests/addon/support.lua")
local shim = S.shim
local Player = shim.PlayerMeta

local SID = "76561198000000001"
local STEAM32 = "STEAM_0:1:19867136"

local function fakeULib()
	local calls = {}
	ULib = {
		bans = {},
		ucl = { users = {}, groups = { user = {}, vip = {}, premium = {}, admin = {} } },
		addBan = function(id, minutes, reason, name, admin)
			calls[#calls + 1] = { "addBan", id, minutes, reason, admin }
			ULib.bans[id] = { unban = minutes == 0 and 0 or os.time() + minutes * 60, reason = reason, admin = admin }
			hook.Run("ULibPlayerBanned", id, ULib.bans[id])
		end,
		unban = function(id, admin)
			ULib.bans[id] = nil
			hook.Run("ULibPlayerUnBanned", id, admin)
		end,
	}
	ULib.ucl.addUser = function(id, allow, deny, group)
		if group and not ULib.ucl.groups[group] then error("Group does not exist for adding user to (" .. group .. ")") end
		ULib.ucl.users[id] = { allow = allow or {}, deny = deny or {}, group = group }
		for _, p in ipairs(shim.players) do
			if p:SteamID() == id then p.group = group end
		end
	end
	return calls
end

local function events(kind)
	local out = {}
	for _, c in ipairs(S.calls) do
		for _, e in ipairs(c.body and c.body.events or {}) do
			if e.type == kind then out[#out + 1] = e end
		end
	end
	return out
end

test("group.add replaces only replaceable groups and remove restores the old one", function()
	S.reset()
	Flute.config.managed_groups = { "vip", "premium" }
	local p = shim.player({ sid = SID, name = "Alice" })
	local admin = shim.player({ sid = "76561198000000002", name = "Admin", group = "admin" })
	local who = { sid = SID, name = "Alice" }
	S.deliver({
		S.cmd(100, "group.add", { group = "vip" }, who),
		S.cmd(101, "group.add", { group = "superadmin" }, who),
		S.cmd(102, "group.add", { group = "vip" }, { sid = admin.sid, name = "Admin" }),
	})
	eq(p.group, "vip")
	eq(S.ackFor(100).status, "done")
	eq(S.ackFor(101).reason, "forbidden: superadmin is an admin group")
	eq(S.ackFor(102).reason, "group_conflict")
	eq(admin.group, "admin")
	S.deliver({ S.cmd(103, "group.remove", { group = "vip" }, who) })
	eq(p.group, "user")
	eq(Flute.state.groups[SID], nil)
	local groups = S.lastCall("/sync").body.platform.capabilities.groups
	eq(groups[1], "vip")
	eq(groups[2], "premium")
end)

test("builtin groups wait for the player and come back on join", function()
	S.reset()
	S.deliver({ S.cmd(110, "group.add", { group = "vip" }, { sid = SID, name = "Alice" }) })
	eq(S.ackFor(110).reason, "player_offline")
	local p = shim.player({ sid = SID, name = "Alice" })
	S.deliver({ S.cmd(111, "group.add", { group = "vip", expires_at = "2099-01-01T00:00:00Z" }, { sid = SID }) })
	eq(p.group, "vip")
	p.group = "user"
	Flute.groups.onJoin(p, SID)
	eq(p.group, "vip", "re-applied on join")
	Flute.state.groups[SID].held[1].expires = os.time() - 1
	Flute.groups.sweep()
	eq(p.group, "user", "expired group removed")
end)

test("ULib groups work offline and keep personal rights", function()
	S.reset()
	fakeULib()
	ULib.ucl.users[STEAM32] = { allow = { "ulx noclip" }, deny = {}, group = "user" }
	S.deliver({ S.cmd(120, "group.add", { group = "vip" }, { sid = SID, name = "Alice" }) })
	eq(S.ackFor(120).status, "done")
	eq(ULib.ucl.users[STEAM32].group, "vip")
	eq(ULib.ucl.users[STEAM32].allow[1], "ulx noclip")
	S.deliver({ S.cmd(121, "group.remove", { group = "vip" }, { sid = SID }) })
	eq(ULib.ucl.users[STEAM32].group, "user")
	ULib = nil
end)

test("admin groups are refused even when managed, a vip group is granted", function()
	S.reset()
	fakeULib()
	ULib.ucl.groups.owner = { inherit_from = "superadmin" }
	ULib.ucl.groups.superadmin = {}
	local managed = Flute.config.managed_groups
	Flute.config.managed_groups = { "vip", "admin", "owner" }
	S.deliver({
		S.cmd(125, "group.add", { group = "admin" }, { sid = SID, name = "Alice" }),
		S.cmd(126, "group.add", { group = "owner" }, { sid = SID, name = "Alice" }),
		S.cmd(127, "group.add", { group = "vip" }, { sid = SID, name = "Alice" }),
	})
	eq(S.ackFor(125).reason, "forbidden: admin is an admin group")
	eq(S.ackFor(126).reason, "forbidden: owner is an admin group", "inherits superadmin")
	eq(S.ackFor(127).status, "done")
	eq(ULib.ucl.users[STEAM32].group, "vip")
	Flute.config.allow_admin_groups = true
	S.deliver({ S.cmd(124, "group.add", { group = "admin" }, { sid = SID, name = "Alice" }) })
	eq(S.ackFor(124).status, "done", "allowed by the config")
	Flute.config.allow_admin_groups = false
	Flute.config.managed_groups = managed
	ULib = nil
end)

test("ban text from the site reaches ULib without line breaks, quotes or excess length", function()
	S.reset()
	local calls = fakeULib()
	local name
	local addBan = ULib.addBan
	ULib.addBan = function(id, minutes, reason, n, admin)
		name = n
		addBan(id, minutes, reason, n, admin)
	end
	S.deliver({ S.cmd(129, "ban.apply", { reason = 'cheat"\n"ulx luarun x;' .. string.rep("r", 200), duration = 0, admin = "Mod\r\nX" },
		{ sid = SID, name = 'Al"ice\0' .. string.rep("n", 100) }) })
	eq(calls[1][4], "cheatulx luarun x" .. string.rep("r", 111))
	eq(calls[1][5], "ModX")
	eq(name, "Alice" .. string.rep("n", 59))
	ULib = nil
end)

test("a kick reason from the site loses line breaks and quotes", function()
	S.reset()
	local p = shim.player({ sid = SID, name = "Alice" })
	S.deliver({ S.cmd(128, "player.kick", { reason = 'bye"\nquit;' }, { sid = SID }) })
	eq(p.kicked, "byequit")
	eq(S.ackFor(128).status, "done")
end)

test("ULib bans: the echo carries ref, one without ref is not sent, an admin's ban is reported", function()
	S.reset()
	local calls = fakeULib()
	S.deliver({ S.cmd(130, "ban.apply", { reason = "cheat", duration = 90, admin = "Mod", ref = "r-1" }, { sid = SID, name = "Alice" }) })
	eq(calls[1][2], STEAM32)
	eq(calls[1][3], 2, "90 s rounds up to 2 minutes")
	eq(calls[1][5], "Mod")
	S.deliver({ S.cmd(131, "ban.lift", {}, { sid = SID }) })
	ULib.addBan("STEAM_0:0:5", 10, "spam", nil, "Admin(STEAM_0:1:19867136)")
	S.deliver({})
	local issued = events("ban.issued")
	eq(#issued, 2)
	eq(issued[1].data.ref, "r-1")
	eq(issued[2].data.source, "ulx")
	eq(issued[2].data.admin.value, SID)
	eq(issued[2].data.duration > 590, true)
	eq(#events("ban.lifted"), 0, "lift without ref is an echo")
	ULib = nil
end)

test("ULib: lifting a ban ULib does not have, and a site-record ban", function()
	S.reset()
	fakeULib()
	S.deliver({ S.cmd(135, "ban.lift", { ref = "r-2" }, { sid = SID }) })
	eq(S.ackFor(135).status, "done", S.ackFor(135).reason)
	S.deliver({ S.cmd(136, "ban.apply", { reason = "x", duration = 0, record = "site" }, { sid = SID }) })
	eq(ULib.bans[STEAM32], nil, "a site record stays out of ULib")
	eq(hook.Run("CheckPassword", SID, "1.2.3.4", "", "", "Alice"), false)
	S.deliver({ S.cmd(137, "ban.lift", {}, { sid = SID }) })
	eq(S.ackFor(137).status, "done")
	eq(hook.Run("CheckPassword", SID, "1.2.3.4", "", "", "Alice"), nil)
	eq(#events("ban.issued"), 0)
	local lifted = events("ban.lifted")
	eq(#lifted, 1, "only the lift with ref is reported")
	eq(lifted[1].data.ref, "r-2")
	ULib = nil
end)

test("record: site and no admin mod use the addon's own ban list", function()
	S.reset()
	local p = shim.player({ sid = SID, name = "Alice" })
	S.deliver({ S.cmd(140, "ban.apply", { reason = "cheat", duration = 0, record = "site" }, { sid = SID }) })
	eq(p.kicked ~= nil, true)
	local allowed, message = hook.Run("CheckPassword", SID, "1.2.3.4", "", "", "Alice")
	eq(allowed, false)
	eq(message:find("cheat", 1, true) ~= nil, true)
	S.deliver({ S.cmd(141, "ban.lift", {}, { sid = SID }) })
	eq(hook.Run("CheckPassword", SID, "1.2.3.4", "", "", "Alice"), nil)
end)

test("gag blocks chat but not the addon's commands, mute blocks voice", function()
	S.reset()
	local p = shim.player({ sid = SID, name = "Alice" })
	S.deliver({ S.cmd(150, "comms.gag", { reason = "spam", duration = 60 }, { sid = SID }) })
	eq(hook.Run("PlayerSay", p, "hello"), "")
	S.site(function() return 200, { linked = true, balance = 12.5, currency = "RUB" } end)
	eq(hook.Run("PlayerSay", p, "!balance"), "")
	shim.advance(1)
	eq(p.chat[#p.chat]:find("12.50 RUB", 1, true) ~= nil, true, p.chat[#p.chat])
	S.deliver({ S.cmd(151, "comms.mute", { duration = 0 }, { sid = SID }), S.cmd(152, "comms.unblock", { type = "gag" }, { sid = SID }) })
	eq(hook.Run("PlayerSay", p, "hello"), nil)
	eq(hook.Run("PlayerCanHearPlayersVoice", p, p), false)
	S.deliver({ S.cmd(153, "comms.unblock", { type = "bogus" }, { sid = SID }) })
	eq(S.ackFor(153).reason, "invalid_args")
end)

test("DarkRP money: deposit, refuse an overdraft, wait while loading", function()
	S.reset()
	DarkRP = {}
	function Player:addMoney(n) self.money = (self.money or 0) + n end
	function Player:getDarkRPVar() return self.money or 0 end
	local p = shim.player({ sid = SID, name = "Alice" })
	S.deliver({
		S.cmd(160, "economy.deposit", { amount = 100 }, { sid = SID }),
		S.cmd(161, "economy.withdraw", { amount = 500 }, { sid = SID }),
		S.cmd(162, "economy.deposit", { amount = 1.5 }, { sid = SID }),
		S.cmd(163, "economy.deposit", { amount = 5, currency = "nope" }, { sid = SID }),
	})
	eq(p.money, 100)
	eq(S.ackFor(161).reason, "insufficient_funds")
	eq(S.ackFor(162).reason, "invalid_args")
	eq(S.ackFor(163).reason, "unsupported_action")
	p.DarkRPUnInitialized = true
	S.deliver({ S.cmd(164, "economy.deposit", { amount = 1 }, { sid = SID }) })
	eq(S.ackFor(164).status, "deferred")
	eq(p.money, 100)
	DarkRP, Player.addMoney, Player.getDarkRPVar = nil, nil, nil
end)

test("Pointshop items: unknown, already owned, given once", function()
	S.reset()
	PS = { Items = { hat = {} } }
	local given = 0
	function Player:PS_GiveItem(id)
		given = given + 1
		self.PS_Items[id] = {}
		return true
	end
	function Player:PS_HasItem(id) return self.PS_Items[id] ~= nil end
	local p = shim.player({ sid = SID, name = "Alice" })
	p.PS_Items = {}
	S.deliver({
		S.cmd(170, "gmod.ps.item.give", { item = "hat" }, { sid = SID }),
		S.cmd(171, "gmod.ps.item.give", { item = "hat" }, { sid = SID }),
		S.cmd(172, "gmod.ps.item.give", { item = "nope" }, { sid = SID }),
	})
	eq(given, 1)
	eq(S.ackFor(171).status, "done")
	eq(S.ackFor(172).reason, "invalid_args")
	PS, Player.PS_GiveItem, Player.PS_HasItem = nil, nil, nil
end)

test("Pointshop 2 items: full inventory waits, the promise result is the ack", function()
	S.reset()
	Pointshop2 = { GetItemClassByName = function(name) return name == "knife" and {} or nil end }
	local space, settle = 0, nil
	function Player:PS2_HasInventorySpace() return space > 0 end
	function Player:PS2_EasyAddItem()
		return { Then = function(_, ok, bad) settle = { ok, bad } end }
	end
	local p = shim.player({ sid = SID, name = "Alice" })
	p.PS2_Inventory = {}
	S.deliver({ S.cmd(180, "gmod.ps2.item.give", { item = "knife" }, { sid = SID }), S.cmd(181, "gmod.ps2.item.give", { item = "x" }, { sid = SID }) })
	eq(S.ackFor(180).reason, "inventory_full")
	eq(S.ackFor(181).reason, "invalid_args")
	eq(p.chat[#p.chat]:find("knife", 1, true) ~= nil, true)
	space = 1
	Flute.commands.receive({ S.cmd(182, "gmod.ps2.item.give", { item = "knife" }, { sid = SID }) })
	eq(Flute.state.journal["182"], nil, "not done before the promise settles")
	settle[1]()
	eq(Flute.state.journal["182"] ~= nil, true)
	Pointshop2, Player.PS2_HasInventorySpace, Player.PS2_EasyAddItem = nil, nil, nil
end)

test("!link shows the site's pending message and maps errors", function()
	S.reset()
	local p = shim.player({ sid = SID, name = "Alice" })
	S.site(function(_, path, body)
		if body.code == "GOOD1234" then return 200, { pending = true, linked = false, message = "Confirm on the site." } end
		return 422, { errors = { { code = "link_code_invalid", message = "Code unknown." } } }
	end)
	hook.Run("PlayerSay", p, "!link good1234")
	shim.advance(1)
	eq(S.lastCall("/accounts/link").body.code, "GOOD1234")
	eq(p.chat[#p.chat], Flute.config.chat_prefix .. "Confirm on the site.")
	p.FluteCooldown = nil
	p.FluteLang = "ru"
	hook.Run("PlayerSay", p, "!link bad")
	shim.advance(1)
	eq(p.chat[#p.chat]:find("Код неверный", 1, true) ~= nil, true, p.chat[#p.chat])
end)

test("menu clicks are checked against the cached tree", function()
	S.reset()
	local p = shim.player({ sid = SID, name = "Alice" })
	Flute.menu.update(true, "v1")
	local root = { id = "root", type = "page", label = "Menu", items = {
		{ id = "shop.vip", type = "button", label = "VIP", price = { amount = 5 } },
		{ id = "core.settings.ads", type = "toggle", label = "Ads", value = true },
		{ id = "shop.off", type = "button", label = "Off", disabled = true },
	} }
	S.site(function(_, path)
		if path:find("^/menu%?") then return 200, { enabled = true, version = "v1", root = root } end
		if path == "/sync" then return 200, S.syncData() end
		return 200, { result = "ok", message = "Bought." }
	end)
	hook.Run("PlayerSay", p, "!flute")
	shim.advance(1)
	eq(S.lastCall("/menu?identity=steam%3A" .. SID .. "&locale=en&name=Alice") ~= nil, true)
	eq(shim.sent[#shim.sent].name, "flute_menu")
	shim.receive("flute_menu_click", p, { "shop.fake", false, false, "" })
	shim.advance(1)
	shim.receive("flute_menu_click", p, { "shop.off", false, false, "" })
	shim.advance(1)
	eq(S.lastCall("/menu/action"), nil, "forged and disabled ids are not posted")
	shim.receive("flute_menu_click", p, { "shop.vip", false, false, "" })
	shim.advance(1)
	local call = S.lastCall("/menu/action")
	eq(call.body.item_id, "shop.vip")
	eq(#call.body.payload.request_id, 32)
	eq(p.chat[#p.chat], Flute.config.chat_prefix .. "Bought.")
	p.FluteCooldown.click = nil
	shim.receive("flute_menu_click", p, { "core.settings.ads", false, false, "" })
	shim.advance(1)
	local last = S.lastCall("/menu/action")
	eq(last.body.item_id, "core.settings.ads", last.raw)
	eq(last.body.payload.value, false, last.raw)
end)

local function reportMenu()
	local sent = shim.sent[#shim.sent]
	eq(sent.name, "flute_menu")
	return S.json.decode(sent.data[4])
end

local function pick(ply, id)
	shim.advance(1)
	shim.receive("flute_menu_click", ply, { id, false, false, "" })
	shim.advance(3)
end

test("!report sends chat.report with the target's recent chat", function()
	S.reset()
	S.site(function() return 200, S.syncData() end)
	local me = shim.player({ sid = SID, name = "Alice" })
	local bob = shim.player({ sid = "76561198000000002", name = "Bobby" })
	shim.player({ sid = "90071996842377216", name = "Bot", bot = true })
	shim.player({ sid = "76561198000000003", name = "Carol" })
	hook.Run("PlayerSay", bob, "old line", false)
	shim.advance(301)
	hook.Run("PlayerSay", bob, "  ez  ", true)
	hook.Run("PlayerSay", bob, "!balance", false)
	hook.Run("PlayerSay", bob, "a" .. string.rep("я", 150), false)
	hook.Run("PlayerSay", me, "!report", false)
	local menu = reportMenu()
	eq(#menu.root.items, 2, "self and bots are not offered")
	eq(menu.root.items[1].label, "Bobby")
	eq(menu.page, nil)
	eq(menu.root.items[1].items[1].label, "Wallhack or other cheats")
	shim.advance(2)
	hook.Run("PlayerSay", me, "/report BOB", false)
	menu = reportMenu()
	eq(menu.page, "report." .. bob.sid, "a single match opens its reasons")
	pick(me, "report." .. bob.sid .. ".nonsense")
	pick(me, "report." .. SID .. ".aimbot")
	eq(#events("chat.report"), 0, "unknown reasons and self reports are ignored")
	pick(me, "report." .. bob.sid .. ".aimbot")
	local list = events("chat.report")
	eq(#list, 1)
	local e = list[1]
	eq(e.identity.value, SID)
	eq(e.name, "Alice")
	eq(e.id:match("^g%d+$") ~= nil, true, e.id)
	eq(e.data.target.type, "steam")
	eq(e.data.target.value, bob.sid)
	eq(e.data.target_name, "Bobby")
	eq(e.data.reason, "aimbot")
	eq(e.data.map, "gm_construct")
	eq(e.data.tick, nil)
	eq(e.data.target_stats.kills, 2)
	eq(#e.data.recent_chat, 2, "old lines and commands are left out")
	eq(e.data.recent_chat[1].text, "ez")
	eq(e.data.recent_chat[1].team, true)
	eq(e.data.recent_chat[1].at:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%dZ$") ~= nil, true, e.data.recent_chat[1].at)
	eq(#e.data.recent_chat[2].text, 199, "cut on a character boundary")
	eq(me.chat[#me.chat], Flute.config.chat_prefix .. "Your report on Bobby went to the moderators.")
	eq(shim.sent[#shim.sent].name, "flute_menu_close")
	hook.Run("player_disconnect", { networkid = bob:SteamID(), name = "Bobby" })
	eq(Flute.reports.chat[bob.sid], nil, "chat is dropped on disconnect")
end)

test("report limits: one per target per 5 minutes, at most report_max per 10 minutes", function()
	S.reset()
	S.site(function() return 200, S.syncData() end)
	Flute.config.report_max = 2
	local me = shim.player({ sid = SID, name = "Alice" })
	local others = {}
	for i = 2, 4 do others[i] = shim.player({ sid = "7656119800000000" .. i, name = "P" .. i }) end
	pick(me, "report." .. others[2].sid .. ".grief")
	pick(me, "report." .. others[2].sid .. ".abuse")
	eq(me.chat[#me.chat]:match("already reported") ~= nil, true, me.chat[#me.chat])
	pick(me, "report." .. others[3].sid .. ".other")
	pick(me, "report." .. others[4].sid .. ".other")
	eq(me.chat[#me.chat]:match("Too many reports. Try again in 5%d%d s.") ~= nil, true, me.chat[#me.chat])
	eq(#events("chat.report"), 2)
	shim.advance(600)
	pick(me, "report." .. others[4].sid .. ".other")
	eq(#events("chat.report"), 3)
	Flute.config.report_max = 3
	others[2].gone = true
	shim.advance(301)
	pick(me, "report." .. others[2].sid .. ".other")
	eq(me.chat[#me.chat], Flute.config.chat_prefix .. "That player has already left.")
end)

test("reports switched off: no chat or console command", function()
	S.reset()
	local me = shim.player({ sid = SID, name = "Alice" })
	shim.player({ sid = "76561198000000002", name = "Bobby" })
	Flute.config.reports = false
	Flute.account.bind()
	eq(shim.concommands.report, nil)
	local sentBefore = #shim.sent
	hook.Run("PlayerSay", me, "!report", false)
	eq(#shim.sent, sentBefore)
	Flute.config.reports = true
	Flute.account.bind()
	shim.advance(2)
	shim.console_run("report", "bob", me)
	eq(reportMenu().page, "report.76561198000000002")
end)
