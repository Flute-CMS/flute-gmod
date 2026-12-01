local function reply(ply, text)
	if IsValid(ply) then ply:PrintMessage(HUD_PRINTCONSOLE, text) else print(text) end
end

local function allowed(ply)
	if not IsValid(ply) or ply:IsSuperAdmin() then return true end
	reply(ply, "This command is for server admins.")
	return false
end

local function words(s)
	local out = {}
	for w in tostring(s or ""):gmatch("%S+") do out[#out + 1] = w end
	return out
end

concommand.Add("flute_setup", function(ply, _, _, argStr)
	-- Console or RCON only: an in-game admin could point the addon at a site and token of their own and run console commands through it.
	if IsValid(ply) then return reply(ply, "flute_setup runs only in the server console or over RCON.") end
	local w = words(argStr)
	local url, token = w[1], w[2]
	if not url or not token then
		return reply(ply, 'Usage: flute_setup "https://your-site.example" flute_srv_… (keep the quotes: the console cuts an unquoted // )')
	end
	url = url:gsub('^"', ""):gsub('"$', ""):gsub("/+$", "")
	token = token:gsub('^"', ""):gsub('"$', "")
	if not url:find("://", 1, true) then url = "https://" .. url end
	local problem = Flute.settings.urlProblem(url)
	if problem then return reply(ply, "Not saved: " .. problem) end
	if not token:match("^flute_srv_%x+$") then return reply(ply, "The token must start with flute_srv_ (Admin → Servers → server → GameLink)") end
	Flute.config.url = url
	Flute.config.token = token
	Flute.settings.save()
	reply(ply, "Saved. Connecting to " .. url .. "…")
	Flute.sync.run(function(ok, err)
		if ok then
			reply(ply, "Connected to " .. url .. " (server #" .. tostring(Flute.sync.serverId) .. ")")
		else
			reply(ply, "Not connected: " .. tostring(err))
		end
	end)
end)

concommand.Add("flute_status", function(ply)
	if not allowed(ply) then return end
	local cfg, s = Flute.config, Flute.sync
	local lines = {
		"FluteGModConnect " .. Flute.VERSION,
		"Site: " .. (cfg.url ~= "" and cfg.url or "not configured"),
		"Token: " .. (cfg.token ~= "" and (cfg.token:sub(1, 16) .. "…") or "not set"),
		"Token sent: never (key id and signature)"
			.. (Flute.http.verified ~= nil and (", answers verified: " .. (Flute.http.verified and "yes" or "no")) or ""),
		"Last sync: " .. (s.lastOk and ((os.time() - s.lastOk) .. " s ago, server #" .. tostring(s.serverId)) or "never"),
		"Last error: " .. tostring(s.lastError or "none"),
		"Queued: " .. #Flute.state.acks .. " acks, " .. #Flute.state.events .. " events",
		"Actions: " .. table.concat(Flute.actions.available(), ", "),
		"Groups via " .. Flute.groups.backend().name .. ", managed: " .. table.concat(cfg.managed_groups, ", "),
		"Menu: " .. (cfg.menu and (Flute.menu.enabled and "on" or "off on the site") or "off in config"),
	}
	for _, line in ipairs(lines) do reply(ply, line) end
end)

concommand.Add("flute_sync", function(ply)
	if not allowed(ply) then return end
	Flute.sync.run(function(ok, err) reply(ply, ok and "Synced." or ("Sync failed: " .. tostring(err))) end)
end)

concommand.Add("flute_reload", function(ply)
	if not allowed(ply) then return end
	Flute.settings.load()
	Flute.account.bind()
	reply(ply, "Reloaded data/flute/config.json")
end)
