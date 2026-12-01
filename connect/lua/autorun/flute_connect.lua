if SERVER then
	AddCSLuaFile("flute/core/json.lua")
	AddCSLuaFile("flute/lang/init.lua")
	AddCSLuaFile("flute/lang/en.lua")
	AddCSLuaFile("flute/lang/ru.lua")
	AddCSLuaFile("flute/lang/uk.lua")
	AddCSLuaFile("flute/cl/init.lua")
	AddCSLuaFile("flute/cl/menu.lua")
	include("flute/sv/init.lua")
else
	include("flute/cl/init.lua")
end
