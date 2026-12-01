local echo, clean = Flute.core.echo, Flute.core.args.clean

local M = { echo = echo.new(), fadminReady = false }

local function hasULib()
	return ULib ~= nil and ULib.addBan ~= nil and ULib.unban ~= nil
end

local function str(v, limit)
	if type(v) ~= "string" then return nil end
	return v:sub(1, limit or 255)
end

local function expiresAt(duration)
	duration = math.max(math.floor(tonumber(duration) or 0), 0)
	if duration == 0 then return 0 end
	return os.time() + duration
end

local function active(entry)
	return entry and (entry.expires == 0 or entry.expires > os.time())
end

local function banMessage(lang, ban)
	local reason = ban.reason or ""
	if ban.expires == 0 then return Flute.lang.get(lang, "banned", { reason = reason }) end
	return Flute.lang.get(lang, "banned_until", { reason = reason, time = os.date("%Y-%m-%d %H:%M", ban.expires) })
end

local function kick(sid, message)
	local ply = player.GetBySteamID64(sid)
	if IsValid(ply) then ply:Kick(message) end
	game.KickID(util.SteamIDFrom64(sid), message)
end

local function banApply(ctx)
	local a = ctx.args
	if not ctx.sid or tonumber(a.duration or 0) == nil then return ctx.finish("failed", "invalid_args") end
	local reason = clean(a.reason, 128) or ""
	local admin = clean(a.admin, 64) or "Flute"
	local ban = { expires = expiresAt(a.duration), reason = reason, ref = str(a.ref, 64), admin = admin }
	if hasULib() and a.record ~= "site" then
		local minutes = ban.expires == 0 and 0 or math.ceil(math.max(math.floor(tonumber(a.duration)), 1) / 60)
		echo.remember(M.echo, ctx.sid, "ban", "issued", ban.ref, os.time())
		local ok, err = pcall(ULib.addBan, util.SteamIDFrom64(ctx.sid), minutes, reason, clean(ctx.name, 64), admin)
		if not ok then return ctx.finish("failed", "error: " .. tostring(err):sub(1, 200)) end
		return ctx.finish("done")
	end
	Flute.state.bans[ctx.sid] = ban
	Flute.store.save()
	kick(ctx.sid, banMessage(Flute.players.lang(ctx.ply), ban))
	ctx.finish("done")
end

local function banLift(ctx)
	if not ctx.sid then return ctx.finish("failed", "invalid_args") end
	Flute.state.bans[ctx.sid] = nil
	Flute.store.save()
	local steam32 = util.SteamIDFrom64(ctx.sid)
	if hasULib() then
		echo.remember(M.echo, ctx.sid, "ban", "lifted", str(ctx.args.ref, 64), os.time())
		local ok, err = pcall(ULib.unban, steam32, clean(ctx.args.admin, 64) or "Flute")
		if not ok then return ctx.finish("failed", "error: " .. tostring(err):sub(1, 200)) end
	end
	ctx.finish("done")
end

local function commsBlock(kind, ctx)
	local a = ctx.args
	if not ctx.sid or tonumber(a.duration or 0) == nil then return ctx.finish("failed", "invalid_args") end
	local st = Flute.state.comms
	st[ctx.sid] = st[ctx.sid] or {}
	st[ctx.sid][kind] = { expires = expiresAt(a.duration), reason = str(a.reason) or "", ref = str(a.ref, 64) }
	Flute.store.save()
	if ctx.ply then Flute.players.tell(ctx.ply, kind == "gag" and "gagged" or "muted", { reason = st[ctx.sid][kind].reason }) end
	ctx.finish("done")
end

local function commsUnblock(ctx)
	local kind = ctx.args.type
	if not ctx.sid or (kind ~= "gag" and kind ~= "mute" and kind ~= "all") then return ctx.finish("failed", "invalid_args") end
	local entry = Flute.state.comms[ctx.sid]
	if entry then
		for _, k in ipairs({ "gag", "mute" }) do
			if (kind == "all" or kind == k) and entry[k] then
				entry[k] = nil
				if ctx.ply then Flute.players.tell(ctx.ply, k == "gag" and "gag_lifted" or "mute_lifted") end
			end
		end
		if not entry.gag and not entry.mute then Flute.state.comms[ctx.sid] = nil end
		Flute.store.save()
	end
	ctx.finish("done")
