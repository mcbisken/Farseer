-- Förråd: säger till när något du brukar köpa börjar ta slut (som ShamanAlerts gör): vatten, Ankh,
-- manapotions, vapenstenar/olja och hållbarhet. Räknas utanför strid. En varning kommer när något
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
}
SU.SUPPLIES = SUPPLIES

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
			local v = def.value()
			local limit = self:Limit(def)
			local name = nameOf(def)
			table.insert(out, { def = def, name = name, value = v, limit = limit,
				low = v ~= nil and v < limit,
				text = v == nil and (name .. " ?") or (def.percent and string.format("%s %d %%", name, v) or string.format("%s %d", name, v)) })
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
