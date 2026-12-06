-- Nästa spell: en ikon som visar vad prioritetslistan säger just nu, för Enhancement och Elemental.
-- Listorna följer Methods Forever-guider (1.60.1):
--   Enhancement: eld-totem -> Flame Shock uppe -> Stormstrike -> Lightning Bolt vid 5 Maelstrom -> Earth Shock
--                -> Fire Nova. Med flera fiender går Fire Nova före Stormstrike.
--   Elemental:   eld-totem -> Flame Shock uppe -> (Lightning Mastery) -> Lava Burst -> Lightning Bolt.
--                Med flera fiender: Magma Totem -> Fire Nova -> Chain Lightning.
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
	["Fire Nova"] = 10, ["Chain Lightning"] = 6, ["Lava Burst"] = 8,
	["Lightning Mastery"] = 180, ["Elemental Mastery"] = 180, ["Rage of the Farseer"] = 120,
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

local function fireStanding() return ns.Totems:SlotStanding(ns.SLOT.FIRE) == true end

-- Eld-totemet att lägga: Magma med flera fiender, annars Searing (det du kan)
local function fireTotem(aoe)
	local order = aoe and { "Magma Totem", "Searing Totem" } or { "Searing Totem", "Magma Totem" }
	for _, t in ipairs(order) do
		if knows(t) then return t end
	end
end

local function mastery()
	if knows("Lightning Mastery") then return "Lightning Mastery" end
	if knows("Elemental Mastery") then return "Elemental Mastery" end
end

-- Vilken lista gäller: specen från talangerna, eller ditt eget val på Combat-fliken
function NX:Spec()
	local want = cfg().spec
	if want == "enhancement" or want == "elemental" then return want end
	local s = ns.Spec and ns.Spec:Current()
	if s == "enhancement" or s == "elemental" then return s end
	return nil
end

-- Spellen att trycka nu och varför (nil = inget att föreslå)
function NX:Pick(now)
	now = now or GetTime()
	local spec = self:Spec()
	if not spec then return nil end
	local c = cfg()
	local aoe = c.aoe ~= false and ns.Advisor ~= nil and ns.Advisor:AoeCount() ~= nil
	local fire = fireStanding()
	local flameLeft = ns.HUD:FlameLeft(now)
	local shock = ns.HUD:Ready("Earth Shock", now)
	local nova = knows("Fire Nova") and fire and self:Ready("Fire Nova", now)

	if c.totem ~= false and not fire then
		local t = fireTotem(aoe)
		if t then return t, "no fire totem" end
	end
	if spec == "enhancement" then
		if knows("Flame Shock") and shock and flameLeft <= REFRESH then return "Flame Shock", "Flame Shock is down" end
		if c.cooldowns and knows("Rage of the Farseer") and self:Ready("Rage of the Farseer", now) then
			return "Rage of the Farseer", "cooldown"
		end
		if aoe and nova then return "Fire Nova", "several enemies" end
		if knows("Stormstrike") and self:Ready("Stormstrike", now) and ns.HUD.InRange("Stormstrike") ~= false then
			return "Stormstrike", "off cooldown"
		end
		local mw = ns.Procs and ns.Procs:Maelstrom()
		if type(mw) == "number" and mw >= 5 then
			if aoe and knows("Chain Lightning") and self:Ready("Chain Lightning", now) then return "Chain Lightning", "5 Maelstrom" end
			if knows("Lightning Bolt") then return "Lightning Bolt", "5 Maelstrom" end
		end
		if knows("Earth Shock") and shock then return "Earth Shock", "shock ready" end
		if nova then return "Fire Nova", "off cooldown" end
		return nil
	end
	-- Elemental
	if aoe then
		if nova then return "Fire Nova", "several enemies" end
	elseif knows("Flame Shock") and shock and flameLeft <= REFRESH then
		return "Flame Shock", "Flame Shock is down"
	end
	if c.cooldowns then
		local m = mastery()
		if m and self:Ready(m, now) then return m, "cooldown" end
	end
	if aoe then
		if knows("Chain Lightning") and self:Ready("Chain Lightning", now) then return "Chain Lightning", "several enemies" end
	elseif knows("Lava Burst") and self:Ready("Lava Burst", now) and flameLeft > REFRESH then
		return "Lava Burst", "Flame Shock is up"
	end
	if knows("Lightning Bolt") then return "Lightning Bolt", "filler" end
	return nil
end

-- Listan i ord, för fliken Rotation
local LISTS = {
	enhancement = "Fire totem  >  Flame Shock when it is down  >  Stormstrike  >  Lightning Bolt at 5 Maelstrom  >  "
		.. "Earth Shock  >  Fire Nova.  Several enemies: Magma Totem, and Fire Nova before Stormstrike.",
	elemental = "Fire totem  >  Flame Shock when it is down  >  Lava Burst  >  Lightning Bolt.  "
		.. "Several enemies: Magma Totem  >  Fire Nova  >  Chain Lightning  >  Lightning Bolt.",
}
function NX:ListText()
	local spec = self:Spec()
	if not spec then return "No list for your spec: the suggestion is for Enhancement and Elemental. Pick a list above to use one anyway." end
	return "|cffffd100" .. (ns.SPEC_NAME[spec] or spec) .. ":|r  " .. LISTS[spec]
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
	if now < previewUntil or not ns.char.locked then
		show(frame.spell or (self:Spec() == "elemental" and "Lightning Bolt" or "Stormstrike"), "preview")
		return
	end
	-- I strid mot ett fientligt mål som inte är en spelare (listorna gäller PvE)
	if not (InCombatLockdown() and hostileTarget()) or ns.get(UnitIsPlayer, "target") == true then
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
	if not spec then return "no list for your spec (Enhancement and Elemental only)" end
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
