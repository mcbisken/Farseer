-- Fiender nära dig (som ShamanAlerts räknar): namnskyltarna för levande, angripbara enheter inom ett
-- avstånd. Avståndet mäter spelet åt oss via räckvidden på vissa föremål (5, 10 eller 20 yd), och det går
-- att läsa även i strid. Säger spelet inget används en spells räckvidd (Stormstrike nära, en shock på
-- 20 yd), och i sista hand bara om enheten är i strid. Fiendernas namnskyltar måste vara påslagna.

local _, ns = ...
local EN = {}
ns.Enemies = EN

local RANGE_ITEMS = { [5] = 8149, [10] = 17626, [20] = 1191 }
local RANGE_SPELLS = {
	near = { "Stormstrike" },
	far = { "Earth Shock", "Flame Shock", "Frost Shock" },
}
local MAX_NAMEPLATES = 40

local KEEP = 0.2           -- sekunder ett svar gäller (rådgivaren och varningarna frågar flera gånger i sekunden)
local cache = { at = -1 }  -- [yards] = antal (false = går inte att räkna)
local itemsAsked = 0
EN.method = nil            -- hur avståndet senast mättes: "item", "spell" eller "combat"
EN.why = nil               -- varför det inte gick att räkna

-- Be spelet ladda mätföremålens data (utan den svarar räckviddsfrågan inte)
local function loadRangeItems()
	local request = C_Item and C_Item.RequestLoadItemDataByID
	if not request then return end
	for _, item in pairs(RANGE_ITEMS) do pcall(request, item) end
end

local function rangeSpell(kind)
	for _, name in ipairs(RANGE_SPELLS[kind]) do
		local id = ns.Spellbook:ID(name)
		if id then return id end
	end
end

-- Är enheten närmare än yards? true/false och hur det mättes, eller nil när spelet inte säger något.
local function unitWithin(unit, yards)
	local item = RANGE_ITEMS[yards]
	if item and C_Item and C_Item.IsItemInRange then
		local cached = true
		if C_Item.IsItemDataCachedByID then cached = ns.get(C_Item.IsItemDataCachedByID, item) == true end
		if cached then
			local r = ns.get(C_Item.IsItemInRange, item, unit)
			if type(r) == "boolean" then return r, "item" end
		elseif itemsAsked + 5 < GetTime() then
			itemsAsked = GetTime()
			loadRangeItems()
		end
	end
	local spell = rangeSpell(yards >= 20 and "far" or "near")
	if spell and C_Spell and C_Spell.IsSpellInRange then
		local r = ns.get(C_Spell.IsSpellInRange, spell, unit)
		if r ~= nil then return r == true or r == 1, "spell" end
	end
	return nil
end

-- true/false + metod; nil = spelet håller något hemligt (då går det inte att räkna)
local function enemyNear(unit, inCombat, yards)
	local okE, exists = pcall(UnitExists, unit)
	if not okE or ns.isSecret(exists) then return nil end
	if not exists then return false end
	local okA, attackable = pcall(UnitCanAttack, "player", unit)
	local okD, dead = pcall(UnitIsDeadOrGhost, unit)
	if not okA or not okD or ns.isSecret(attackable) or ns.isSecret(dead) then return nil end
	if not attackable or dead then return false end
	local fighting
	if UnitAffectingCombat then
		local ok, r = pcall(UnitAffectingCombat, unit)
		if ok and not ns.isSecret(r) then fighting = r and true or false end
	end
	-- I strid räknas inte den som står bredvid utan att vara med
	if inCombat and fighting == false then return false end
	local near, method = unitWithin(unit, yards)
	if near ~= nil then return near, method end
	if fighting ~= nil then return fighting, "combat" end
	return true, "combat"
end

-- Antal fiender inom yards (5, 10 eller 20; annat = 10), eller nil när det inte går att räkna
function EN:Near(yards)
	yards = RANGE_ITEMS[yards] and yards or 10
	local now = GetTime()
	if now - cache.at >= KEEP or now < cache.at then cache = { at = now } end
	local hit = cache[yards]
	if hit ~= nil then return hit or nil end
	cache[yards] = false
	EN.why = nil
	if GetCVar then
		local shown = ns.get(GetCVar, "nameplateShowEnemies")
		if shown == "0" or shown == 0 then
			EN.why = "enemy nameplates are off"
			return nil
		end
	end
	local inCombat = InCombatLockdown() and true or false
	local total, used = 0, nil
	for i = 1, MAX_NAMEPLATES do
		local near, how = enemyNear("nameplate" .. i, inCombat, yards)
		if near == nil then
			EN.why = "the game hides the nameplates' units"
			return nil
		end
		if how then used = how end
		if near then total = total + 1 end
	end
	cache[yards] = total
	EN.method = used
	return total
end

function EN:State()
	local n = self:Near(10)
	if n == nil then return "cannot count: " .. tostring(EN.why or "unknown") end
	local how = { item = "an item's range", spell = "a spell's range", combat = "combat state only" }
	return n .. " within 10 yd" .. (EN.method and (" (measured by " .. how[EN.method] .. ")") or "")
end
