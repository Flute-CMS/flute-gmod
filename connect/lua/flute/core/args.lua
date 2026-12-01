local M = {}

-- Always refused, whatever blocked_commands says: each runs, chains or rewrites other commands and convars.
M.ALWAYS_BLOCKED = {
	"quit", "exit", "_restart", "restart", "killserver",
	"rcon", "rcon_password", "sv_password", "exec", "execifexists", "alias", "bind", "meta", "toggle", "incrementvar", "multvar",
	"lua_run", "lua_run_cl", "lua_openscript", "lua_openscript_cl", "sv_allowcslua", "sv_cheats",
	"plugin_load", "plugin_unload", "writeid", "writeip", "removeip", "con_logfile", "logaddress_add",
	"sv_downloadurl", "sv_loadingurl",
	"flute_setup", "ulx luarun", "ulx rcon", "ulx exec", "ulx cexec", "ulx ent",
}

function M.split(line)
	if type(line) ~= "string" or line:find("[;%c]") then return nil end
	local args, pos, len = {}, 1, #line
	while pos <= len do
		local s = line:find("%S", pos)
		if not s then break end
		if line:sub(s, s) == '"' then
			local e = line:find('"', s + 1, true)
			if not e then return nil end
			args[#args + 1] = line:sub(s + 1, e - 1)
			pos = e + 1
		else
			local e = (line:find('[%s"]', s) or len + 1) - 1
			args[#args + 1] = line:sub(s, e)
			pos = e + 1
		end
	end
	-- How the engine joins the arguments back is not documented: a quoted name could become two words there.
	if #args == 0 or not args[1]:match("^[%w_]+$") then return nil end
	return args
end

-- Site text bound for an admin mod's ban list or a console line: a line break or quote there writes a line of its own.
function M.clean(s, limit)
	if type(s) ~= "string" then return nil end
	s = s:gsub("[%c\127\";]", "")
	if #s > limit then s = s:sub(1, limit):gsub("[\194-\244][\128-\191]*$", "") end
	return s
end

-- Rules match the words the engine may see, so a quoted "luarun print(1)" still counts as luarun.
function M.blocked(args, rules)
	local words = {}
	for _, a in ipairs(args) do
		for w in a:lower():gmatch("%S+") do words[#words + 1] = w end
	end
	for _, rule in ipairs(rules) do
		local hit, i = false, 0
		for w in tostring(rule):lower():gmatch("%S+") do
			i = i + 1
			hit = words[i] == w
			if not hit then break end
		end
		if hit then return rule end
	end
	return nil
end

return M
