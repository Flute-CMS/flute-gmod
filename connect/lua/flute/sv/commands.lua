local queue, args = Flute.core.queue, Flute.core.args

local M = {}

function M.finish(cmd, status, reason, retryIn)
	local st = Flute.state
	if status == "done" then st.journal[tostring(cmd.id)] = os.time() end
	Flute.store.pushAck(queue.ack(cmd, status, reason, retryIn))
	if Flute.config.debug or status == "failed" then
		Flute.log("Command #" .. tostring(cmd.id) .. " " .. tostring(cmd.action or "raw") .. ": " .. status .. (reason and (" (" .. reason .. ")") or ""))
	end
	Flute.sync.soon(1)
end

local function runRaw(cmd, finish)
	if not Flute.config.allow_raw then return finish("failed", "unsupported_action") end
	local list = args.split(cmd.command)
	if not list then return finish("failed", "invalid_args") end
	local rule = args.blocked(list, args.ALWAYS_BLOCKED) or args.blocked(list, Flute.config.blocked_commands)
	if rule then
		Flute.warn("Console command from the site refused by the blocklist (" .. rule .. "): " .. tostring(cmd.command))
		return finish("failed", "invalid_args")
	end
	RunConsoleCommand(unpack(list))
	finish("done")
end

function M.execute(cmd)
	local finished = false
	local function finish(status, reason, retryIn)
		if finished then return end
		finished = true
		M.finish(cmd, status, reason, retryIn)
	end
	if cmd.kind == "raw" then
		local ok, err = pcall(runRaw, cmd, finish)
		if not ok then finish("failed", "error: " .. tostring(err):sub(1, 200)) end
		return
	end
	local action = Flute.actions.get(cmd.action)
	if cmd.kind ~= "action" or not action then return finish("failed", "unsupported_action") end
	local identity = type(cmd.player) == "table" and cmd.player.identity or nil
	local sid = type(identity) == "table" and identity.type == "steam" and identity.value or nil
	local ply = Flute.players.find(identity)
	if cmd.require_online and identity and not ply then return finish("deferred", "player_offline") end
	local ctx = {
		cmd = cmd,
		args = type(cmd.args) == "table" and cmd.args or {},
		ply = ply,
		sid = sid,
		name = type(cmd.player) == "table" and cmd.player.name or nil,
		finish = finish,
	}
	function ctx.offline()
		finish("deferred", "player_offline", (not cmd.require_online) and 60 or nil)
	end
	local ok, err = pcall(action, ctx)
	if not ok then
		Flute.warn("Action " .. tostring(cmd.action) .. " failed: " .. tostring(err))
		finish("failed", "error: " .. tostring(err):sub(1, 200))
	end
end

local function arm(id)
	local entry = Flute.state.pending[id]
	if not entry then return end
	timer.Create("flute.cmd." .. id, math.max(0, entry.runAt - os.time()), 1, function()
		local p = Flute.state.pending[id]
		if not p then return end
		Flute.state.pending[id] = nil
		Flute.store.save()
		if queue.triage(p.cmd, Flute.state.journal, Flute.state.pending, os.time()) == "expired" then
			return M.finish(p.cmd, "failed", "expired")
		end
		M.execute(p.cmd)
	end)
end

function M.receive(list)
	local st, now = Flute.state, os.time()
	for _, cmd in ipairs(list) do
		if type(cmd) == "table" and cmd.id ~= nil then
			local id = tostring(cmd.id)
			local verdict = queue.triage(cmd, st.journal, st.pending, now)
			if verdict == "duplicate" then
				M.finish(cmd, "done")
			elseif verdict == "pending" then
				st.pending[id].cmd.claim_token = cmd.claim_token
				Flute.store.save()
			elseif verdict == "expired" then
				M.finish(cmd, "failed", "expired")
			elseif verdict == "delay" then
				st.pending[id] = { cmd = cmd, runAt = now + math.floor(tonumber(cmd.delay)) }
				Flute.store.save()
				arm(id)
			else
				M.execute(cmd)
			end
		end
	end
end

function M.restore()
	for id in pairs(Flute.state.pending) do arm(id) end
end

return M
