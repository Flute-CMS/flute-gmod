local phrases = {
	en = include("flute/lang/en.lua"),
	ru = include("flute/lang/ru.lua"),
	uk = include("flute/lang/uk.lua"),
}

local M = {}

function M.normalize(code)
	code = tostring(code or ""):lower():sub(1, 2)
	if phrases[code] then return code end
	return "en"
end

function M.get(lang, key, vars)
	local text = (phrases[M.normalize(lang)] or phrases.en)[key] or phrases.en[key] or key
	return (text:gsub("{(%w+)}", function(name)
		local v = vars and vars[name]
		if v == nil then return "" end
		return tostring(v)
	end):gsub("%s+$", ""))
end

return M
