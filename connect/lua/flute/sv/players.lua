local M = {}

function M.steamid(ply)
	if not IsValid(ply) or ply:IsBot() or not ply:IsFullyAuthenticated() then return nil end
	local sid = ply:SteamID64()
	if not sid or sid == "0" then return nil end
	return sid
end

function M.identity(sid)
	return { type = "steam", value = sid }
end

function M.find(identity)
	if type(identity) ~= "table" or identity.type ~= "steam" or type(identity.value) ~= "string" then return nil end
	local ply = player.GetBySteamID64(identity.value)
	if ply and M.steamid(ply) then return ply end
	return nil
end

function M.lang(ply)
	return IsValid(ply) and ply.FluteLang or Flute.config.language
end

function M.text(ply, key, vars)
	return Flute.lang.get(M.lang(ply), key, vars)
end

function M.say(ply, text)
	if IsValid(ply) then ply:ChatPrint(Flute.config.chat_prefix .. text) end
end

function M.tell(ply, key, vars)
	M.say(ply, M.text(ply, key, vars))
end

function M.notify(ply, title, text)
	net.Start("flute_notify")
	net.WriteString(title or "")
	net.WriteString(text or "")
	net.Send(ply)
end

function M.openUrl(ply, url)
	net.Start("flute_url")
	net.WriteString(url)
	net.Send(ply)
end

function M.cooldown(ply, key, seconds)
	local now = SysTime()
	ply.FluteCooldown = ply.FluteCooldown or {}
	if (ply.FluteCooldown[key] or 0) > now then return true end
	ply.FluteCooldown[key] = now + seconds
	return false
end

return M
