-- v2.9: de mindre idéerna. Call när två eller fler totems är nere, Totemic Call mot att lägga om,
-- tangenten på knappar och varningar.

local ns = FARSEER_NS
local test, check = TEST, CHECK
local AD, TO, BE, KM, CA = ns.Advisor, ns.Totems, ns.BindingEngine, ns.KeyMode, ns.CharAlerts

local function cast(name) MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", MOCK.known[name]) end

local function drop(name, age)
	local slot = MOCK.TOTEM_SLOT[name]
	MOCK.totems[slot] = { name = name, start = MOCK.time - (age or 0), dur = 300 }
	cast(name)
	MOCK.fire("PLAYER_TOTEM_UPDATE", slot)
	MOCK.runTimers()
	return slot
end

local function clearTotems()
	cast("Totemic Recall")
	for s = 1, 4 do MOCK.totems[s] = nil end
	MOCK.fire("PLAYER_TOTEM_UPDATE")
	MOCK.runTimers()
end

local function alertText()
	local out = {}
	local function walk(w)
		if type(w.__text) == "string" then table.insert(out, w.__text) end
		for _, ch in ipairs(w.__children or {}) do walk(ch) end
	end
	if _G.FarseerAlert then walk(_G.FarseerAlert) end
	return table.concat(out, " | ")
end

