-- Ljud som spelet spelar självt (C_UnitAuras.AddAuraSound): när en buff kommer, får fler stackar eller
-- försvinner. Addonet får inte veta att det hände, så ljuden fungerar även i strid där buffarna är dolda.
--   skölden faller av (Lightning/Water Shield)   -> ShieldLost.ogg
--   Clearcasting procar                          -> Proc.ogg
--   ny Maelstrom-stack                           -> Stack.ogg
-- Ljuden registreras hos spelet per buff-ID, utanför strid. Filerna räknas fram av tools/make_sounds.py.
-- (Klangen för buffar från andra sköts av Modules/CharAlerts.lua på samma sätt.)

local _, ns = ...
local AS = ns.module("AuraSounds")

local MEDIA = "Interface\\AddOns\\Farseer\\Media\\"

local function cfg() return ns.char.procs end

local function shieldIDs()
	local list = {}
	for _, s in ipairs(ns.SHIELDS) do
		for _, id in ipairs(ns.SHIELD_IDS[s] or {}) do table.insert(list, id) end
	end
	return list
end

local function knowsShield()
	for _, s in ipairs(ns.SHIELDS) do
		if ns.Spellbook:Knows(s) then return true end
	end
	return false
end

local function procIDs(key)
	for _, d in ipairs(ns.Procs.PROCS or {}) do
		if d.key == key then return d.ids or {} end
	end
	return {}
end

-- key = inställningen i ns.char.procs, triggers = namnen i Enum.UnitAuraSoundTrigger
local SOUNDS = {
	{ key = "soundShield", default = true, triggers = { "Removed" }, file = "ShieldLost.ogg",
		ids = shieldIDs, usable = knowsShield },
	{ key = "soundClearcast", default = false, triggers = { "Added" }, file = "Proc.ogg",
		ids = function() return procIDs("clearcast") end },
	{ key = "soundMaelstrom", default = false, triggers = { "Added", "ApplicationsIncreased" }, file = "Stack.ogg",
		ids = function() return ns.MAELSTROM_BUFF or {} end,
		usable = function() return ns.Spellbook:Knows("Maelstrom Weapon") end },
}
AS.SOUNDS = SOUNDS

local regs = {}
local pending = true
local state = "not set up"

function AS:Enabled(def)
	local v = cfg()[def.key]
	if v == nil then return def.default end
	return v and true or false
end

-- Registrera om ljuden efter inställningarna. Bara utanför strid och när auror går att läsa.
function AS:Setup()
	local AG = ns.AuraGate
	if InCombatLockdown() or (AG and AG.AurasSecret()) then
		pending = true
		return false
	end
	pending = false
	local U = C_UnitAuras
	if U and U.RemoveAuraSound then
		for _, reg in ipairs(regs) do pcall(U.RemoveAuraSound, reg) end
	end
	regs = {}
	local trig = Enum and Enum.UnitAuraSoundTrigger
	if not (U and U.AddAuraSound and trig) then
		state = "this client cannot play aura sounds"
		return true
	end
	for _, def in ipairs(SOUNDS) do
		if self:Enabled(def) and (not def.usable or def.usable()) then
			for _, name in ipairs(def.triggers) do
				local t = trig[name]
				if t ~= nil then
					for _, id in ipairs(def.ids()) do
						local ok, reg = pcall(U.AddAuraSound, t,
							{ unitToken = "player", spellID = id, outputChannel = "Master", soundFileName = MEDIA .. def.file })
						if ok and reg then table.insert(regs, reg) end
					end
				end
			end
		end
	end
	state = #regs .. " sound(s) played by the game"
	return true
end

-- Inställningarna ändrades (eller nya spells): registrera om vid nästa tillfälle
function AS:Changed()
	pending = true
	self:Setup()
end

function AS:Count() return #regs end
function AS:State() return state end

-- Provlyssna en fil (inställningarna)
function AS:Play(def)
	if PlaySoundFile then pcall(PlaySoundFile, MEDIA .. def.file, "Master") end
end

function AS:OnShamanLogin()
	ns.listen("PROCS_CHANGED", function() AS:Changed() end)
	ns.listen("SPELLS_CHANGED", function() AS:Changed() end)
	ns.listen("PROFILE_LOADED", function() AS:Changed() end)
	ns.listen("COMBAT_END", function() if pending then AS:Setup() end end)
	-- En encounter- eller PvP-låsning kan släppa först efter striden (som i Procs)
	ns.on("ADDON_RESTRICTION_STATE_CHANGED", function()
		C_Timer.After(0.2, function() if pending and not InCombatLockdown() then AS:Setup() end end)
	end)
	ns.on("PLAYER_ENTERING_WORLD", function() C_Timer.After(2, function() AS:Changed() end) end)
end
