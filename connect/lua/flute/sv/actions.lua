local json = Flute.json

local M = { handlers = {}, checks = {} }

function M.register(name, handler, available)
	M.handlers[name] = handler
	M.checks[name] = available
end

function M.get(name)
	local handler = M.handlers[name]
	local check = M.checks[name]
	if not handler or (check and not check()) then return nil end
	return handler
end

function M.available()
	local list = json.array()
	if Flute.config.allow_raw then list[1] = "raw" end
	local names = {}
	for name in pairs(M.handlers) do
		if M.get(name) then names[#names + 1] = name end
	end
	table.sort(names)
	for _, name in ipairs(names) do list[#list + 1] = name end
	return list
end

local function text(v, limit)
	if type(v) ~= "string" or v == "" then return nil end
	return v:sub(1, limit or 1000)
end

M.register("player.kick", function(ctx)
	if not ctx.sid then return ctx.finish("failed", "invalid_args") end
	local ply = ctx.ply or player.GetBySteamID64(ctx.sid)
	if IsValid(ply) then ply:Kick(Flute.core.args.clean(ctx.args.reason, 128) or "") end
	ctx.finish("done")
end)

M.register("message.player", function(ctx)
	local msg = text(ctx.args.text)
	if not msg or not ctx.sid then return ctx.finish("failed", "invalid_args") end
	if not ctx.ply then return ctx.offline() end
	Flute.players.say(ctx.ply, msg)
	ctx.finish("done")
end)

M.register("message.broadcast", function(ctx)
	local msg = text(ctx.args.text)
	if not msg then return ctx.finish("failed", "invalid_args") end
	PrintMessage(HUD_PRINTTALK, Flute.config.chat_prefix .. msg)
	ctx.finish("done")
end)

M.register("message.title", function(ctx)
	local title = text(ctx.args.title, 200)
	if not title or not ctx.sid then return ctx.finish("failed", "invalid_args") end
	if not ctx.ply then return ctx.offline() end
	net.Start("flute_title")
	net.WriteString(title)
	net.WriteString(text(ctx.args.subtitle, 200) or "")
	net.WriteFloat(math.min(math.max(tonumber(ctx.args.stay) or 5, 1), 30))
	net.Send(ctx.ply)
	ctx.finish("done")
end)

M.register("notify.player", function(ctx)
	local title, body = text(ctx.args.title, 200), text(ctx.args.text)
	if not (title or body) or not ctx.sid then return ctx.finish("failed", "invalid_args") end
	if not ctx.ply then return ctx.offline() end
	Flute.players.notify(ctx.ply, title, body)
	ctx.finish("done")
end)

M.register("menu.refresh", function(ctx)
	Flute.menu.drop(ctx.sid)
	ctx.finish("done")
end, function() return Flute.config.menu end)

return M
