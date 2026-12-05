-- v2.11: AoE-tips efter antal fiender nära dig (namnskyltar + spelets räckviddskontroll).

local ns = FARSEER_NS
local test, check = TEST, CHECK
local EN, AD, CA = ns.Enemies, ns.Advisor, ns.CharAlerts

local function cast(name) MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", MOCK.known[name]) end

local function learn(names)
	local did = {}
	for _, name in ipairs(names) do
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

-- Namnskyltar: plates = { { near = bool, hostile = bool, dead = bool, fighting = bool }, ... }.
-- Avståndet svarar "spelet" på via ett föremåls räckvidd (som i klienten).
local function setPlates(plates)
	for i = 1, 40 do MOCK.units["nameplate" .. i] = nil end
	for i, p in ipairs(plates) do
		MOCK.units["nameplate" .. i] = { exists = true, name = "Mob " .. i, hostile = p.hostile ~= false, dead = p.dead,
			near = p.near, fighting = p.fighting }
	end
end

local function fakeRange(opts)
	opts = opts or {}
	local old = { C_Item.IsItemInRange, C_Item.IsItemDataCachedByID, rawget(_G, "UnitAffectingCombat"), rawget(_G, "GetCVar") }
	local asked = {}
	C_Item.IsItemInRange = function(item, unit)
		asked[item] = true
		if opts.secret then return SECRET end
		if opts.noItems then return nil end
		local u = MOCK.units[unit]
		return u ~= nil and u.near == true
	end
	C_Item.IsItemDataCachedByID = function() return true end
	rawset(_G, "UnitAffectingCombat", function(unit)
		local u = MOCK.units[unit]
		if u == nil or u.fighting == nil then return true end
		return u.fighting
	end)
	rawset(_G, "GetCVar", function(name) if name == "nameplateShowEnemies" then return opts.platesOff and "0" or "1" end end)
	return asked, function()
		C_Item.IsItemInRange, C_Item.IsItemDataCachedByID = old[1], old[2]
		rawset(_G, "UnitAffectingCombat", old[3])
		rawset(_G, "GetCVar", old[4])
		setPlates({})
	end
end

local function tick() MOCK.time = MOCK.time + 0.5 end   -- svaret sparas per tidpunkt

test("v30: fiender nära dig räknas från namnskyltarna", function()
	MOCK.combat = false
	local asked, restore = fakeRange()
	setPlates({ { near = true }, { near = true }, { near = false }, { near = true, hostile = false }, { near = true, dead = true } })
	tick()
	check(EN:Near(10) == 2, "två levande fiender inom 10 yd (" .. tostring(EN:Near(10)) .. ")")
	check(asked[17626] == true and EN.method == "item", "mätt med 10 yd-föremålets räckvidd")
	check(EN:State() == "2 within 10 yd (measured by an item's range)", "debug: " .. EN:State())
	-- Samma tidpunkt = sparat svar; ny tidpunkt = räknas om
	setPlates({ { near = true }, { near = true }, { near = true }, { near = true } })
	check(EN:Near(10) == 2, "samma ögonblick: sparat svar")
	tick()
	check(EN:Near(10) == 4, "nästa ögonblick: fyra")
	-- Andra avstånd använder andra föremål
	tick()
	EN:Near(5)
	EN:Near(20)
	check(asked[8149] and asked[1191], "5 och 20 yd har egna föremål")
	-- I strid räknas inte den som står bredvid utan att vara med
	MOCK.combat = true
	setPlates({ { near = true }, { near = true, fighting = false }, { near = true } })
	tick()
	check(EN:Near(10) == 2, "i strid: åskådaren räknas inte")
	MOCK.combat = false
	restore()
	-- Fiendernas namnskyltar avstängda: går inte att räkna
	asked, restore = fakeRange({ platesOff = true })
	setPlates({ { near = true }, { near = true }, { near = true } })
	tick()
	check(EN:Near(10) == nil and EN:State():find("enemy nameplates are off", 1, true), "namnskyltar av: " .. EN:State())
	restore()
	-- Utan föremålens räckvidd: en spells räckvidd (Stormstrike nära)
	local forget = learn({ "Stormstrike" })
	asked, restore = fakeRange({ noItems = true })
	setPlates({ { near = true }, { near = true } })
	local oldRange = MOCK.range
	MOCK.range = { [MOCK.known["Stormstrike"]] = true }
	tick()
	check(EN:Near(10) == 2 and EN.method == "spell", "spellens räckvidd som reserv (" .. tostring(EN.method) .. ")")
	-- Varken eller: bara om de är i strid
	MOCK.range = {}
	setPlates({ { near = false, fighting = true }, { near = false, fighting = false } })
	tick()
	check(EN:Near(10) == 1 and EN.method == "combat", "sista utvägen: de som är i strid")
	MOCK.range = oldRange
	restore()
	forget()
	tick()
	check(EN:Near(10) == 0, "inga namnskyltar: noll")
end)

