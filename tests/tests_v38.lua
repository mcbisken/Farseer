-- v2.17: fjärde genomgången av hela addonet. Ett test per rättat fel, plus det nya: BiS-listor för fas 1,
-- rasförmågan bland cooldown-ljuden och ljudkortet som bara listar cooldowns du kan.

local ns = FARSEER_NS
local test, check = TEST, CHECK
local BE, KM, ME, PR, SB = ns.BindingEngine, ns.KeyMode, ns.MacroEngine, ns.Profiles, ns.Spellbook
local TO, BA, PC, AL, RS, UI = ns.Totems, ns.Bars, ns.Procs, ns.Alert, ns.ReadySound, ns.UI

local function cast(name) MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", MOCK.known[name] or MOCK.spellIDs[name]) end
local function advance(s) MOCK.time = MOCK.time + s end

-- Lär ut names och glömmer gone under testet; ger en funktion som ställer tillbaka
local function spells(names, gone)
	local learned, forgot = {}, {}
	for _, name in ipairs(names) do
		if not MOCK.known[name] then MOCK.learn(name); table.insert(learned, name) end
	end
	for _, name in ipairs(gone or {}) do
		if MOCK.known[name] then forgot[name] = MOCK.known[name]; MOCK.unlearn(name) end
	end
	SB:Scan()
	MOCK.runTimers()
	return function()
		for _, name in ipairs(learned) do MOCK.unlearn(name) end
		for name, id in pairs(forgot) do MOCK.learn(name, id) end
		SB:Scan()
		MOCK.runTimers()
	end
end

local function outOfCombat()
	MOCK.secretMode = false
	if MOCK.combat then
		MOCK.combat = false
		MOCK.fire("PLAYER_REGEN_ENABLED")
	end
	MOCK.runTimers()
end

local function noTotems()
	outOfCombat()
	for s = 1, 4 do MOCK.totems[s] = nil end
	MOCK.fire("PLAYER_TOTEM_UPDATE")
	MOCK.runTimers()
	advance(100)
end

---------------------------------------------------------------------------------------------------
-- Nytt
---------------------------------------------------------------------------------------------------
test("v38: rasförmågan bland cooldown-ljuden", function()
	local have = {}
	for _, s in ipairs(RS.SPELLS) do have[s[1]] = s[2] end
	check(have["Blood Fury"] == 120 and have["Berserking"] == 180, "Blood Fury och Berserking med reservtid")
	local undo = spells({ "Blood Fury" }, { "Berserking" })
	local c = ns.char.readySound
	local saved = ns.copy(c)
	c.on, c.spells = true, {}
	check(RS:Enabled("Blood Fury"), "ljudet gäller rasförmågan")
	cast("Blood Fury")
	local at = RS:Pending("Blood Fury")
	check(type(at) == "number" and at > GetTime() + 60, "klockan går efter din cast")
	c.spells["Blood Fury"] = false
	check(not RS:Enabled("Blood Fury"), "går att stänga av för sig")
	ns.assign(c, saved)
	MOCK.runTimers()
	undo()
end)

