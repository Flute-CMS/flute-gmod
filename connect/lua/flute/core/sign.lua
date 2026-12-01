local sha = include("flute/core/sha256.lua")

local M = {}

function M.key(token)
	return sha.hex(token)
end

function M.keyId(key)
	return sha.hex(key):sub(1, 32)
end

function M.request(key, timestamp, method, path, body, nonce)
	local message = timestamp .. "\n" .. method:upper() .. "\n" .. path .. "\n" .. sha.hex(body or "") .. "\n" .. nonce
	return "sha256=" .. sha.hmacHex(key, message)
end

function M.response(key, nonce, status, signed)
	local message = "response\n" .. nonce .. "\n" .. tostring(status) .. "\n" .. sha.hex(signed)
	return "sha256=" .. sha.hmacHex(key, message)
end

function M.verifyResponse(key, nonce, status, signed, signature)
	return M.equals(M.response(key, nonce, status, signed), signature)
end

M.equals = sha.equals
M.sha256 = sha.hex

return M
