-- Varningar bredvid karaktären (som ShamanAlerts gör): stora ikoner i två kolumner, en på var sida om
-- karaktären, så att blicken kan stanna på striden.
--   vänster: Flame Shock saknas på target, Stormstrike redo
--   höger:   sköld saknas, Clearcasting
-- Det som hänger på en buff/debuff går inte att läsa i strid, så spelet avgör själv via en aura-grind
-- (ns.AuraGate): addonet ritar ikonen och säger när den är aktuell (strid, fientligt target), spelet
-- visar den bara medan auran saknas/finns. Stormstrike följer HUD:ens egen klocka.
-- Grindarna byggs utanför strid; ändrade inställningar visas direkt som förhandsvisning.

local _, ns = ...
local CA = ns.module("CharAlerts")

local GAP = 10            -- mellan ikonerna i en kolumn
local CAPTION = 14        -- textraden under ikonen
local GLOW = 1.6          -- skenet runt ikonen, i ikonstorlekar (ramen måste rymma det: grinden klipper)

local function cfg() return ns.char.charAlerts end

local function hostileTarget()
	return ns.get(UnitExists, "target") == true and ns.get(UnitCanAttack, "player", "target") == true
		and ns.get(UnitIsDeadOrGhost, "target") ~= true
end

local function knownShield()
	for _, s in ipairs(ns.SHIELDS) do
		if ns.Spellbook:Knows(s) then return s end
	end
end

local function procDef(key)
	for _, d in ipairs(ns.Procs.PROCS or {}) do if d.key == key then return d end end
end

-- Spell-ID:n ur tabellen plus ranken du kan (för Flame Shock är spellens ID också debuffens)
local function spellIDs(name)
	local set, list = {}, {}
	local known = ns.Spellbook:ID(name)
	if known then set[known] = true end
	for _, id in ipairs((ns.SPELL_IDS and ns.SPELL_IDS[name]) or {}) do set[id] = true end
	for id in pairs(set) do table.insert(list, id) end
	table.sort(list)
	return list
end

local function shieldIDs()
	local list = {}
	for _, s in ipairs(ns.SHIELDS) do
		for _, id in ipairs(ns.SHIELD_IDS[s] or {}) do table.insert(list, id) end
	end
	table.sort(list)
	return list
end

-- side: -1 = vänster om karaktären, 1 = höger. gate = spelet avgör (auran saknas/finns).
-- usable() = hör varningen till den här karaktären, when() = är den aktuell just nu (det addonet vet).
local ALERTS = {
	{ key = "flame", side = -1, caption = "NO FLAME SHOCK", color = { 1, 0.45, 0.1 },
		icon = function() return ns.spellIcon("Flame Shock") end,
		gate = { unit = "target", filter = "HARMFUL|PLAYER", active = false },
		ids = function() return spellIDs("Flame Shock") end,
		usable = function() return ns.Spellbook:Knows("Flame Shock") end,
		when = function() return InCombatLockdown() and hostileTarget() end },
	{ key = "stormstrike", side = -1, caption = "STORMSTRIKE", color = { 0.45, 0.75, 1 },
		icon = function() return ns.spellIcon("Stormstrike") end,
		usable = function() return ns.Spellbook:Knows("Stormstrike") end,
		when = function(now)
			return InCombatLockdown() and hostileTarget() and ns.HUD ~= nil and ns.HUD:Ready("Stormstrike", now) == true
		end },
	{ key = "shield", side = 1, caption = "NO SHIELD", color = { 0.35, 0.6, 1 },
		icon = function() return ns.spellIcon(knownShield() or "Lightning Shield") end,
		gate = { unit = "player", filter = "HELPFUL", active = false },
		ids = shieldIDs,
		-- Bara när sköldens buff har setts med ett känt ID: ett okänt ID skulle varna hela tiden
		usable = function() return knownShield() ~= nil and cfg().shieldSeen == true end,
		when = function() return InCombatLockdown() end },
	{ key = "clearcast", side = 1, caption = "CLEARCASTING", color = { 0.6, 0.9, 1 },
		icon = function()
			local d = procDef("clearcast")
			return d and ns.Procs:ProcIcon(d, nil) or "Interface\\Icons\\Spell_Shadow_ManaBurn"
		end,
		gate = { unit = "player", filter = "HELPFUL", active = true },
		ids = function() local d = procDef("clearcast"); return d and d.ids or {} end,
		usable = function() local d = procDef("clearcast"); return d ~= nil and ns.Procs:ProcExpected(d) == true end,
		when = function() return true end },
}
CA.ALERTS = ALERTS

