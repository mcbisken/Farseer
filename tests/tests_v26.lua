-- v2.7: det som inte gick i strid. Låg mana (spelet jämför den dolda manan mot tröskeln), Maelstrom-antal
-- ur Lightning Bolts kostnad, purge-ikonen via spelets container på target, och "utom räckhåll" för
-- totems via aura-grindar (ns.AuraGate).

local ns = FARSEER_NS
local test, check = TEST, CHECK
local PC, TO, AG = ns.Procs, ns.Totems, ns.AuraGate

local function cast(name) MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", MOCK.known[name]) end

local function learn(names)
	local did = {}
	for _, name in ipairs(names) do
		-- MOCK.known, inte Spellbook:Knows: en tidigare test kan ha glömt spellen utan ny skanning
		if not MOCK.known[name] then MOCK.learn(name); table.insert(did, name) end
	end
	ns.Spellbook:Scan()
	MOCK.runTimers()
	return function()
		for _, name in ipairs(did) do MOCK.unlearn(name) end
		ns.Spellbook:Scan()
		MOCK.runTimers()
	end
end

-- Falsk aura-container med både slots och grupper. Varje container sparas i made.
local function fakeContainers(made, opts)
	opts = opts or {}
	local realCreate = CreateFrame
	local hadAnchor = rawget(_G, "AnchorUtil")
	if not opts.noAnchorUtil then rawset(_G, "AnchorUtil", { FlowLayoutAxis = { Horizontal = 1, Vertical = 2 } }) end
	rawset(_G, "CreateFrame", function(kind, name, parent, template)
		if kind ~= "AuraContainer" then return realCreate(kind, name, parent, template) end
		if opts.fail then error("CreateFrame: unknown frame type 'AuraContainer'") end
		local c = realCreate("Frame", name, parent)
		c.template, c.slots, c.groups = template, {}, {}
		function c:SetUnit(u) self.unit = u end
		function c:SetEnabled(v) self.enabled = v end
		function c:AddAuraSlot(slot, filter, o)
			local b = realCreate("Frame", nil, c)
			local s = { name = slot, filter = filter, opts = o, button = b }
			function b:SetIcon(t) s.icon = t end
			function b:SetApplicationBar() end
			function b:SetApplicationCount() end
			function b:SetDurationCooldown() end
			table.insert(self.slots, s)
			o.initializeFrame(b)
			return b
		end
		function c:AddAuraGroup(group, filter, o)
			table.insert(self.groups, { name = group, filter = filter, opts = o })
			o.initializeFrame(realCreate("Frame", nil, c))
		end
		table.insert(made, c)
		return c
	end)
	return function()
		rawset(_G, "CreateFrame", realCreate)
		rawset(_G, "AnchorUtil", hadAnchor)
	end
end

local function withGroup(made, pred)
	for _, c in ipairs(made) do
		if c.groups[1] and (not pred or pred(c)) then return c end
	end
end

---------------------------------------------------------------------------------------------------
-- 1. Låg mana
---------------------------------------------------------------------------------------------------
-- Spelets kurvor: sparar punkterna, UnitPowerPercent ger det "spelet" räknat ut
local function fakeCurves(state)
	local old = { rawget(_G, "UnitPowerPercent"), rawget(_G, "C_CurveUtil"), rawget(_G, "Enum") }
	rawset(_G, "C_CurveUtil", { CreateCurve = function()
		local c = { points = {} }
		function c:SetType(t) self.kind = t end
		function c:AddPoint(x, y) table.insert(self.points, { x, y }) end
		state.curves = (state.curves or 0) + 1
		state.curve = c
		return c
	end })
	local e = old[3] or {}
	e.LuaCurveType = e.LuaCurveType or { Step = "step" }
	rawset(_G, "Enum", e)
	rawset(_G, "UnitPowerPercent", function(unit, power, predicted, curve)
		state.asked = { unit, power, predicted, curve }
		return state.answer
	end)
	return function()
		rawset(_G, "UnitPowerPercent", old[1])
		rawset(_G, "C_CurveUtil", old[2])
		rawset(_G, "Enum", old[3])
	end
end

