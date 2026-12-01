local M = {}

local function rankMap(list)
	local map = {}
	for i, g in ipairs(list or {}) do map[g] = i end
	return map
end

local function top(rec, ranks)
	local best, bestRank
	for _, h in ipairs(rec.held) do
		local r = ranks[h.group] or 0
		if not bestRank or r > bestRank then best, bestRank = h.group, r end
	end
	return best or rec.base
end

local function without(held, group)
	local out = {}
	for _, h in ipairs(held) do
		if h.group ~= group then out[#out + 1] = h end
	end
	return out
end

function M.grant(rec, current, group, expires, managed, replaceable)
	local ranks, base = rankMap(managed), rankMap(replaceable)
	if not ranks[group] then return nil, nil, "invalid_args" end
	if not ranks[current] and not base[current] then return nil, nil, "group_conflict" end
	rec = rec or { base = base[current] and current or (replaceable[1] or "user"), held = {} }
	if base[current] then rec.base = current end
	rec.held = without(rec.held, group)
	rec.held[#rec.held + 1] = { group = group, expires = expires }
	return rec, top(rec, ranks)
end

function M.revoke(rec, current, group, managed)
	if not rec then return nil, nil end
	local had = false
	for _, h in ipairs(rec.held) do
		if h.group == group then had = true end
	end
	if not had then return rec, nil end
	rec.held = without(rec.held, group)
	local applied = current == group and top(rec, rankMap(managed)) or nil
	if #rec.held == 0 then rec = nil end
	return rec, applied
end

function M.expired(rec, now)
	local out = {}
	for _, h in ipairs(rec and rec.held or {}) do
		if h.expires and h.expires <= now then out[#out + 1] = h.group end
	end
	return out
end

function M.target(rec, managed)
	if not rec then return nil end
	return top(rec, rankMap(managed))
end

return M
