local json, P = Flute.json, Flute.players

local M = { enabled = false, version = nil, cache = {} }

local CHUNK = 60000

local function index(item, out)
	if type(item) ~= "table" or type(item.id) ~= "string" then return end
	out[item.id] = item
	if type(item.items) == "table" then
		for _, child in ipairs(item.items) do index(child, out) end
	end
end

function M.update(enabled, version)
	if version ~= M.version then M.cache = {} end
	M.version = version
	if M.enabled and not enabled then
		net.Start("flute_menu_close")
		net.Broadcast()
	end
	M.enabled = enabled
end

function M.drop(sid)
	if sid then M.cache[sid] = nil else M.cache = {} end
end

local function send(ply, root, page)
	local packed = util.Compress(json.encode({ root = root, page = page }))
	if not packed then return end
	local total = math.ceil(#packed / CHUNK)
	for i = 1, total do
		local part = packed:sub((i - 1) * CHUNK + 1, i * CHUNK)
		net.Start("flute_menu")
		net.WriteUInt(i, 8)
		net.WriteUInt(total, 8)
		net.WriteUInt(#part, 16)
		net.WriteData(part, #part)
		net.Send(ply)
	end
end

M.send = send

local function fetch(ply, sid, callback)
	local entry = M.cache[sid]
	if entry and entry.version == M.version and entry.lang == P.lang(ply) then return callback(entry) end
	local path = "/menu?identity=" .. Flute.http.encode("steam:" .. sid)
		.. "&locale=" .. Flute.http.encode(ply.FluteLocale or P.lang(ply))
		.. "&name=" .. Flute.http.encode(ply:Nick())
	Flute.http.request({ method = "GET", path = path }, function(result)
		if not IsValid(ply) then return end
		local data = result.ok and type(result.data) == "table" and result.data
		if not data then
			if result.code == "feature_disabled" then return P.tell(ply, "menu_disabled") end
			return P.tell(ply, "site_down")
		end
		if not data.enabled or type(data.root) ~= "table" then return P.tell(ply, "menu_disabled") end
		local fresh = { version = M.version, lang = P.lang(ply), root = data.root, items = {} }
		index(data.root, fresh.items)
		M.cache[sid] = fresh
		callback(fresh)
	end)
end

function M.open(ply, page)
	if not Flute.config.menu or not M.enabled then return P.tell(ply, "menu_disabled") end
	local sid = P.steamid(ply)
	if not sid then return P.tell(ply, "steam_pending") end
	if P.cooldown(ply, "menu", 1) then return end
	fetch(ply, sid, function(entry) send(ply, entry.root, page) end)
end

local function confirm(ply, id, text)
	net.Start("flute_menu_confirm")
	net.WriteString(id)
	net.WriteString(text or "")
	net.Send(ply)
end

local function answer(ply, sid, id, page, result)
	local data = result.ok and type(result.data) == "table" and result.data
	if not data then
		if result.code == "unknown_menu_item" then
			M.drop(sid)
			return M.open(ply, page)
		end
		if result.code == "feature_disabled" then return P.tell(ply, "menu_disabled") end
		local reason = type(result.details) == "table" and result.details.reason
		if type(reason) == "string" then return P.say(ply, reason) end
		if result.code and result.message then return P.say(ply, result.message) end
		return P.tell(ply, "site_down")
	end
	if data.result == "confirm" then
		return confirm(ply, id, type(data.confirm) == "table" and data.confirm.text or nil)
	end
	if type(data.message) == "string" and data.message ~= "" then P.say(ply, data.message) end
	if type(data.notify) == "table" then P.notify(ply, data.notify.title, data.notify.text) end
	if type(data.open_url) == "table" and type(data.open_url.url) == "string" then
		P.say(ply, data.open_url.url)
		Flute.account.showUrl(ply, data.open_url.url)
	end
	if data.refresh then
		M.drop(sid)
		ply.FluteCooldown.menu = nil
		M.open(ply, page)
	end
	if data.result == "ok" then Flute.sync.soon(1) end
end

net.Receive("flute_menu_click", function(_, ply)
	local id = net.ReadString()
	local confirmed = net.ReadBool()
	local value = net.ReadBool()
	local page = net.ReadString()
	local sid = P.steamid(ply)
	if not sid or P.cooldown(ply, "click", 0.5) then return end
	if id:sub(1, 7) == "report." then return Flute.reports.pick(ply, sid, id) end
	local entry = M.cache[sid]
	local item = entry and entry.items[id]
	if not item or (item.type ~= "button" and item.type ~= "toggle") or item.disabled == true then return end
	local payload = { request_id = Flute.http.randomId() }
	if confirmed then payload.confirmed = true end
	if item.type == "toggle" then payload.value = value end
	local body = { identity = P.identity(sid), item_id = id, payload = payload }
	Flute.http.request({ method = "POST", path = "/menu/action", body = body }, function(result)
		if IsValid(ply) then answer(ply, sid, id, page ~= "" and page or nil, result) end
	end)
end)

net.Receive("flute_hello", function(_, ply)
	local locale = net.ReadString():match("^[%w%-_]+$")
	if not locale then return end
	ply.FluteLocale = locale:sub(1, 8)
	ply.FluteLang = Flute.lang.normalize(locale)
end)

return M
