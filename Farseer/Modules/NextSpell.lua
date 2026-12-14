-- Rotationen: går igenom prioritetslistan för din spec (Data\Rotation.lua, Wowheads Forever-guider) och säger
-- vilket steg som gäller nu. Två ramar visar svaret: ikonen "nästa spell" här (Enhancement och Elemental) och
-- hela listan i Modules\RotationList.lua (alla tre specs).
-- Cooldowns och auror går inte att läsa i strid, så allt räknas från dina egna casts: Stormstrike och
-- shocks via HUD:ens klocka, Flame Shock via HUD:ens timer, övriga via klockorna här.

local _, ns = ...
local NX = ns.module("NextSpell")

local REFRESH = 1.5       -- Flame Shock läggs om när så här lite tid är kvar (sekunder)
local frame
local castAt = {}         -- [spell] = tid för din senaste cast
local previewUntil = 0

-- Används när klienten inte ger spellens grundcooldown
local FALLBACK_CD = {
	["Fire Nova"] = 10, ["Chain Lightning"] = 6, ["Lava Burst"] = 8, ["Riptide"] = 6,
	["Lightning Mastery"] = 180, ["Elemental Mastery"] = 180, ["Rage of the Farseer"] = 120,
	["Blood Fury"] = 120, ["Berserking"] = 180,
}
NX.FALLBACK_CD = FALLBACK_CD

local function cfg() return ns.char.nextSpell end
local function bar() return ns.char.bars.next end
local function knows(spell) return ns.Spellbook:Knows(spell) end

local function baseCooldown(spell)
	local id = ns.Spellbook:ID(spell)
	local ms = id and GetSpellBaseCooldown and ns.get(GetSpellBaseCooldown, id)
	if type(ms) == "number" and ms > 0 then return ms / 1000 end
	return FALLBACK_CD[spell]
end
NX.BaseCooldown = baseCooldown

-- Redo enligt egen klocka? Stormstrike och shocks har HUD:en redan en klocka för.
function NX:Ready(spell, now)
	now = now or GetTime()
	if spell == "Stormstrike" then return ns.HUD:Ready("Stormstrike", now) end
	if spell == "Earth Shock" or spell == "Flame Shock" or spell == "Frost Shock" then return ns.HUD:Ready("Earth Shock", now) end
	local at = castAt[spell]
	if not at then return true end
	local cd = baseCooldown(spell)
	if not cd or now - at >= cd then
		castAt[spell] = nil
		return true
	end
	return false
end

local function hostileTarget()
	return ns.get(UnitExists, "target") == true and ns.get(UnitCanAttack, "player", "target") == true
		and ns.get(UnitIsDeadOrGhost, "target") ~= true
end
NX.HostileTarget = hostileTarget

local function fireStanding() return ns.Totems:SlotStanding(ns.SLOT.FIRE) == true end

-- Vilken lista gäller: specen från talangerna, eller ditt eget val på fliken Rotation
function NX:Spec()
	local want = cfg().spec
	if ns.ROTATION[want] then return want end
	local s = ns.Spec and ns.Spec:Current()
	if ns.ROTATION[s] then return s end
	return nil
end

-- "single" eller "aoe". Skada: flera fiender nära dig (gränsen på fliken Around you). Restoration: grupplistan
-- i en raid, annars den för ett mål (vem som är skadad går inte att se).
function NX:Mode(spec)
	spec = spec or self:Spec()
	if spec == "restoration" then
		return ns.get(IsInRaid) == true and "aoe" or "single"
	end
	if cfg().aoe ~= false and ns.Advisor ~= nil and ns.Advisor:AoeCount() ~= nil then return "aoe" end
	return "single"
end

-- Spellen ett steg står för. Eld-totemet: guidens, eller ditt eget val mot en fiende; det andra om du inte kan det.
local OTHER_FIRE = { ["Magma Totem"] = "Searing Totem", ["Searing Totem"] = "Magma Totem" }
local function stepSpell(step, mode)
	if step.totem then
		local want = step.totem
		local own = cfg().fireTotem
		if mode == "single" and OTHER_FIRE[own] then want = own end
		if not knows(want) and knows(OTHER_FIRE[want]) then return OTHER_FIRE[want] end
		return want
	end
	-- Rasförmågan: den offensiva du har (Blood Fury för orc, Berserking för troll), annars finns steget inte
	if step.racial then
		for _, r in ipairs(ns.RACIAL_OFFENSIVE) do
			if knows(r) then return r end
		end
		return nil
	end
	if step.alt and not knows(step.spell) and knows(step.alt) then return step.alt end
	return step.spell
end