---------------------------------------------------------------------------------------------------
test("v28: Call föreslås när två eller fler av setets totems är nere", function()
	local a = ns.char.advisor
	check(ns.DEFAULTS.char.advisor.callMissing == true, "på som standard")
	local oldMissing, oldGroup = a.callMissing, MOCK.group
	a.callMissing = true
	MOCK.combat = false
	ns.Bars:SetMode("PVE", true)
	clearTotems()
	ns.Alert:Hide(true)
	-- Lägg set 1 i Call (högerklick utanför strid)
	_G.FarseerSit1:Click("RightButton", true)
	MOCK.runTimers()
	check(ns.Bars:LoadedIndex() == 1, "set 1 ligger i Call")
	local sit = ns.Bars:Situation(1)
	local set = ns.Bars:KnownTotems(sit)
	check(#set >= 3, "setet har minst tre totems (" .. #set .. ")")
	-- Inget står: CallDown ser luckorna, men den regeln är "DROP TOTEMS!"
	local r = AD:CallDown()
	check(r and #r.down == #set and r.sit == sit and r.call == "Call of the Elements", "alla nere: " .. tostring(r and #r.down))
	-- I strid i grupp, två av setets totems står
	MOCK.group = 2
	MOCK.combat = true
	MOCK.fire("PLAYER_REGEN_DISABLED")
	drop(set[1])
	drop(set[2])
	MOCK.time = MOCK.time + 10
	r = AD:CallDown()
	check(r and #r.down == #set - 2, "två står: " .. tostring(r and #r.down) .. " nere")
	AD:Evaluate()
	check(ns.Alert:Current() ~= "calldown", "en kort väntan först (du kanske håller på att lägga dem)")
	MOCK.time = MOCK.time + 3
	AD:Evaluate()
	if #set - 2 >= 2 then
		check(ns.Alert:Current() == "calldown", "förslaget visas: " .. tostring(ns.Alert:Current()))
		local text = alertText()
		check(text:find("CALL: " .. (#set - 2) .. " TOTEMS DOWN", 1, true), "rubriken säger hur många")
		check(text:find(sit.name, 1, true) and text:find((set[3]:gsub(" Totem$", "")), 1, true), "texten nämner setet och totemet")
	end
	-- Ett till läggs: bara en lucka kvar, förslaget försvinner
	drop(set[3])
	if #set == 4 then
		AD:Evaluate()
		check(ns.Alert:Current() ~= "calldown", "en lucka: inget förslag")
		check(AD:CallDown() == nil, "CallDown: under två")
	end
	-- Ett annat totem i samma element räknas inte som en lucka
	clearTotems()
	drop(set[1])
	drop(set[2])
	local el3 = ns.Spellbook:TotemElement(set[3])
	local other
	for name, slot in pairs(MOCK.TOTEM_SLOT) do
		if slot == MOCK.TOTEM_SLOT[set[3]] and name ~= set[3] and MOCK.known[name] then other = name break end
	end
	if other and #set == 4 then
		drop(other)
		r = AD:CallDown()
		check(r == nil, "annat " .. tostring(el3) .. "-totem i slotten: bara en lucka kvar")
	end
	-- Avstängt
	clearTotems()
	drop(set[1])
	drop(set[2])
	MOCK.time = MOCK.time + 5
	a.callMissing = false
	AD:Evaluate()
	AD:Evaluate()
	check(ns.Alert:Current() ~= "calldown", "avstängt: inget förslag")
	a.callMissing = true
	-- Inga totems alls: den gamla påminnelsen går före
	clearTotems()
	MOCK.time = MOCK.time + 5
	AD:Evaluate()
	check(ns.Alert:Current() == "nototems", "inga alls: DROP TOTEMS (" .. tostring(ns.Alert:Current()) .. ")")
	MOCK.combat = false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	MOCK.runTimers()
	MOCK.group = oldGroup
	a.callMissing = oldMissing
	clearTotems()
	AD:Evaluate()
	ns.Alert:Hide(true)
end)

---------------------------------------------------------------------------------------------------
test("v28: Totemic Call mot att lägga om", function()
	MOCK.combat = false
	clearTotems()
	local oldCost = MOCK.manaCost
	local soe, ms, call = "Strength of Earth Totem", "Mana Spring Totem", "Totemic Call"
	MOCK.manaCost = { [MOCK.known[soe]] = 80, [MOCK.known[ms]] = 120, [MOCK.known[call]] = 150 }
	check(ns.Bars:ManaCost(soe) == 80 and ns.Bars:ManaCost(call) == 150, "kostnaderna läses")
	-- Ett totem: att lägga om det är billigare
	local c, r, n = TO:CallVsRecast({ soe })
	check(c == 150 and r == 80 and n == 1, "Totemic Call 150 mot 80")
	local text, callWins = TO:CallAdvice({ soe })
	check(callWins == false and text == "Cheaper: recasting it (80 mana, Totemic Call 150).", "ett totem: " .. tostring(text))
	-- Två totems: Totemic Call är billigare
	text, callWins = TO:CallAdvice({ soe, ms })
	check(callWins == true and text == "Totemic Call costs 150 mana, recasting 2 totems 200.", "två totems: " .. tostring(text))
	-- Utan lista räknas de som står
	drop(soe)
	drop(ms)
	c, r, n = TO:CallVsRecast()
	check(c == 150 and r == 200 and n == 2, "de som står: 200")
	-- Varningen för räckvidd säger vilket som lönar sig
	local ta, adv = ns.char.totemAlerts, ns.char.advisor
	local oldRange, oldAlert, oldQuiet = ta.range, ta.rangeAlert, adv.soloQuiet
	ta.range, ta.rangeAlert, adv.soloQuiet = true, true, false
	clearTotems()
	ns.Alert:Hide(true)
	MOCK.auras.player = { { name = "Strength of Earth", spellId = 777 } }
	drop(soe)
	MOCK.time = MOCK.time + 4
	TO:CheckRange()
	MOCK.auras.player = {}
	TO:CheckRange()
	TO:CheckRange()
	check(TO:OutOfRange(MOCK.TOTEM_SLOT[soe]), "utom räckhåll")
	local shown = alertText()
	check(shown:find("Recast it or move closer.", 1, true) and shown:find("Cheaper: recasting it (80 mana, Totemic Call 150).", 1, true),
		"ett totem långt bort: lägg om (" .. shown .. ")")
	-- Okänd kostnad: som förut, utan siffror
	MOCK.manaCost = nil
	local realCost = C_Spell.GetSpellPowerCost
	C_Spell.GetSpellPowerCost = function() return nil end
	check(TO:CallAdvice({ soe }) == nil, "okänd kostnad: inget råd")
	C_Spell.GetSpellPowerCost = realCost
	-- Utan Totemic Call: inget att jämföra
	MOCK.manaCost = { [MOCK.known[soe]] = 80 }
	local id = MOCK.known[call]
	MOCK.unlearn(call)
	ns.Spellbook:Scan()
	MOCK.runTimers()
	check(TO:CallAdvice({ soe }) == nil, "utan Totemic Call: inget råd")
	MOCK.learn(call, id)
	ns.Spellbook:Scan()
	MOCK.runTimers()
	ta.range, ta.rangeAlert, adv.soloQuiet = oldRange, oldAlert, oldQuiet
	MOCK.manaCost = oldCost
	MOCK.auras.player = {}
	clearTotems()
	ns.Alert:Hide(true)
	MOCK.runTimers()
end)

---------------------------------------------------------------------------------------------------
test("v28: spellnamnen i en makrotext", function()
	local function names(body) return table.concat(BE:MacroSpells(body), "|") end
	check(names("#showtooltip Earth Shock\n/cast [@focus,harm] Earth Shock; Earth Shock") == "Earth Shock|Earth Shock|Earth Shock",
		"villkor tas bort")
	check(names("/cast Healing Wave(Rank 3)") == "Healing Wave", "rank tas bort")
	check(names("/castsequence reset=10 Strength of Earth Totem, Windfury Totem, Mana Spring Totem")
		== "Strength of Earth Totem|Windfury Totem|Mana Spring Totem", "castsequence utan reset")
	check(names("/cast !Lightning Shield\n/use 13") == "Lightning Shield|13", "utropstecken tas bort")
	check(names("/stopcasting\n/say hello\n/target focus") == "", "andra kommandon räknas inte")
	check(names(nil) == "", "ingen text")
end)

test("v28: tangenten för en spell", function()
	local oldBindings, oldMacros = MOCK.bindings, MOCK.macros
	MOCK.bindings, MOCK.macros = {}, {}
	MOCK.combat = false
	local realAction = GetActionInfo
	local actions = {}
	rawset(_G, "GetActionInfo", function(slot)
		local a = actions[slot]
		if a then return a[1], a[2], a[3] end
	end)
	local hadMacroInfo = rawget(_G, "GetMacroInfo")
	rawset(_G, "GetMacroInfo", function(i) return MOCK.macros[i] and MOCK.macros[i].name or nil end)
	local function refresh() MOCK.fire("UPDATE_BINDINGS") end
	refresh()
	check(BE:SpellKey("Flame Shock") == nil, "inget bundet: ingen tangent")
	-- Spell på ett aktionsfält med tangent (huvudfältets knapp 3)
	actions[3] = { "spell", MOCK.known["Flame Shock"] }
	SetBinding("3", "ACTIONBUTTON3")
	refresh()
	check(BE:SpellKey("Flame Shock") == "3", "aktionsfältet: " .. tostring(BE:SpellKey("Flame Shock")))
	-- Makro på ett annat fält (MULTIACTIONBAR1 börjar på plats 61)
	CreateMacro("MyStorm", 1, "#showtooltip Stormstrike\n/startattack\n/cast Stormstrike")
	actions[62] = { "macro", GetMacroIndexByName("MyStorm") }
	SetBinding("SHIFT-2", "MULTIACTIONBAR1BUTTON2")
	refresh()
	check(BE:SpellKey("Stormstrike") == "SHIFT-2", "makro på ett fält: " .. tostring(BE:SpellKey("Stormstrike")))
	-- Makro bundet direkt (som Farseers mallar gör). Första spellen i makrot går före en som står sist.
	CreateMacro("FS Shock", 1, "/cast [@focus,harm] Earth Shock; Earth Shock")
	CreateMacro("FS Combo", 1, "/castsequence Lightning Bolt, Earth Shock")
	SetBindingMacro("F", "FS Combo")
	SetBindingMacro("2", "FS Shock")
	refresh()
	check(BE:SpellKey("Earth Shock") == "2", "eget makro före ett där spellen står sist: " .. tostring(BE:SpellKey("Earth Shock")))
	check(BE:SpellKey("Lightning Bolt") == "F", "första spellen i det bundna makrot")
	-- En direkt spell-bindning går före allt
	SetBindingSpell("G", "Flame Shock")
	refresh()
	check(BE:SpellKey("Flame Shock") == "G", "direkt bindning: " .. tostring(BE:SpellKey("Flame Shock")))
	-- Svaret sparas tills något ändras (en uppslagning som inte är en direkt bindning fyller minnet)
	check(BE:SpellKey("Stormstrike") == "SHIFT-2", "fälten lästa")
	actions[3] = nil
	MOCK.bindings["G"] = nil
	check(BE:SpellKey("Flame Shock") == "3", "sparat svar tills en händelse kommer")
	MOCK.fire("ACTIONBAR_SLOT_CHANGED", 3)
	check(BE:SpellKey("Flame Shock") == nil, "ACTIONBAR_SLOT_CHANGED: räknas om")
	check(BE:ShortKey(BE:SpellKey("Stormstrike")) == "s2", "kort tangenttext")
	rawset(_G, "GetActionInfo", realAction)
	rawset(_G, "GetMacroInfo", hadMacroInfo)
	MOCK.bindings, MOCK.macros = oldBindings, oldMacros
	refresh()
end)

test("v28: tangenten syns på knappar och varningar", function()
	local oldBindings = MOCK.bindings
	MOCK.bindings = {}
	MOCK.combat = false
	-- Farseers övriga knappar
	local shield, callBtn, earth = _G.FarseerShieldButton, _G.FarseerTotemicCall, _G.FarseerTotemEARTH
	check(shield and callBtn and earth, "knapparna finns")
	SetBindingClick("T", "FarseerShieldButton", "LeftButton")
	SetBindingClick("SHIFT-C", "FarseerTotemicCall", "LeftButton")
	SetBindingClick("CTRL-1", "FarseerTotemEARTH", "RightButton")
	MOCK.fire("UPDATE_BINDINGS")
	check(shield.keyText and shield.keyText:GetText() == "T", "sköldknappen: " .. tostring(shield.keyText and shield.keyText:GetText()))
	check(callBtn.keyText and callBtn.keyText:GetText() == "sC", "Totemic Call: " .. tostring(callBtn.keyText and callBtn.keyText:GetText()))
	check(earth.keyText and earth.keyText:GetText() == "c1", "totemtidens knapp (högerklick): " .. tostring(earth.keyText and earth.keyText:GetText()))
	local p = earth.keyText.__points[#earth.keyText.__points]
	check(p[1] == "TOPLEFT", "totemtiderna har tangenten till vänster (pulsen står i mitten)")
	check(_G.FarseerSit1.keyText == nil, "situationsknapparna ritar sin tangent själva")
	MOCK.bindings = {}
	MOCK.fire("UPDATE_BINDINGS")
	check(shield.keyText:GetText() == "", "obunden: ingen text")
	-- Varningarna bredvid karaktären: spellens tangent
	local had = MOCK.known["Flame Shock"]
	if not had then MOCK.learn("Flame Shock") end
	ns.Spellbook:Scan()
	MOCK.runTimers()
	local c = ns.char.charAlerts
	local saved = ns.copy(c)
	check(ns.DEFAULTS.char.charAlerts.keys == true, "tangenter på varningarna är på som standard")
	c.flame, c.keys = true, true
	SetBindingSpell("3", "Flame Shock")
	MOCK.fire("UPDATE_BINDINGS")
	CA:Reset()
	CA:Update()
	local f = CA:Frame("flame")
	check(f and f.key and f.key:GetText() == "3", "tangenten på varningen: " .. tostring(f and f.key and f.key:GetText()))
	SetBindingSpell("SHIFT-F", "Flame Shock")
	MOCK.bindings["3"] = nil
	MOCK.fire("UPDATE_BINDINGS")
	MOCK.runTimers()   -- flera händelser i rad blir ett SPELL_KEYS_CHANGED strax efteråt (v2.17)
	CA:Update()
	check(f.key:GetText() == "sF", "ny tangent följer med: " .. tostring(f.key:GetText()))
	c.keys = false
	CA:Dirty()
	CA:Update()
	check(f.key:GetText() == "", "avstängt: ingen tangent")
	for k in pairs(c) do c[k] = nil end
	for k, v in pairs(saved) do c[k] = v end
	if not had then MOCK.unlearn("Flame Shock") end
	ns.Spellbook:Scan()
	MOCK.runTimers()
	MOCK.bindings = oldBindings
	MOCK.fire("UPDATE_BINDINGS")
	CA:Reset()
	CA:Update()
	-- Inställningarna finns
	ns.Options:Open("character")
	local found = {}
	local function walk(w)
		if type(w.__text) == "string" then found[w.__text] = true end
		for _, ch in ipairs(w.__children or {}) do walk(ch) end
	end
	walk(_G.FarseerOptions or UIParent)
	check(found["Show the key on the alerts"], "Around you: kryssrutan för tangenter")
	ns.Options:Open("advisor")
	found = {}
	walk(_G.FarseerOptions or UIParent)
	check(found["Suggest Call when 2+ totems are down"], "Warnings: kryssrutan för Call-förslaget")
	ns.Options:Hide()
end)