test("v26: låg mana i strid när manan är dold", function()
	local c = ns.char.procs
	local oldMana, oldPct, oldMode = c.mana, c.manaPct, ns.db.alert.mode
	c.mana, c.manaPct, ns.db.alert.mode = true, 30, "always"
	local realPower = UnitPower
	rawset(_G, "UnitPower", function() return SECRET end)
	local st = { answer = 1 }
	local restore = fakeCurves(st)
	ns.Alert:Hide(true)
	-- Utanför strid: ingenting
	MOCK.combat = false
	PC:CheckMana()
	check(PC:LowManaBox() == nil, "utanför strid: ingen ruta")
	-- I strid: rutan visas och spelet sätter dess alpha
	MOCK.combat = true
	PC:CheckMana()
	local box = PC:LowManaBox()
	check(box ~= nil, "i strid med dold mana: rutan finns")
	check(box and box:GetAlpha() == 1, "spelets svar sätts som alpha")
	check(st.asked and st.asked[1] == "player" and st.asked[2] == 0 and st.asked[4] == st.curve, "spelet får manan och kurvan")
	local p = st.curve.points
	check(st.curve.kind == "step" and #p == 2 and p[1][1] == 0 and p[1][2] == 1 and p[2][1] == 0.3 and p[2][2] == 0,
		"stegkurva: 1 under 30 %, 0 över")
	check(box and box.title:GetText() == "LOW MANA" and type(box.text:GetText()) == "string" and box.text:GetText() ~= "", "titel och råd")
	check(ns.Alert:Current() ~= "lowmana", "ingen vanlig varning (addonet vet inte om manan är låg)")
	-- Över tröskeln: spelet svarar 0, rutan finns kvar men är genomskinlig
	st.answer = 0
	PC:CheckMana()
	check(PC:LowManaBox() ~= nil and PC:LowManaBox():GetAlpha() == 0, "över tröskeln: alpha 0")
	-- Ett secret svar går rakt till SetAlpha
	st.answer = SECRET
	PC:CheckMana()
	check(PC:LowManaBox() ~= nil, "secret svar: rutan står kvar")
	-- Samma tröskel = samma kurva; ny tröskel = ny kurva
	local n = st.curves
	PC:CheckMana()
	check(st.curves == n, "kurvan återanvänds")
	c.manaPct = 20
	PC:CheckMana()
	check(st.curves == n + 1 and st.curve.points[2][1] == 0.2, "ny tröskel: ny kurva")
	-- Varningar avstängda / funktionen av / striden slut: borta
	ns.db.alert.mode = "off"
	PC:CheckMana()
	check(PC:LowManaBox() == nil, "varningar av: ingen ruta")
	ns.db.alert.mode = "always"
	PC:CheckMana()
	check(PC:LowManaBox() ~= nil, "på igen")
	c.mana = false
	PC:CheckMana()
	check(PC:LowManaBox() == nil and PC:LowManaState() == "off", "funktionen av: ingen ruta")
	c.mana = true
	PC:CheckMana()
	MOCK.combat = false
	PC:CheckMana()
	check(PC:LowManaBox() == nil, "striden slut: borta")
	check(PC:LowManaState():find("game compares", 1, true), "debug: spelet jämför")
	restore()
	-- Klienten har inga kurvor: ingen ruta, och det sägs i debug
	MOCK.combat = true
	rawset(_G, "UnitPowerPercent", nil)
	PC:CheckMana()
	check(PC:LowManaBox() == nil, "utan kurvor: ingen ruta")
	check(PC:LowManaState():find("only when your mana can be read", 1, true), "debug: bara läsbar mana")
	-- Läsbar mana: den vanliga varningen med procent, ingen ruta
	rawset(_G, "UnitPower", realPower)
	restore = fakeCurves(st)
	MOCK.mana = { 1000, 1000 }
	PC:CheckMana()
	MOCK.mana = { 100, 1000 }
	PC:CheckMana()
	check(ns.Alert:Current() == "lowmana", "läsbar mana: vanliga varningen (" .. tostring(ns.Alert:Current()) .. ")")
	check(PC:LowManaBox() == nil, "läsbar mana: ingen extra ruta")
	restore()
	MOCK.mana = { 1000, 1000 }
	MOCK.combat = false
	ns.Alert:Hide(true)
	MOCK.runTimers()
	c.mana, c.manaPct, ns.db.alert.mode = oldMana, oldPct, oldMode
end)

---------------------------------------------------------------------------------------------------
-- 2. Maelstrom ur Lightning Bolts kostnad
---------------------------------------------------------------------------------------------------
local function stacks(n)
	MOCK.auras.player = (n and n > 0) and { { name = "Maelstrom Weapon", spellId = 408505, applications = n, auraInstanceID = 61 } } or {}
end

