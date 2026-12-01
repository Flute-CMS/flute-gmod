local VECTOR_TOKEN = "flute_srv_000000000000000000000000000000000000000000000000"

local function bytes()
	local out = {}
	for i = 0, 255 do out[#out + 1] = string.char(i) end
	return table.concat(out)
end

return {
	groupName = "FluteGModConnect on the real engine",
	cases = {
		{
			name = "the addon loads",
			func = function()
				expect(Flute).to.exist()
				expect(Flute.VERSION).to.exist()
				expect(Flute.actions.get("group.add")).to.exist()
			end,
		},
		{
			name = "SHA-256 matches util.SHA256, zero bytes included",
			func = function()
				local sha = Flute.core.sign.sha256
				for _, s in ipairs({ "", "abc", "\0", "a\0b", bytes(), string.rep("x", 1000) }) do
					expect(sha(s)).to.equal(util.SHA256(s))
				end
			end,
		},
		{
			name = "protocol signature vectors",
			func = function()
				local sign = Flute.core.sign
				local key = sign.key(VECTOR_TOKEN)
				expect(sign.keyId(key)).to.equal("198d655d2b718c74ee009a316dccfb17")
				expect(sign.request(key, "1790000000000", "POST", "/api/v1/link/sync", "{}", "0123456789abcdef0123456789abcdef"))
					.to.equal("sha256=509dbb33cb45c3632c295cbc3d9aed2784d5184729aa4210a11be4aa8aa88a29")
				expect(sign.response(key, "0123456789abcdef0123456789abcdef", 200, '{"ok":true,"data":{}}'))
					.to.equal("sha256=62e84f9e7f19ab2ae80abdd78c0f2841f5f5571eedec5f5091028e4b16a20edd")
			end,
		},
		{
			name = "millisecond timestamps and SteamID64 survive this branch's number handling",
			func = function()
				expect(#Flute.core.clock.formatMillis(os.time() * 1000)).to.equal(13)
				expect(Flute.json.encode({ ts = 1790000000123 })).to.equal('{"ts":1790000000123}')
				expect(util.SteamIDFrom64("76561198000000001")).to.equal("STEAM_0:1:19867136")
				expect(util.SteamIDTo64("STEAM_0:1:19867136")).to.equal("76561198000000001")
			end,
		},
		{
			name = "state is written to data/flute",
			func = function()
				Flute.store.saveNow()
				expect(file.Exists("flute/state.json", "DATA")).to.beTrue()
				expect(Flute.json.decode(file.Read("flute/state.json", "DATA"))).to.exist()
			end,
		},
		{
			name = "stats hooks: one EntityFireBullets per shot, damage info as the handlers read it",
			func = function()
				for _, name in ipairs({ "PlayerDeath", "OnNPCKilled", "EntityFireBullets", "PostEntityTakeDamage", "PlayerSpawnedProp", "PlayerSpawnedVehicle" }) do
					expect(hook.GetTable()[name]["flute.stats"]).to.exist()
				end
				expect(GAMEMODE.TeamBased).to.beFalse()
				local prop = ents.Create("prop_physics")
				prop:SetModel("models/props_c17/oildrum001.mdl")
				prop:SetPos(Vector(0, 0, 200))
				prop:Spawn()
				local shots, info = 0, nil
				hook.Add("EntityFireBullets", "flute.test", function(ent) if ent == prop then shots = shots + 1 end end)
				hook.Add("PostEntityTakeDamage", "flute.test", function(ent, dmg, taken)
					if ent == prop then info = { attacker = dmg:GetAttacker(), damage = dmg:GetDamage(), bullet = dmg:IsBulletDamage(), taken = taken } end
				end)
				prop:FireBullets({ Num = 8, Src = prop:GetPos(), Dir = Vector(0, 0, -1), Spread = Vector(0.1, 0.1, 0), Damage = 1 })
				prop:TakeDamage(5, game.GetWorld(), game.GetWorld())
				hook.Remove("EntityFireBullets", "flute.test")
				hook.Remove("PostEntityTakeDamage", "flute.test")
				prop:Remove()
				expect(shots).to.equal(1)
				expect(info).to.exist()
				expect(info.damage).to.equal(5)
				expect(info.bullet).to.beFalse()
				expect(type(info.taken)).to.equal("boolean")
			end,
		},
		{
			name = "a player.stats event as it is queued",
			func = function()
				local sid = "76561198000000001"
				Flute.stats.open[sid] = { shots = 3, damage = 60 }
				Flute.stats.cut(sid)
				local events = Flute.state.events
				local ev = table.remove(events)
				expect(ev.id).to.equal("s-" .. Flute.stats.run .. "-" .. sid .. "-" .. Flute.stats.spans[sid])
				expect(Flute.json.encode(ev.data)).to.equal('{"counters":{"damage":60,"shots":3}}')
			end,
		},
	},
}
