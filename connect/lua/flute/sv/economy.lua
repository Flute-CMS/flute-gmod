local M = {}

local function meta() return FindMetaTable("Player") end

local BACKENDS = {
	darkrp = {
		detect = function() return DarkRP ~= nil and meta().addMoney ~= nil end,
		ready = function(ply) return not ply.DarkRPUnInitialized and ply.getDarkRPVar ~= nil end,
		deposit = function(ply, amount) return ply:addMoney(amount) ~= false end,
		balance = function(ply) return ply:getDarkRPVar("money") or 0 end,
		withdraw = function(ply, amount) return ply:addMoney(-amount) ~= false end,
	},
	pointshop = {
		detect = function() return PS ~= nil and meta().PS_GivePoints ~= nil end,
		ready = function(ply) return ply.PS_Points ~= nil end,
		deposit = function(ply, amount) ply:PS_GivePoints(amount) return true end,
		balance = function(ply) return ply:PS_GetPoints() end,
		withdraw = function(ply, amount) ply:PS_TakePoints(amount) return true end,
	},
	ps2 = {
		detect = function() return Pointshop2 ~= nil and meta().PS2_AddStandardPoints ~= nil end,
		ready = function(ply) return ply.PS2_Wallet ~= nil end,
		deposit = function(ply, amount) ply:PS2_AddStandardPoints(amount) return true end,
		balance = function(ply) return tonumber(ply.PS2_Wallet.points) or 0 end,
		withdraw = function(ply, amount) ply:PS2_AddStandardPoints(-amount) return true end,
	},
	ps2_premium = {
		detect = function() return Pointshop2 ~= nil and meta().PS2_AddPremiumPoints ~= nil end,
		ready = function(ply) return ply.PS2_Wallet ~= nil end,
		deposit = function(ply, amount) ply:PS2_AddPremiumPoints(amount) return true end,
		balance = function(ply) return tonumber(ply.PS2_Wallet.premiumPoints) or 0 end,
		withdraw = function(ply, amount) ply:PS2_AddPremiumPoints(-amount) return true end,
	},
}

local ORDER = { "darkrp", "pointshop", "ps2" }

function M.backend(currency)
	if type(currency) ~= "string" or currency == "" then currency = Flute.config.currency end
	if currency == "" then
		for _, name in ipairs(ORDER) do
			if BACKENDS[name].detect() then return BACKENDS[name] end
		end
		return nil
	end
	local b = BACKENDS[currency]
	if b and b.detect() then return b end
	return nil
end

local function anyBackend()
	return M.backend("") ~= nil or (Flute.config.currency ~= "" and M.backend(Flute.config.currency) ~= nil)
end

local function transfer(ctx, withdraw)
	local amount = tonumber(ctx.args.amount)
	if not ctx.sid or not amount or amount <= 0 or amount ~= math.floor(amount) then
		return ctx.finish("failed", "invalid_args")
	end
	local b = M.backend(ctx.args.currency)
	if not b then return ctx.finish("failed", "unsupported_action") end
	if not ctx.ply then return ctx.offline() end
	if not b.ready(ctx.ply) then return ctx.finish("deferred", "not_ready", 30) end
	if withdraw and b.balance(ctx.ply) < amount then return ctx.finish("failed", "insufficient_funds") end
	local ok
	if withdraw then ok = b.withdraw(ctx.ply, amount) else ok = b.deposit(ctx.ply, amount) end
	if ok then ctx.finish("done") else ctx.finish("failed", "invalid_args") end
end

Flute.actions.register("economy.deposit", function(ctx) transfer(ctx, false) end, anyBackend)
Flute.actions.register("economy.withdraw", function(ctx) transfer(ctx, true) end, anyBackend)

local function itemArg(ctx)
	local item = ctx.args.item
	if type(item) ~= "string" or item == "" or not ctx.sid then return nil end
	return item
end

Flute.actions.register("gmod.ps.item.give", function(ctx)
	local item = itemArg(ctx)
	if not item or not PS.Items[item] then return ctx.finish("failed", "invalid_args") end
	if not ctx.ply then return ctx.offline() end
	if ctx.ply.PS_Items == nil then return ctx.finish("deferred", "not_ready", 30) end
	if ctx.ply:PS_HasItem(item) then return ctx.finish("done") end
	if ctx.ply:PS_GiveItem(item) then ctx.finish("done") else ctx.finish("failed", "invalid_args") end
end, function() return PS ~= nil and PS.Items ~= nil and meta().PS_GiveItem ~= nil end)

Flute.actions.register("gmod.ps2.item.give", function(ctx)
	local item = itemArg(ctx)
	if not item or not Pointshop2.GetItemClassByName(item) then return ctx.finish("failed", "invalid_args") end
	local ply = ctx.ply
	if not ply then return ctx.offline() end
	if ply.PS2_Inventory == nil then return ctx.finish("deferred", "not_ready", 30) end
	local ok, hasSpace = pcall(ply.PS2_HasInventorySpace, ply, 1)
	if not ok then return ctx.finish("deferred", "not_ready", 30) end
	if not hasSpace then
		Flute.players.tell(ply, "inventory_full", { item = item })
		return ctx.finish("deferred", "inventory_full", 60)
	end
	ply:PS2_EasyAddItem(item, nil, false):Then(function()
		ctx.finish("done")
	end, function(code, reason)
		local text = tostring(reason or code or "Pointshop 2 error")
		if text:find("No space", 1, true) then return ctx.finish("deferred", "inventory_full", 60) end
		ctx.finish("failed", text:sub(1, 200))
	end)
end, function()
	return Pointshop2 ~= nil and Pointshop2.GetItemClassByName ~= nil and meta().PS2_EasyAddItem ~= nil
end)

return M
