-- Förråd: säger till när något du brukar köpa börjar ta slut (som ShamanAlerts gör): vatten, Ankh,
-- manapotions, vapenstenar/olja och hållbarhet, plus det som inte får saknas: totemföremålen och
-- Hearthstone, och (valfritt) lediga platser i väskorna. Räknas utanför strid. En varning kommer när något
-- går under sin gräns, och igen när du kommer till en stad eller öppnar en handlare medan det fortfarande
-- är lågt. Drycker och potions räknas bara om de passar din level.

local _, ns = ...
local SU = ns.module("Supplies")

local MIN_LEVEL = 10      -- inga förrådsvarningar för helt nya karaktärer
local AGAIN = 60          -- sekunder mellan två påminnelser (stad/handlare)

-- { itemID, level }: kända drycker och potions (Classic). Det som passar är din levels översta steg.
local DRINKS = {
	{ 159, 1 }, { 1179, 5 }, { 1205, 15 }, { 1708, 25 }, { 1645, 35 }, { 8766, 45 },
	-- Magikerns vatten
	{ 5350, 1 }, { 2288, 5 }, { 2136, 15 }, { 3772, 25 }, { 8077, 35 }, { 8078, 45 }, { 8079, 55 },
}
local MANA_POTIONS = { { 2455, 5 }, { 3385, 14 }, { 3827, 22 }, { 6149, 31 }, { 13443, 41 }, { 13444, 49 } }
local DRINK_SPAN, POTION_SPAN = 15, 20   -- hur många levels under din som fortfarande räknas
local ANKH = 17030
SU.DRINKS, SU.MANA_POTIONS = DRINKS, MANA_POTIONS

local function cfg() return ns.char.supplies end

local function itemCount(id)
	local n = ns.get(C_Item and C_Item.GetItemCount, id)
	if type(n) ~= "number" then n = ns.get(GetItemCount, id) end
	return type(n) == "number" and n or nil
end

local function level()
	local l = ns.get(UnitLevel, "player")
	return type(l) == "number" and l or nil
end

-- Antal i väskorna av det som passar din level; nil = går inte att räkna
local function countSuited(list, span)
	local lvl = level()
	if not lvl then return nil end
	local total = 0
	for _, it in ipairs(list) do
		if it[2] <= lvl and it[2] >= lvl - span then
			local n = itemCount(it[1])
			if n == nil then return nil end
			total = total + n
		end
	end
	return total
end

-- Use-effektens namn avgör sorten: allt vatten har "Drink", alla manapotions "Restore Mana". Så räknas
-- även drycker och potions som inte står i listorna (Forevers egna). Namnen slås också upp på klientens språk.
local KINDS = {
	drink = { names = { "Drink", "Refreshment" }, ids = { 430 } },
	potion = { names = { "Restore Mana" }, ids = { 437 } },
}
local function kindNames(kind)
	local k = KINDS[kind]
	if not k.set then
		k.set = {}
		for _, n in ipairs(k.names) do k.set[n] = true end
		for _, id in ipairs(k.ids) do
			local n = C_Spell and C_Spell.GetSpellName and ns.get(C_Spell.GetSpellName, id)
			if type(n) == "string" then k.set[n] = true end
		end
	end
	return k.set
end

local function minLevel(id)
	local info = C_Item and C_Item.GetItemInfo
	if not info then return nil end
	local ok, _, _, _, _, min = ns.getAll(info, id)
	return ok and type(min) == "number" and min or nil
end

-- Antal i väskorna av en sort som passar din level. Listan ger leveln för kända föremål; okända känns
-- igen på use-effekten. Utan väskläsning räknas bara listan. nil = går inte att räkna.
local function countKind(kind, list, span)
	local C = C_Container
	if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return countSuited(list, span) end
	local lvl = level()
	if not lvl then return nil end
	local known = {}
	for _, it in ipairs(list) do known[it[1]] = it[2] end
	local names = kindNames(kind)
	local total = 0
	for bag = 0, (tonumber(NUM_BAG_SLOTS) or 4) do
		local slots = ns.get(C.GetContainerNumSlots, bag)
		for slot = 1, (type(slots) == "number" and slots or 0) do
			local info = ns.get(C.GetContainerItemInfo, bag, slot)
			local id = ns.field(info, "itemID")
			if id then
				local lv, match = known[id], known[id] ~= nil
				if not match then
					local spell = C_Item and C_Item.GetItemSpell and ns.get(C_Item.GetItemSpell, id)
					if type(spell) == "string" and names[spell] then match, lv = true, minLevel(id) end
				end
				-- Okänd level (föremålet är inte laddat än): räkna det hellre än att varna i onödan
				if match and (lv == nil or (lv <= lvl and lv >= lvl - span)) then
					local n = ns.field(info, "stackCount")
					total = total + (type(n) == "number" and n or 1)
				end
			end
		end
	end
	return total
