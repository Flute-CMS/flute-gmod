local byte, char, sub, find, format = string.byte, string.char, string.sub, string.find, string.format
local floor, huge = math.floor, math.huge
local concat = table.concat

local M = {}
local ARRAY = {}

function M.array(t)
	return setmetatable(t or {}, ARRAY)
end

local ESCAPES = { ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

local function escapeChar(c)
	return ESCAPES[c] or format("\\u%04x", byte(c))
end

local function isArray(t)
	return getmetatable(t) == ARRAY or t[1] ~= nil
end

local encodeValue

local function encodeTable(t, out)
	if isArray(t) then
		out[#out + 1] = "["
		for i = 1, #t do
			if i > 1 then out[#out + 1] = "," end
			encodeValue(t[i], out)
		end
		out[#out + 1] = "]"
		return
	end
	local keys = {}
	for k in pairs(t) do keys[#keys + 1] = tostring(k) end
	table.sort(keys)
	out[#out + 1] = "{"
	for i, k in ipairs(keys) do
		if i > 1 then out[#out + 1] = "," end
		encodeValue(k, out)
		out[#out + 1] = ":"
		local v = t[k]
		if v == nil then v = t[tonumber(k)] end
		encodeValue(v, out)
	end
	out[#out + 1] = "}"
end

encodeValue = function(v, out)
	local kind = type(v)
	if kind == "string" then
		out[#out + 1] = '"' .. v:gsub('[%c"\\]', escapeChar) .. '"'
	elseif kind == "number" then
		if v ~= v or v == huge or v == -huge then
			out[#out + 1] = "null"
		elseif v == floor(v) and v > -1e15 and v < 1e15 then
			out[#out + 1] = format("%.0f", v)
		else
			out[#out + 1] = format("%.14g", v)
		end
	elseif kind == "boolean" then
		out[#out + 1] = v and "true" or "false"
	elseif kind == "table" then
		encodeTable(v, out)
	else
		out[#out + 1] = "null"
	end
end

function M.encode(v)
	local out = {}
	encodeValue(v, out)
	return concat(out)
end

local function utf8(cp)
	if cp < 0x80 then return char(cp) end
	if cp < 0x800 then return char(0xC0 + floor(cp / 0x40), 0x80 + cp % 0x40) end
	if cp < 0x10000 then
		return char(0xE0 + floor(cp / 0x1000), 0x80 + floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
	end
	return char(0xF0 + floor(cp / 0x40000), 0x80 + floor(cp / 0x1000) % 0x40, 0x80 + floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
end

local SIMPLE = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

local decodeValue

local function fail(pos, what)
	error({ json = format("%s at %d", what, pos) })
end

local function skip(s, pos)
	return find(s, "[^ \t\r\n]", pos) or #s + 1
end

local function decodeString(s, pos)
	local parts, i = {}, pos + 1
	while true do
		local j = find(s, '["\\]', i)
		if not j then fail(pos, "unterminated string") end
		parts[#parts + 1] = sub(s, i, j - 1)
		if sub(s, j, j) == '"' then return concat(parts), j + 1 end
		local e = sub(s, j + 1, j + 1)
		if e == "u" then
			local cp = tonumber(sub(s, j + 2, j + 5), 16)
			if not cp then fail(j, "bad unicode escape") end
			i = j + 6
			if cp >= 0xD800 and cp <= 0xDBFF and sub(s, i, i + 1) == "\\u" then
				local lo = tonumber(sub(s, i + 2, i + 5), 16)
				if lo and lo >= 0xDC00 and lo <= 0xDFFF then
					cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
					i = i + 6
				end
			end
			parts[#parts + 1] = utf8(cp)
		elseif SIMPLE[e] then
			parts[#parts + 1] = SIMPLE[e]
			i = j + 2
		else
			fail(j, "bad escape")
		end
	end
end

local function decodeArray(s, pos)
	local t, n = M.array(), 0
	pos = skip(s, pos + 1)
	if sub(s, pos, pos) == "]" then return t, pos + 1 end
	while true do
		local v
		v, pos = decodeValue(s, pos)
		n = n + 1
		t[n] = v
		pos = skip(s, pos)
		local c = sub(s, pos, pos)
		if c == "]" then return t, pos + 1 end
		if c ~= "," then fail(pos, "expected , or ]") end
		pos = skip(s, pos + 1)
	end
end

local function decodeObject(s, pos)
	local t = {}
	pos = skip(s, pos + 1)
	if sub(s, pos, pos) == "}" then return t, pos + 1 end
	while true do
		if sub(s, pos, pos) ~= '"' then fail(pos, "expected key") end
		local k, v
		k, pos = decodeString(s, pos)
		pos = skip(s, pos)
		if sub(s, pos, pos) ~= ":" then fail(pos, "expected :") end
		v, pos = decodeValue(s, skip(s, pos + 1))
		t[k] = v
		pos = skip(s, pos)
		local c = sub(s, pos, pos)
		if c == "}" then return t, pos + 1 end
		if c ~= "," then fail(pos, "expected , or }") end
		pos = skip(s, pos + 1)
	end
end

local LITERALS = { ["true"] = true, ["false"] = false }

decodeValue = function(s, pos)
	pos = skip(s, pos)
	local c = sub(s, pos, pos)
	if c == "{" then return decodeObject(s, pos) end
	if c == "[" then return decodeArray(s, pos) end
	if c == '"' then return decodeString(s, pos) end
	for word, value in pairs(LITERALS) do
		if sub(s, pos, pos + #word - 1) == word then return value, pos + #word end
	end
	if sub(s, pos, pos + 3) == "null" then return nil, pos + 4 end
	local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
	if num and num ~= "" and tonumber(num) then return tonumber(num), pos + #num end
	fail(pos, "unexpected character")
end

function M.decode(s)
	if type(s) ~= "string" then return nil, "not a string" end
	local ok, v, pos = pcall(decodeValue, s, 1)
	if not ok then
		if type(v) == "table" and v.json then return nil, v.json end
		error(v, 0)
	end
	if skip(s, pos) <= #s then return nil, "trailing data at " .. pos end
	return v
end

return M
