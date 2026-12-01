local json = Flute.json

local PATH = "flute/config.json"

local DEFAULTS = {
	url = "",
	token = "",
	allow_insecure_http = false,
	allow_raw = false,
	blocked_commands = {},
	http_timeout = 15,
	managed_groups = { "vip" },
	replaceable_groups = { "user" },
	allow_admin_groups = false,
	currency = "",
	commands = { link = "link", login = "login", balance = "balance", menu = "flute", settings = "settings", report = "report" },
	report_deaths = true,
	report_rounds = true,
	report_stats = true,
	reports = true,
	report_reasons = { "wallhack", "aimbot", "abuse", "grief", "other" },
	report_same_target_seconds = 300,
	report_max = 3,
	report_window_seconds = 600,
	menu = true,
	hibernate_think = true,
	language = "en",
	chat_prefix = "[Flute] ",
	debug = false,
}

local M = {}

local function copy(v)
	if type(v) ~= "table" then return v end
	local out = {}
	for k, x in pairs(v) do out[k] = copy(x) end
	return out
end

function M.load()
	local cfg = copy(DEFAULTS)
	local raw = file.Read(PATH, "DATA")
	if raw and raw ~= "" then
		local saved, err = json.decode(raw)
		if type(saved) == "table" then
			for k, v in pairs(saved) do
				if DEFAULTS[k] ~= nil and type(v) == type(DEFAULTS[k]) then cfg[k] = v end
			end		else
			Flute.warn("data/" .. PATH .. " is not valid JSON (" .. tostring(err) .. "); using defaults")
		end
	end
	for name, default in pairs(DEFAULTS.commands) do
		if type(cfg.commands[name]) ~= "string" then cfg.commands[name] = default end
	end
	cfg.url = cfg.url:gsub("/+$", "")
	Flute.config = cfg
	if not raw then M.save() end
	return cfg
end

function M.save()
	file.CreateDir("flute")
	file.Write(PATH, json.encode(Flute.config))
end

function M.urlProblem(url)
	if type(url) ~= "string" or not url:match("^https?://[^/]+") then return "the site URL must start with https://" end
	if url:match("^http://") and not Flute.config.allow_insecure_http then
		return "http:// is refused: anyone between the server and the site reads it. Use https://, or set allow_insecure_http to true if the site is on this machine"
	end
	return nil
end

function M.configured()
	local cfg = Flute.config
	return M.urlProblem(cfg.url) == nil and type(cfg.token) == "string" and cfg.token ~= ""
end

function M.problem()
	local url = Flute.config.url
	if type(url) == "string" and url ~= "" and M.urlProblem(url) then return "not connecting to " .. url .. ": " .. M.urlProblem(url) end
	return "not configured: run flute_setup <url> <token> in the server console"
end

return M