end

local TOTEM_ITEMS = {
	{ el = "EARTH", item = 5175, name = "Earth Totem" },
	{ el = "FIRE", item = 5176, name = "Fire Totem" },
	{ el = "WATER", item = 5177, name = "Water Totem" },
	{ el = "AIR", item = 5178, name = "Air Totem" },
}
local HEARTHSTONE = 6948
SU.TOTEM_ITEMS = TOTEM_ITEMS

-- Lediga platser i vanliga väskor (inte örtväskor och liknande); nil = går inte att läsa
local function freeSlots()
	local get = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
	if not get then return nil end
	local total = 0
	for bag = 0, (tonumber(NUM_BAG_SLOTS) or 4) do
		local ok, free, family = ns.getAll(get, bag)
		if ok and type(free) == "number" and (family == nil or family == 0) then total = total + free end
	end
	return total
end

local function wantsStones()
	local spec = ns.char.bisSpec or (ns.Spec and ns.Spec.Detect and ns.Spec:Detect())
	return spec == "enhancement" and "melee" or "caster"
end

-- value() ger antalet (eller procenten), nil = okänt. usable() = hör förrådet till den här karaktären.
local SUPPLIES = {
	{ key = "water", name = "Water", default = 10, on = true,
		value = function() return countKind("drink", DRINKS, DRINK_SPAN) end },
	{ key = "ankh", name = "Ankh", default = 2, on = true,
		usable = function()
			return ns.Spellbook:Knows("Reincarnation") and not (ns.Leveling and ns.Leveling:ReagentFree())
		end,
		value = function() return itemCount(ANKH) end },
	{ key = "potion", name = "Mana potions", default = 2, on = false,
		value = function() return countKind("potion", MANA_POTIONS, POTION_SPAN) end },
	{ key = "stone", default = 2, on = false,
		name = function() return wantsStones() == "melee" and "Weapon stones" or "Weapon oil" end,
		value = function()
			if not (ns.Leveling and ns.Leveling.OilsInBags) then return nil end
			return (ns.Leveling:OilsInBags(wantsStones()))
		end },
	{ key = "repair", name = "Durability", default = 30, on = true, percent = true,
		value = function()
			local d = ns.Leveling and ns.Leveling.LowestDurability and ns.Leveling:LowestDurability()
			return d and math.floor(d) or nil
		end },
	-- Totemföremålen (Earth/Fire/Water/Air Totem): utan dem går elementets totems inte att lägga. Bevakas
	-- för de element du kan ett totem i. flag = finns/saknas, ingen gräns.
	{ key = "totems", name = "Totem items", on = true, flag = true,
		usable = function() return next(SU:TotemItems()) ~= nil end,
		check = function()
			local missing = {}
			for _, t in ipairs(TOTEM_ITEMS) do
				if SU:TotemItems()[t.el] then
					local n = itemCount(t.item)
					if n == nil then return nil end
					if n == 0 then table.insert(missing, t.name) end
				end
			end
			if #missing == 0 then return false, "Totem items ok" end
			return true, table.concat(missing, ", ") .. " missing"
		end },
	{ key = "hearth", name = "Hearthstone", on = true, flag = true,
		check = function()
			local n = itemCount(HEARTHSTONE)
			if n == nil then return nil end
			if n > 0 then return false, "Hearthstone ok" end
			return true, "Hearthstone missing"
		end },
	{ key = "bags", name = "Bag space", default = 4, on = false, suffix = "free",
		value = function() return freeSlots() end },
}
SU.SUPPLIES = SUPPLIES

-- Elementen du kan lägga totems i: { EARTH = true, ... }
function SU:TotemItems()
	local els = {}
	for name, info in pairs(ns.TOTEMS or {}) do
		if info.el and not els[info.el] and ns.Spellbook:Knows(name) then els[info.el] = true end
	end
	return els
end

local function nameOf(def) return type(def.name) == "function" and def.name() or def.name end

function SU:Enabled(def)
	local c = cfg()
	local v = c[def.key]
	if v == nil then return def.on end
	return v and true or false
end
function SU:Limit(def)
	local v = tonumber(cfg()[def.key .. "Min"])
	return v or def.default
end