local plain = {}          -- [key] = vanlig ram: Stormstrike och förhandsvisningen
local gates = {}          -- [key] = { gate, sig }
local slots = {}          -- [key] = { x, y } för de varningar som är med
local gateError           -- klienten har inga grindar: försök inte igen
local previewUntil = 0
local dirty = true        -- bygg (om) grindarna vid nästa tillfälle utanför strid

local function within(v, lo, hi, default)
	v = tonumber(v) or default
	return math.max(lo, math.min(hi, v))
end

-- Ikonstorlek, ramens bredd och höjd (ikon + sken + text), avstånd från mitten, höjdled
local function dims()
	local c = cfg()
	local size = within(c.size, 24, 96, 40)
	local w = math.floor(size * GLOW)
	return size, w, w + CAPTION, within(c.dist, 60, 600, 220), within(c.y, -400, 400, 0)
end
CA.Dims = dims

local function flashOn() return ns.char.procs.flash ~= false end

-- Ritar varningen i en ram (grindens eller en vanlig): sken, färgad kant, ikon och text
local function draw(f, def, size, w)
	local c = def.color
	local glow = f:CreateTexture(nil, "BACKGROUND")
	glow:SetSize(w, w)
	glow:SetPoint("TOP", f, "TOP", 0, 0)
	glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	pcall(glow.SetBlendMode, glow, "ADD")
	glow:SetVertexColor(c[1], c[2], c[3])
	local edge = f:CreateTexture(nil, "BORDER")
	edge:SetSize(size + 4, size + 4)
	edge:SetPoint("CENTER", glow, "CENTER", 0, 0)
	edge:SetColorTexture(c[1], c[2], c[3], 1)
	local icon = f:CreateTexture(nil, "ARTWORK")
	icon:SetSize(size, size)
	icon:SetPoint("CENTER", glow, "CENTER", 0, 0)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	if not pcall(icon.SetTexture, icon, def.icon()) then icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark") end
	local fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	fs:SetPoint("BOTTOM", f, "BOTTOM", 0, 0)
	pcall(fs.SetFontObject, fs, ns.Theme.Font("FarseerFontLabel"))
	fs:SetTextColor(c[1], c[2], c[3])
	fs:SetText(def.caption)
	f.icon, f.caption = icon, fs
	local addPulse = ns.Procs.addPulse
	f.pulse = addPulse and addPulse(glow, 0.35, 0.5) or nil
	if f.pulse then f.pulse:Set(flashOn()) end
end

