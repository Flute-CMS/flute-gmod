local rules, clock, json = Flute.core.groups, Flute.core.clock, Flute.json

local M = {}

local function keys(t)
	local out = json.array()
	for k in pairs(t or {}) do out[#out + 1] = tostring(k) end
	table.sort(out)
	return out
end

local function signalCami(ply, old, new)
	if CAMI and CAMI.SignalUserGroupChanged then CAMI.SignalUserGroupChanged(ply, old, new, "flute") end
end

local BACKENDS = {
	{
		name = "ulib",
		detect = function() return ULib and ULib.ucl and ULib.ucl.addUser end,
		offline = true,
		current = function(sid, ply)
			if IsValid(ply) then return ply:GetUserGroup() end
			local user = ULib.ucl.users[util.SteamIDFrom64(sid)]
			return user and user.group or "user"
		end,
		set = function(sid, _, group)
			local id = util.SteamIDFrom64(sid)
			local user = ULib.ucl.users[id]
			return pcall(ULib.ucl.addUser, id, user and user.allow, user and user.deny, group)
		end,
		exists = function(group) return ULib.ucl.groups[group] ~= nil end,
		list = function() return keys(ULib.ucl.groups) end,
	},
	{
		name = "fadmin",
		detect = function() return FAdmin and FAdmin.Access and FAdmin.Access.PlayerSetGroup and FAdmin.Access.Groups end,
		current = function(_, ply) return ply:GetUserGroup() end,
		set = function(_, ply, group)
			local old = ply:GetUserGroup()
			FAdmin.Access.PlayerSetGroup(ply, group)
			signalCami(ply, old, group)
			return true
		end,
		exists = function(group) return FAdmin.Access.Groups[group] ~= nil end,
		list = function() return keys(FAdmin.Access.Groups) end,
	},
	{
		name = "builtin",
		detect = function() return true end,
		current = function(_, ply) return ply:GetUserGroup() end,
		set = function(_, ply, group)
			local old = ply:GetUserGroup()
			ply:SetUserGroup(group)
			signalCami(ply, old, group)
			return true
		end,
		exists = function() return true end,
		list = function() return nil end,
	},
}

function M.backend()
	for _, b in ipairs(BACKENDS) do
		if b.detect() then return b end
	end
end

function M.list()
	local own = M.backend().list()
	local out = json.array()
	for _, g in ipairs(Flute.config.managed_groups) do
		if not own or table.HasValue(own, g) then out[#out + 1] = g end
	end
	return out
end

local function apply(b, sid, ply, current, target)
	if not target or target == current then return true end
	if not b.exists(target) then return false end
	return b.set(sid, ply, target)
end

M.apply = apply

local ADMIN_GROUPS = { superadmin = true, admin = true }

-- A group that is, or inherits, an admin rank: the site could otherwise hand out RCON-level rights.
function M.privileged(group)
	local seen = {}
	while type(group) == "string" and not seen[group] do
		if ADMIN_GROUPS[group:lower()] then return true end
		seen[group] = true
		local fadmin = FAdmin and FAdmin.Access and FAdmin.Access.Groups and FAdmin.Access.Groups[group]
		if fadmin and (tonumber(fadmin.ADMIN) or 0) > 0 then return true end
		local ulib = ULib and ULib.ucl and ULib.ucl.groups and ULib.ucl.groups[group]
		group = ulib and ulib.inherit_from or nil
	end
	return false
end

function M.grant(ctx)
	local cfg, b = Flute.config, M.backend()
	local group = ctx.args.group
	if not ctx.sid or type(group) ~= "string" or group == "" then return ctx.finish("failed", "invalid_args") end
	local expires
	if ctx.args.expires_at ~= nil then
		expires = clock.parseIso(ctx.args.expires_at)
		if not expires then return ctx.finish("failed", "invalid_args") end
		if expires <= os.time() then return ctx.finish("done") end
	end
	if not b.offline and not ctx.ply then return ctx.offline() end
	if not b.exists(group) then return ctx.finish("failed", "invalid_args") end
	if not cfg.allow_admin_groups and M.privileged(group) then
		Flute.warn("group.add refused: " .. group .. " is an admin group (set allow_admin_groups to true to allow it)")
		return ctx.finish("failed", "forbidden: " .. group .. " is an admin group")
	end
	local current = b.current(ctx.sid, ctx.ply)
	local rec, target, reason = rules.grant(Flute.state.groups[ctx.sid], current, group, expires, cfg.managed_groups, cfg.replaceable_groups)
	if reason then return ctx.finish("failed", reason) end
	if not apply(b, ctx.sid, ctx.ply, current, target) then return ctx.finish("failed", "invalid_args") end
	Flute.state.groups[ctx.sid] = rec
	Flute.store.save()
	ctx.finish("done")
end

local function revoke(b, sid, ply, group)
	local rec = Flute.state.groups[sid]
	if not rec then return true end
	if not b.offline and not IsValid(ply) then
		local copy = { base = rec.base, held = {} }
		for _, h in ipairs(rec.held) do
			if h.group ~= group then copy.held[#copy.held + 1] = h end
		end
		Flute.state.groups[sid] = copy
		Flute.store.save()
		return true
	end
	local current = b.current(sid, ply)
	local nextRec, target = rules.revoke(rec, current, group, Flute.config.managed_groups)
	if not apply(b, sid, ply, current, target) then return false end
	Flute.state.groups[sid] = nextRec
	Flute.store.save()
	return true
end

function M.remove(ctx)
	local group = ctx.args.group
	if not ctx.sid or type(group) ~= "string" or group == "" then return ctx.finish("failed", "invalid_args") end
	if revoke(M.backend(), ctx.sid, ctx.ply, group) then
		ctx.finish("done")
	else
		ctx.finish("failed", "invalid_args")
	end
end

function M.sweep()
	local b, now = M.backend(), os.time()
	for sid, rec in pairs(Flute.state.groups) do
		for _, group in ipairs(rules.expired(rec, now)) do
			revoke(b, sid, player.GetBySteamID64(sid), group)
		end
	end
end

function M.onJoin(ply, sid)
	M.sweep()
	local b, rec = M.backend(), Flute.state.groups[sid]
	if not rec or b.offline then return end
	local cfg = Flute.config
	local current = ply:GetUserGroup()
	if not table.HasValue(cfg.managed_groups, current) and not table.HasValue(cfg.replaceable_groups, current) then return end
	apply(b, sid, ply, current, rules.target(rec, cfg.managed_groups))
	if #rec.held == 0 then
		Flute.state.groups[sid] = nil
		Flute.store.save()
	end
end

Flute.actions.register("group.add", M.grant)
Flute.actions.register("group.remove", M.remove)

return M
