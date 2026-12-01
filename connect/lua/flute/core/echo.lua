local M = {}

local WINDOW = 30

function M.new()
	return { entries = {} }
end

function M.remember(echo, steamid, kind, direction, ref, now)
	echo.entries[steamid .. ":" .. kind .. ":" .. direction] = { ref = ref, untilAt = now + WINDOW }
end

function M.match(echo, steamid, kind, direction, now)
	local key = steamid .. ":" .. kind .. ":" .. direction
	local entry = echo.entries[key]
	if not entry then return false end
	if entry.untilAt < now then
		echo.entries[key] = nil
		return false
	end
	return true, entry.ref
end

return M
