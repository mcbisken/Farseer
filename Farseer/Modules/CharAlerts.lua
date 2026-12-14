-- Varningar bredvid karaktären (som ShamanAlerts gör): stora ikoner i två kolumner, en på var sida om
-- karaktären, så att blicken kan stanna på striden.
--   vänster: Flame Shock saknas på target, Stormstrike redo
--   höger:   sköld saknas, Clearcasting
-- Det som hänger på en buff/debuff går inte att läsa i strid, så spelet avgör själv via en aura-grind
-- (ns.AuraGate): addonet ritar ikonen och säger när den är aktuell (strid, fientligt target), spelet
-- visar den bara medan auran saknas/finns. Stormstrike följer HUD:ens egen klocka.
-- Grindarna byggs utanför strid; ändrade inställningar visas direkt som förhandsvisning.
-- Ovanför karaktären: buffar du får av andra (Innervate, Power Infusion ...), se längre ned.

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

-- Vilket botemedel du har mot en debufftyp: totemet (hela gruppen) före den enskilda spellen
local CLEANSERS = {
	Poison = { "Poison Cleansing Totem", "Cure Poison" },
	Disease = { "Disease Cleansing Totem", "Cure Disease" },
}
local function cleanser(kind)
	for _, spell in ipairs(CLEANSERS[kind]) do
		if ns.Spellbook:Knows(spell) then return spell end
	end
end
local GROUP_UNITS = { "player", "party1", "party2", "party3", "party4" }

local function playerTarget() return ns.get(UnitIsPlayer, "target") == true end
local function friendlyFocus()
	return ns.get(UnitExists, "focus") == true and ns.get(UnitCanAssist, "player", "focus") == true
		and ns.get(UnitIsDeadOrGhost, "focus") ~= true
end
local frostActive   -- sätts nedan: är Frost Shock-varningen med?

-- Fire Novas cooldown: egen klocka från din cast (cooldownen går inte att läsa i strid). Längden är
-- spellens grundcooldown om klienten ger den, annars 10 s.
local fireNovaAt
local function fireNovaReady(now)
	if not fireNovaAt then return true end
	local cd = 10
	local id = ns.Spellbook:ID("Fire Nova")
	local ms = id and GetSpellBaseCooldown and ns.get(GetSpellBaseCooldown, id)
	if type(ms) == "number" and ms > 0 then cd = ms / 1000 end
	if (now or GetTime()) - fireNovaAt >= cd then
		fireNovaAt = nil
		return true
	end
	return false
end