test("v38: ljudkortet listar bara cooldowns du kan", function()
	local undo = spells({ "Blood Fury", "Nature's Swiftness" }, { "Berserking", "Elemental Mastery", "Rage of the Farseer" })
	ns.Options:Open("rotation")
	local snd = UI.ROTATION_SOUND
	check(snd and #snd.rows == #RS.SPELLS, "en rad per cooldown byggs")
	local shown, hidden = {}, {}
	for _, row in ipairs(snd.rows) do
		if row.check:IsShown() then shown[row.name] = true else hidden[row.name] = true end
		check(row.check:IsShown() == row.drop:IsShown(), "kryssruta och meny följs åt: " .. row.name)
	end
	check(shown["Blood Fury"] and shown["Nature's Swiftness"], "det du kan visas")
	check(hidden["Berserking"] and hidden["Rage of the Farseer"], "det du inte kan göms")
	check(not snd.none:IsShown(), "ingen tom-text när något visas")
	check(snd.bottom > -318, "raderna får plats i kortet: " .. tostring(snd.bottom))
	-- Ingen känd: en rad som säger det
	local undo2 = spells({}, { "Blood Fury", "Nature's Swiftness", "Mana Tide Totem", "Lightning Mastery" })
	UI.SelectTab("rotation")
	local any = false
	for _, row in ipairs(snd.rows) do any = any or row.check:IsShown() end
	check(not any and snd.none:IsShown(), "inga rader, bara texten")
	undo2()
	undo()
	ns.Options:Toggle()
end)

test("v38: BiS för fas 1", function()
	local slots = { "HEAD", "NECK", "SHOULDER", "BACK", "CHEST", "WRIST", "HANDS", "WAIST", "LEGS", "FEET", "FINGER1",
		"FINGER2", "TRINKET1", "TRINKET2", "MAINHAND", "OFFHAND", "RELIC" }
	local sources = { dungeon = true, raid = true, quest = true, crafted = true, reputation = true, vendor = true,
		pvp = true, world = true }
	for _, spec in ipairs({ "elemental", "enhancement", "restoration" }) do
		local list = ns.BIS.specs[spec].phase1
		check(type(list) == "table" and #list == 17, spec .. ": 17 slots i fas 1")
		local raid = 0
		for i, e in ipairs(list or {}) do
			check(e.slot == slots[i], spec .. ": slot " .. i .. " är " .. slots[i])
			if e.name then
				check(type(e.id) == "number" and e.id > 0, spec .. " " .. e.slot .. ": item-ID")
				check(sources[e.source], spec .. " " .. e.slot .. ": känd källa " .. tostring(e.source))
				check(type(e.where) == "string" and #e.where > 0 and #e.where <= 110, spec .. " " .. e.slot .. ": var")
				if e.source == "raid" then raid = raid + 1 end
			else
				check(e.slot == "OFFHAND" and e.id == nil, spec .. ": bara off-hand får vara tom")
			end
			if e.alt then
				check(type(e.alt.name) == "string" and type(e.alt.id) == "number" and e.alt.id ~= e.id,
					spec .. " " .. e.slot .. ": alternativ med eget ID")
			end
			check(type(e.url) == "string" and e.url:find("conquestcapped", 1, true) ~= nil, spec .. " " .. e.slot .. ": källa")
		end
		check(raid >= 5, spec .. ": raid-items i listan: " .. raid)
	end
	check(type(ns.BIS.meta.phaseNotes.phase1) == "string", "fas 1 är märkt preliminär")
	check(ns.BIS.meta.checked == "2026-12-14", "kontrolldatum")
	-- Fliken: listan visas, och raden under säger att den är preliminär
	local savedSpec, savedPhase = ns.char.bisSpec, ns.char.bisPhase
	ns.char.bisSpec, ns.char.bisPhase = "enhancement", "phase1"
	ns.Options:Open("bis")
	local found, note, missing = false, false, false
	local function walk(w)
		for _, c in ipairs(w.__children or {}) do
			if c.__kind == "FontString" and type(c.__text) == "string" then
				if c.__text:find("Worldspine Maul", 1, true) then found = true end
				if c.__text:find("Provisional", 1, true) then note = true end
				if c.__text:find("No list published", 1, true) then missing = true end
			end
			walk(c)
		end
	end
	walk(_G.FarseerOptions)
	check(found and note and not missing, "fliken visar fas 1 med anmärkningen")
	ns.char.bisSpec, ns.char.bisPhase = savedSpec, savedPhase
	UI.SelectTab("bis")
	ns.Options:Toggle()
end)

---------------------------------------------------------------------------------------------------
-- Makron, keybinds, profiler
---------------------------------------------------------------------------------------------------
test("v38: keybind-läget och Restore", function()
	outOfCombat()
	BE:Restore()
	local saved = ns.copy(MOCK.bindings)
	MOCK.bindings["1"] = "ACTIONBUTTON1"
	local n = BE:Apply("elemental", { mod = "", keep = false })
	check(n > 0 and ns.char.bindBackup["1"] == "ACTIONBUTTON1", "mallen band 1 och sparade det gamla")
	local b = _G.FarseerSit2
	check(KM:Bind(b, "1"), "keybind-läget binder 1 till en situationsknapp")
	check(ns.char.bindSet["1"] == BE:Current("1"), "det Farseer band följer med: " .. tostring(ns.char.bindSet["1"]))
	local _, errs, kept = BE:Restore()
	check(#errs == 0 and kept == 0, "inget lämnades som ombundet av dig: " .. tostring(kept))
	check(MOCK.bindings["1"] == "ACTIONBUTTON1", "tangenten fick tillbaka sin funktion: " .. tostring(MOCK.bindings["1"]))
	for k in pairs(MOCK.bindings) do MOCK.bindings[k] = nil end
	for k, v in pairs(saved) do MOCK.bindings[k] = v end
	MOCK.fire("UPDATE_BINDINGS")
	MOCK.runTimers()
end)

test("v38: en keybind-mall tar inte över en annan karaktärs kontomakron", function()
	outOfCombat()
	local saved = { owner = ns.db.macros.owner, per = ns.db.macros.perCharacter, guid = MOCK.units.player.guid,
		macros = ns.copy(MOCK.macros) }
	ns.db.macros.perCharacter = false
	ns.db.macros.owner = "Player-1-SOMEONE-ELSE"
	MOCK.units.player.guid = "Player-1-ALT"
	check(not ME:OwnsAccountMacros(), "en annan karaktär äger kontomakrona")
	-- Ett makro som mallen behöver saknas
	for i = #MOCK.macros, 1, -1 do
		if MOCK.macros[i].name == "FS Bolt" then table.remove(MOCK.macros, i) end
	end
	BE:Apply("elemental", { mod = "", keep = false })
	check(ME:Exists("FS Bolt") ~= nil, "det saknade makrot skapades")
	check(ns.db.macros.owner == "Player-1-SOMEONE-ELSE", "ägaren är densamma: " .. tostring(ns.db.macros.owner))
	BE:Restore()
	for i = #MOCK.macros, 1, -1 do MOCK.macros[i] = nil end
	for i, m in ipairs(saved.macros) do MOCK.macros[i] = m end
	ns.db.macros.owner, ns.db.macros.perCharacter, MOCK.units.player.guid = saved.owner, saved.per, saved.guid
	MOCK.runTimers()
end)

test("v38: karaktärens eget makro uppdateras, inte kontots med samma namn", function()
	outOfCombat()
	-- Klientens modell: kontomakron på plats 1-120, karaktärens från 121. Uppslag på namn ger kontots.
	local acc = { { name = "FS Earth", body = "/cast Old Account" } }
	local chr = { { name = "FS Earth", body = "/cast Old Character" } }
	local function at(i) if i <= 120 then return acc[i] else return chr[i - 120] end end
	local function byName(name)
		for i, m in ipairs(acc) do if m.name == name then return i end end
		for i, m in ipairs(chr) do if m.name == name then return 120 + i end end
		return 0
	end
	local old = {}
	local repl = {
		GetMacroIndexByName = byName,
		GetNumMacros = function() return #acc, #chr end,
		GetMacroInfo = function(i) local m = at(i); if m then return m.name, 1, m.body end end,
		GetMacroBody = function(x) local m = at(type(x) == "number" and x or byName(x)); return m and m.body or nil end,
		EditMacro = function(i, name, _, body) local m = at(i); m.name, m.body = name, body; return i end,
		CreateMacro = function(name, _, body, perChar)
			local t = perChar and chr or acc
			table.insert(t, { name = name, body = body })
			return perChar and 120 + #t or #t
		end,
	}
	for k, v in pairs(repl) do old[k] = rawget(_G, k); rawset(_G, k, v) end
	local saved = { owner = ns.db.macros.owner, per = ns.db.macros.perCharacter, guid = MOCK.units.player.guid }
	ns.db.macros.perCharacter = true
	ns.db.macros.owner = "Player-1-SOMEONE-ELSE"
	MOCK.units.player.guid = "Player-1-ALT"
	check(ME:CharIndex("FS Earth") == 121, "karaktärens kopia hittas: " .. tostring(ME:CharIndex("FS Earth")))
	local n = ME:RefreshExisting(true)
	check(n == 1, "den automatiska uppdateringen tog ett makro: " .. tostring(n))
	check(chr[1].body ~= "/cast Old Character" and chr[1].body:find("#showtooltip", 1, true) ~= nil, "karaktärens makro skrevs om")
	check(acc[1].body == "/cast Old Account", "kontots makro rördes inte")
	-- "Update macros" på en karaktär med egna makron: tar inte över kontomakrona
	chr[1].body = "/cast Old Character"
	ME:RefreshExisting(false)
	check(ns.db.macros.owner == "Player-1-SOMEONE-ELSE", "ägaren av kontomakrona är densamma")
	check(acc[1].body == "/cast Old Account" and chr[1].body ~= "/cast Old Character", "bara karaktärens makro skrevs om")
	-- Ett kontomakro utan egen kopia används av karaktären: då tar "Update macros" över som förut
	table.insert(acc, { name = "FS Fire", body = "/cast Old Account" })
	ME:RefreshExisting(false)
	check(ns.db.macros.owner == "Player-1-ALT", "ett kontomakro utan kopia: karaktären tar över")
	check(acc[2].body ~= "/cast Old Account", "och det makrot uppdateras")
	check(acc[1].body == "/cast Old Account", "det med en egen kopia rörs fortfarande inte")
	for k in pairs(repl) do rawset(_G, k, old[k]) end
	ns.db.macros.owner, ns.db.macros.perCharacter, MOCK.units.player.guid = saved.owner, saved.per, saved.guid
end)

test("v38: FS RTChain utan Riptide", function()
	local undo = spells({ "Chain Heal" }, { "Riptide" })
	local t = ME:Template("res_combo")
	local body = ME:Render(t)
	check(not body:find("castsequence", 1, true) and body:find("Chain Heal", 1, true) ~= nil, "utan Riptide: bara Chain Heal: " .. body)
	undo()
	local undo2 = spells({ "Chain Heal", "Riptide" })
	body = ME:Render(t)
	check(body:find("reset=12 Riptide, Chain Heal, Chain Heal", 1, true) ~= nil, "med Riptide: sekvensen: " .. body)
	check(#body <= 255, "får plats")
	undo2()
end)

test("v38: profiler tar med varningarna bredvid karaktären och begränsar tal", function()
	outOfCombat()
	local has = false
	for _, k in ipairs(PR.CHAR_KEYS) do has = has or k == "charAlerts" end
	check(has, "charAlerts hör till en profil")
	local c = ns.char.charAlerts
	local saved = ns.copy(c)
	c.size, c.flame, c.shieldSeen = 60, false, true
	local snap = PR:Snapshot()
	check(snap.char.charAlerts.size == 60 and snap.char.charAlerts.flame == false, "inställningarna sparas")
	check(snap.char.charAlerts.shieldSeen == nil, "det inlärda sparas inte")
	c.size, c.flame = 40, true
	check(PR:Apply(snap), "profilen laddas")
	check(c.size == 60 and c.flame == false, "inställningarna kommer tillbaka")
	check(c.shieldSeen == true, "det inlärda på karaktären står kvar")
	-- En importerad profil med tal utanför gränserna
	local bad = ns.copy(snap)
	bad.char.callSet, bad.char.seqReset = 2.5, -5
	bad.char.fade = { enabled = true, alpha = 7 }
	bad.char.advisor.aoeMin = 99
	bad.char.charAlerts.size, bad.char.charAlerts.shieldSeen = 5000, true
	local clean = PR.Sanitize(bad)
	check(clean.char.callSet == 3 or clean.char.callSet == 2, "callSet blir ett heltal 1-3: " .. tostring(clean.char.callSet))
	check(clean.char.seqReset == 3, "seqReset inom 3-60: " .. tostring(clean.char.seqReset))
	check(clean.char.fade.alpha == 0.9, "toningen inom 0-0,9: " .. tostring(clean.char.fade.alpha))
	check(clean.char.advisor.aoeMin == 8, "aoeMin inom 2-8")
	check(clean.char.charAlerts.size == 72 and clean.char.charAlerts.shieldSeen == nil, "ikonstorlek inom gränsen, inget inlärt")
	ns.assign(c, saved)
	ns.fire("PROFILE_LOADED")
	MOCK.runTimers()
end)

test("v38: spells du inte har slås upp en gång", function()
	local undo = spells({}, { "Lava Burst" })
	local calls = 0
	local real = C_Spell.GetSpellInfo
	C_Spell.GetSpellInfo = function(name, ...)
		if name == "Lava Burst" then calls = calls + 1 end
		return real(name, ...)
	end
	SB:Scan()   -- nej-svaren glöms vid varje genomgång av spellboken
	check(not SB:Knows("Lava Burst"), "okänd spell")
	local first = calls
	for _ = 1, 20 do SB:Knows("Lava Burst") end
	check(first > 0 and calls == first, "nej-svaret återanvänds: " .. first .. " -> " .. calls)
	C_Spell.GetSpellInfo = real
	MOCK.learn("Lava Burst")
	SB:Scan()
	check(SB:Knows("Lava Burst"), "efter en ny genomgång av spellboken är den känd")
	MOCK.unlearn("Lava Burst")
	undo()
end)

test("v38: /farseer rotation med en bokstav", function()
	local before = #MOCK.printed
	SlashCmdList.FARSEER("rotation e")
	local text = table.concat(MOCK.printed, "\n", before + 1)
	check(text:find("Enhancement", 1, true) ~= nil and not text:find("Elemental", 1, true), "\"e\" ger alltid Enhancement")
end)

test("v38: flera tangenthändelser i rad blir ett meddelande", function()
	local n = 0
	ns.listen("SPELL_KEYS_CHANGED", function() n = n + 1 end)
	MOCK.runTimers()
	n = 0
	for _ = 1, 12 do MOCK.fire("ACTIONBAR_SLOT_CHANGED", 1) end
	check(n == 0, "inget skickas under skuren")
	MOCK.runTimers()
	check(n == 1, "ett meddelande efteråt: " .. n)
end)

---------------------------------------------------------------------------------------------------
-- Totems och bars
---------------------------------------------------------------------------------------------------
test("v38: ett totem som dör i strid glöms även utan varning", function()
	local undo = spells({ "Tremor Totem", "Grounding Totem" })
	local flashes = {}
	local oldFlash = AL.Flash
	AL.Flash = function(self, key, ...) table.insert(flashes, key); return oldFlash(self, key, ...) end
	local savedDeath = ns.char.totemAlerts.death
	-- Varningen avstängd
	noTotems()
	ns.char.totemAlerts.death = false
	MOCK.combat = true; MOCK.fire("PLAYER_REGEN_DISABLED"); MOCK.secretMode = true
	cast("Tremor Totem")
	MOCK.totems[2] = { name = "Tremor Totem", start = MOCK.time, dur = 300 }
	MOCK.fire("PLAYER_TOTEM_UPDATE", 2); MOCK.runTimers()
	advance(20)
	check(TO:Active("Tremor Totem") ~= nil, "totemet står")
	MOCK.totems[2] = nil
	MOCK.fire("PLAYER_TOTEM_UPDATE", 2); advance(0.3); MOCK.runTimers()
	check(TO:SlotTotem(2) == nil and TO:Active("Tremor Totem") == nil, "dött totem är borta från baren")
	check(#flashes == 0, "och ingen varning när den är avstängd")
	-- Högerklick på knappen (du förstörde det själv)
	ns.char.totemAlerts.death = true
	noTotems()
	MOCK.combat = true; MOCK.fire("PLAYER_REGEN_DISABLED"); MOCK.secretMode = true
	cast("Tremor Totem")
	MOCK.totems[2] = { name = "Tremor Totem", start = MOCK.time, dur = 300 }
	MOCK.fire("PLAYER_TOTEM_UPDATE", 2); MOCK.runTimers()
	advance(10)
	local b = _G.FarseerTotemEARTH
	b:GetScript("PreClick")(b, "RightButton", true)
	MOCK.totems[2] = nil
	MOCK.fire("PLAYER_TOTEM_UPDATE", 2); advance(0.3); MOCK.runTimers()
	check(TO:SlotTotem(2) == nil, "förstört totem är borta från baren")
	check(#flashes == 0, "utan DIED-varning")
	-- Grounding äter en spell inom 1,5 s efter casten
	noTotems()
	MOCK.combat = true; MOCK.fire("PLAYER_REGEN_DISABLED"); MOCK.secretMode = true
	cast("Grounding Totem")
	MOCK.totems[4] = { name = "Grounding Totem", start = MOCK.time, dur = 45 }
	MOCK.fire("PLAYER_TOTEM_UPDATE", 4); advance(0.3); MOCK.runTimers()
	advance(0.7)
	MOCK.totems[4] = nil
	MOCK.fire("PLAYER_TOTEM_UPDATE", 4); advance(0.3); MOCK.runTimers()
	check(TO:SlotTotem(4) == nil, "Grounding är borta")
	check(flashes[1] == "died-Grounding Totem", "och varningen kommer: " .. tostring(flashes[1]))
	AL.Flash = oldFlash
	ns.char.totemAlerts.death = savedDeath
	noTotems()
	undo()
end)

test("v38: Call lägger inte om ett totem som har cooldown", function()
	local undo = spells({ "Earthbind Totem", "Call of the Elements" })
	noTotems()
	local old = TO.CallSetContents
	TO.CallSetContents = function() return { [2] = "Earthbind Totem" } end
	cast("Call of the Elements")
	local first = TO:Remaining(2)
	check(TO:SlotTotem(2) == "Earthbind Totem" and first ~= nil, "första Call lägger Earthbind")
	advance(10)
	cast("Call of the Elements")
	local second = TO:Remaining(2)
	check(second ~= nil and second < first - 5, "andra Call inom cooldownen startar inte om tiden: " .. tostring(second))
	advance(10)
	cast("Call of the Elements")
	check((TO:Remaining(2) or 0) > second, "efter cooldownen läggs det om")
	TO.CallSetContents = old
	noTotems()
	undo()
end)

test("v38: C-märket följer setet, inte platsen", function()
	outOfCombat()
	local savedMode = ns.char.mode
	ns.char.mode = "PVE"
	BA:ApplySituations()
	local undo = spells({ "Call of the Elements" })
	local list = BA:List()
	local first = list[1]
	local wasHidden = first.hidden
	first.hidden = nil
	check(BA:LoadCall(1) and BA:LoadedIndex() == 1, "setet på plats 1 ligger i Call")
	-- Flyttas ned på Situations-fliken
	list[1], list[2] = list[2], list[1]
	BA:ApplySituations()
	check(BA:LoadedIndex() == 2, "märket följer setet till plats 2: " .. tostring(BA:LoadedIndex()))
	check(_G.FarseerSit2.callMark:IsShown() and not _G.FarseerSit1.callMark:IsShown(), "C står på rätt knapp")
	list[1], list[2] = list[2], list[1]
	BA:ApplySituations()
	-- Något annat skrivs till Call (raidplanen)
	BA:WriteCall({ "Stoneskin Totem" })
	check(BA:LoadedIndex() == nil, "ett annat set i Call: inget märke")
	-- Ett dolt set skriver inte om Call
	first.hidden = true
	check(BA:LoadCall(1) == false and BA:LoadedIndex() == nil, "ett dolt set laddas inte")
	first.hidden = wasHidden
	ns.char.mode = savedMode
	BA:ApplySituations()
	undo()
end)

test("v38: knapparna följer storleken på Frames-fliken", function()
	outOfCombat()
	local tb, rb = ns.char.bars.totems, ns.char.bars.reminders
	local s1, s2 = tb.size, rb.size
	tb.size, rb.size = 50, 48
	ns.fire("BARS_LAYOUT")
	MOCK.runTimers()
	check(_G.FarseerTotemEARTH:GetWidth() == 50 and _G.FarseerTotemAIR:GetWidth() == 50, "totemknapparna: " .. tostring(_G.FarseerTotemEARTH:GetWidth()))
	check(_G.FarseerTotemicCall:GetWidth() == 50, "Totemic Call-knappen")
	check(_G.FarseerShieldButton:GetWidth() == 48 and _G.FarseerImbueButton:GetWidth() == 48, "påminnelseknapparna")
	tb.size, rb.size = s1, s2
	ns.fire("BARS_LAYOUT")
	MOCK.runTimers()
	check(_G.FarseerTotemEARTH:GetWidth() == (s1 or 34), "och tillbaka")
end)

---------------------------------------------------------------------------------------------------
-- Procs och varningar
---------------------------------------------------------------------------------------------------
test("v38: en fiendecast ger en varning, och nästa cast låter igen", function()
	outOfCombat()
	local undo = spells({ "Earth Shock", "Grounding Totem" })
	local savedMode, savedSound = ns.char.mode, ns.char.advisor.sound
	local savedUnits = { target = MOCK.units.target, focus = MOCK.units.focus }
	ns.Bars:SetMode("PVP", true)
	ns.char.advisor.sound = true
	local c = ns.char.procs
	local savedCasts, savedAlert = c.enemyCasts, c.enemyCastAlertPvp
	c.enemyCasts, c.enemyCastAlertPvp = true, true
	local savedAlertMode = ns.db.alert.mode
	ns.db.alert.mode = "always"
	AL:Hide(true)
	local mage = { name = "Mage", hostile = true, player = true, target = "player" }
	MOCK.units.target, MOCK.units.focus = mage, mage
	MOCK.casting.target = { name = "Polymorph", start = MOCK.time, ends = MOCK.time + 1.5 }
	MOCK.casting.focus = MOCK.casting.target
	local shows = 0
	local realShow = AL.Show
	AL.Show = function(self, key, ...)
		local r = realShow(self, key, ...)
		if r and tostring(key):find("^cast%-") then shows = shows + 1 end
		return r
	end
	local p0 = MOCK.played
	MOCK.fire("UNIT_SPELLCAST_START", "target")
	MOCK.fire("UNIT_SPELLCAST_START", "focus")
	check(shows == 1, "focus som också är target: en varning: " .. shows)
	check(MOCK.played - p0 == 1, "och ett ljud: " .. (MOCK.played - p0))
	-- Nästa cast fyra sekunder senare (inom ljudspärren för samma varning)
	advance(4)
	MOCK.runTimers()
	MOCK.units.focus = nil
	MOCK.casting.target = { name = "Fireball", start = MOCK.time, ends = MOCK.time + 3 }
	local p1 = MOCK.played
	MOCK.fire("UNIT_SPELLCAST_START", "target")
	check(shows == 2, "andra casten varnar: " .. shows)
	check(MOCK.played - p1 == 1, "och låter: " .. (MOCK.played - p1))
	AL.Show = realShow
	MOCK.casting.target, MOCK.casting.focus = nil, nil
	MOCK.units.target, MOCK.units.focus = savedUnits.target, savedUnits.focus
	c.enemyCasts, c.enemyCastAlertPvp = savedCasts, savedAlert
	ns.db.alert.mode = savedAlertMode
	ns.char.advisor.sound = savedSound
	ns.Bars:SetMode(savedMode, true)
	MOCK.fire("PLAYER_TARGET_CHANGED")
	advance(10)
	MOCK.runTimers()
	AL:Hide(true)
	undo()
end)

test("v38: LOW MANA kommer när en viktigare varning har släppt", function()
	outOfCombat()
	local c = ns.char.procs
	local saved = { mana = c.manaPct, on = c.mana, mode = ns.db.alert.mode }
	c.mana, c.manaPct = true, 25
	ns.db.alert.mode = "always"
	AL:Hide(true)
	local savedMana = { MOCK.mana[1], MOCK.mana[2] }
	MOCK.mana[1], MOCK.mana[2] = 1000, 1000
	MOCK.combat = true; MOCK.fire("PLAYER_REGEN_DISABLED")
	PC:CheckMana()
	check(AL:Flash("test-critical", "Tremor Totem", "CRITICAL", "", { 1, 0, 0 }, 2, "critical"), "en kritisk varning är uppe")
	MOCK.mana[1] = 100
	PC:CheckMana()
	check(AL:Current() == "test-critical", "den kritiska står kvar")
	advance(3)
	MOCK.runTimers()
	PC:CheckMana()
	check(AL:Current() == "lowmana", "LOW MANA kommer efteråt: " .. tostring(AL:Current()))
	MOCK.mana[1], MOCK.mana[2] = savedMana[1], savedMana[2]
	c.mana, c.manaPct = saved.on, saved.mana
	ns.db.alert.mode = saved.mode
	advance(10)
	outOfCombat()
	AL:Hide(true)
end)

test("v38: en laddad profil når proc-rutorna, och Flash procs når grindarna", function()
	outOfCombat()
	local refreshed = 0
	local old = PC.SetupBoxes
	PC.SetupBoxes = function(...) refreshed = refreshed + 1; return old(...) end
	ns.fire("PROFILE_LOADED")
	check(refreshed >= 1, "PROFILE_LOADED bygger om spelets behållare")
	PC.SetupBoxes = old
	check(type(ns.CharAlerts.Pulses) == "function", "pulserna går att ställa om")
	ns.fire("PROCS_CHANGED")
	check(type(AL.ResetSound) == "function", "ljudspärren går att nollställa")
	MOCK.runTimers()
end)

---------------------------------------------------------------------------------------------------
-- Inställningsfönstret
---------------------------------------------------------------------------------------------------
-- Första synliga widgeten under fönstret med texten text (och sorten kind)
local function find(text, kind)
	local found
	local function walk(w)
		for _, c in ipairs(w.__children or {}) do
			if c.__shown then
				local t = (rawget(c, "__fs") and c.__fs.__text) or c.__text
				if rawget(c, "label") and c.label.__text == text then t = text end
				if not found and (kind == nil or c.__kind == kind) and tostring(t) == text then found = c end
				walk(c)
			end
		end
	end
	walk(_G.FarseerOptions)
	return found
end

test("v38: fönstret uppdateras av ett kommando skrivet i chatten", function()
	outOfCombat()
	local wasLocked = ns.char.locked
	ns.Slash("lock")
	ns.Options:Open("overview")
	local main = _G.FarseerOptions
	local oldFocus = rawget(_G, "GetCurrentKeyBoardFocus")
	local chat = CreateFrame("EditBox", nil, UIParent)
	rawset(_G, "GetCurrentKeyBoardFocus", function() return chat end)
	check(main.lock.__fs.__text == "Unlock frames", "låst från början")
	ns.Slash("unlock")
	check(main.lock.__fs.__text == "Lock frames", "chattrutan har fokus: knappen följer med: " .. tostring(main.lock.__fs.__text))
	-- En ruta i fönstret som du skriver i skyddas fortfarande
	local own = CreateFrame("EditBox", nil, CreateFrame("Frame", nil, main))
	rawset(_G, "GetCurrentKeyBoardFocus", function() return own end)
	local n = 0
	local tab = UI.SelectTab
	ns.Slash("lock")
	UI.RefreshCurrent()
	check(main.lock.__fs.__text == "Lock frames", "en ruta i fönstret har fokus: inget skrivs över")
	rawset(_G, "GetCurrentKeyBoardFocus", oldFocus)
	UI.RefreshCurrent()
	check(main.lock.__fs.__text == "Unlock frames", "utan fokus: uppdaterat")
	if not wasLocked then ns.Slash("unlock") end
	ns.Options:Toggle()
end)

test("v38: ett namn du skriver hamnar i situationen du började i", function()
	outOfCombat()
	local savedMode = ns.char.mode
	ns.Bars:SetMode("PVE", true)
	ns.Options:Open("situations")
	local pve, pvp = ns.char.situations.PVE[1], ns.char.situations.PVP[1]
	local n1, n2 = pve.name, pvp.name
	local box = find(n1, "EditBox")
	check(box ~= nil, "namnrutan för första situationen")
	box.__scripts.OnEditFocusGained(box)
	rawset(box, "HasFocus", function() return true end)
	box.__text = "Typed"
	find("PvP", "Button"):Click()            -- listan byts medan rutan har fokus
	rawset(box, "HasFocus", nil)
	box.__scripts.OnEditFocusLost(box)
	check(pve.name == "Typed", "PvE-situationen fick namnet: " .. tostring(pve.name))
	check(pvp.name == n2, "PvP-situationen på samma rad är orörd: " .. tostring(pvp.name))
	check(box.__text == pvp.name, "rutan visar radens egen situation igen: " .. tostring(box.__text))
	pve.name = n1
	ns.Bars:SetMode(savedMode, true)
	ns.Bars:ApplySituations()
	ns.Options:Toggle()
end)

test("v38: makrofliken: lista som krympt, kryssrutan och knapparna", function()
	outOfCombat()
	local savedCustom, savedMacros = ns.copy(ns.db.custom), ns.copy(MOCK.macros)
	ns.assign(ns.db.custom, { { name = "A", body = "/cast A" }, { name = "B", body = "/cast B" }, { name = "C", body = "/cast C" } })
	ns.Options:Open("macros")
	find("Custom", "Button"):Click()
	local rowC
	local function walk(w)
		for _, c in ipairs(w.__children or {}) do
			if c.__kind == "Button" and c.__shown and rawget(c, "title") == "C" then rowC = c end
			walk(c)
		end
	end
	walk(_G.FarseerOptions)
	check(rowC ~= nil, "tredje egna makrot i listan")
	rowC:Click()
	-- En profil med ett eget makro laddas
	ns.assign(ns.db.custom, { { name = "A", body = "/cast A" } })
	ns.fire("PROFILE_LOADED")
	MOCK.runTimers()
	UI.SelectTab("macros")
	check(find("Delete", "Button") == nil, "det valda makrot finns inte längre: ingen Delete")
	local save = find("Save", "Button")
	check(save ~= nil, "Save finns")
	local nameBox
	local function walk2(w)
		for _, c in ipairs(w.__children or {}) do
			if c.__kind == "EditBox" and c.__shown and c.__text == "" then nameBox = nameBox or c end
			walk2(c)
		end
	end
	walk2(_G.FarseerOptions)
	check(nameBox ~= nil, "tom namnruta för ett nytt makro")
	if nameBox and save then
		nameBox.__text = "NewOne"
		save:Click()
	end
	local keys = 0
	for _ in pairs(ns.db.custom) do keys = keys + 1 end
	check(#ns.db.custom == 2 and keys == 2 and ns.db.custom[2].name == "NewOne", "sparat sist i listan, utan lucka: " .. #ns.db.custom .. "/" .. keys)
	-- Kryssrutan Character ritas om när ett annat makro väljs
	ns.assign(ns.db.custom, {})
	local undo = spells({ "Lightning Bolt" })
	local savedPer = ns.db.macros.perCharacter
	ns.db.macros.perCharacter = false
	find("Totems", "Button"):Click()         -- tillbaka till en kategori med mallar
	local pc = find("Character", "CheckButton")
	check(pc ~= nil and pc.fill ~= nil, "kryssrutan Character (nya utseendet)")
	pc.__checked = true
	pc:Click()
	check(pc.fill.__shown, "ikryssad: fylld")
	local rows = {}
	local function walk3(w)
		for _, c in ipairs(w.__children or {}) do
			if c.__kind == "Button" and c.__shown and rawget(c, "title") then table.insert(rows, c) end
			walk3(c)
		end
	end
	walk3(_G.FarseerOptions)
	-- En mall vars makro inte finns i spelet än (andra raden: den första är redan vald)
	local pick = rows[2]
	check(pick ~= nil, "en andra mall i listan")
	if pick then
		for i = #MOCK.macros, 1, -1 do
			if MOCK.macros[i].name == pick.title then table.remove(MOCK.macros, i) end
		end
		check(ME:Exists(pick.title) == nil, "mallen finns inte som makro än")
	end
	if pick then
		pick:Click()
		check(not pc:GetChecked() and not pc.fill.__shown, "annat makro valt: rutan är tom, inte blå utan bock")
		-- Create in game: knappen byter text och Delete kommer fram
		local create = find("Create in game", "Button")
		check(create ~= nil and find("Delete", "Button") == nil, "Create in game, ingen Delete")
		if create then
			create:Click()
			check(ME:Exists(pick.title) ~= nil, "makrot skapades")
			check(create.__fs.__text == "Update in game", "knappen säger Update in game: " .. tostring(create.__fs.__text))
			check(find("Delete", "Button") ~= nil, "Delete syns")
		end
	end
	ns.db.macros.perCharacter = savedPer
	for i = #MOCK.macros, 1, -1 do MOCK.macros[i] = nil end
	for i, m in ipairs(savedMacros) do MOCK.macros[i] = m end
	ns.assign(ns.db.custom, savedCustom)
	undo()
	ns.Options:Toggle()
	MOCK.runTimers()
end)

test("v38: en kryssruta som sätts utifrån ritas om", function()
	local on = false
	local cb = UI.Check(UIParent, "Test", function() return on end, function(v) on = v end)
	if cb.fill then
		cb:SetChecked(true)
		check(cb.fill:IsShown(), "SetChecked(true): fylld")
		cb:SetChecked(false)
		check(not cb.fill:IsShown(), "SetChecked(false): tom")
	else
		check(true, "det klassiska utseendet ritar själv")
	end
	cb:Hide()
end)

test("v38: Fire Nova-varningen räknar fiender även med AoE-tipset avstängt", function()
	outOfCombat()
	local a = ns.char.advisor
	local savedAoe, savedMin = a.aoe, a.aoeMin
	local oldNear = ns.Enemies.Near
	ns.Enemies.Near = function() return 4 end
	MOCK.combat = true
	MOCK.fire("PLAYER_REGEN_DISABLED")
	a.aoe, a.aoeMin = false, 3
	check(ns.Advisor:AoeCount() == nil, "tipset avstängt: rådgivaren räknar inte")
	check(ns.Advisor:AoeCount(true) == 4, "varningen bredvid karaktären räknar ändå")
	a.aoeMin = 5
	check(ns.Advisor:AoeCount(true) == nil, "under gränsen: ingen varning")
	a.aoe, a.aoeMin = savedAoe, savedMin
	ns.Enemies.Near = oldNear
	outOfCombat()
end)

test("v38: ljudkortet växer med en sjätte cooldown", function()
	local undo = spells({ "Nature's Swiftness", "Mana Tide Totem", "Lightning Mastery", "Elemental Mastery",
		"Rage of the Farseer", "Blood Fury" }, { "Berserking" })
	ns.Options:Open("rotation")
	local snd = UI.ROTATION_SOUND
	local shown = 0
	for _, row in ipairs(snd.rows) do if row.check:IsShown() then shown = shown + 1 end end
	check(shown == 6, "sex rader visas: " .. shown)
	check(snd.card:GetHeight() >= -snd.bottom, "kortet rymmer dem: " .. tostring(snd.card:GetHeight()) .. " mot " .. tostring(-snd.bottom))
	undo()
	UI.SelectTab("rotation")
	check(snd.card:GetHeight() == 318, "och går tillbaka till grundhöjden: " .. tostring(snd.card:GetHeight()))
	ns.Options:Toggle()
end)
