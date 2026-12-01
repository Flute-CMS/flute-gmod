local bit = bit
local band, bor, bxor, bnot = bit.band, bit.bor, bit.bxor, bit.bnot
local rshift, lshift, ror, tobit, tohex = bit.rshift, bit.lshift, bit.ror, bit.tobit, bit.tohex
local byte, char, rep = string.byte, string.char, string.rep

local K = {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function pad(msg)
	local len = #msg
	local zeros = (55 - len) % 64
	local bits = len * 8
	local hi = math.floor(bits / 4294967296)
	local lo = bits % 4294967296
	return msg .. "\128" .. rep("\0", zeros)
		.. char(band(rshift(hi, 24), 255), band(rshift(hi, 16), 255), band(rshift(hi, 8), 255), band(hi, 255))
		.. char(band(rshift(lo, 24), 255), band(rshift(lo, 16), 255), band(rshift(lo, 8), 255), band(lo, 255))
end

local function block(H, s, i, w)
	for j = 1, 16 do
		local a, b, c, d = byte(s, i + (j - 1) * 4, i + (j - 1) * 4 + 3)
		w[j] = bor(lshift(a, 24), lshift(b, 16), lshift(c, 8), d)
	end
	for j = 17, 64 do
		local v15, v2 = w[j - 15], w[j - 2]
		local s0 = bxor(ror(v15, 7), ror(v15, 18), rshift(v15, 3))
		local s1 = bxor(ror(v2, 17), ror(v2, 19), rshift(v2, 10))
		w[j] = tobit(w[j - 16] + s0 + w[j - 7] + s1)
	end
	local a, b, c, d, e, f, g, h = H[1], H[2], H[3], H[4], H[5], H[6], H[7], H[8]
	for j = 1, 64 do
		local S1 = bxor(ror(e, 6), ror(e, 11), ror(e, 25))
		local ch = bxor(band(e, f), band(bnot(e), g))
		local t1 = tobit(h + S1 + ch + K[j] + w[j])
		local S0 = bxor(ror(a, 2), ror(a, 13), ror(a, 22))
		local maj = bxor(band(a, b), band(a, c), band(b, c))
		local t2 = tobit(S0 + maj)
		h, g, f, e, d, c, b, a = g, f, e, tobit(d + t1), c, b, a, tobit(t1 + t2)
	end
	H[1], H[2], H[3], H[4] = tobit(H[1] + a), tobit(H[2] + b), tobit(H[3] + c), tobit(H[4] + d)
	H[5], H[6], H[7], H[8] = tobit(H[5] + e), tobit(H[6] + f), tobit(H[7] + g), tobit(H[8] + h)
end

local M = {}

function M.hex(msg)
	local H = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 }
	for j = 1, 8 do H[j] = tobit(H[j]) end
	local s, w = pad(msg), {}
	for i = 1, #s, 64 do block(H, s, i, w) end
	local out = {}
	for j = 1, 8 do out[j] = tohex(H[j], 8) end
	return table.concat(out)
end

local function unhex(h)
	return (h:gsub("..", function(x) return char(tonumber(x, 16)) end))
end

function M.raw(msg)
	return unhex(M.hex(msg))
end

local function xorPad(key, n)
	return (key:gsub(".", function(c) return char(bxor(byte(c), n)) end)) .. rep(char(n), 64 - #key)
end

function M.hmacHex(key, msg)
	if #key > 64 then key = M.raw(key) end
	return M.hex(xorPad(key, 0x5c) .. M.raw(xorPad(key, 0x36) .. msg))
end

function M.equals(a, b)
	if type(a) ~= "string" or type(b) ~= "string" or #a ~= #b then return false end
	local diff = 0
	for i = 1, #a do diff = bor(diff, bxor(byte(a, i), byte(b, i))) end
	return diff == 0
end

return M
