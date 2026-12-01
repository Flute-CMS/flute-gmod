local json = Flute.json
local queue = Flute.core.queue

local PATH = "flute/state.json"
local MAX_EVENTS = 1000

local M = {}

local function fresh()
	return {
		journal = {},
		pending = {},
		acks = json.array(),
		events = json.array(),
		groups = {},
		bans = {},
		comms = {},
		seq = 0,
	}
end

function M.load()
	local st = fresh()
	local raw = file.Read(PATH, "DATA")
	if raw and raw ~= "" then
		local saved = json.decode(raw)
		if type(saved) == "table" then
			for k, v in pairs(saved) do
				if type(v) == type(st[k]) then st[k] = v end
			end
		else
			Flute.warn("data/" .. PATH .. " is damaged; starting with an empty state")
		end
	end
	json.array(st.acks)
	json.array(st.events)
	queue.prune(st.journal, os.time())
	Flute.state = st
	return st
end

function M.saveNow()
	timer.Remove("flute.save")
	file.CreateDir("flute")
	file.Write(PATH, json.encode(Flute.state))
end

function M.save()
	if not timer.Exists("flute.save") then timer.Create("flute.save", 1, 1, M.saveNow) end
end

function M.nextId(prefix)
	local st = Flute.state
	st.seq = st.seq + 1
	M.save()
	return prefix .. string.format("%.0f", st.seq)
end

function M.pushAck(ack)
	local acks = Flute.state.acks
	acks[#acks + 1] = ack
	M.save()
end

function M.pushEvent(event)
	local events = Flute.state.events
	events[#events + 1] = event
	while #events > MAX_EVENTS do table.remove(events, 1) end
	M.save()
end

function M.take(list, n)
	local out = json.array()
	for i = 1, math.min(n, #list) do out[i] = list[i] end
	return out
end

function M.drop(list, n)
	for _ = 1, math.min(n, #list) do table.remove(list, 1) end
	M.save()
end

return M