-- { { def, name, value, low, text } } för de förråd som är på och hör till karaktären
function SU:Status()
	local out = {}
	for _, def in ipairs(SUPPLIES) do
		if self:Enabled(def) and (not def.usable or def.usable()) then
			local name = nameOf(def)
			if def.flag then
				-- Finns/saknas: check() ger (saknas?, text), nil = går inte att läsa
				local low, text = def.check()
				table.insert(out, { def = def, name = name, value = low ~= nil and (low and 0 or 1) or nil, limit = 1,
					low = low == true, text = low == nil and (name .. " ?") or text })
			else
				local v = def.value()
				local limit = self:Limit(def)
				local text
				if v == nil then
					text = name .. " ?"
				elseif def.percent then
					text = string.format("%s %d %%", name, v)
				elseif def.suffix then
					text = string.format("%s %d %s", name, v, def.suffix)
				else
					text = string.format("%s %d", name, v)
				end
				table.insert(out, { def = def, name = name, value = v, limit = limit, low = v ~= nil and v < limit, text = text })
			end
		end
	end
	return out
end

-- En rad med allt (inställningarna och /farseer supplies)
function SU:Summary()
	local parts = {}
	for _, s in ipairs(self:Status()) do
		table.insert(parts, s.low and ("|cffff8040" .. s.text .. "|r") or s.text)
	end
	if #parts == 0 then return "Nothing is being watched." end
	return table.concat(parts, "  ·  ")
end

local warned = {}         -- [key] = true: redan varnat för den här bristen
local lastWarn = 0

local function quietNow()
	if InCombatLockdown() then return true end
	if ns.get(UnitIsDeadOrGhost, "player") == true or ns.get(UnitOnTaxi, "player") == true then return true end
	local lvl = level()
	if lvl and lvl < MIN_LEVEL then return true end
	if cfg().noInstances ~= false and ns.get(IsInInstance) == true then return true end
	return false
end

-- reason: nil = något ändrades (varnar bara för nya brister), "town"/"merchant" = påminn om allt som är lågt
function SU:Check(reason)
	local c = cfg()
	if not c or c.on == false or quietNow() then return nil end
	local low, fresh = {}, false
	for _, s in ipairs(self:Status()) do
		if s.low then
			table.insert(low, s)
			if not warned[s.def.key] then fresh = true end
			warned[s.def.key] = true
		elseif s.value ~= nil then
			warned[s.def.key] = nil   -- påfyllt: varna igen nästa gång det tar slut
		end
	end
	if #low == 0 then return nil end
	local now = GetTime()
	local remind = (reason == "town" or reason == "merchant") and now - lastWarn >= AGAIN
	if not (fresh or remind) then return nil end
	lastWarn = now
	local parts = {}
	for _, s in ipairs(low) do table.insert(parts, s.text) end
	local text = table.concat(parts, "  ·  ")
	local where = reason == "merchant" and "Stock up here: " or reason == "town" and "Stock up while you're in town: " or "Running low: "
	ns.Alert:Flash("supplies", "Interface\\Icons\\INV_Misc_Bag_08", "LOW SUPPLIES", where .. text, { 1, 0.6, 0.25 }, 5, "info")
	ns.print("|cffff8040low supplies|r: %s", text)
	return low
end

function SU:Forget()
	wipe(warned)
	lastWarn = 0
end

-- Väskorna ändras ofta i klungor (loot, köp): räkna en gång när det lugnat sig. En väntande påminnelse
-- (stad/handlare) ligger kvar även om en vanlig väskhändelse kommer efter.
local token = 0
local pending
function SU:Soon(reason)
	pending = reason or pending
	token = token + 1
	local mine = token
	C_Timer.After(1.5, function()
		if mine ~= token then return end
		local why = pending
		pending = nil
		local ok, err = pcall(SU.Check, SU, why)
		if not ok then ns.report(err) end
	end)
end

function SU:OnShamanLogin()
	ns.on("BAG_UPDATE_DELAYED", function() SU:Soon() end)
	ns.on("UPDATE_INVENTORY_DURABILITY", function() SU:Soon() end)
	ns.on("PLAYER_ENTERING_WORLD", function() SU:Soon() end)
	ns.on("MERCHANT_SHOW", function() SU:Soon("merchant") end)
	ns.on("PLAYER_UPDATE_RESTING", function()
		if ns.get(IsResting) == true then SU:Soon("town") end
	end)
	ns.listen("COMBAT_END", function() SU:Soon() end)
	ns.listen("SPEC_CHANGED", function() SU:Soon() end)
end