end

Flute.actions.register("ban.apply", banApply)
Flute.actions.register("ban.lift", banLift)
Flute.actions.register("comms.gag", function(ctx) commsBlock("gag", ctx) end)
Flute.actions.register("comms.mute", function(ctx) commsBlock("mute", ctx) end)
Flute.actions.register("comms.unblock", commsUnblock)

function M.blocked(ply, kind)
	local sid = Flute.players.steamid(ply)
	local entry = sid and Flute.state.comms[sid]
	if not entry or not entry[kind] then return nil end
	if active(entry[kind]) then return entry[kind] end
	entry[kind] = nil
	Flute.store.save()
	return nil
end

hook.Add("CheckPassword", "flute.bans", function(sid)
	local ban = Flute.state.bans[sid]
	if not ban then return end
	if active(ban) then return false, banMessage(Flute.config.language, ban) end
	Flute.state.bans[sid] = nil
	Flute.store.save()
end)

hook.Add("PlayerCanHearPlayersVoice", "flute.mute", function(_, talker)
	if M.blocked(talker, "mute") then return false, false end
end)

local function adminIdentity(value)
	if type(value) == "string" then
		local steam32 = value:match("(STEAM_%d:%d:%d+)")
		if steam32 then return Flute.players.identity(util.SteamIDTo64(steam32)) end
		return nil
	end
	local sid = IsValid(value) and value:IsPlayer() and Flute.players.steamid(value)
	return sid and Flute.players.identity(sid) or nil
end

local function nameOf(value)
	if type(value) == "string" then return str(value, 64) end
	if IsValid(value) and value:IsPlayer() then return value:Nick() end
	return nil
end

local function report(kind, steam32, data)
	local sid = util.SteamIDTo64(steam32 or "")
	if not sid or sid == "0" then return end
	local hit, ref = echo.match(M.echo, sid, "ban", kind == "ban.issued" and "issued" or "lifted", os.time())
	if hit and not ref then return end
	data.ref = ref
	local ply = player.GetBySteamID64(sid)
	Flute.events.push(kind, sid, IsValid(ply) and ply:Nick() or nil, data)
end

hook.Add("ULibPlayerBanned", "flute.bans", function(steamid, ban)
	ban = ban or {}
	local unban = tonumber(ban.unban) or 0
	local adminName = ban.modified_admin or ban.admin
	report("ban.issued", steamid, {
		reason = ban.reason or "",
		duration = unban == 0 and 0 or math.max(unban - os.time(), 1),
		admin = adminIdentity(adminName),
		admin_name = str(adminName, 64),
		source = "ulx",
	})
end)

hook.Add("ULibPlayerUnBanned", "flute.bans", function(steamid, admin)
	report("ban.lifted", steamid, {
		admin = adminIdentity(admin),
		admin_name = nameOf(admin),
		source = "ulx",
	})
end)

hook.Add("DarkRPDBInitialized", "flute.fadmin", function()
	timer.Simple(1, function() M.fadminReady = true end)
end)

hook.Add("FAdmin_StoreBan", "flute.bans", function(steamid, _, minutes, reason, adminName, adminSteam)
	if not M.fadminReady then return end
	minutes = tonumber(minutes) or 0
	report("ban.issued", steamid, {
		reason = str(reason) or "",
		duration = math.floor(minutes * 60),
		admin = adminIdentity(adminSteam),
		admin_name = str(adminName, 64),
		source = "fadmin",
	})
end)

hook.Add("FAdmin_UnBan", "flute.bans", function(admin, steamid)
	if not M.fadminReady then return end
	report("ban.lifted", steamid, { admin = adminIdentity(admin), admin_name = nameOf(admin), source = "fadmin" })
end)

return M
