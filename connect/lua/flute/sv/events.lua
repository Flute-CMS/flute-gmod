local M = { joinedAt = {}, awaitsFirstBlood = false }

function M.push(kind, sid, name, data)
	Flute.store.pushEvent({
		type = kind,
		id = Flute.store.nextId("g"),
		at = os.time(),
		identity = sid and Flute.players.identity(sid) or nil,
		name = name,
		data = data or {},
	})
	Flute.sync.soon(2)
end

local HITGROUPS = {}

local function hitgroupName(victim)
	if next(HITGROUPS) == nil and HITGROUP_HEAD then
		HITGROUPS[HITGROUP_HEAD] = "head"
		HITGROUPS[HITGROUP_CHEST] = "chest"
		HITGROUPS[HITGROUP_STOMACH] = "stomach"
		HITGROUPS[HITGROUP_LEFTARM] = "left_arm"
		HITGROUPS[HITGROUP_RIGHTARM] = "right_arm"
		HITGROUPS[HITGROUP_LEFTLEG] = "left_leg"
		HITGROUPS[HITGROUP_RIGHTLEG] = "right_leg"
	end
	return HITGROUPS[victim:LastHitGroup()]
end

function M.joined(ply, sid)
	M.joinedAt[sid] = os.time()
	M.push("player.join", sid, ply:Nick(), {})
	Flute.groups.onJoin(ply, sid)
	Flute.sync.soon(1)
end

hook.Add("PlayerInitialSpawn", "flute.join", function(ply)
	if ply:IsBot() then return end
	local name = "flute.auth." .. ply:EntIndex()
	timer.Create(name, 1, 60, function()
		if not IsValid(ply) then return timer.Remove(name) end
		local sid = Flute.players.steamid(ply)
		if sid then
			timer.Remove(name)
			M.joined(ply, sid)
		end
	end)
end)

gameevent.Listen("player_disconnect")
hook.Add("player_disconnect", "flute.quit", function(data)
	if data.bot == 1 or type(data.networkid) ~= "string" then return end
	local sid = util.SteamIDTo64(data.networkid)
	local since = M.joinedAt[sid]
	if not since then return end
	M.joinedAt[sid] = nil
	Flute.stats.cut(sid)
	M.push("player.quit", sid, data.name, { seconds = os.time() - since, reason = data.reason })
end)

hook.Add("PlayerDeath", "flute.death", function(victim, inflictor, attacker)
	if not Flute.config.report_deaths then return end
	local sid = Flute.players.steamid(victim)
	if not sid then return end
	local data = { weapon = "", headshot = false }
	local hitgroup = hitgroupName(victim)
	if hitgroup then
		data.hitgroup = hitgroup
		data.headshot = hitgroup == "head"
	end
	if IsValid(attacker) and attacker:IsPlayer() and attacker ~= victim then
		local asid = Flute.players.steamid(attacker)
		if asid then data.attacker = Flute.players.identity(asid) end
		if M.awaitsFirstBlood and Flute.stats.live() then
			M.awaitsFirstBlood = false
			if asid then data.tags = Flute.json.array({ "first_blood" }) end
		end
		data.attacker_name = attacker:Nick()
		local weapon = attacker:GetActiveWeapon()
		if IsValid(weapon) then data.weapon = weapon:GetClass() end
	end
	if data.weapon == "" and IsValid(inflictor) and inflictor ~= attacker then data.weapon = inflictor:GetClass() end
	M.push("player.death", sid, victim:Nick(), data)
end)

hook.Add("TTTBeginRound", "flute.round", function() M.awaitsFirstBlood = true end)

hook.Add("TTTEndRound", "flute.round", function(result)
	if not Flute.config.report_rounds then return end
	local data = { scores = {}, map = game.GetMap() }
	if isstring(result) then
		data.winner = result:sub(1, 16)
	elseif result == WIN_TRAITOR then
		data.winner = "traitors"
	elseif result == WIN_INNOCENT then
		data.winner = "innocents"
	elseif result == WIN_TIMELIMIT then
		data.winner = "innocents"
		data.reason = "timelimit"
	else
		data.winner = tostring(result)
	end
	M.push("round.end", nil, nil, data)
end)

return M
