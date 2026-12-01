local P = Flute.players

local M = { handlers = {} }

local function steamOrTell(ply)
	local sid = P.steamid(ply)
	if not sid then P.tell(ply, "steam_pending") end
	return sid
end

local function siteError(ply, result, known)
	local key = known and result.code and known[result.code]
	if key then return P.tell(ply, key) end
	if result.code == "too_many_requests" then return P.tell(ply, "too_fast") end
	if result.code and result.message then return P.say(ply, result.message) end
	P.tell(ply, "site_down")
end

function M.showUrl(ply, url)
	P.openUrl(ply, url)
	ply:PrintMessage(HUD_PRINTCONSOLE, url)
end

function M.link(ply, code)
	local sid = steamOrTell(ply)
	if not sid then return end
	code = code:match("^(%S+)")
	if not code then return P.tell(ply, "link_usage") end
	if P.cooldown(ply, "account", 3) then return P.tell(ply, "too_fast") end
	local body = { identity = P.identity(sid), name = ply:Nick(), code = code:upper():sub(1, 32) }
	Flute.http.request({ method = "POST", path = "/accounts/link", body = body }, function(result)
		if not IsValid(ply) then return end
		local data = result.ok and type(result.data) == "table" and result.data
		if not data then
			return siteError(ply, result, { link_code_invalid = "link_invalid", already_linked = "link_taken", too_many_requests = "too_fast" })
		end
		if data.pending then
			if type(data.message) == "string" and data.message ~= "" then return P.say(ply, data.message) end
			return P.tell(ply, "link_pending")
		end
		P.tell(ply, "link_already_yours", { name = tostring(data.name or "") })
	end)
end

function M.login(ply)
	local sid = steamOrTell(ply)
	if not sid then return end
	if P.cooldown(ply, "account", 3) then return P.tell(ply, "too_fast") end
	Flute.http.request({ method = "POST", path = "/accounts/login-url", body = { identity = P.identity(sid) } }, function(result)
		if not IsValid(ply) then return end
		local url = result.ok and type(result.data) == "table" and result.data.url
		if type(url) ~= "string" then
			return siteError(ply, result, { login_disabled = "login_disabled", identity_unverified = "login_disabled", not_linked = "not_linked" })
		end
		P.tell(ply, "login_link", { url = url })
		M.showUrl(ply, url)
	end)
end

local function money(v)
	v = tonumber(v) or 0
	if v == math.floor(v) then return string.format("%.0f", v) end
	return string.format("%.2f", v)
end

function M.balance(ply)
	local sid = steamOrTell(ply)
	if not sid then return end
	if P.cooldown(ply, "account", 3) then return P.tell(ply, "too_fast") end
	Flute.http.request({ method = "GET", path = "/players/steam:" .. sid }, function(result)
		if not IsValid(ply) then return end
		local data = result.ok and type(result.data) == "table" and result.data
		if not data then return siteError(ply, result, { not_linked = "not_linked" }) end
		if not data.linked or data.balance == nil then return P.tell(ply, "not_linked") end
		P.tell(ply, "balance", { amount = money(data.balance), currency = tostring(data.currency or "") })
	end)
end

local function bind()
	local c = Flute.config.commands
	M.handlers = {}
	M.handlers[c.link:lower()] = M.link
	M.handlers[c.login:lower()] = M.login
	M.handlers[c.balance:lower()] = M.balance
	M.handlers[c.menu:lower()] = function(ply) Flute.menu.open(ply) end
	M.handlers[c.settings:lower()] = function(ply) Flute.menu.open(ply, "core.settings") end
	if M.reportCommand then concommand.Remove(M.reportCommand) end
	M.reportCommand = nil
	if Flute.config.reports and c.report ~= "" then
		M.handlers[c.report:lower()] = Flute.reports.open
		M.reportCommand = c.report:lower()
		concommand.Add(M.reportCommand, function(ply, _, _, argStr)
			if IsValid(ply) then Flute.reports.open(ply, argStr) end
		end)
	end
end

M.bind = bind

hook.Add("PlayerSay", "flute.chat", function(ply, text, team)
	local first = text:sub(1, 1)
	if first == "!" or first == "/" then
		local word, rest = text:sub(2):match("^(%S+)%s*(.-)%s*$")
		local handler = word and M.handlers[word:lower()]
		if handler then
			handler(ply, rest or "")
			return ""
		end
	end
	local gag = Flute.sanctions.blocked(ply, "gag")
	if gag then
		P.tell(ply, "gagged", { reason = gag.reason })
		return ""
	end
	Flute.reports.remember(ply, text, team)
end)

concommand.Add("flute_menu", function(ply, _, args)
	if IsValid(ply) then Flute.menu.open(ply, args[1]) end
end)

return M
