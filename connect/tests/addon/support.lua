SHIM_DATA = ROOT .. "/.tmp/addon-data"
os.execute("rm -rf '" .. SHIM_DATA .. "'")
local shim = dofile(ROOT .. "/tests/shim/gmod.lua")

local TOKEN = "flute_srv_" .. string.rep("ab", 24)
file.CreateDir("flute")
file.Write("flute/config.json", '{"url":"https://site.test/forum","token":"' .. TOKEN .. '","allow_raw":true}')
shim.load()
hook.Run("InitPostEntity")

local json, sign = Flute.json, Flute.core.sign
local S = { shim = shim, json = json, calls = {}, signAnswers = true }

-- handler(method, path, body) -> status, data | { errors = {...} } | raw string
function S.site(handler)
	shim.http = function(req)
		local path = req.url:gsub("^https://site.test/forum/api/v1/link", "")
		local body = req.body and json.decode(req.body) or nil
		S.calls[#S.calls + 1] = { method = req.method, path = path, body = body, headers = req.headers, raw = req.body }
		local status, data, headers = handler(req.method, path, body, req)
		local text
		if type(data) == "string" then
			text = data
		elseif type(data) == "table" and data.errors then
			text = json.encode({ data = false, meta = {}, errors = data.errors }):gsub('"data":false', '"data":null')
		else
			text = json.encode({ data = data or {}, meta = {}, errors = json.array() })
		end
		local nonce = req.headers["X-Flute-Nonce"]
		if nonce and S.signAnswers and type(data) ~= "string" then
			text = json.encode({ signed = text, signature = sign.response(sign.key(TOKEN), nonce, status, text) })
		end
		timer.Simple(0, function() req.success(status, text, headers or {}) end)
		return true
	end
end

function S.syncData(commands)
	return { server_id = 7, next_sync = 5, commands = commands or json.array(), menu_enabled = true, menu_version = "v1" }
end

function S.lastCall(path)
	for i = #S.calls, 1, -1 do
		if S.calls[i].path == path then return S.calls[i] end
	end
end

function S.ackFor(id)
	for i = #S.calls, 1, -1 do
		local c = S.calls[i]
		for _, a in ipairs(c.path == "/sync" and c.body.acks or {}) do
			if a.id == id then return a end
		end
	end
end

function S.reset()
	S.calls = {}
	shim.console, shim.broadcasts, shim.kicks, shim.sent, shim.players = {}, {}, {}, {}, {}
	Flute.state.journal, Flute.state.pending = {}, {}
	Flute.state.acks, Flute.state.events = json.array(), json.array()
	Flute.state.groups, Flute.state.bans, Flute.state.comms = {}, {}, {}
	Flute.sync.busy = false
	Flute.sync.failures = 0
	Flute.stats.open, Flute.stats.spans, Flute.stats.run = {}, {}, "run1"
	Flute.events.awaitsFirstBlood = false
	Flute.reports.chat, Flute.reports.sent = {}, {}
	shim.timers["flute.stats"].at = shim.clock + 60
	Flute.http.verified = nil
	S.signAnswers = true
end

-- deliver commands in one sync, then let the next sync carry the acks
function S.deliver(commands, seconds)
	local sent = false
	S.site(function(_, path)
		if path == "/sync" and not sent then
			sent = true
			return 200, S.syncData(commands)
		end
		return 200, S.syncData()
	end)
	Flute.sync.run()
	shim.advance(seconds or 3)
end

function S.cmd(id, action, args, player, extra)
	local c = { id = id, claim_token = "t" .. id, kind = action == "raw" and "raw" or "action", action = action ~= "raw" and action or nil,
		command = action == "raw" and args or nil, args = action ~= "raw" and (args or {}) or {}, require_online = false, delay = 0, attempt = 1 }
	if player then c.player = { identity = { type = "steam", value = player.sid }, name = player.name } end
	for k, v in pairs(extra or {}) do c[k] = v end
	return c
end

S.TOKEN = TOKEN
return S
