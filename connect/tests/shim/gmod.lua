-- A stand-in for the parts of the Garry's Mod API the addon touches, so its server code runs under plain LuaJIT.
local shim = {
	clock = 0, timers = {}, hooks = {}, receivers = {}, concommands = {},
	console = {}, broadcasts = {}, sent = {}, kicks = {}, logs = {}, players = {}, requests = {},
}
SHIM = shim

local DATA = assert(SHIM_DATA, "SHIM_DATA must point at a scratch directory")
os.execute("mkdir -p '" .. DATA .. "'")

SERVER, CLIENT = true, false
VERSIONSTR = "2026.09.17"
HUD_PRINTCONSOLE, HUD_PRINTTALK = 2, 3
HITGROUP_HEAD, HITGROUP_CHEST, HITGROUP_STOMACH = 1, 2, 3
HITGROUP_LEFTARM, HITGROUP_RIGHTARM, HITGROUP_LEFTLEG, HITGROUP_RIGHTLEG = 4, 5, 6, 7

include = function(path) return dofile(ROOT .. "/lua/" .. path) end
AddCSLuaFile = function() end
unpack = unpack or table.unpack
isstring = function(v) return type(v) == "string" end
Color = function(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
MsgC = function(...)
	local parts = {}
	for _, v in ipairs({ ... }) do
		if type(v) == "string" then parts[#parts + 1] = v end
	end
	shim.logs[#shim.logs + 1] = table.concat(parts)
	if SHIM_VERBOSE then io.write(table.concat(parts)) end
end
IsValid = function(v)
	if v == nil or v == false then return false end
	if type(v) == "table" and v.IsValid then return v:IsValid() end
	return true
end
function table.HasValue(t, value)
	for _, v in pairs(t) do
		if v == value then return true end
	end
	return false
end

hook = {}
function hook.Add(event, name, fn)
	shim.hooks[event] = shim.hooks[event] or {}
	shim.hooks[event][name] = fn
end
function hook.Remove(event, name)
	if shim.hooks[event] then shim.hooks[event][name] = nil end
end
function hook.Run(event, ...)
	for _, fn in pairs(shim.hooks[event] or {}) do
		local a, b = fn(...)
		if a ~= nil then return a, b end
	end
end
hook.Call = function(event, _, ...) return hook.Run(event, ...) end

timer = {}
function timer.Create(name, delay, reps, fn)
	shim.timers[name] = { at = shim.clock + delay, delay = delay, reps = reps, fn = fn }
end
local anon = 0
function timer.Simple(delay, fn)
	anon = anon + 1
	timer.Create("__simple" .. anon, delay, 1, fn)
end
function timer.Remove(name) shim.timers[name] = nil end
function timer.Exists(name) return shim.timers[name] ~= nil end
function timer.TimeLeft(name)
	local t = shim.timers[name]
	return t and (t.at - shim.clock) or nil
end

function shim.advance(seconds)
	local target = shim.clock + seconds
	while true do
		local name, due
		for n, t in pairs(shim.timers) do
			if t.at <= target and (not due or t.at < due.at) then name, due = n, t end
		end
		if not due then break end
		shim.clock = math.max(shim.clock, due.at)
		if due.reps == 1 then
			shim.timers[name] = nil
		else
			if due.reps > 1 then due.reps = due.reps - 1 end
			due.at = due.at + math.max(due.delay, 0.001)
		end
		due.fn()
	end
	shim.clock = target
end

local function dataPath(path) return DATA .. "/" .. path end
file = {}
function file.Read(path)
	local f = io.open(dataPath(path), "rb")
	if not f then return nil end
	local s = f:read("*a")
	f:close()
	return s
end
function file.Write(path, s)
	local f = assert(io.open(dataPath(path), "wb"))
	f:write(s)
	f:close()
	return true
end
function file.CreateDir(path) os.execute("mkdir -p '" .. dataPath(path) .. "'") end
function file.Exists(path) return file.Read(path) ~= nil end
function file.Delete(path) os.remove(dataPath(path)) end

local BASE = 76561197960265728ULL
util = {}
function util.AddNetworkString() end
function util.Compress(s) return s end
function util.Decompress(s) return s end
function util.SteamIDFrom64(s)
	local v = 0ULL
	for d in tostring(s):gmatch("%d") do v = v * 10 + tonumber(d) end
	local id = tonumber(v - BASE)
	return "STEAM_0:" .. (id % 2) .. ":" .. math.floor(id / 2)
end
function util.SteamIDTo64(s)
	local y, z = tostring(s):match("^STEAM_%d:(%d):(%d+)$")
	if not y then return "0" end
	return (tostring(BASE + tonumber(z) * 2 + tonumber(y)):gsub("ULL$", ""))
end

net = {}
local outgoing, incoming
function net.Start(name) outgoing = { name = name, data = {} } end
for _, kind in ipairs({ "String", "Bool", "Float", "UInt", "Data" }) do
	net["Write" .. kind] = function(v) outgoing.data[#outgoing.data + 1] = v end
	net["Read" .. kind] = function() return table.remove(incoming, 1) end
end
function net.Send(ply)
	outgoing.to = ply
	shim.sent[#shim.sent + 1] = outgoing
end
function net.Broadcast() net.Send(nil) end
function net.Receive(name, fn) shim.receivers[name] = fn end
function shim.receive(name, ply, values)
	incoming = values
	shim.receivers[name](0, ply)
end

concommand = {}
function concommand.Add(name, fn) shim.concommands[name] = fn end
function concommand.Remove(name) shim.concommands[name] = nil end
function shim.console_run(name, argStr, ply)
	local args = {}
	for w in argStr:gmatch("%S+") do args[#args + 1] = w end
	shim.concommands[name](ply, name, args, argStr)
end
function RunConsoleCommand(...) shim.console[#shim.console + 1] = { ... } end
function PrintMessage(_, text) shim.broadcasts[#shim.broadcasts + 1] = text end
function GetHostName() return "Shim server" end
function RealTime() return shim.clock end
function SysTime() return os.clock() + shim.clock end
function CurTime() return shim.clock end

game = {
	GetMap = function() return "gm_construct" end,
	MaxPlayers = function() return 32 end,
	KickID = function(id, reason) shim.kicks[#shim.kicks + 1] = { id = id, reason = reason } end,
}
engine = { ActiveGamemode = function() return "sandbox" end, TickInterval = function() return 1 / 66 end }
gameevent = { Listen = function() end }

local Player = {}
Player.__index = Player
shim.PlayerMeta = Player
function FindMetaTable(name) return name == "Player" and Player or nil end
function Player:IsValid() return not self.gone end
function Player:SteamID64() return self.sid end
function Player:SteamID() return util.SteamIDFrom64(self.sid) end
function Player:Nick() return self.name end
Player.Name = Player.Nick
function Player:IsBot() return self.bot == true end
function Player:IsPlayer() return true end
function Player:Team() return self.team or 1001 end
function Player:IsFullyAuthenticated() return self.authed end
function Player:IsSuperAdmin() return self.group == "superadmin" end
function Player:Ping() return 30 end
function Player:Frags() return 2 end
function Player:Deaths() return 1 end
function Player:TimeConnected() return 60 end
function Player:OwnerSteamID64() return self.sid end
function Player:EntIndex() return self.index end
function Player:LastHitGroup() return self.hitgroup or 0 end
function Player:GetActiveWeapon() return self.weapon end
function Player:GetUserGroup() return self.group end
function Player:SetUserGroup(g) self.group = g end
function Player:ChatPrint(text) self.chat[#self.chat + 1] = text end
function Player:PrintMessage(_, text) self.chat[#self.chat + 1] = text end
function Player:Kick(reason)
	self.kicked = reason
	self.gone = true
end

function shim.player(opts)
	local ply = setmetatable({
		sid = opts.sid, name = opts.name or "Player", group = opts.group or "user",
		authed = opts.authed ~= false, bot = opts.bot, chat = {}, index = #shim.players + 1,
	}, Player)
	shim.players[#shim.players + 1] = ply
	return ply
end

player = {}
function player.GetHumans()
	local out = {}
	for _, p in ipairs(shim.players) do
		if not p.gone then out[#out + 1] = p end
	end
	return out
end
player.GetAll = player.GetHumans
function player.GetBySteamID64(sid)
	for _, p in ipairs(player.GetHumans()) do
		if p.sid == sid then return p end
	end
	return false
end

local function quote(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end

function shim.curl(req)
	local base = DATA .. "/http"
	local cmd = { "curl -s -m " .. (req.timeout or 15), "-X " .. req.method }
	for k, v in pairs(req.headers or {}) do cmd[#cmd + 1] = "-H " .. quote(k .. ": " .. v) end
	if req.body then
		local f = assert(io.open(base .. ".req", "wb"))
		f:write(req.body)
		f:close()
		cmd[#cmd + 1] = "-H " .. quote("Content-Type: " .. req.type) .. " --data-binary @" .. quote(base .. ".req")
	end
	cmd[#cmd + 1] = "-D " .. quote(base .. ".hdr") .. " -o " .. quote(base .. ".out") .. " -w '%{http_code}' " .. quote(req.url)
	local p = io.popen(table.concat(cmd, " "))
	local code = tonumber(p:read("*a"))
	p:close()
	if not code or code == 0 then
		timer.Simple(0, function() req.failed("unsuccessful") end)
		return true
	end
	local headers = {}
	for line in (file.Read("http.hdr") or ""):gmatch("[^\r\n]+") do
		local k, v = line:match("^([^:]+):%s*(.*)$")
		if k then headers[k] = v end
	end
	local body = file.Read("http.out") or ""
	timer.Simple(0, function() req.success(code, body, headers) end)
	return true
end

shim.http = shim.curl
HTTP = function(req)
	shim.requests[#shim.requests + 1] = req
	return shim.http(req)
end

function shim.load()
	include("autorun/flute_connect.lua")
end

return shim