test("v30: AoE-tips i rådgivaren", function()
	local forget = learn({ "Magma Totem", "Searing Totem" })
	local a = ns.char.advisor
	check(ns.DEFAULTS.char.advisor.aoe == true and ns.DEFAULTS.char.advisor.aoeMin == 3, "standard: på, tre fiender")
	local oldAoe, oldMin, oldGroup, oldComp = a.aoe, a.aoeMin, MOCK.group, a.groupComp
	a.aoe, a.aoeMin, a.groupComp = true, 3, false
	local _, restore = fakeRange()
	ns.Bars:SetMode("PVE", true)
	MOCK.combat = false
	cast("Totemic Recall")
	for s = 1, 4 do MOCK.totems[s] = nil end
	MOCK.fire("PLAYER_TOTEM_UPDATE")
	MOCK.runTimers()
	ns.Alert:Hide(true)
	local aoeIdx = ns.Bars:FindByName("AoE")
	check(aoeIdx ~= nil, "AoE-setet finns")
	local aoeButton = _G["FarseerSit" .. aoeIdx]
	-- Utanför strid: aldrig
	setPlates({ { near = true }, { near = true }, { near = true }, { near = true } })
	tick()
	check(AD:AoeCount() == nil, "utanför strid: inget tips")
	-- I strid med för få
	MOCK.combat = true
	MOCK.fire("PLAYER_REGEN_DISABLED")
	setPlates({ { near = true }, { near = true } })
	tick()
	check(AD:AoeCount() == nil, "två fiender: under gränsen")
	local recs = AD:Evaluate()
	check(recs["Magma Totem"] == nil and not aoeButton.rec:IsShown(), "inget tips, ingen markering")
	-- Tre nära: Magma Totem glöder (tyst), AoE-setet markeras grönt
	setPlates({ { near = true }, { near = true }, { near = true }, { near = false } })
	tick()
	check(AD:AoeCount() == 3, "tre fiender nära")
	recs = AD:Evaluate()
	check(recs["Magma Totem"] and recs["Magma Totem"].kind == "quiet", "Magma Totem föreslås tyst")
	check(recs["Magma Totem"].reason:find("3 enemies close", 1, true), "skälet: " .. tostring(recs["Magma Totem"].reason))
	check(aoeButton.rec:IsShown() and aoeButton.reason == "3 enemies close", "AoE-setet grönmarkerat")
	check(ns.Alert:Current() ~= "Magma Totem", "ingen varningsruta")
	-- Magma står redan: inget förslag om totemet, setet är fortfarande markerat
	MOCK.totems[1] = { name = "Magma Totem", start = MOCK.time, dur = 20 }
	cast("Magma Totem")
	MOCK.fire("PLAYER_TOTEM_UPDATE", 1)
	MOCK.runTimers()
	tick()
	recs = AD:Evaluate()
	check(recs["Magma Totem"] == nil, "Magma står: inget förslag")
	check(aoeButton.rec:IsShown(), "setet markerat så länge packet står kvar")
	-- Packet dör: markeringen släpper
	setPlates({ { near = true } })
	tick()
	AD:Evaluate()
	check(not aoeButton.rec:IsShown(), "under gränsen igen: markeringen släpper")
	-- Högre gräns
	a.aoeMin = 5
	setPlates({ { near = true }, { near = true }, { near = true }, { near = true } })
	tick()
	check(AD:AoeCount() == nil, "gräns 5: fyra räcker inte")
	a.aoeMin = 3
	-- Avstängt
	a.aoe = false
	tick()
	check(AD:AoeCount() == nil, "avstängt: inget tips")
	a.aoe = true
	-- PvP-läge: Magma glöder men inget set markeras
	MOCK.combat = false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	MOCK.runTimers()
	ns.Bars:SetMode("PVP", true)
	MOCK.combat = true
	MOCK.fire("PLAYER_REGEN_DISABLED")
	tick()
	AD:Evaluate()
	local marked = false
	for i = 1, (ns.MAX_SITUATIONS or 10) do
		local b = _G["FarseerSit" .. i]
		if b and b.rec and b.rec:IsShown() then marked = true end
	end
	check(not marked, "PvP: inget set markeras")
	MOCK.combat = false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	MOCK.runTimers()
	ns.Bars:SetMode("PVE", true)
	restore()
	a.aoe, a.aoeMin, a.groupComp = oldAoe, oldMin, oldComp
	MOCK.group = oldGroup
	cast("Totemic Recall")
	for s = 1, 4 do MOCK.totems[s] = nil end
	MOCK.fire("PLAYER_TOTEM_UPDATE")
	MOCK.runTimers()
	tick()
	AD:Evaluate()
	ns.Alert:Hide(true)
	forget()
end)