-- Villkoren i Data\Rotation.lua: gäller steget nu, och varför (x = läget, se NX:Steps)
local WHEN = {
	nofire = function(x) return not x.fire, "no fire totem" end,
	flame = function(x) return x.shock and x.flame <= REFRESH, "Flame Shock is down" end,
	cooldown = function(x, spell) return NX:Ready(spell, x.now), "cooldown" end,
	strike = function(x, spell) return NX:Ready(spell, x.now) and ns.HUD.InRange(spell) ~= false, "off cooldown" end,
	maelstrom = function()
		local mw = ns.Procs and ns.Procs:Maelstrom()
		return type(mw) == "number" and mw >= (ns.MAELSTROM_MAX or 5), "5 Maelstrom"
	end,
	shock = function(x) return x.shock, "shock ready" end,
	nova = function(x, spell, step)
		if not (x.fire and NX:Ready(spell, x.now)) then return false end
		if step.min and (x.count or 0) < step.min then return false end
		return true, x.aoe and "several enemies" or "off cooldown"
	end,
	ready = function(x, spell) return NX:Ready(spell, x.now), x.aoe and "several enemies" or "off cooldown" end,
	lava = function(x, spell) return NX:Ready(spell, x.now) and x.flame > REFRESH, "Flame Shock is up" end,
	filler = function() return true, "filler" end,
}

-- Stegen i listan som gäller nu, bara spells du kan: { spell, text, lit, pick, why, manual }.
--   lit = går att trycka nu, pick = det första sådana steget (det listan säger), manual = ditt eget val
--   (läkning, och totem/cooldowns när du har stängt av dem): lyser när den är redo men föreslås aldrig.
-- Tabellen återanvänds vid nästa anrop: läs den direkt, spara den inte.
local steps, pool = {}, {}
function NX:Steps(now, spec, mode)
	now = now or GetTime()
	spec = spec or self:Spec()
	local lists = spec and ns.ROTATION[spec]
	if not lists then return nil end
	mode = mode or self:Mode(spec)
	local c = cfg()
	local x = pool.x or {}
	pool.x = x
	x.now, x.aoe, x.fire = now, mode == "aoe", fireStanding()
	x.flame, x.shock = ns.HUD:FlameLeft(now), ns.HUD:Ready("Earth Shock", now)
	x.count = ns.Advisor ~= nil and ns.Advisor:AoeCount() or nil
	local n, picked = 0, false
	for _, step in ipairs(lists[mode]) do
		local spell = not step.note and stepSpell(step, mode)
		if spell and knows(spell) then
			local manual = step.when == "manual" or (step.when == "nofire" and c.totem == false)
				or (step.when == "cooldown" and not c.cooldowns)
			local lit, why
			if manual then
				if step.totem then lit = not x.fire else lit = self:Ready(spell, now) end
			else
				lit, why = WHEN[step.when](x, spell, step)
			end
			n = n + 1
			local row = pool[n] or {}
			pool[n] = row
			row.spell, row.text, row.manual, row.lit, row.why = spell, step.text, manual, lit and true or false, why
			row.pick = (lit and not manual and not picked) or false
			if row.pick then picked = true end
			steps[n] = row
		end
	end
	for i = #steps, n + 1, -1 do steps[i] = nil end
	return steps, spec, mode
end

-- Spellen att trycka nu och varför (nil = inget att föreslå)
function NX:Pick(now)
	local list = self:Steps(now)
	if not list then return nil end
	for _, s in ipairs(list) do
		if s.pick then return s.spell, s.why end
	end
	return nil
end

-- Hur många steg du kan i en lista (ramen i RotationList.lua byggs för den längsta)
function NX:Count(spec, mode)
	local lists = ns.ROTATION[spec]
	local n = 0
	for _, step in ipairs(lists and lists[mode] or {}) do
		local spell = not step.note and stepSpell(step, mode)
		if spell and knows(spell) then n = n + 1 end
	end
	return n
end

-- Listan som guiden skriver den, för fliken Rotation: { name, icon, text, known, note }. Även steg du inte
-- har lärt dig än (known = false) och sådant addonet inte kan avgöra (note).
function NX:Reference(spec, mode)
	local lists = ns.ROTATION[spec]
	local out = {}
	for _, step in ipairs(lists and lists[mode] or {}) do
		local spell = not (step.note and step.name) and stepSpell(step, mode) or nil
		-- En rasförmåga din ras inte har står inte med alls
		local absent = step.racial and not spell
		local known = not absent and (spell == nil or knows(spell))
		if not absent and (known or not step.extra) then
			table.insert(out, { name = step.name or spell, icon = ns.spellIcon(step.icon or spell), text = step.text,
				known = known, note = step.note == true })
		end
	end
	return out
end

