local M = { open = {}, spans = {}, run = string.format("%x", os.time()) }

local MAX = 999999999
local SPAWNED = { "PlayerSpawnedProp", "PlayerSpawnedRagdoll", "PlayerSpawnedEffect", "PlayerSpawnedSENT", "PlayerSpawnedNPC", "PlayerSpawnedVehicle", "PlayerSpawnedSWEP" }

local function isTTT()
	return GetRoundState ~= nil and ROUND_ACTIVE ~= nil
end

-- TTT counts only the active round: preparation and the end screen are its warmup.
function M.live()
	return not isTTT() or GetRoundState() == ROUND_ACTIVE
end

function M.add(ply, word, amount)
	if not Flute.config.report_stats or not M.live() then return end
	local sid = Flute.players.steamid(ply)
	if not sid or amount < 1 then return end
	local counters = M.open[sid] or {}
	M.open[sid] = counters
	counters[word] = math.min(MAX, (counters[word] or 0) + amount)
end

-- Spans keep counting after a quit, so a rejoin on the same map gets a new id.
function M.cut(sid)
	local any = false
	for id, counters in pairs(sid and { [sid] = M.open[sid] } or M.open) do
		M.open[id] = nil
		local span = (M.spans[id] or 0) + 1
		M.spans[id] = span
		Flute.store.pushEvent({
			type = "player.stats",
			id = "s-" .. M.run .. "-" .. id .. "-" .. span,
			at = os.time(),
			identity = Flute.players.identity(id),
			data = { counters = counters },
		})
		any = true
	end
	if any then Flute.sync.soon(2) end
end

local function sameSide(a, b)
	if isTTT() then
		if a.IsInTeam then return a:IsInTeam(b) end
		return a:GetTraitor() == b:GetTraitor()
	end
	return GAMEMODE ~= nil and GAMEMODE.TeamBased == true and a:Team() == b:Team()
end

hook.Add("PlayerDeath", "flute.stats", function(victim, _, attacker)
	if attacker == victim then
		M.add(victim, "suicides", 1)
	elseif IsValid(attacker) and attacker:IsPlayer() and Flute.players.steamid(victim) and sameSide(attacker, victim) then
		M.add(attacker, "teamkills", 1)
	end
end)

hook.Add("OnNPCKilled", "flute.stats", function(_, attacker)
	if IsValid(attacker) and attacker:IsPlayer() then M.add(attacker, "npcs", 1) end
end)

-- One call per trigger pull, however many pellets it carries; returning a value would change the bullet.
hook.Add("EntityFireBullets", "flute.stats", function(ent)
	if IsValid(ent) and ent:IsPlayer() then M.add(ent, "shots", 1) end
end)

-- Pellets of one shot land in the same tick, so a victim counts once per attacker per tick and hits stay comparable to shots.
hook.Add("PostEntityTakeDamage", "flute.stats", function(victim, dmg, taken)
	if not taken or not IsValid(victim) or not victim:IsPlayer() or not Flute.players.steamid(victim) then return end
	local attacker = dmg:GetAttacker()
	if not IsValid(attacker) or not attacker:IsPlayer() or attacker == victim then return end
	M.add(attacker, "damage", math.floor(dmg:GetDamage() + 0.5))
	if not dmg:IsBulletDamage() then return end
	local now = CurTime()
	if attacker.FluteHitAt == now and attacker.FluteHitVictim == victim then return end
	attacker.FluteHitAt, attacker.FluteHitVictim = now, victim
	M.add(attacker, "hits", 1)
end)

for _, name in ipairs(SPAWNED) do
	hook.Add(name, "flute.stats", function(ply) M.add(ply, "built", 1) end)
end

-- While the site is down the deltas keep adding up here instead of pushing deaths out of the event buffer.
timer.Create("flute.stats", 60, 0, function()
	if Flute.sync.failures == 0 then M.cut() end
end)

return M