test("v30: FIRE NOVA bredvid karaktären med fiender nära", function()
	local forget = learn({ "Fire Nova", "Magma Totem", "Stormstrike" })
	local c, a = ns.char.charAlerts, ns.char.advisor
	check(ns.DEFAULTS.char.charAlerts.firenova == true, "på som standard")
	local saved = ns.copy(c)
	for _, k in ipairs({ "flame", "frost", "shield", "clearcast", "riptide", "poison", "disease", "received" }) do c[k] = false end
	c.stormstrike, c.firenova, c.size, c.dist, c.y = true, true, 40, 220, 0
	local oldAoe, oldMin = a.aoe, a.aoeMin
	a.aoe, a.aoeMin = true, 3
	local _, restore = fakeRange()
	MOCK.combat, MOCK.auraLock = false, false
	cast("Totemic Recall")
	for s = 1, 4 do MOCK.totems[s] = nil end
	MOCK.fire("PLAYER_TOTEM_UPDATE")
	MOCK.runTimers()
	CA:Reset()
	CA:Update()
	-- Vänster kolumn: Stormstrike och Fire Nova, ingen grind (addonet vet själv)
	local ss, fn = CA:Slot("stormstrike"), CA:Slot("firenova")
	check(ss and fn and ss.x == -220 and fn.x == -220 and ss.y == 44 and fn.y == -44, "två platser till vänster")
	check(CA:Gate("firenova") == nil, "ingen grind behövs")
	local f = CA:Frame("firenova")
	check(f and f.caption:GetText() == "FIRE NOVA", "texten")
	-- I strid med tre nära men utan eld-totem: inget (Fire Nova exploderar vid totemet)
	MOCK.combat = true
	setPlates({ { near = true }, { near = true }, { near = true } })
	tick()
	CA:Update()
	check(not f:IsShown(), "utan eld-totem: ingen varning")
	-- Eld-totem nere: varningen visas
	MOCK.totems[1] = { name = "Magma Totem", start = MOCK.time, dur = 20 }
	cast("Magma Totem")
	MOCK.fire("PLAYER_TOTEM_UPDATE", 1)
	MOCK.runTimers()
	tick()
	CA:Update()
	check(f:IsShown(), "eld-totem + tre fiender + redo: FIRE NOVA")
	-- Castad: borta tills cooldownen (10 s) är över
	cast("Fire Nova")
	tick()
	CA:Update()
	check(not f:IsShown(), "castad: borta")
	MOCK.time = MOCK.time + 11
	CA:Update()
	check(f:IsShown(), "cooldownen över: tillbaka")
	-- Klienten ger spellens grundcooldown: den gäller
	local hadBase = rawget(_G, "GetSpellBaseCooldown")
	rawset(_G, "GetSpellBaseCooldown", function() return 30000 end)
	cast("Fire Nova")
	MOCK.time = MOCK.time + 11
	CA:Update()
	check(not f:IsShown(), "grundcooldown 30 s: inte redo efter 11 s")
	MOCK.time = MOCK.time + 20
	CA:Update()
	check(f:IsShown(), "efter 31 s: redo")
	rawset(_G, "GetSpellBaseCooldown", hadBase)
	-- För få fiender: borta
	setPlates({ { near = true }, { near = true } })
	tick()
	CA:Update()
	check(not f:IsShown(), "två fiender: ingen varning")
	MOCK.combat = false
	restore()
	a.aoe, a.aoeMin = oldAoe, oldMin
	CA:Reset()
	for k in pairs(c) do c[k] = nil end
	for k, v in pairs(saved) do c[k] = v end
	cast("Totemic Recall")
	for s = 1, 4 do MOCK.totems[s] = nil end
	MOCK.fire("PLAYER_TOTEM_UPDATE")
	MOCK.runTimers()
	forget()
	CA:Update()
	CA:Reset()
	-- Inställningarna och raderna finns
	ns.Options:Open("character")
	local found = {}
	local function walk(w)
		if type(w.__text) == "string" then found[w.__text] = true end
		for _, ch in ipairs(w.__children or {}) do walk(ch) end
	end
	walk(_G.FarseerOptions or UIParent)
	check(found["Fire Nova ready with enemies close"] and found["Enemies close for AoE"], "Around you: Fire Nova och antalet")
	ns.Options:Open("advisor")
	found = {}
	walk(_G.FarseerOptions or UIParent)
	check(found["Several enemies close -> Magma Totem and the AoE set"], "Warnings: AoE-tipset")
	ns.Options:Hide()
	local ok, text = pcall(function() return ns.Report:Text() end)
	check(ok and text:find("Enemies near you:", 1, true), "rapporten har raden")
	local ids = {}
	for _, it in ipairs(ns.TEST_PLAN) do ids[it.id] = true end
	check(ids.aoe, "testlistan har punkten")
end)
