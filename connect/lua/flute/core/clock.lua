local floor = math.floor

local M = {}

local function daysFromCivil(y, m, d)
	if m <= 2 then y = y - 1 end
	local era = floor(y / 400)
	local yoe = y - era * 400
	local mp = (m + 9) % 12
	local doy = floor((153 * mp + 2) / 5) + d - 1
	local doe = yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy
	return era * 146097 + doe - 719468
end

function M.parseIso(s)
	if type(s) == "number" then return s end
	if type(s) ~= "string" then return nil end
	local y, mo, d, h, mi, sec, rest = s:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)[T ](%d%d):(%d%d):(%d%d)(.*)$")
	if not y then return nil end
	y, mo, d, h, mi, sec = tonumber(y), tonumber(mo), tonumber(d), tonumber(h), tonumber(mi), tonumber(sec)
	if mo < 1 or mo > 12 or d < 1 or d > 31 or h > 23 or mi > 59 or sec > 60 then return nil end
	rest = rest:gsub("^%.%d+", "")
	local offset = 0
	if rest ~= "Z" and rest ~= "" then
		local sign, oh, om = rest:match("^([+-])(%d%d):?(%d%d)$")
		if not sign then return nil end
		offset = (tonumber(oh) * 3600 + tonumber(om) * 60) * (sign == "-" and -1 or 1)
	end
	return daysFromCivil(y, mo, d) * 86400 + h * 3600 + mi * 60 + sec - offset
end

function M.formatMillis(ms)
	return string.format("%.0f", ms)
end

return M
