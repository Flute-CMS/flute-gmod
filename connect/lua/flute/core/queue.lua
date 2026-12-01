local clock = include("flute/core/clock.lua")

local M = {}

M.KEEP = 86400

function M.triage(cmd, journal, pending, now)
	local id = tostring(cmd.id)
	if journal[id] then return "duplicate" end
	if pending[id] then return "pending" end
	local expires = cmd.expires_at and clock.parseIso(cmd.expires_at)
	if expires and expires <= now then return "expired" end
	if (tonumber(cmd.delay) or 0) > 0 then return "delay" end
	return "run"
end

function M.ack(cmd, status, reason, retryIn)
	return { id = cmd.id, claim_token = cmd.claim_token, status = status, reason = reason, retry_in = retryIn }
end

function M.prune(journal, now)
	for id, at in pairs(journal) do
		if now - at > M.KEEP then journal[id] = nil end
	end
end

return M
