-- v2.12: bossmod-varningar tänder knappen, ljud som spelet spelar, fler förråd (totemföremål,
-- Hearthstone, väskutrymme) och musknappar i keybind-läget.

local ns = FARSEER_NS
local test, check = TEST, CHECK
local BM, AD, AS, SU, KM = ns.BossMods, ns.Advisor, ns.AuraSounds, ns.Supplies, ns.KeyMode

local function cast(name) MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", MOCK.known[name]) end

local function clearTotems()
	cast("Totemic Recall")
	for s = 1, 4 do MOCK.totems[s] = nil end
	MOCK.fire("PLAYER_TOTEM_UPDATE")
	MOCK.runTimers()
end

local function counterButton(totem)
	for i = 1, 12 do
		local b = _G["FarseerCounter" .. i]
		if b and b.spell == totem then return b end
	end
end

---------------------------------------------------------------------------------------------------
test("v31: bossmod-varningen tänder kontratotemets knapp", function()
	local c = ns.char.procs
	local oldBoss, oldAdv = c.bossmods, ns.char.advisor.enabled
	c.bossmods, ns.char.advisor.enabled = true, true
	MOCK.combat = false
	clearTotems()
	BM:ClearAll()
	ns.Alert:Hide(true)
	local rule = BM:Match("Bellowing Roar")
	check(rule and rule.totem == "Tremor Totem", "regeln: fear -> Tremor")
	check(next(BM:Wanted()) == nil, "inget önskat före varningen")
	MOCK.combat = true
	MOCK.fire("PLAYER_REGEN_DISABLED")
	BM:Fire(rule, "Bellowing Roar", 4)
	local w = BM:Wanted()
	check(w["Tremor Totem"] and w["Tremor Totem"]:find("Bellowing Roar in 4 s", 1, true), "önskat: " .. tostring(w["Tremor Totem"]))
	-- Rådgivaren gör det till ett tyst förslag: knappen glöder, rutan visar BossMods själv
	local recs = AD:Evaluate()
	check(recs["Tremor Totem"] and recs["Tremor Totem"].kind == "quiet", "tyst förslag i rådgivaren")
	local b = counterButton("Tremor Totem")
	check(b ~= nil, "Tremor finns på kontratotem-baren")
	check(b and b.glow:IsShown(), "knappen glöder")
	check(b and type(b.reason) == "string" and b.reason:find("boss timer", 1, true), "knappens tooltip säger varför")
	-- Totemet läggs: glöden släpper
	MOCK.totems[2] = { name = "Tremor Totem", start = MOCK.time, dur = 120 }
	cast("Tremor Totem")
	MOCK.fire("PLAYER_TOTEM_UPDATE", 2)
	MOCK.runTimers()
	recs = AD:Evaluate()
	check(recs["Tremor Totem"] == nil and not b.glow:IsShown(), "totemet står: ingen glöd")
	-- Utan att totemet läggs: glöden håller tills förmågan har kommit (4 s + 3 s)
	clearTotems()
	BM:Fire(rule, "Bellowing Roar", 4)
	MOCK.time = MOCK.time + 6
	AD:Evaluate()
	check(b.glow:IsShown(), "efter 6 s: glöder fortfarande")
	MOCK.time = MOCK.time + 2
	AD:Evaluate()
	check(not b.glow:IsShown() and next(BM:Wanted()) == nil, "efter 8 s: släckt")
	-- Avstängt, och rensat när bossmodden rensas
	BM:Fire(rule, "Bellowing Roar", 4)
	c.bossmods = false
	check(next(BM:Wanted()) == nil, "bossmods av: inget önskat")
	c.bossmods = true
	check(BM:Wanted()["Tremor Totem"] ~= nil, "på igen: kvar")
	BM:ClearAll()
	check(next(BM:Wanted()) == nil, "ClearAll rensar")
	MOCK.combat = false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	MOCK.runTimers()
	c.bossmods, ns.char.advisor.enabled = oldBoss, oldAdv
	clearTotems()
	AD:Evaluate()
	ns.Alert:Hide(true)
end)

---------------------------------------------------------------------------------------------------
local function fakeAuraSounds(regs)
	local U = C_UnitAuras
	local old = { U.AddAuraSound, U.RemoveAuraSound, rawget(_G, "Enum") }
	local e = old[3] or {}
	local hadTrigger = e.UnitAuraSoundTrigger
	e.UnitAuraSoundTrigger = { Added = 0, ApplicationsIncreased = 1, Removed = 2 }
	rawset(_G, "Enum", e)
	local nextReg = 0
	U.AddAuraSound = function(trigger, info)
		nextReg = nextReg + 1
		regs[nextReg] = { trigger = trigger, info = info }
		return nextReg
	end
	U.RemoveAuraSound = function(reg) regs[reg] = nil end
	return function()
		U.AddAuraSound, U.RemoveAuraSound = old[1], old[2]
		e.UnitAuraSoundTrigger = hadTrigger
		rawset(_G, "Enum", old[3])
	end