-- Vilka varningar är med, och var står de? Varje sida är en kolumn, centrerad i höjdled.
local function layout()
	local c = cfg()
	local _, _, h, dist, y = dims()
	local cols = { [-1] = {}, [1] = {} }
	for _, def in ipairs(ALERTS) do
		if c[def.key] ~= false and def.usable() and not (def.gate and gateError) then
			table.insert(cols[def.side], def)
		end
	end
	local out = {}
	for side, list in pairs(cols) do
		for i, def in ipairs(list) do
			out[def.key] = { x = side * dist, y = y + ((#list + 1) / 2 - i) * (h + GAP) }
		end
	end
	return out
end

local function plainFrame(def)
	local f = plain[def.key]
	local size, w, h = dims()
	if f and f.size ~= size then
		f:Hide()
		f = nil
	end
	if not f then
		f = CreateFrame("Frame", nil, UIParent)
		pcall(f.SetFrameStrata, f, "LOW")
		pcall(f.EnableMouse, f, false)
		f:SetSize(w, h)
		f.size = size
		draw(f, def, size, w)
		f:Hide()
		plain[def.key] = f
	end
	return f
end

-- Vanliga ramar: plats och blinkning (går när som helst, de är inte spelets)
function CA:Place()
	slots = layout()
	for _, def in ipairs(ALERTS) do
		local s = slots[def.key]
		if s then
			local f = plainFrame(def)
			f:ClearAllPoints()
			f:SetPoint("CENTER", UIParent, "CENTER", s.x, s.y)
			if f.pulse then f.pulse:Set(flashOn()) end
		elseif plain[def.key] then
			plain[def.key]:Hide()
		end
	end
end

local function dropGate(key)
	local g = gates[key]
	if g then g.gate:Drop() end
	gates[key] = nil
end

-- Bygg (om) grindarna efter inställningarna. Bara utanför strid och när auror går att läsa.
function CA:Setup()
	local AG = ns.AuraGate
	if not AG or AG.Locked() then return false end
	dirty = false
	self:Place()
	local size, w, h = dims()
	for _, def in ipairs(ALERTS) do
		local s = def.gate and slots[def.key]
		local ids = s and def.ids()
		local sig = s and (table.concat(ids, ",") .. ":" .. size .. ":" .. s.x .. ":" .. s.y)
		if gates[def.key] and gates[def.key].sig ~= sig then dropGate(def.key) end
		if s and not gates[def.key] and not gateError then
			local gate, err = AG.New({
				unit = def.gate.unit, filter = def.gate.filter, ids = ids, active = def.gate.active,
				width = w, height = h, strata = "LOW",
				place = function(host) host:SetPoint("CENTER", UIParent, "CENTER", s.x, s.y) end,
			})
			if gate then
				draw(gate.visual, def, size, w)
				gates[def.key] = { gate = gate, sig = sig }
			elseif err == "locked" then
				dirty = true
				return false
			else
				-- Klienten kan inte: grind-varningarna utgår (Stormstrike finns kvar) och platserna räknas om
				gateError = err
				for key in pairs(gates) do dropGate(key) end
				self:Place()
				return false
			end
		end
	end
	return true
end

-- Skölden har setts med ett känt ID (utanför strid): först då får "sköld saknas" en grind
local function watchShield()
	local c = cfg()
	if c.shieldSeen or InCombatLockdown() or not ns.Procs.playerAura then return end
	for _, s in ipairs(ns.SHIELDS) do
		local a, blocked = ns.Procs.playerAura(ns.SHIELD_IDS[s], nil)
		if not blocked and a ~= nil and not ns.isSecret(a) then
			c.shieldSeen = true
			dirty = true
			return
		end
	end
end

function CA:Update()
	local c = cfg()
	if not c then return end
	watchShield()
	if dirty then self:Setup() end
	local now = GetTime()
	local preview = now < previewUntil
	for _, def in ipairs(ALERTS) do
		local s = slots[def.key]
		local g = gates[def.key]
		local f = plain[def.key]
		local want = s ~= nil and c[def.key] ~= false and def.when(now) and true or false
		if g then g.gate:SetShown(want and not preview) end
		if f then
			-- Den vanliga ramen: förhandsvisningen, och varningar utan grind (Stormstrike)
			local show = s ~= nil and (preview or (want and not def.gate))
			if f:IsShown() ~= show then f:SetShown(show) end
		end
	end
end

-- Visa alla varningar en stund (inställningarna)
function CA:Preview(seconds)
	seconds = seconds or 3
	previewUntil = GetTime() + seconds
	self:Place()
	self:Update()
	C_Timer.After(seconds + 0.05, function() CA:Update() end)
end

-- Inställningarna ändrades: visa direkt, bygg om grindarna när klickandet lugnat sig och striden är över
local token = 0
function CA:Changed()
	self:Preview(3)
	token = token + 1
	local mine = token
	C_Timer.After(1, function()
		if mine ~= token then return end
		ns.afterCombat("char-alerts", function() dirty = true; CA:Update() end)
	end)
end

function CA:Frame(key) return plain[key] end
function CA:Gate(key) return gates[key] and gates[key].gate or nil end
function CA:Slot(key) return slots[key] end
function CA:Dirty() dirty = true end
function CA:Reset()
	if InCombatLockdown() then return false end
	for key in pairs(gates) do dropGate(key) end
	gateError = nil
	previewUntil = 0
	dirty = true
	return true
end
function CA:State()
	local n, g = 0, 0
	for _ in pairs(slots) do n = n + 1 end
	for _ in pairs(gates) do g = g + 1 end
	if gateError then return n .. " alert(s), aura alerts unavailable: " .. tostring(gateError) end
	return n .. " alert(s), " .. g .. " decided by the game"
end

function CA:OnShamanLogin()
	ns.every(0.25, "char-alerts", function() CA:Update() end)
	ns.listen("SPELLS_CHANGED", function() dirty = true end)
	ns.listen("SPEC_CHANGED", function() dirty = true end)
	ns.listen("PROFILE_LOADED", function() dirty = true end)
	ns.listen("PROCS_CHANGED", function() CA:Place() end)
	ns.listen("COMBAT_END", function() CA:Update() end)
end