test("v26: Maelstrom-antalet ur Lightning Bolts kostnad i strid", function()
	local forget = learn({ "Maelstrom Weapon", "Lightning Bolt" })
	local id = MOCK.known["Lightning Bolt"]
	local oldCost, oldCT = MOCK.manaCost, MOCK.castTime
	MOCK.manaCost, MOCK.castTime = { [id] = 200 }, { [id] = 2500 }
	MOCK.combat, MOCK.auraLock = false, false
	ns.char.mwCost = {}
	-- Inget lärt: ingen uppskattning
	check(PC:MaelstromFromCost() == nil, "inget lärt: nil")
	check(PC:MaelstromCostState():find("not learned", 1, true), "debug: not learned")
	-- Utanför strid utan stackar: kostnaden utan Maelstrom lärs
	stacks(0)
	local n, _, _, est = PC:Maelstrom()
	check(n == 0 and est == false, "läst: 0 stackar")
	check(ns.char.mwCost.zero == 200 and ns.char.mwCost.id == id, "kostnaden utan stackar är lärd")
	check(PC:MaelstromFromCost() == nil, "inte bekräftad än: används inte")
	check(PC:MaelstromCostState():find("not confirmed", 1, true), "debug: not confirmed")
	-- En kostnad som inte följer stackarna bekräftar inget
	stacks(2)
	MOCK.manaCost[id] = 200
	PC:Maelstrom()
	check(not ns.char.mwCost.ok, "kostnaden rörde sig inte: inte bekräftad")
	-- Stackar kvar efter en strid: kostnaden följer 20 % per stack
	MOCK.manaCost[id] = 120
	n, _, _, est = PC:Maelstrom()
	check(n == 2 and est == false and ns.char.mwCost.ok == true, "2 stackar och 60 % kostnad: bekräftad")
	check(PC:MaelstromCostState() == "confirmed", "debug: confirmed")
	-- I strid: buffen går inte att läsa, kostnaden gör det
	MOCK.combat, MOCK.auraLock = true, true
	MOCK.manaCost[id] = 80
	n, _, _, est = PC:Maelstrom()
	check(n == 3 and est == true, "60 % av: 3 stackar (" .. tostring(n) .. ")")
	MOCK.manaCost[id] = 200
	check(PC:Maelstrom() == 0, "full kostnad: 0 stackar")
	MOCK.manaCost[id] = 161   -- avrundad kostnad
	check(PC:Maelstrom() == 1, "avrundad kostnad: 1 stack")
	-- Gratis och omedelbar = 5; gratis men med casttid (Clearcasting) = okänt
	MOCK.manaCost[id], MOCK.castTime[id] = 0, 0
	n, _, _, est = PC:Maelstrom()
	check(n == 5 and est == true, "gratis och omedelbar: 5 stackar")
	MOCK.castTime[id] = 2500
	n, _, _, est = PC:Maelstrom()
	check(est == false and PC:MaelstromFromCost() == nil, "gratis med casttid (Clearcasting): okänt")
	-- En kostnad mitt emellan två stackar (annan rabatt): okänt
	MOCK.manaCost[id] = 140
	check(PC:MaelstromFromCost() == nil, "halvvägs mellan två stackar: okänt")
	-- Ljudet vid 5 går nu i strid, en gång
	local oldSound, oldShow = ns.char.procs.maelstromSound, ns.char.procs.maelstrom
	ns.char.procs.maelstromSound, ns.char.procs.maelstrom = true, true
	MOCK.manaCost[id], MOCK.castTime[id] = 80, 2500
	PC:UpdateMaelstrom()
	local played = MOCK.played
	MOCK.manaCost[id], MOCK.castTime[id] = 0, 0
	PC:UpdateMaelstrom()
	check(MOCK.played == played + 1, "ljud vid 5 stackar i strid")
	PC:UpdateMaelstrom()
	check(MOCK.played == played + 1, "bara en gång")
	-- Ny rank (annat spell-ID): används inte förrän kostnaden lärts om
	ns.char.mwCost.id = id + 9999
	check(PC:MaelstromFromCost() == nil, "annat spell-ID: okänt")
	ns.char.mwCost.id = id
	-- Utan talangen: aldrig
	MOCK.unlearn("Maelstrom Weapon")
	ns.Spellbook:Scan()
	MOCK.runTimers()
	check(PC:MaelstromFromCost() == nil, "utan Maelstrom Weapon: nil")
	MOCK.combat, MOCK.auraLock = false, false
	MOCK.auras.player = {}
	MOCK.manaCost, MOCK.castTime = oldCost, oldCT
	ns.char.procs.maelstromSound, ns.char.procs.maelstrom = oldSound, oldShow
	ns.char.mwCost = {}
	forget()
end)