end

local function byFile(regs, file)
	local out = {}
	for _, r in pairs(regs) do
		if r.info.soundFileName == "Interface\\AddOns\\Farseer\\Media\\" .. file then table.insert(out, r) end
	end
	return out
end

test("v31: ljud som spelet spelar när buffar ändras", function()
	local c = ns.char.procs
	local d = ns.DEFAULTS.char.procs
	check(d.soundShield == true and d.soundClearcast == false and d.soundMaelstrom == false, "standard: bara skölden")
	local saved = { c.soundShield, c.soundClearcast, c.soundMaelstrom }
	local hadMW = MOCK.known["Maelstrom Weapon"]
	if not hadMW then MOCK.learn("Maelstrom Weapon") end
	if not MOCK.known["Lightning Shield"] then MOCK.learn("Lightning Shield") end
	ns.Spellbook:Scan()
	MOCK.runTimers()
	MOCK.combat, MOCK.auraLock = false, false
	local regs = {}
	local restore = fakeAuraSounds(regs)
	-- Skölden faller av: ett ljud per sköld-ID, på "försvann"
	c.soundShield, c.soundClearcast, c.soundMaelstrom = true, false, false
	AS:Changed()
	local shield = byFile(regs, "ShieldLost.ogg")
	check(#shield == 9, "nio sköld-ID:n (Lightning 7 + Water 2): " .. #shield)
	check(shield[1].trigger == 2 and shield[1].info.unitToken == "player" and shield[1].info.outputChannel == "Master",
		"på dig, när buffen försvinner")
	check(#byFile(regs, "Proc.ogg") == 0 and #byFile(regs, "Stack.ogg") == 0, "de andra är av")
	check(AS:State() == "9 sound(s) played by the game" and AS:Count() == 9, "debug: " .. AS:State())
	-- Clearcasting: när buffen kommer
	c.soundClearcast = true
	AS:Changed()
	local proc = byFile(regs, "Proc.ogg")
	check(#proc == 1 and proc[1].trigger == 0 and proc[1].info.spellID == 16246, "Clearcasting: när den kommer")
	check(#byFile(regs, "ShieldLost.ogg") == 9, "omregistrering ger inga dubbletter")
	-- Maelstrom: när den kommer och vid varje ny stack
	c.soundMaelstrom = true
	AS:Changed()
	local st = byFile(regs, "Stack.ogg")
	local triggers = {}
	for _, r in ipairs(st) do triggers[r.trigger] = r.info.spellID end
	check(#st == 2 and triggers[0] == 408505 and triggers[1] == 408505, "Maelstrom: första stacken och varje ny")
	-- I strid ändras inget; det görs efter striden
	MOCK.combat, MOCK.auraLock = true, true
	c.soundMaelstrom = false
	AS:Changed()
	check(#byFile(regs, "Stack.ogg") == 2, "i strid: registreringarna rörs inte")
	MOCK.combat, MOCK.auraLock = false, false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	MOCK.runTimers()
	check(#byFile(regs, "Stack.ogg") == 0, "efter striden: borttaget")
	-- Allt av
	c.soundShield, c.soundClearcast = false, false
	AS:Changed()
	check(AS:Count() == 0 and next(regs) == nil, "allt av: inga ljud")
	restore()
	-- Klienten kan inte
	c.soundShield = true
	AS:Changed()
	check(AS:State():find("cannot play aura sounds", 1, true), "utan stöd: " .. AS:State())
	c.soundShield, c.soundClearcast, c.soundMaelstrom = saved[1], saved[2], saved[3]
	if not hadMW then MOCK.unlearn("Maelstrom Weapon") end
	ns.Spellbook:Scan()
	MOCK.runTimers()
	AS:Changed()
	-- Inställningarna finns på Procs-fliken
	ns.Options:Open("procs")
	local found = {}
	local function walk(w)
		if type(w.__text) == "string" then found[w.__text] = true end
		for _, ch in ipairs(w.__children or {}) do walk(ch) end
	end
	walk(_G.FarseerOptions or UIParent)
	check(found["Sounds the game plays (also in combat)"] and found["Shield falls off"] and found["Clearcasting procs"]
		and found["Every Maelstrom Weapon stack"], "Procs: ljuden")
	ns.Options:Hide()
	local ok, text = pcall(function() return ns.Report:Text() end)
	check(ok and text:find("Aura sounds:", 1, true), "rapporten har raden")
end)

---------------------------------------------------------------------------------------------------
test("v31: totemföremål, Hearthstone och väskutrymme", function()
	local s = ns.char.supplies
	local saved = ns.copy(s)
	for k in pairs(s) do s[k] = nil end
	s.on, s.noInstances = true, true
	s.water, s.ankh, s.repair = false, false, false
	local oldLevel, oldCounts, oldInst, oldMode = MOCK.level, MOCK.itemCounts, MOCK.instanceType, ns.db.alert.mode
	MOCK.level, MOCK.instanceType, ns.db.alert.mode = 60, "none", "always"
	MOCK.combat = false
	local function status()
		local st = {}
		for _, x in ipairs(SU:Status()) do st[x.def.key] = x end
		return st
	end
	-- Du kan totems i alla fyra element (testkaraktären): alla fyra föremålen behövs
	local els = SU:TotemItems()
	check(els.EARTH and els.FIRE and els.WATER and els.AIR, "alla fyra element")
	MOCK.itemCounts = { [5175] = 1, [5176] = 1, [5177] = 1, [5178] = 1, [6948] = 1 }
	local st = status()
	check(st.totems and not st.totems.low and st.totems.text == "Totem items ok", "alla finns: " .. tostring(st.totems and st.totems.text))
	check(st.hearth and not st.hearth.low and st.hearth.text == "Hearthstone ok", "Hearthstone finns")
	check(st.bags == nil, "väskutrymme är av som standard")
	SU:Forget()
	ns.Alert:Hide(true)
	check(SU:Check() == nil, "inget saknas: ingen varning")
	-- Ett totemföremål i banken
	MOCK.itemCounts[5176], MOCK.itemCounts[5178] = 0, 0
	st = status()
	check(st.totems.low and st.totems.text == "Fire Totem, Air Totem missing", "saknas: " .. st.totems.text)
	local before = #MOCK.printed
	local low = SU:Check()
	check(low and #low == 1 and low[1].def.key == "totems", "varning för totemföremålen")
	check(#MOCK.printed == before + 1 and MOCK.printed[#MOCK.printed]:find("Fire Totem, Air Totem missing", 1, true), "raden i chatten")
	ns.Alert:Hide(true)
	check(SU:Check() == nil, "varnar en gång")
	-- Tillbaka i väskan: tyst, och varnar igen nästa gång
	MOCK.itemCounts[5176], MOCK.itemCounts[5178] = 1, 1
	check(SU:Check() == nil, "tillbaka: tyst")
	MOCK.itemCounts[5175] = 0
	low = SU:Check()
	check(low and low[1].text == "Earth Totem missing", "nästa gång: ny varning")
	ns.Alert:Hide(true)
	MOCK.itemCounts[5175] = 1
	SU:Check()
	-- Hearthstone saknas
	MOCK.itemCounts[6948] = 0
	low = SU:Check()
	check(low and low[1].def.key == "hearth" and low[1].text == "Hearthstone missing", "Hearthstone saknas")
	ns.Alert:Hide(true)
	MOCK.itemCounts[6948] = 1
	SU:Check()
	-- Bara elementen du kan: utan något lufttotem behövs inget Air Totem
	local air = {}
	for name, info in pairs(ns.TOTEMS) do
		if info.el == "AIR" and MOCK.known[name] then air[name] = MOCK.known[name]; MOCK.unlearn(name) end
	end
	ns.Spellbook:Scan()
	MOCK.runTimers()
	MOCK.itemCounts[5178] = 0
	check(SU:TotemItems().AIR == nil and not status().totems.low, "inget lufttotem lärt: Air Totem behövs inte")
	for name, id in pairs(air) do MOCK.learn(name, id) end
	ns.Spellbook:Scan()
	MOCK.runTimers()
	MOCK.itemCounts[5178] = 1
	-- Väskutrymme (av som standard): lediga platser i vanliga väskor
	local oldC = rawget(_G, "C_Container")
	local free = { [0] = { 2, 0 }, [1] = { 1, 0 }, [2] = { 6, 32 } }   -- väska 2 är en örtväska
	rawset(_G, "C_Container", { GetContainerNumFreeSlots = function(bag)
		local f = free[bag]
		if f then return f[1], f[2] end
		return 0, 0
	end })
	s.bags = true
	st = status()
	check(st.bags and st.bags.value == 3 and st.bags.low and st.bags.text == "Bag space 3 free", "tre lediga, örtväskan räknas inte: "
		.. tostring(st.bags and st.bags.text))
	s.bagsMin = 2
	check(not status().bags.low, "gräns 2: tre räcker")
	rawset(_G, "C_Container", oldC)
	s.bags, s.bagsMin = nil, nil
	-- Sammanfattningen och fliken
	local sum = SU:Summary()
	check(sum:find("Totem items ok", 1, true) and sum:find("Hearthstone ok", 1, true), "sammanfattning: " .. sum)
	ns.Options:Open("supplies")
	local found = {}
	local function walk(w)
		if type(w.__text) == "string" then found[w.__text] = (found[w.__text] or 0) + 1 end
		for _, ch in ipairs(w.__children or {}) do walk(ch) end
	end
	walk(_G.FarseerOptions or UIParent)
	check(found["Totem items"] and found["Hearthstone"] and found["Bag space"], "Supplies: de nya raderna")
	ns.Options:Hide()
	MOCK.level, MOCK.itemCounts, MOCK.instanceType, ns.db.alert.mode = oldLevel, oldCounts, oldInst, oldMode
	for k in pairs(s) do s[k] = nil end
	for k, v in pairs(saved) do s[k] = v end
	SU:Forget()
	ns.Alert:Hide(true)
	MOCK.runTimers()
end)

---------------------------------------------------------------------------------------------------
test("v31: keybind-läget tar musknappar och hjul", function()
	local BE = ns.BindingEngine
	MOCK.combat = false
	local oldBindings = MOCK.bindings
	MOCK.bindings = {}
	local b = _G.FarseerSit1
	local hadOver = rawget(b, "IsMouseOver")
	rawset(b, "IsMouseOver", function() return true end)
	check(KM:MouseKey("MiddleButton") == "BUTTON3" and KM:MouseKey("Button4") == "BUTTON4" and KM:MouseKey("Button5") == "BUTTON5",
		"mittenknapp och sidoknappar")
	check(KM:MouseKey("LeftButton") == nil and KM:MouseKey("RightButton") == nil, "vänster och höger binds inte")
	check(KM:Start() == true, "läget startat")
	KM:Track()
	-- Sidoknapp
	KM:OnMouse("Button4")
	check(GetBindingAction("BUTTON4") == "CLICK FarseerSit1:LeftButton", "sidoknapp 4 bunden: " .. GetBindingAction("BUTTON4"))
	check(BE:ShortKey(BE:KeyFor("CLICK FarseerSit1:LeftButton")) == "M4", "visas som M4")
	-- Vänsterklick: inget binds och inget castas
	KM:OnMouse("LeftButton")
	check(GetBindingAction("BUTTON1") == "" and GetBindingAction("BUTTON4") == "CLICK FarseerSit1:LeftButton", "vänsterklick gör ingenting")
	-- Hjulet, uppåt och nedåt (den nya bindningen flyttar knappen)
	KM:OnWheel(1)
	check(GetBindingAction("MOUSEWHEELUP") == "CLICK FarseerSit1:LeftButton" and GetBindingAction("BUTTON4") == "", "hjul upp, gamla släpptes")
	KM:OnWheel(-1)
	check(GetBindingAction("MOUSEWHEELDOWN") == "CLICK FarseerSit1:LeftButton", "hjul ned")
	KM:OnWheel(0)
	-- Med modifier
	local realShift = IsShiftKeyDown
	rawset(_G, "IsShiftKeyDown", function() return true end)
	KM:OnMouse("MiddleButton")
	rawset(_G, "IsShiftKeyDown", realShift)
	check(GetBindingAction("SHIFT-BUTTON3") == "CLICK FarseerSit1:LeftButton", "Shift + mittenknapp")
	-- Utan knapp under musen händer inget
	rawset(b, "IsMouseOver", function() return false end)
	KM:Track()
	KM:OnMouse("Button5")
	check(GetBindingAction("BUTTON5") == "", "ingen knapp under musen: inget binds")
	rawset(b, "IsMouseOver", function() return true end)
	KM:Track()
	KM:Clear(b)
	check(GetBindingAction("SHIFT-BUTTON3") == "", "Delete rensar")
	KM:Stop()
	rawset(b, "IsMouseOver", hadOver)
	MOCK.bindings = oldBindings
	MOCK.fire("UPDATE_BINDINGS")
end)

test("v31: testlistan har de nya punkterna", function()
	local ids = {}
	for _, it in ipairs(ns.TEST_PLAN) do ids[it.id] = true end
	check(ids.bossglow and ids.aurasounds and ids.totemitems and ids.mousebind, "fyra nya punkter")
end)