-- Listan i ord: "Enhancement — One enemy: A > B. Several enemies: C > D."
function NX:ListText(spec)
	spec = spec or self:Spec()
	if not spec then return "No list yet: Farseer can't tell your spec. Pick a list on the Rotation tab." end
	local parts = {}
	for _, mode in ipairs({ "single", "aoe" }) do
		local names = {}
		for _, r in ipairs(self:Reference(spec, mode)) do
			if not r.note then table.insert(names, r.name) end
		end
		table.insert(parts, ns.ROTATION_MODES[spec][mode] .. ": " .. table.concat(names, " > "))
	end
	return "|cffffd100" .. (ns.SPEC_NAME[spec] or spec) .. "|r  " .. table.concat(parts, ".  ") .. "."
end

---------------------------------------------------------------------------------------------------
-- Ikonen
---------------------------------------------------------------------------------------------------
function NX:Build()
	if frame then return frame end
	local T = ns.Theme
	local b = bar()
	frame = CreateFrame("Frame", "FarseerNextSpell", UIParent)
	frame:SetFrameStrata("MEDIUM")
	frame.icon = frame:CreateTexture(nil, "ARTWORK")
	frame.icon:SetAllPoints()
	frame.key = frame:CreateFontString(nil, "OVERLAY", T.Font("FarseerFontKey"))
	frame.key:SetPoint("TOPRIGHT", -2, -2)
	frame.label = frame:CreateFontString(nil, "OVERLAY", T.Font("FarseerFontLabel"))
	frame.label:SetPoint("TOP", frame, "BOTTOM", 0, -2)
	T.SkinIcon(frame)
	-- Blå kant: skiljer förslaget från cooldown-ikonerna
	if not T.Classic() then T.Border(frame, { T.C.accent[1], T.C.accent[2], T.C.accent[3], 0.9 }, "OVERLAY", 1) end
	ns.placeFrame(frame, b)
	ns.makeMovable(frame, b, "Farseer: next spell")
	frame:Hide()
	self:Layout()
	return frame
end

function NX:Layout()
	if not frame then return end
	local b = bar()
	local size = tonumber(b.size) or 46
	frame:SetSize(size, size)
	ns.placeFrame(frame, b)
	self:Update()
end

function NX:Frame() return frame end
function NX:Shown() return frame ~= nil and frame:IsShown() and frame.spell or nil end

local function show(spell, why)
	if frame.spell ~= spell then
		frame.spell = spell
		frame.icon:SetTexture(ns.spellIcon(spell))
		local key = cfg().key ~= false and ns.BindingEngine:SpellKey(spell) or nil
		frame.key:SetText(key and ns.BindingEngine:ShortKey(key) or "")
	end
	frame.why = why
	frame.label:SetText(cfg().label and spell or "")
	-- Utom räckvidd: röd ikon (du behöver gå närmare, inte trycka)
	if ns.HUD.InRange(spell) == false then frame.icon:SetVertexColor(1, 0.35, 0.35) else frame.icon:SetVertexColor(1, 1, 1) end
	frame:Show()
end

function NX:Update()
	if not frame then return end
	local now = GetTime()
	local b = bar()
	if not b.show or not ns.isShaman then frame:Hide() return end
	local spec = self:Spec()
	if now < previewUntil or not ns.char.locked then
		show(frame.spell or (spec == "elemental" and "Lightning Bolt" or "Stormstrike"), "preview")
		return
	end
	-- I strid mot ett fientligt mål som inte är en spelare (listorna gäller PvE). En healer väljer själv:
	-- Restoration har bara listan.
	if spec == "restoration" or not (InCombatLockdown() and hostileTarget()) or ns.get(UnitIsPlayer, "target") == true then
		frame:Hide()
		frame.spell = nil
		return
	end
	local spell, why = self:Pick(now)
	if spell then show(spell, why) else frame:Hide(); frame.spell = nil end
end

function NX:Preview(seconds)
	self:Build()
	previewUntil = GetTime() + (seconds or 3)
	self:Update()
	C_Timer.After((seconds or 3) + 0.05, function() NX:Update() end)
end

function NX:State()
	local b = bar()
	if not b.show then return "off" end
	local spec = self:Spec()
	if not spec then return "no list: spec unknown (pick one on the Rotation tab)" end
	if spec == "restoration" then return "restoration list: the icon is for Enhancement and Elemental" end
	local spell, why = self:Pick()
	return string.format("%s list, now: %s", spec, spell and (spell .. " (" .. tostring(why) .. ")") or "nothing")
end

function NX:OnShamanLogin()
	self:Build()
	ns.every(0.1, "next-spell", function() NX:Update() end)
	ns.listen("PLAYER_CAST", function(name)
		if type(name) == "string" then castAt[name] = GetTime() end
		NX:Update()
	end)
	for _, msg in ipairs({ "BARS_LAYOUT", "PROFILE_LOADED", "LOCK_CHANGED" }) do
		ns.listen(msg, function() NX:Layout() end)
	end
	for _, msg in ipairs({ "SPELL_KEYS_CHANGED", "SPEC_CHANGED", "SPELLS_CHANGED" }) do
		ns.listen(msg, function() if frame then frame.spell = nil end end)
	end
end