-- side: -1 = vänster om karaktären, 1 = höger, ±2 = kolumnen utanför. gate = spelet avgör (auran saknas/finns).
-- usable() = hör varningen till den här karaktären, when() = är den aktuell just nu (det addonet vet).
local ALERTS = {
	{ key = "flame", side = -1, caption = "NO FLAME SHOCK", color = { 1, 0.45, 0.1 },
		icon = function() return ns.spellIcon("Flame Shock") end,
		spell = function() return "Flame Shock" end,
		gate = { unit = "target", filter = "HARMFUL|PLAYER", active = false },
		ids = function() return spellIDs("Flame Shock") end,
		usable = function() return ns.Spellbook:Knows("Flame Shock") end,
		-- Mot en spelare gäller Frost Shock i stället (när den varningen är med)
		when = function() return InCombatLockdown() and hostileTarget() and not (frostActive() and playerTarget()) end },
	-- Frost Shock saknas på en spelare du har som target (PvP: håll dem saktade). Delar plats med Flame
	-- Shock: de visas aldrig samtidigt.
	{ key = "frost", side = -1, share = "flame", caption = "NO FROST SHOCK", color = { 0.4, 0.7, 1 },
		icon = function() return ns.spellIcon("Frost Shock") end,
		spell = function() return "Frost Shock" end,
		gate = { unit = "target", filter = "HARMFUL|PLAYER", active = false },
		ids = function() return spellIDs("Frost Shock") end,
		usable = function() return ns.Spellbook:Knows("Frost Shock") end,
		when = function() return InCombatLockdown() and hostileTarget() and playerTarget() end },
	{ key = "stormstrike", side = -1, caption = "STORMSTRIKE", color = { 0.45, 0.75, 1 },
		icon = function() return ns.spellIcon("Stormstrike") end,
		spell = function() return "Stormstrike" end,
		usable = function() return ns.Spellbook:Knows("Stormstrike") end,
		when = function(now)
			return InCombatLockdown() and hostileTarget() and ns.HUD ~= nil and ns.HUD:Ready("Stormstrike", now) == true
		end },
	-- Fire Nova redo med flera fiender nära (den exploderar vid ditt eld-totem, så ett måste stå)
	{ key = "firenova", side = -1, caption = "FIRE NOVA", color = { 1, 0.6, 0.15 },
		icon = function() return ns.spellIcon("Fire Nova") end,
		spell = function() return "Fire Nova" end,
		usable = function() return ns.Spellbook:Knows("Fire Nova") end,
		when = function(now)
			return ns.Advisor ~= nil and ns.Advisor:AoeCount(true) ~= nil and fireNovaReady(now)
				and ns.Totems:SlotStanding(ns.SLOT.FIRE) == true
		end },
	{ key = "shield", side = 1, caption = "NO SHIELD", color = { 0.35, 0.6, 1 },
		icon = function() return ns.spellIcon(knownShield() or "Lightning Shield") end,
		spell = function() return (ns.Reminders and ns.Reminders:ShieldSpell()) or knownShield() end,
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
	-- Riptide saknas på ditt focus (healer: den ska ligga på tanken). Din egen Riptide, i strid.
	{ key = "riptide", side = 1, caption = "NO RIPTIDE", color = { 0.3, 0.8, 0.9 },
		icon = function() return ns.spellIcon("Riptide") end,
		spell = function() return "Riptide" end,
		gate = { unit = "focus", filter = "HELPFUL|PLAYER", active = false },
		ids = function() return spellIDs("Riptide") end,
		usable = function() return ns.Spellbook:Knows("Riptide") end,
		when = function() return InCombatLockdown() and friendlyFocus() end },
	-- Gift eller sjukdom på dig eller någon i din grupp (ytterst till höger). Går inte att läsa i strid, så
	-- spelet filtrerar självt på typ (includeDispelTypes); en grind per enhet på samma plats.
	{ key = "poison", side = 2, caption = "POISON", color = { 0.3, 0.9, 0.3 },
		icon = function() return ns.spellIcon(cleanser("Poison")) end,
		spell = function() return cleanser("Poison") end,
		gate = { units = GROUP_UNITS, filter = "HARMFUL", active = true,
			candidates = function() return { includeDispelTypes = { Poison = true } } end },
		usable = function() return cleanser("Poison") ~= nil end,
		when = function() return true end },
	{ key = "disease", side = 2, caption = "DISEASE", color = { 0.8, 0.6, 0.3 },
		icon = function() return ns.spellIcon(cleanser("Disease")) end,
		spell = function() return cleanser("Disease") end,
		gate = { units = GROUP_UNITS, filter = "HARMFUL", active = true,
			candidates = function() return { includeDispelTypes = { Disease = true } } end },
		usable = function() return cleanser("Disease") ~= nil end,
		when = function() return true end },
}
CA.ALERTS = ALERTS

local plain = {}          -- [key] = vanlig ram: Stormstrike och förhandsvisningen
local gates = {}          -- [key] = { gate, sig }
local slots = {}          -- [key] = { x, y } för de varningar som är med
frostActive = function() return slots.frost ~= nil end
local gateError           -- klienten har inga grindar: försök inte igen
local previewUntil = 0
local dirty = true        -- bygg (om) grindarna vid nästa tillfälle utanför strid
local keysDirty = true    -- skriv om tangenterna på varningarna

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
	-- Tangenten som castar spellen (uppe till höger på ikonen)
	local key = f:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	key:SetPoint("TOPRIGHT", icon, "TOPRIGHT", -1, -2)
	f.icon, f.caption, f.key = icon, fs, key
	local addPulse = ns.Procs.addPulse
	f.pulse = addPulse and addPulse(glow, 0.35, 0.5) or nil
	if f.pulse then f.pulse:Set(flashOn()) end
end

-- Vilka varningar är med, och var står de? Varje sida är en kolumn, centrerad i höjdled.
local function layout()
	local c = cfg()
	local _, w, h, dist, y = dims()
	local active = {}
	for _, def in ipairs(ALERTS) do
		if c[def.key] ~= false and def.usable() and not (def.gate and gateError) then active[def.key] = true end
	end
	-- En kolumn per sida (±1 närmast karaktären, ±2 utanför den). En varning som delar plats med en annan
	-- som är med får ingen egen rad.
	local cols = {}
	for _, def in ipairs(ALERTS) do
		if active[def.key] and not (def.share and active[def.share]) then
			cols[def.side] = cols[def.side] or {}
			table.insert(cols[def.side], def)
		end
	end
	local out = {}
	for side, list in pairs(cols) do
		local sign, depth = side < 0 and -1 or 1, math.abs(side) - 1
		for i, def in ipairs(list) do
			out[def.key] = { x = sign * (dist + depth * (w + GAP)), y = y + ((#list + 1) / 2 - i) * (h + GAP) }
		end
	end
	for _, def in ipairs(ALERTS) do
		local s = active[def.key] and def.share and out[def.share]
		if s then out[def.key] = { x = s.x, y = s.y } end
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
	keysDirty = true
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

-- Tangenterna på varningarna: spellens tangent från aktionsfälten, makron eller en direkt bindning
function CA:UpdateKeys()
	keysDirty = false
	local show = cfg().keys ~= false
	for _, def in ipairs(ALERTS) do
		local text = ""
		if show and def.spell then
			text = ns.BindingEngine:ShortKey(ns.BindingEngine:SpellKey(def.spell()))
		end
		local f, g = plain[def.key], gates[def.key]
		if f and f.key then f.key:SetText(text) end
		for _, gate in ipairs(g and g.list or {}) do
			if gate.visual.key then gate.visual.key:SetText(text) end
		end
	end
end

local function dropGate(key)
	local g = gates[key]
	if g then
		for _, gate in ipairs(g.list) do gate:Drop() end
	end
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
		local ids = s and def.ids and def.ids() or nil
		local sig = s and ((ids and table.concat(ids, ",") or "-") .. ":" .. size .. ":" .. s.x .. ":" .. s.y)
		if gates[def.key] and gates[def.key].sig ~= sig then dropGate(def.key) end
		if s and not gates[def.key] and not gateError then
			-- En grind per enhet (gift/sjukdom: du och gruppen), alla på samma plats
			local list, failed = {}, nil
			for _, unit in ipairs(def.gate.units or { def.gate.unit }) do
				local gate, err = AG.New({
					unit = unit, filter = def.gate.filter, ids = ids, active = def.gate.active,
					candidates = def.gate.candidates and def.gate.candidates() or nil,
					width = w, height = h, strata = "LOW",
					place = function(host) host:SetPoint("CENTER", UIParent, "CENTER", s.x, s.y) end,
				})
				if not gate then failed = err break end
				draw(gate.visual, def, size, w)
				table.insert(list, gate)
			end
			if not failed then
				gates[def.key] = { list = list, gate = list[1], sig = sig }
			else
				for _, gate in ipairs(list) do gate:Drop() end
				if failed == "locked" then
					dirty = true
					return false
				end
				-- Klienten kan inte: grind-varningarna utgår (Stormstrike finns kvar) och platserna räknas om
				gateError = failed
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

---------------------------------------------------------------------------------------------------
-- Buffar från andra (som ShamanAlerts gör): Innervate, Power Infusion, Blessing of Protection och
-- Blessing of Freedom. En rad med en fast plats per buff ovanför karaktären. Spelets container ger
-- varje plats en knapp bara medan buffen sitter på dig, med buffens ikon och tid kvar, även i strid.
-- Ljudet när buffen kommer spelar spelet självt (C_UnitAuras.AddAuraSound): addonet får inte veta
-- att den kom.
---------------------------------------------------------------------------------------------------
local RECEIVED = {
	{ key = "innervate", name = "Innervate", ids = { 29166 }, icon = "Interface\\Icons\\Spell_Nature_Lightning",
		color = { 0.4, 1, 0.5 } },
	{ key = "powerinfusion", name = "Power Infusion", ids = { 10060 }, icon = "Interface\\Icons\\Spell_Holy_PowerInfusion",
		color = { 1, 0.9, 0.4 } },
	{ key = "protection", name = "Blessing of Protection", ids = { 1022, 5599, 10278 },
		icon = "Interface\\Icons\\Spell_Holy_SealOfProtection", color = { 1, 0.85, 0.55 } },
	{ key = "freedom", name = "Blessing of Freedom", ids = { 1044 }, icon = "Interface\\Icons\\Spell_Holy_SealOfValor",
		color = { 1, 0.75, 0.4 } },
}
CA.RECEIVED = RECEIVED
local RECEIVED_SOUND = "Interface\\AddOns\\Farseer\\Media\\Received.ogg"
local TIMER = 16          -- textraden med tid kvar under ikonen

local received            -- nil = inte byggd, false = gick inte, annars { container, hosts, sig, buttons }
local receivedPlain       -- vanliga ramar: förhandsvisningen
local receivedError
local soundRegs = {}
local soundsPending = true
local soundState = "not set up"

-- Ikonstorlek och radens mitt
local function receivedDims()
	local c = cfg()
	return within(c.size, 24, 96, 40), within(c.rx, -600, 600, 0), within(c.ry, -400, 400, 260)
end
CA.ReceivedDims = receivedDims

local function receivedSpot(i, size, x, y)
	return x + (i - (#RECEIVED + 1) / 2) * (size + GAP + 4), y
end

-- Kant och ikon i en ram (spelets knapp eller förhandsvisningen). Ger ikonen och textraden.
local function drawReceived(f, def, size)
	local c = def.color
	local edge = f:CreateTexture(nil, "BORDER")
	edge:SetSize(size + 4, size + 4)
	edge:SetPoint("TOP", f, "TOP", 0, 0)
	edge:SetColorTexture(c[1], c[2], c[3], 1)
	local icon = f:CreateTexture(nil, "ARTWORK")
	icon:SetSize(size, size)
	icon:SetPoint("CENTER", edge, "CENTER", 0, 0)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	icon:SetTexture(def.icon)
	local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	fs:SetPoint("BOTTOM", f, "BOTTOM", 0, 0)
	pcall(fs.SetFontObject, fs, ns.Theme.Font("FarseerFontTimer"))
	return icon, fs, edge
end

local function initReceivedButton(box, def, button, host, size)
	button:ClearAllPoints()
	button:SetAllPoints(host)
	pcall(button.EnableMouse, button, false)
	pcall(button.SetMouseClickEnabled, button, false)
	pcall(button.SetMouseMotionEnabled, button, false)
	local icon, fs, edge = drawReceived(button, def, size)
	pcall(button.SetIcon, button, icon)
	-- Tid kvar: spelet skriver den i texten och ritar svepet över ikonen
	pcall(button.SetDurationText, button, fs)
	local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	cd:SetAllPoints(icon)
	pcall(cd.SetHideCountdownNumbers, cd, true)
	pcall(cd.SetDrawEdge, cd, false)
	if not pcall(button.SetDurationCooldown, button, cd) then cd:Hide() end
	local addPulse = ns.Procs.addPulse
	local pulse = addPulse and addPulse(edge, 0.4, 0.5) or nil
	if pulse then
		pulse:Set(flashOn())
		table.insert(box.pulses, pulse)
	end
	box.buttons = box.buttons + 1
end

local function dropReceived()
	local box = received
	received = nil
	receivedError = nil
	if type(box) ~= "table" then return end
	if box.container then
		pcall(box.container.SetEnabled, box.container, false)
		pcall(box.container.Hide, box.container)
	end
	for _, host in ipairs(box.hosts) do pcall(host.Hide, host) end
end

-- Bygg raden (eller bygg om efter ändrade mått). Bara utanför strid och när auror går att läsa.
function CA:SetupReceived()
	local AG = ns.AuraGate
	if not AG or InCombatLockdown() then return received or nil end
	local want = cfg().received ~= false
	local size, x, y = receivedDims()
	local sig = size .. ":" .. x .. ":" .. y
	if type(received) == "table" and (not want or received.sig ~= sig) then dropReceived() end
	if not want then return nil end
	if type(received) == "table" then
		for _, p in ipairs(received.pulses) do pcall(p.Set, p, flashOn()) end
		return received
	end
	if received == false then return false end
	if AG.AurasSecret() then return nil end
	local box = { hosts = {}, pulses = {}, buttons = 0, sig = sig }
	local ok, err = pcall(function()
		local c = CreateFrame("AuraContainer", nil, UIParent, "CustomAuraContainerTemplate")
		box.container = c
		c:SetAllPoints(UIParent)
		pcall(c.SetFrameStrata, c, "LOW")
		c:SetUnit("player")
		pcall(c.EnableMouse, c, false)
		for i, def in ipairs(RECEIVED) do
			local host = AG.Frame(UIParent)
			host:SetSize(size + 4, size + 4 + TIMER)
			host:SetPoint("CENTER", UIParent, "CENTER", receivedSpot(i, size, x, y))
			table.insert(box.hosts, host)
			c:AddAuraSlot(def.key, "HELPFUL", {
				candidateFilters = AG.Filter(def.ids),
				initializeFrame = function(button)
					local ok2, e2 = pcall(initReceivedButton, box, def, button, host, size)
					if not ok2 then ns.report(def.name .. " container button: " .. tostring(e2)) end
				end,
			})
		end
		pcall(c.SetEnabled, c, true)
		c:Show()
		pcall(c.UpdateAllAuras, c)
	end)
	if not ok then
		received = box
		dropReceived()
		received = false
		receivedError = tostring(err)
		return false
	end
	received = box
	return box
end

-- Ljudet: registreras hos spelet per buff-ID (utanför strid). Av = registreringarna tas bort.
function CA:SetupSounds()
	if InCombatLockdown() or ns.AuraGate.AurasSecret() then
		soundsPending = true
		return false
	end
	soundsPending = false
	local U = C_UnitAuras
	if U and U.RemoveAuraSound then
		for _, reg in ipairs(soundRegs) do pcall(U.RemoveAuraSound, reg) end
	end
	soundRegs = {}
	local c = cfg()
	if c.received == false or c.receivedSound == false then soundState = "off" return true end
	local trig = Enum and Enum.UnitAuraSoundTrigger
	if not (U and U.AddAuraSound and trig and trig.Added ~= nil) then
		soundState = "this client cannot play aura sounds"
		return true
	end
	for _, def in ipairs(RECEIVED) do
		for _, id in ipairs(def.ids) do
			local ok, reg = pcall(U.AddAuraSound, trig.Added,
				{ unitToken = "player", spellID = id, outputChannel = "Master", soundFileName = RECEIVED_SOUND })
			if ok and reg then table.insert(soundRegs, reg) end
		end
	end
	soundState = #soundRegs .. " sound(s) played by the game"
	return true
end

local function showReceivedPreview(show)
	if not show then
		if receivedPlain then
			for _, f in ipairs(receivedPlain) do if f:IsShown() then f:Hide() end end
		end
		return
	end
	local size, x, y = receivedDims()
	if receivedPlain and receivedPlain.size ~= size then
		for _, f in ipairs(receivedPlain) do f:Hide() end
		receivedPlain = nil
	end
	if not receivedPlain then
		receivedPlain = { size = size }
		for i, def in ipairs(RECEIVED) do
			local f = CreateFrame("Frame", nil, UIParent)
			pcall(f.SetFrameStrata, f, "LOW")
			pcall(f.EnableMouse, f, false)
			f:SetSize(size + 4, size + 4 + TIMER)
			local _, fs = drawReceived(f, def, size)
			fs:SetText("15")
			f.text = fs
			receivedPlain[i] = f
		end
	end
	for i, f in ipairs(receivedPlain) do
		f:ClearAllPoints()
		f:SetPoint("CENTER", UIParent, "CENTER", receivedSpot(i, size, x, y))
		if not f:IsShown() then f:Show() end
	end
end

function CA:Received() return type(received) == "table" and received or nil end
function CA:ReceivedPreview() return receivedPlain and receivedPlain[1] and receivedPlain[1]:IsShown() and receivedPlain or nil end
function CA:ReceivedState()
	if cfg().received == false then return "off" end
	local s
	if received == nil then
		s = "not built"
	elseif received == false then
		s = "unavailable: " .. tostring(receivedError)
	else
		s = "active (drawn by the game)"
	end
	return s .. ", sound: " .. soundState
end

function CA:Update()
	local c = cfg()
	if not c then return end
	watchShield()
	if dirty then
		self:Setup()
		self:SetupReceived()
	end
	if soundsPending then self:SetupSounds() end
	if keysDirty then self:UpdateKeys() end
	local now = GetTime()
	local preview = now < previewUntil
	showReceivedPreview(preview and c.received ~= false)
	for _, def in ipairs(ALERTS) do
		local s = slots[def.key]
		local g = gates[def.key]
		local f = plain[def.key]
		local want = s ~= nil and c[def.key] ~= false and def.when(now) and true or false
		for _, gate in ipairs(g and g.list or {}) do gate:SetShown(want and not preview) end
		if f then
			-- Den vanliga ramen: förhandsvisningen, och varningar utan grind (Stormstrike)
			-- I förhandsvisningen visas bara en av två varningar som delar plats
			local doubled = def.share and slots[def.share] ~= nil
			local show = s ~= nil and ((preview and not doubled) or (not preview and want and not def.gate))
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
		ns.afterCombat("char-alerts", function() dirty = true; soundsPending = true; CA:Update() end)
	end)
end

function CA:Frame(key) return plain[key] end
function CA:Gate(key) return gates[key] and gates[key].gate or nil end
function CA:Gates(key) return gates[key] and gates[key].list or {} end
function CA:Slot(key) return slots[key] end
function CA:Dirty() dirty = true; keysDirty = true end
function CA:Reset()
	if InCombatLockdown() then return false end
	for key in pairs(gates) do dropGate(key) end
	gateError = nil
	dropReceived()
	soundsPending = true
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

-- "Flash procs" av/på: även grindarnas och buffradens pulser (de sätts annars bara när de byggs)
function CA:Pulses()
	local on = flashOn()
	for _, g in pairs(gates) do
		for _, gate in ipairs(g.list or {}) do
			local p = gate.visual and gate.visual.pulse
			if p then pcall(p.Set, p, on) end
		end
	end
	if type(received) == "table" then
		for _, p in ipairs(received.pulses or {}) do pcall(p.Set, p, on) end
	end
end

function CA:OnShamanLogin()
	-- Platserna räknas ut direkt: efter en /reload mitt i en strid är aurorna låsta och Setup väntar, men
	-- Stormstrike och Fire Nova (vanliga ramar) behöver inga grindar
	self:Place()
	ns.every(0.25, "char-alerts", function() CA:Update() end)
	ns.listen("SPELLS_CHANGED", function() dirty = true end)
	ns.listen("SPEC_CHANGED", function() dirty = true end)
	ns.listen("PROFILE_LOADED", function() dirty = true; soundsPending = true end)
	ns.listen("PROCS_CHANGED", function() CA:Place(); CA:Pulses() end)
	ns.listen("COMBAT_END", function() CA:Update() end)
	ns.listen("SPELL_KEYS_CHANGED", function() keysDirty = true end)
	ns.listen("PLAYER_CAST", function(name) if name == "Fire Nova" then fireNovaAt = GetTime() end end)
end
