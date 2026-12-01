local json = Flute.json
local T = Flute.T

local M = { parts = {}, materials = {} }
Flute.menu = M

local function findPath(item, id, path)
	path = path or {}
	if type(item) ~= "table" or item.type ~= "page" then return nil end
	path[#path + 1] = item
	if item.id == id then return path end
	for _, child in ipairs(item.items or {}) do
		local found = findPath(child, id, path)
		if found then return found end
	end
	path[#path] = nil
	return nil
end

local function click(id, confirmed, value)
	net.Start("flute_menu_click")
	net.WriteString(id)
	net.WriteBool(confirmed == true)
	net.WriteBool(value == true)
	local page = M.stack and M.stack[#M.stack]
	net.WriteString(page and page.id or "")
	net.SendToServer()
end

local function ask(text, title, onYes)
	Derma_Query(text, title or "", T("ui_yes"), onYes, T("ui_no"))
end

local function wrapped(parent, text, font)
	local label = parent:Add("DLabel")
	label:Dock(TOP)
	label:DockMargin(4, 4, 4, 4)
	label:SetFont(font or "DermaDefault")
	label:SetText(text)
	label:SetWrap(true)
	label:SetAutoStretchVertical(true)
	return label
end

local function image(parent, url)
	local path = url:match("^https?://[^?#]+%.(%a+)") or ""
	local ext = path:lower()
	if ext ~= "png" and ext ~= "jpg" and ext ~= "jpeg" then return end
	local img = parent:Add("DImage")
	img:Dock(TOP)
	img:SetTall(140)
	img:DockMargin(4, 4, 4, 4)
	img:SetKeepAspect(true)
	local cached = M.materials[url]
	if cached then return img:SetMaterial(cached) end
	http.Fetch(url, function(body)
		file.CreateDir("flute/img")
		local name = "flute/img/" .. util.CRC(url) .. "." .. ext
		file.Write(name, body)
		M.materials[url] = Material("data/" .. name)
		if IsValid(img) then img:SetMaterial(M.materials[url]) end
	end)
end

local function button(parent, text, onClick)
	local b = parent:Add("DButton")
	b:Dock(TOP)
	b:DockMargin(4, 2, 4, 2)
	b:SetTall(30)
	b:SetText(text)
	b.DoClick = onClick
	return b
end

local render

local function renderItem(list, item)
	local label = item.label or item.label_short or ""
	if item.type == "page" then
		button(list, label .. "  ›", function()
			M.stack[#M.stack + 1] = item
			render()
		end)
	elseif item.type == "info" then
		wrapped(list, label)
	elseif item.type == "toggle" then
		button(list, label .. ": " .. T(item.value and "ui_on" or "ui_off"), function() click(item.id, false, not item.value) end)
	elseif item.type == "button" then
		local text = item.price_label and (label .. "  ·  " .. item.price_label) or label
		local b = button(list, text, function()
			local action = type(item.action) == "table" and item.action or {}
			if action.type == "confirm" then
				ask(action.text or T("ui_confirm"), label, function() click(item.id, true) end)
			else
				click(item.id, false)
			end
		end)
		if item.disabled then
			b:SetEnabled(false)
			if item.reason then
				b:SetTooltip(item.reason)
				wrapped(list, item.reason, "DermaDefault"):SetTextColor(Color(200, 200, 200))
			end
		end
	end
end

render = function()
	local frame, page = M.frame, M.stack[#M.stack]
	if not IsValid(frame) or not page then return end
	frame:SetTitle(page.label or "")
	frame.list:Clear()
	if type(page.image) == "string" then image(frame.list, page.image) end
	if type(page.description) == "string" and page.description ~= "" then wrapped(frame.list, page.description) end
	for _, item in ipairs(page.items or {}) do renderItem(frame.list, item) end
	frame.back:SetVisible(#M.stack > 1)
end

local function open(root, pageId)
	local path = pageId and findPath(root, pageId) or { root }
	if not IsValid(M.frame) then
		local frame = vgui.Create("DFrame")
		frame:SetSize(math.min(560, ScrW() - 40), math.min(620, ScrH() - 40))
		frame:Center()
		frame:MakePopup()
		local footer = frame:Add("DPanel")
		footer:Dock(BOTTOM)
		footer:SetTall(34)
		footer:SetPaintBackground(false)
		frame.back = footer:Add("DButton")
		frame.back:Dock(LEFT)
		frame.back:SetWide(120)
		frame.back:SetText("‹ " .. T("ui_back"))
		frame.back.DoClick = function()
			if #M.stack > 1 then M.stack[#M.stack] = nil end
			render()
		end
		local close = footer:Add("DButton")
		close:Dock(RIGHT)
		close:SetWide(120)
		close:SetText(T("ui_close"))
		close.DoClick = function() frame:Close() end
		frame.list = frame:Add("DScrollPanel")
		frame.list:Dock(FILL)
		M.frame = frame
	end
	M.root = root
	M.stack = path
	render()
end

net.Receive("flute_menu", function()
	local index, total = net.ReadUInt(8), net.ReadUInt(8)
	local part = net.ReadData(net.ReadUInt(16))
	if index == 1 then M.parts = {} end
	M.parts[index] = part
	if index < total then return end
	local packed = table.concat(M.parts)
	M.parts = {}
	local decoded = json.decode(util.Decompress(packed) or "")
	if type(decoded) == "table" and type(decoded.root) == "table" then open(decoded.root, decoded.page) end
end)

net.Receive("flute_menu_confirm", function()
	local id, text = net.ReadString(), net.ReadString()
	ask(text ~= "" and text or T("ui_confirm"), "", function() click(id, true) end)
end)

net.Receive("flute_menu_close", function()
	if IsValid(M.frame) then M.frame:Remove() end
end)