---------------------------------------------------------------------------------------------------
-- 3. Purge i strid
---------------------------------------------------------------------------------------------------
test("v26: purge-ikonen ritas av spelets container på target", function()
	local forget = learn({ "Purge" })
	local oldPurge = ns.char.procs.purge
	ns.char.procs.purge = true
	MOCK.combat, MOCK.auraLock = false, false
	PC:ResetPurgeBox()
	local made = {}
	local restore = fakeContainers(made)
	MOCK.combat = true
	check(PC:SetupPurgeBox() == nil, "i strid: byggs inte")
	MOCK.combat = false
	local box = PC:SetupPurgeBox()
	check(type(box) == "table", "byggd utanför strid")
	local c = made[#made]
	check(c.unit == "target", "containern följer target")
	local s = c.slots[1]
	check(s and s.filter == "HELPFUL|RAID_PLAYER_DISPELLABLE", "spelet väljer buffar du kan ta bort (" .. tostring(s and s.filter) .. ")")
	check(s and s.opts.candidateFilters == nil, "inget ID-filter")
	check(s and s.icon ~= nil, "spelet sätter buffens ikon")
	check(PC:PurgeBoxState() == "active", "debug: " .. PC:PurgeBoxState())
	check(PC:SetupPurgeBox() == box and #made == 1, "byggs en gång")
	-- I strid går fiendens buffar inte att läsa: vår ikon är en osynlig plats i raden
	MOCK.units.target = { exists = true, hostile = true, name = "Mage" }
	MOCK.combat, MOCK.auraLock = true, true
	local f = _G.FarseerProcpurge
	PC:UpdatePurge()
	check(f:IsShown() and f.icon:GetAlpha() == 0, "platsen reserverad, spelets knapp ritar")
	check(f.count:GetText() == "", "inget eget tal")
	-- Utanför strid läser addonet som förut och visar sin egen ikon
	MOCK.combat, MOCK.auraLock = false, false
	MOCK.auras.target = { { name = "Arcane Intellect", spellId = 1459, dispelName = "Magic", icon = 55 } }
	PC:UpdatePurge()
	check(f:IsShown() and f.icon:GetAlpha() == 1 and f.buffs and #f.buffs == 1, "läsbart: egen ikon med buffen")
	MOCK.auras.target = {}
	PC:UpdatePurge()
	check(not f:IsShown(), "inget att ta bort: dold")
	-- Vänligt target: ingen plats
	MOCK.units.target = { exists = true, hostile = false, name = "Friend" }
	MOCK.combat, MOCK.auraLock = true, true
	PC:UpdatePurge()
	check(not f:IsShown(), "vänligt target: ingen plats")
	MOCK.combat, MOCK.auraLock = false, false
	restore()
	-- Klienten saknar containern: som förut
	PC:ResetPurgeBox()
	restore = fakeContainers(made, { fail = true })
	check(PC:SetupPurgeBox() == false and PC:PurgeBoxState():find("unavailable", 1, true), "ingen container: unavailable")
	restore()
	MOCK.units.target = { exists = true, hostile = true, name = "Mage" }
	MOCK.combat, MOCK.auraLock = true, true
	PC:UpdatePurge()
	check(not f:IsShown(), "utan container: ingen tom plats i strid")
	MOCK.combat, MOCK.auraLock = false, false
	MOCK.units.target = nil
	MOCK.auras.target = nil
	PC:ResetPurgeBox()
	ns.char.procs.purge = oldPurge
	forget()
end)

---------------------------------------------------------------------------------------------------
-- 4. Aura-grindar och totemräckvidd i strid
---------------------------------------------------------------------------------------------------
test("v26: aura-grind (saknas / finns)", function()
	MOCK.combat, MOCK.auraLock = false, false
	local made = {}
	local restore = fakeContainers(made)
	local g = AG.New({ unit = "target", filter = "HARMFUL|PLAYER", ids = { 11, 22 }, active = false, width = 40, height = 30,
		place = function(host) host:SetPoint("CENTER", UIParent, "CENTER", 5, 6) end })
	check(g ~= nil, "grinden byggd")
	local c = made[1]
	check(c.unit == "target" and c.enabled == true and c:IsShown(), "containern på target, påslagen")
	check(c.template:find("CustomAuraContainerTemplate", 1, true) and c.template:find("DisableUntrustedLayoutScriptsTemplate", 1, true),
		"container- och layoutmall")
	local grp = c.groups[1]
	check(grp.filter == "HARMFUL|PLAYER" and grp.opts.maxFrameCount == 1, "en grupp med högst ett element")
	check(grp.opts.candidateFilters.includeSpellIDs[11] and grp.opts.candidateFilters.includeSpellIDs[22], "filter på ID:n")
	check(grp.opts.layout.elementWidth == 41 and grp.opts.layout.elementHeight == 30, "elementet är en bildbredd (+1)")
	-- Urklippet hänger i containerns högra kant: "saknas" ligger det över bilden (-1)
	local p = g.clip.__points[#g.clip.__points]
	check(p[1] == "TOPLEFT" and p[2] == c and p[3] == "TOPRIGHT" and p[4] == -1, "saknas: urklippet över bilden")
	check(g.clip:GetWidth() == 40 and g.clip:GetHeight() == 30, "urklippet är lika stort som bilden")
	check(not g.visual:IsShown(), "addonets del är dold tills den visas")
	g:SetShown(true)
	check(g.visual:IsShown(), "SetShown visar")
	g:SetShown(false)
	check(not g.visual:IsShown(), "SetShown döljer")
	g:Drop()
	check(c.enabled == false and not c:IsShown() and not g.host:IsShown(), "Drop stänger containern")
	-- "Finns": urklippet ligger en bildbredd till vänster tills auran kommer
	local a = AG.New({ unit = "player", filter = "HELPFUL", active = true, width = 40, height = 30,
		place = function(host) host:SetPoint("CENTER", UIParent, "CENTER", 0, 0) end })
	local pa = a.clip.__points[#a.clip.__points]
	check(pa[4] == -41, "finns: urklippet en bildbredd till vänster")
	check(made[2].groups[1].opts.candidateFilters == nil, "utan ID:n väljer spelet via filtret")
	a:Drop()
	-- Byggs inte i strid eller med låsta auror
	MOCK.combat = true
	local none, why = AG.New({ unit = "player", filter = "HELPFUL", width = 10, height = 10, place = function() end })
	check(none == nil and why == "locked", "i strid: locked")
	MOCK.combat = false
	restore()
	-- Klienten saknar flödeslayouten: fel, ingen grind
	restore = fakeContainers(made, { noAnchorUtil = true })
	rawset(_G, "AnchorUtil", nil)
	none, why = AG.New({ unit = "player", filter = "HELPFUL", width = 10, height = 10, place = function() end })
	check(none == nil and type(why) == "string" and why ~= "locked", "utan AnchorUtil: fel (" .. tostring(why) .. ")")
	restore()
end)

test("v26: utom räckhåll för totems i strid", function()
	local forget = learn({ "Strength of Earth Totem", "Stoneskin Totem", "Mana Spring Totem" })
	local ta = ns.char.totemAlerts
	local oldRange = ta.range
	ta.range = true
	MOCK.combat, MOCK.auraLock = false, false
	ns.char.totemBuffSeen = {}
	TO:ResetRangeGates()
	local made = {}
	local restore = fakeContainers(made)
	local function soeGate() return withGroup(made, function(c) return c.enabled and c.groups[1].opts.candidateFilters.includeSpellIDs[777] end) end
	-- Inget sett: inga grindar
	TO:SetupRangeGates()
	check(#made == 0 and TO:RangeGate("Strength of Earth Totem") == nil, "ingen buff sedd: ingen grind")
	check(TO:RangeGateState():find("no totem buff seen", 1, true), "debug: inget sett")
	-- Totemet står och buffen syns på dig (utanför strid): ID:t sparas och grinden byggs
	MOCK.auras.player = { { name = "Strength of Earth", spellId = 777 } }
	MOCK.totems[2] = { name = "Strength of Earth Totem", start = MOCK.time, dur = 300 }
	cast("Strength of Earth Totem")
	MOCK.fire("PLAYER_TOTEM_UPDATE", 2)
	MOCK.runTimers()
	MOCK.time = MOCK.time + 4
	TO:CheckRange()
	check(ns.char.totemBuffSeen["Strength of Earth Totem"] and ns.char.totemBuffSeen["Strength of Earth Totem"][777], "buffens ID sparat")
	local gate = TO:RangeGate("Strength of Earth Totem")
	check(gate ~= nil, "grind för Strength of Earth")
	local c = soeGate()
	check(c and c.unit == "player" and c.groups[1].filter == "HELPFUL", "grinden läser dina buffar")
	check(c and c.groups[1].opts.candidateFilters.includeSpellIDs[8076], "tabellens ID:n är med")
	check(TO:RangeGate("Stoneskin Totem") == nil and TO:RangeGate("Mana Spring Totem") == nil, "osedda buffar får ingen grind")
	check(TO:RangeGateState() == "1 totem buff(s) watched by the game", "debug: " .. TO:RangeGateState())
	local p = gate and gate.clip.__points[#gate.clip.__points]
	check(p and p[4] == -1, "\"saknas\"-grind")
	-- Läsbart: CheckRange sköter markeringen själv, grinden visas inte
	check(gate and not gate.visual:IsShown(), "läsbara buffar: grinden vilar")
	-- I strid går buffarna inte att läsa: grinden visas för totemet som står
	MOCK.combat, MOCK.auraLock = true, true
	TO:CheckRange()
	check(gate and gate.visual:IsShown(), "i strid: grinden visas (spelet avgör om OOR syns)")
	-- Nylagt totem: tre sekunders nåd
	MOCK.totems[2] = { name = "Strength of Earth Totem", start = MOCK.time, dur = 300 }
	cast("Strength of Earth Totem")
	MOCK.fire("PLAYER_TOTEM_UPDATE", 2)
	MOCK.runTimers()
	TO:CheckRange()
	check(gate and not gate.visual:IsShown(), "nylagt: väntar 3 s")
	MOCK.time = MOCK.time + 4
	TO:CheckRange()
	check(gate and gate.visual:IsShown(), "efter 3 s: visas")
	-- Ett annat totem i slotten: dess grind (finns ingen) och inte Strength of Earths
	MOCK.totems[2] = { name = "Stoneskin Totem", start = MOCK.time, dur = 300 }
	cast("Stoneskin Totem")
	MOCK.fire("PLAYER_TOTEM_UPDATE", 2)
	MOCK.runTimers()
	MOCK.time = MOCK.time + 4
	TO:CheckRange()
	check(gate and not gate.visual:IsShown(), "annat totem i slotten: dold")
	-- Inget byggs om i strid fast något ändras
	local n = #made
	TO:RangeGatesDirty()
	TO:CheckRange()
	check(#made == n, "inga grindar byggs i strid")
	-- Efter striden: ny knappstorlek bygger om, avstängd funktion tar bort
	MOCK.combat, MOCK.auraLock = false, false
	MOCK.totems[2] = { name = "Strength of Earth Totem", start = MOCK.time - 10, dur = 300 }
	cast("Strength of Earth Totem")
	MOCK.fire("PLAYER_TOTEM_UPDATE", 2)
	MOCK.runTimers()
	local oldSize = ns.char.bars.totems.size
	ns.char.bars.totems.size = (oldSize or 34) + 6
	TO:RangeGatesDirty()
	TO:CheckRange()
	local gate2 = TO:RangeGate("Strength of Earth Totem")
	check(gate2 ~= nil and gate2 ~= gate and gate.dropped, "ny storlek: grinden byggs om")
	check(gate2 and gate2.clip:GetWidth() == (oldSize or 34) + 6, "nya grinden har knappens storlek")
	ns.char.bars.totems.size = oldSize
	ta.range = false
	TO:RangeGatesDirty()
	TO:CheckRange()
	check(TO:RangeGate("Strength of Earth Totem") == nil and gate2.dropped, "funktionen av: grindarna stängs")
	check(TO:RangeGateState() == "off", "debug: off")
	ta.range = true
	restore()
	-- Klienten kan inte: ett försök, sedan låter den bli
	TO:ResetRangeGates()
	restore = fakeContainers(made, { fail = true })
	TO:CheckRange()
	check(TO:RangeGateState():find("unavailable", 1, true), "debug: unavailable")
	local before = #made
	TO:RangeGatesDirty()
	TO:CheckRange()
	check(#made == before, "försöker inte igen")
	restore()
	TO:ResetRangeGates()
	cast("Totemic Recall")
	for s = 1, 4 do MOCK.totems[s] = nil end
	MOCK.fire("PLAYER_TOTEM_UPDATE")
	MOCK.runTimers()
	MOCK.auras.player = {}
	ns.char.totemBuffSeen = {}
	ta.range = oldRange
	ns.Alert:Hide(true)
	forget()
end)

---------------------------------------------------------------------------------------------------
-- 5. Varningar bredvid karaktären
---------------------------------------------------------------------------------------------------
local CA = ns.CharAlerts

local function gateOf(made, key)
	local g = CA:Gate(key)
	if not g then return nil end
	for _, c in ipairs(made) do if c == g.container then return c, g end end
	return nil, g
end

test("v26: varningar bredvid karaktären", function()
	local forget = learn({ "Flame Shock", "Stormstrike", "Lightning Shield" })
	local c = ns.char.charAlerts
	check(ns.DEFAULTS.char.charAlerts.flame == true and ns.DEFAULTS.char.charAlerts.dist == 220, "standardvärden finns")
	local saved = ns.copy(c)
	local oldSeen = ns.char.procSeen
	c.flame, c.stormstrike, c.shield, c.clearcast, c.size, c.dist, c.y, c.shieldSeen = true, true, true, true, 40, 220, 0, nil
	c.frost, c.riptide, c.poison, c.disease = false, false, false, false   -- v2.10: de nya varningarna testas i tests_v29
	c.firenova = false   -- v2.11: testas i tests_v30
	ns.char.procSeen = { clearcast = true }
	MOCK.combat, MOCK.auraLock = false, false
	MOCK.auras.player = {}
	MOCK.units.target = nil
	CA:Reset()
	local made = {}
	local restore = fakeContainers(made)
	CA:Update()
	-- Vänster: Flame Shock och Stormstrike. Höger: Clearcasting (skölden är inte sedd än).
	local size, w, h, dist = CA.Dims()
	check(size == 40 and w == 64 and h == 78 and dist == 220, "mått: ikon 40, ram 64 x 78")
	local sf, ss, sc = CA:Slot("flame"), CA:Slot("stormstrike"), CA:Slot("clearcast")
	check(sf and ss and sf.x == -220 and ss.x == -220 and sf.y == 44 and ss.y == -44, "vänster kolumn: två platser kring mitten")
	check(sc and sc.x == 220 and sc.y == 0, "höger kolumn: Clearcasting ensam i mitten")
	check(CA:Slot("shield") == nil and CA:Gate("shield") == nil, "skölden väntar tills buffen har setts")
	local cf, gf = gateOf(made, "flame")
	check(cf and cf.unit == "target" and cf.groups[1].filter == "HARMFUL|PLAYER", "Flame Shock: din debuff på target")
	check(cf and cf.groups[1].opts.candidateFilters.includeSpellIDs[MOCK.known["Flame Shock"]]
		and cf.groups[1].opts.candidateFilters.includeSpellIDs[8050], "Flame Shock: ranken du kan och tabellens ID:n")
	check(gf and gf.clip.__points[#gf.clip.__points][4] == -1, "Flame Shock: \"saknas\"-grind")
	local cc, gc = gateOf(made, "clearcast")
	check(cc and cc.unit == "player" and cc.groups[1].opts.candidateFilters.includeSpellIDs[16246], "Clearcasting: buffen på dig")
	check(gc and gc.clip.__points[#gc.clip.__points][4] == -(w + 1), "Clearcasting: \"finns\"-grind")
	check(CA:Gate("stormstrike") == nil, "Stormstrike behöver ingen grind")
	check(gf and gf.visual.caption:GetText() == "NO FLAME SHOCK", "text under ikonen")
	-- Skölden syns på dig utanför strid: nu får den sin grind och högra kolumnen två platser
	MOCK.auras.player = { { name = "Lightning Shield", spellId = 324 } }
	CA:Update()
	check(c.shieldSeen == true, "skölden sedd")
	local cs = gateOf(made, "shield")
	check(cs and cs.unit == "player" and cs.groups[1].opts.candidateFilters.includeSpellIDs[324]
		and cs.groups[1].opts.candidateFilters.includeSpellIDs[408511], "sköld: Lightning och Water Shields ID:n")
	check(CA:Slot("shield").y == 44 and CA:Slot("clearcast").y == -44, "höger kolumn: två platser")
	check(CA:Gate("clearcast") ~= gc and gc.dropped, "Clearcasting flyttade: grinden byggdes om")
	check(CA:State() == "4 alert(s), 3 decided by the game", "debug: " .. CA:State())
	-- Utanför strid: bara Clearcasting är aktuell (spelet avgör om den syns)
	CA:Update()
	check(not CA:Gate("flame").visual:IsShown() and not CA:Gate("shield").visual:IsShown(), "utanför strid: inga stridsvarningar")
	check(CA:Gate("clearcast").visual:IsShown(), "Clearcasting får synas när som helst")
	check(not CA:Frame("stormstrike"):IsShown(), "Stormstrike: inte utanför strid")
	-- I strid utan target: sköld ja, Flame Shock och Stormstrike nej
	MOCK.combat, MOCK.auraLock = true, true
	CA:Update()
	check(CA:Gate("shield").visual:IsShown(), "i strid: sköldvarningen är aktuell")
	check(not CA:Gate("flame").visual:IsShown() and not CA:Frame("stormstrike"):IsShown(), "utan target: inget åt vänster")
	-- Fientligt target
	MOCK.units.target = { exists = true, hostile = true, name = "Boar" }
	CA:Update()
	check(CA:Gate("flame").visual:IsShown(), "fientligt target: Flame Shock-varningen är aktuell")
	check(CA:Frame("stormstrike"):IsShown(), "Stormstrike redo")
	-- Grindens varning visas aldrig av den vanliga ramen (då skulle den synas fast debuffen sitter)
	check(not CA:Frame("flame"):IsShown(), "Flame Shocks vanliga ram är bara förhandsvisning")
	cast("Stormstrike")
	CA:Update()
	check(not CA:Frame("stormstrike"):IsShown(), "Stormstrike castad: borta")
	MOCK.time = MOCK.time + 30
	CA:Update()
	check(CA:Frame("stormstrike"):IsShown(), "cooldownen över: tillbaka")
	-- Vänligt target: inget
	MOCK.units.target = { exists = true, hostile = false, name = "Friend" }
	CA:Update()
	check(not CA:Gate("flame").visual:IsShown() and not CA:Frame("stormstrike"):IsShown(), "vänligt target: inget")
	-- Ändring i strid: förhandsvisning direkt, grindarna byggs om först efteråt
	local n = #made
	c.dist = 300
	CA:Changed()
	check(CA:Frame("flame"):IsShown() and CA:Frame("shield"):IsShown() and CA:Frame("clearcast"):IsShown(), "förhandsvisning av alla")
	check(not CA:Gate("clearcast").visual:IsShown(), "grindarna vilar under förhandsvisningen")
	local px = CA:Frame("shield").__points[#CA:Frame("shield").__points]
	check(px[4] == 300, "förhandsvisningen står på det nya avståndet")
	MOCK.time = MOCK.time + 4
	MOCK.runTimers()
	check(#made == n, "inga grindar byggs i strid")
	check(not CA:Frame("flame"):IsShown(), "förhandsvisningen släcks")
	MOCK.combat, MOCK.auraLock = false, false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	MOCK.runTimers()
	CA:Update()
	check(#made == n + 3 and CA:Slot("flame").x == -300, "efter striden: tre nya grindar på nya platsen")
	-- En avstängd varning lämnar sin plats och sin grind
	c.flame = false
	CA:Changed()
	MOCK.time = MOCK.time + 4
	MOCK.runTimers()
	CA:Update()
	check(CA:Slot("flame") == nil and CA:Gate("flame") == nil, "avstängd: ingen plats, ingen grind")
	check(CA:Slot("stormstrike").y == 0, "Stormstrike ensam: i mitten")
	c.flame = true
	-- Utan Stormstrike (annan spec): ingen plats
	MOCK.unlearn("Stormstrike")
	ns.Spellbook:Scan()
	MOCK.runTimers()
	CA:Dirty()
	CA:Update()
	check(CA:Slot("stormstrike") == nil and CA:Slot("flame") ~= nil, "utan Stormstrike: bara Flame Shock åt vänster")
	MOCK.learn("Stormstrike")
	ns.Spellbook:Scan()
	MOCK.runTimers()
	restore()
	-- Klienten har inga grindar: aura-varningarna utgår, Stormstrike finns kvar
	CA:Reset()
	restore = fakeContainers(made, { fail = true })
	CA:Update()
	check(CA:Slot("flame") == nil and CA:Slot("shield") == nil and CA:Slot("clearcast") == nil, "utan grindar: inga aura-varningar")
	check(CA:Slot("stormstrike") ~= nil and CA:State():find("unavailable", 1, true), "Stormstrike kvar, debug: unavailable")
	local before = #made
	CA:Dirty()
	CA:Update()
	check(#made == before, "försöker inte igen")
	restore()
	CA:Reset()
	for k in pairs(c) do c[k] = nil end
	for k, v in pairs(saved) do c[k] = v end
	ns.char.procSeen = oldSeen
	MOCK.units.target = nil
	MOCK.auras.player = {}
	restore = fakeContainers(made, { fail = true })
	CA:Update()
	restore()
	CA:Reset()
	forget()
end)

test("v26: fliken Around you har varningarna bredvid karaktären", function()
	ns.Options:Open("character")
	local texts = {}
	local function walk(w)
		if type(w.__text) == "string" then texts[w.__text] = (texts[w.__text] or 0) + 1 end
		for _, ch in ipairs(w.__children or {}) do walk(ch) end
	end
	walk(_G.FarseerOptions or UIParent)
	check(texts["Alerts next to your character"], "rubriken finns")
	check(texts["Flame Shock missing on target"] and texts["Stormstrike ready"] and texts["Shield missing"] and texts["Clearcasting"],
		"de fyra kryssrutorna finns")
	local ok, text = pcall(function() return ns.Report:Text() end)
	check(ok and text:find("Alerts next to character", 1, true) and text:find("Totem range in combat", 1, true)
		and text:find("Aura container (purge)", 1, true) and text:find("Low mana:", 1, true)
		and text:find("Maelstrom count from Lightning Bolt", 1, true), "rapporten har de nya raderna")
	local ids = {}
	for _, it in ipairs(ns.TEST_PLAN) do ids[it.id] = true end
	check(ids.mwcost and ids.lowmana and ids.purgecombat and ids.rangecombat and ids.charalerts, "testlistan har de nya punkterna")
	ns.Options:Hide()
end)
