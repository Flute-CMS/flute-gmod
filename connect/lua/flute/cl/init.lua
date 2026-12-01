Flute = Flute or {}
Flute.json = include("flute/core/json.lua")
Flute.lang = include("flute/lang/init.lua")

local ACCENT = Color(120, 180, 255)

local function language()
	local cvar = GetConVar("gmod_language")
	return cvar and cvar:GetString() or "en"
end

function Flute.T(key, vars)
	return Flute.lang.get(language(), key, vars)
end

local function hello()
	net.Start("flute_hello")
	net.WriteString(language())
	net.SendToServer()
end

hook.Add("InitPostEntity", "flute.hello", hello)
cvars.AddChangeCallback("gmod_language", function() timer.Simple(0, hello) end, "flute")

net.Receive("flute_notify", function()
	local title, text = net.ReadString(), net.ReadString()
	local line = (title ~= "" and text ~= "") and (title .. ": " .. text) or (title .. text)
	notification.AddLegacy(line, NOTIFY_GENERIC, 6)
	surface.PlaySound("buttons/button15.wav")
	chat.AddText(ACCENT, "[Flute] ", color_white, line)
end)

local shown

net.Receive("flute_title", function()
	shown = { title = net.ReadString(), subtitle = net.ReadString() }
	shown.untilAt = CurTime() + net.ReadFloat()
end)

hook.Add("HUDPaint", "flute.title", function()
	if not shown then return end
	if CurTime() > shown.untilAt then
		shown = nil
		return
	end
	local x, y = ScrW() / 2, ScrH() * 0.28
	draw.SimpleTextOutlined(shown.title, "DermaLarge", x, y, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER, 2, color_black)
	if shown.subtitle ~= "" then
		draw.SimpleTextOutlined(shown.subtitle, "DermaDefaultBold", x, y + 34, color_white, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER, 1, color_black)
	end
end)

function Flute.showUrl(url)
	if not url:match("^https?://") then return end
	Derma_Query(url, Flute.T("ui_link"),
		Flute.T("ui_open"), function() gui.OpenURL(url) end,
		Flute.T("ui_copy"), function() SetClipboardText(url) end,
		Flute.T("ui_close"))
end

net.Receive("flute_url", function() Flute.showUrl(net.ReadString()) end)

include("flute/cl/menu.lua")
