-- Runs the real addon under LuaJIT with the engine shim against the mock site, over real HTTP (curl).
ROOT = "."
SHIM_DATA = ROOT .. "/.tmp/integration-data"
SHIM_VERBOSE = true
os.execute("rm -rf '" .. SHIM_DATA .. "'")
local shim = dofile(ROOT .. "/tests/shim/gmod.lua")

local url = arg[1] or "http://127.0.0.1:8888"
local seconds = tonumber(arg[2]) or 40
local token = "flute_srv_" .. string.rep("0123456789abcdef", 3)

file.CreateDir("flute")
file.Write("flute/config.json", '{"url":"' .. url .. '","token":"' .. token .. '","allow_raw":true,"allow_insecure_http":true}')
shim.load()
local alice = shim.player({ sid = "76561198000000001", name = "Alice" })
hook.Run("InitPostEntity")
hook.Run("PlayerInitialSpawn", alice)

local said = {}
local function say(text)
	alice.FluteCooldown = nil
	said[text] = true
	hook.Run("PlayerSay", alice, text)
end

local started = os.time()
while os.time() - started < seconds do
	shim.advance(0.25)
	os.execute("sleep 0.05")
	if shim.clock > 12 and not said["!link valid123"] then say("!link valid123") end
	if shim.clock > 14 and not said["!flute"] then say("!flute") end
	if shim.clock > 16 and not said.click then
		said.click = true
		alice.FluteCooldown = nil
		shim.receive("flute_menu_click", alice, { "core.profile.login", false, false, "core.profile" })
	end
	if shim.clock > 40 and #Flute.state.acks == 0 and said.click then break end
end

local ran = 0
for _, c in ipairs(shim.console) do
	if c[1] == "say" and c[2] == "FluteGModConnect" then ran = ran + 1 end
end
local function has(list, needle)
	for _, line in ipairs(list) do
		if line:find(needle, 1, true) then return true end
	end
	return false
end
local checks = {
	{ "raw command ran exactly once", ran == 1, ran },
	{ "broadcast reached the chat", has(shim.broadcasts, "Command queue works"), table.concat(shim.broadcasts, " | ") },
	{ "group.add set the group", alice.group == "vip", alice.group },
	{ "!link showed the site's pending message", has(alice.chat, "Confirm the link"), table.concat(alice.chat, " | ") },
	{ "menu was sent to the client", (function()
		for _, m in ipairs(shim.sent) do
			if m.name == "flute_menu" then return true end
		end
		return false
	end)(), #shim.sent },
	{ "answers were verified", Flute.http.verified == true, tostring(Flute.http.verified) },
}
local ok = true
for _, c in ipairs(checks) do
	print(string.format("[%s] %s — %s", c[2] and "PASS" or "FAIL", c[1], tostring(c[3])))
	ok = ok and c[2]
end
os.exit(ok and 0 or 1)
