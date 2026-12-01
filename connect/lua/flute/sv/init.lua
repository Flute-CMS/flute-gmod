Flute = Flute or {}
Flute.VERSION = "1.0.0"

function Flute.log(text)
	MsgC(Color(120, 180, 255), "[Flute] ", Color(230, 230, 230), text, "\n")
end

function Flute.warn(text)
	MsgC(Color(255, 170, 60), "[Flute] ", Color(230, 230, 230), text, "\n")
end

Flute.json = include("flute/core/json.lua")
Flute.core = {
	sign = include("flute/core/sign.lua"),
	clock = include("flute/core/clock.lua"),
	args = include("flute/core/args.lua"),
	queue = include("flute/core/queue.lua"),
	echo = include("flute/core/echo.lua"),
	groups = include("flute/core/groups.lua"),
}
Flute.lang = include("flute/lang/init.lua")

for _, name in ipairs({ "flute_hello", "flute_notify", "flute_title", "flute_url", "flute_menu", "flute_menu_click", "flute_menu_confirm", "flute_menu_close" }) do
	util.AddNetworkString(name)
end

Flute.settings = include("flute/sv/config.lua")
Flute.store = include("flute/sv/state.lua")
Flute.settings.load()
Flute.store.load()

Flute.players = include("flute/sv/players.lua")
Flute.http = include("flute/sv/http.lua")
Flute.actions = include("flute/sv/actions.lua")
Flute.commands = include("flute/sv/commands.lua")
Flute.sync = include("flute/sv/sync.lua")
Flute.groups = include("flute/sv/groups.lua")
Flute.economy = include("flute/sv/economy.lua")
Flute.events = include("flute/sv/events.lua")
Flute.stats = include("flute/sv/stats.lua")
Flute.sanctions = include("flute/sv/sanctions.lua")
Flute.menu = include("flute/sv/menu.lua")
Flute.reports = include("flute/sv/reports.lua")
Flute.account = include("flute/sv/account.lua")
include("flute/sv/console.lua")

Flute.account.bind()

hook.Add("InitPostEntity", "flute.start", function()
	if Flute.config.hibernate_think then RunConsoleCommand("sv_hibernate_think", "1") end
	if not Flute.settings.configured() then Flute.warn(Flute.settings.problem()) end
	Flute.commands.restore()
	timer.Create("flute.groups", 60, 0, Flute.groups.sweep)
	Flute.sync.schedule(3)
end)

hook.Add("ShutDown", "flute.save", function()
	Flute.stats.cut()
	Flute.store.saveNow()
end)
