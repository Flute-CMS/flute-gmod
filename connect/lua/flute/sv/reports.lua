local json, P = Flute.json, Flute.players

local M = { chat = {}, sent = {} }

local CHAT_LINES = 10
local CHAT_SECONDS = 300
local MAX_LINE = 200

function M.remember(ply, text, team)
	local sid = P.steamid(ply)
	text = tostring(text or ""):match("^%s*(.-)%s*$")
	if not sid or text == "" then return end
	if #text > MAX_LINE then
		-- Back off to the start of a UTF-8 character so the cut never splits one.
		local i = MAX_LINE + 1
		while i > 1 and text:byte(i) >= 128 and text:byte(i) < 192 do i = i - 1 end
		text = text:sub(1, i - 1)
	end
	local lines = M.chat[sid] or {}
	M.chat[sid] = lines
	lines[#lines + 1] = { t = CurTime(), at = os.time(), text = text, team = team == true }
	while #lines > CHAT_LINES do table.remove(lines, 1) end
end

function M.recentChat(sid)
	local out, now = json.array(), CurTime()
	for _, line in ipairs(M.chat[sid] or {}) do
		if now - line.t <= CHAT_SECONDS then
			out[#out + 1] = { at = os.date("!%Y-%m-%dT%H:%M:%SZ", line.at), text = line.text, team = line.team }
		end
	end
	return out
end

function M.payload(target, sid, reason)
	return {
		target = P.identity(sid),
		target_name = target:Nick():sub(1, 64),
		reason = reason,
		map = game.GetMap(),
		target_stats = { kills = target:Frags(), deaths = target:Deaths() },
		recent_chat = M.recentChat(sid),
	}
end

-- nil when the report may go, otherwise the phrase key and the seconds left.
function M.limited(history, target, now, cfg)
	local same, window = cfg.report_same_target_seconds, cfg.report_window_seconds
	for i = #history, 1, -1 do
		if now - history[i].t >= math.max(same, window) then table.remove(history, i) end
	end
	local last, oldest, recent = nil, nil, 0
	for _, s in ipairs(history) do
		if s.target == target then last = s.t end
		if now - s.t < window then
			recent = recent + 1
			oldest = oldest or s.t
		end
	end
	if last and now - last < same then return "report_same", math.max(1, math.ceil(same - (now - last))) end
	if recent >= math.max(1, cfg.report_max) then return "report_many", math.max(1, math.ceil(window - (now - oldest))) end
	return nil
end

local function reasonLabel(ply, code)
	local key = "reason_" .. code
	local text = P.text(ply, key)
	return text == key and code or text
end

local function targets(sid, query)
	local list = {}
	query = query and query:lower() or ""
	for _, other in ipairs(player.GetHumans()) do
		local osid = P.steamid(other)
		if osid and osid ~= sid and (query == "" or other:Nick():lower():find(query, 1, true)) then
			list[#list + 1] = { sid = osid, name = other:Nick() }
		end
	end
	table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
	return list
end

function M.open(ply, query)
	if not Flute.config.reports then return end
	local sid = P.steamid(ply)
	if not sid then return P.tell(ply, "steam_pending") end
	if P.cooldown(ply, "menu", 1) then return end
	query = query and query:match("^%s*(.-)%s*$") or ""
	local list = targets(sid, query)
	if #list == 0 then
		if query ~= "" and #targets(sid) > 0 then return P.tell(ply, "report_no_match", { name = query }) end
		return P.tell(ply, "report_nobody")
	end
	local root = { type = "page", id = "report", label = P.text(ply, "report_who"), items = {} }
	for _, t in ipairs(list) do
		local page = { type = "page", id = "report." .. t.sid, label = t.name, description = P.text(ply, "report_why", { name = t.name }), items = {} }
		for _, code in ipairs(Flute.config.report_reasons) do
			page.items[#page.items + 1] = { type = "button", id = page.id .. "." .. code, label = reasonLabel(ply, code) }
		end
		root.items[#root.items + 1] = page
	end
	Flute.menu.send(ply, root, #list == 1 and root.items[1].id or nil)
end

function M.pick(ply, sid, id)
	local tsid, code = id:match("^report%.(%d+)%.(.+)$")
	if not Flute.config.reports or not tsid or tsid == sid or not table.HasValue(Flute.config.report_reasons, code) then return end
	local target = player.GetBySteamID64(tsid)
	if not target or not P.steamid(target) then return P.tell(ply, "report_gone") end
	local now = CurTime()
	local history = M.sent[sid] or {}
	M.sent[sid] = history
	local key, wait = M.limited(history, tsid, now, Flute.config)
	if key then return P.tell(ply, key, { seconds = wait }) end
	history[#history + 1] = { target = tsid, t = now }
	Flute.events.push("chat.report", sid, ply:Nick(), M.payload(target, tsid, code))
	net.Start("flute_menu_close")
	net.Send(ply)
	P.tell(ply, "report_sent", { name = target:Nick() })
end

gameevent.Listen("player_disconnect")
hook.Add("player_disconnect", "flute.reports", function(data)
	if type(data.networkid) == "string" then M.chat[util.SteamIDTo64(data.networkid)] = nil end
end)

return M
