local json = Flute.json

local M = { busy = false, failures = 0, lastOk = nil, lastError = "not synced yet", serverId = nil, maintenance = false }

local MENU_CAPS = {
	images = true, descriptions = true, html = false, qr = false, colors = false, input = false,
	max_items_per_page = 50, max_title_len = 64,
}

local function playersList()
	local list = json.array()
	for _, ply in ipairs(player.GetHumans()) do
		local sid = Flute.players.steamid(ply)
		if sid then
			local entry = {
				identity = Flute.players.identity(sid),
				name = ply:Nick(),
				ping = ply:Ping(),
				groups = json.array({ ply:GetUserGroup() }),
				stats = { kills = ply:Frags(), deaths = ply:Deaths(), connected_seconds = math.floor(ply:TimeConnected()) },
			}
			local owner = ply.OwnerSteamID64 and ply:OwnerSteamID64()
			if owner and owner ~= sid and owner ~= "0" then entry.extra = { flutegmod = { owner_steamid64 = owner } } end
			list[#list + 1] = entry
		end
	end
	return list
end

local function capabilities()
	local caps = { actions = Flute.actions.available(), link = true }
	local groups = Flute.groups.list()
	if groups then caps.groups = groups end
	if Flute.config.menu then caps.menu = MENU_CAPS end
	return caps
end

local function body(acks, events)
	return {
		platform = {
			game = "gmod",
			software = "Garry's Mod " .. tostring(VERSIONSTR or VERSION or "") .. " / " .. engine.ActiveGamemode(),
			plugin = "FluteGModConnect/" .. Flute.VERSION,
			auth_mode = "online",
			capabilities = capabilities(),
		},
		full = true,
		uptime = math.floor(RealTime()),
		max_players = game.MaxPlayers(),
		metrics = {
			map = game.GetMap(),
			hostname = GetHostName(),
			gamemode = engine.ActiveGamemode(),
			tickrate = math.floor(1 / engine.TickInterval() + 0.5),
			version = tostring(VERSIONSTR or VERSION or ""),
		},
		players = playersList(),
		acks = acks,
		events = events,
	}
end

function M.schedule(delay)
	timer.Create("flute.sync", math.max(delay, 0.1), 1, M.run)
end

function M.soon(delay)
	if M.busy then
		M.again = true
		return
	end
	local left = timer.Exists("flute.sync") and timer.TimeLeft("flute.sync")
	if not left or left > delay then M.schedule(delay) end
end

local function backoff(result)
	M.failures = M.failures + 1
	if result.status == 429 then return result.retryAfter or 60 end
	if result.status == 401 or result.failure == "token_rejected" then return 60 end
	if result.status >= 400 and result.status < 500 then return 60 end
	return math.min(300, 5 * 2 ^ math.min(M.failures - 1, 6))
end

local function onSuccess(data, ackCount, eventCount)
	local st = Flute.state
	Flute.store.drop(st.acks, ackCount)
	Flute.store.drop(st.events, eventCount)
	if M.failures > 0 then Flute.log("Connected to the site again") end
	M.failures = 0
	M.lastOk = os.time()
	M.lastError = nil
	M.serverId = data.server_id
	M.maintenance = data.maintenance == true
	if type(data.events) == "table" and type(data.events.rejected) == "table" and #data.events.rejected > 0 then
		Flute.warn("The site refused " .. #data.events.rejected .. " event(s): " .. json.encode(data.events.rejected))
	end
	Flute.menu.update(data.menu_enabled == true, data.menu_version)
	if type(data.commands) == "table" then Flute.commands.receive(data.commands) end
	local delay = math.min(math.max(tonumber(data.next_sync) or 30, 2), 120)
	if #st.acks > 0 or #st.events > 0 then delay = 1 end
	return delay
end

function M.run(done)
	if not Flute.settings.configured() then
		M.lastError = Flute.settings.problem()
		M.schedule(30)
		if done then done(false, M.lastError) end
		return
	end
	if M.busy then
		M.again = true
		if done then done(false, "a sync is already running") end
		return
	end
	M.busy = true
	M.again = false
	local st = Flute.state
	local acks, events = Flute.store.take(st.acks, 100), Flute.store.take(st.events, 100)
	Flute.http.request({ method = "POST", path = "/sync", body = body(acks, events) }, function(result)
		M.busy = false
		local delay, ok
		if result.ok and type(result.data) == "table" then
			local value
			ok, value = pcall(onSuccess, result.data, #acks, #events)
			if ok then
				delay = value
			else
				M.lastError = "error while handling the answer: " .. tostring(value)
				Flute.warn(M.lastError)
				delay = 30
			end
		else
			M.lastError = Flute.http.describe(result)
			delay = backoff(result)
			if M.failures == 1 or M.failures % 10 == 0 then
				Flute.warn("Sync failed: " .. M.lastError .. "; next try in " .. delay .. " s")
			end
		end
		if M.again then delay = math.min(delay, 1) end
		M.schedule(delay)
		if done then done(ok == true, M.lastError) end
	end)
end

return M
