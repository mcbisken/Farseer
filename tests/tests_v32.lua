-- v2.13: Restore lämnar ombundna tangenter, nästa spell, ljud när cooldowns är redo, Esc-menyns knapp,
-- fönstrets ram (snabbknappar, beskrivningar, skala och plats), flikarna Frames och Rotation och de
-- nya byggstenarna (kort, stapel, stegare utan etikett, kryssruta med bock).

local ns = FARSEER_NS
local test, check = TEST, CHECK
local BE, NX, RS, OP, UI = ns.BindingEngine, ns.NextSpell, ns.ReadySound, ns.Options, ns.UI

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

-- Byter ut funktioner på en tabell och ger en funktion som lägger tillbaka dem
local function stub(t, repl)
	local old = {}
	for k, v in pairs(repl) do old[k] = rawget(t, k); t[k] = v end
	return function()
		for k in pairs(repl) do t[k] = old[k] end
	end
end

---------------------------------------------------------------------------------------------------
test("v32: Restore lämnar tangenter du har bundit om själv", function()
	local oldBindings, oldBackup, oldSet = MOCK.bindings, ns.char.bindBackup, ns.char.bindSet
	MOCK.bindings = { F1 = "MACRO FS Shield", F2 = "SPELL Earthbind Totem", F3 = "JUMP", F4 = "SPELL Ghost Wolf" }
	ns.char.bindBackup = { F1 = "ACTIONBUTTON1", F2 = "", F3 = "ACTIONBUTTON3", F4 = "ACTIONBUTTON4", F5 = "ACTIONBUTTON5" }
	-- F2 och F4 band Farseer till en spell; F4 har du bundit om till en annan spell efteråt
	ns.char.bindSet = { F1 = "MACRO FS Shield", F2 = "SPELL Earthbind Totem", F3 = "MACRO FS Ground", F4 = "SPELL Purge" }
	check(BE:StillOurs("F1") and BE:StillOurs("F2"), "Farseers bindningar ligger kvar")
	check(not BE:StillOurs("F3") and not BE:StillOurs("F4"), "ombundna tangenter är dina")
	check(BE:StillOurs("F5"), "tom tangent: inget att skriva över")
	local n, errors, kept = BE:Restore()
	check(n == 3 and kept == 2 and #errors == 0, "3 återställda, 2 lämnade: " .. tostring(n) .. "/" .. tostring(kept))
	check(GetBindingAction("F1") == "ACTIONBUTTON1" and GetBindingAction("F2") == "", "F1 och F2 tillbaka")
	check(GetBindingAction("F3") == "JUMP" and GetBindingAction("F4") == "SPELL Ghost Wolf", "F3 och F4 orörda")
	check(GetBindingAction("F5") == "ACTIONBUTTON5", "den tomma tangenten fick tillbaka sitt")
	check(next(ns.char.bindBackup) == nil and next(ns.char.bindSet) == nil, "backupen tömd")
	local text = BE:RestoreText(n, errors, kept)
	check(text:find("3 keys restored", 1, true) and text:find("2 left alone", 1, true), "texten säger båda: " .. text)
	-- Äldre backup utan uppgift om vad Farseer band: bedöms på kommandot
	MOCK.bindings = { F6 = "CLICK FarseerSit1:LeftButton", F7 = "TOGGLEBACKPACK" }
	ns.char.bindBackup = { F6 = "ACTIONBUTTON6", F7 = "ACTIONBUTTON7" }
	check(BE:StillOurs("F6") and not BE:StillOurs("F7"), "utan uppgift: Farseer-klick är vårt, annat är ditt")
	MOCK.bindings, ns.char.bindBackup, ns.char.bindSet = oldBindings, oldBackup, oldSet
	MOCK.fire("UPDATE_BINDINGS")
end)

test("v32: Apply sparar vad Farseer band", function()
	local oldBindings, oldBackup, oldSet, oldPreset = MOCK.bindings, ns.char.bindBackup, ns.char.bindSet, ns.char.lastPreset
	MOCK.bindings, ns.char.bindBackup, ns.char.bindSet = {}, {}, {}
	local id = ns.BINDING_PRESETS[1].id
	local n = BE:Apply(id, { mod = "", keep = false })
	local seen = 0
	for key, action in pairs(ns.char.bindSet) do
		seen = seen + 1
		check(GetBindingAction(key) == action, key .. " sparad som den bands")
		if seen >= 3 then break end
	end
	check(n > 0 and seen > 0, "bindningar sparade: " .. tostring(n))
	BE:Restore()
	MOCK.bindings, ns.char.bindBackup, ns.char.bindSet, ns.char.lastPreset = oldBindings, oldBackup, oldSet, oldPreset
	MOCK.fire("UPDATE_BINDINGS")
	MOCK.runTimers()
end)

---------------------------------------------------------------------------------------------------
-- Nästa spell: läget ställs med stubbar (eld-totem, Flame Shock, Maelstrom, antal fiender, klockor)
local function scene(s)
	local undo = {
		stub(ns.Totems, { SlotStanding = function() return s.fire ~= false end }),
		stub(ns.HUD, {
			FlameLeft = function() return s.flame or 0 end,
			Ready = function(_, spell) return not (s.busy and s.busy[spell]) end,
		}),
		stub(ns.Procs, { Maelstrom = function() return s.mw or 0 end }),
		stub(ns.Advisor, { AoeCount = function() return s.aoe end }),
	}
	return function() for _, u in ipairs(undo) do u() end end
end

test("v32: nästa spell för Enhancement", function()
	local forget = learn({ "Flame Shock", "Earth Shock", "Stormstrike", "Lightning Bolt", "Fire Nova", "Searing Totem",
		"Magma Totem", "Chain Lightning", "Rage of the Farseer" })
	local c = ns.char.nextSpell
	local old = ns.copy(c)
	c.spec, c.totem, c.aoe, c.cooldowns = "enhancement", true, true, false
	local s = { fire = false }
	local undo = scene(s)
	check(NX:Pick() == "Magma Totem", "inget eld-totem: Magma först (Wowheads lista sedan v2.15)")
	s.aoe = 4
	check(NX:Pick() == "Magma Totem", "flera fiender: Magma")
	c.totem = false
	check(NX:Pick() == "Flame Shock", "totemsteget avstängt: vidare i listan")
	c.totem = true
	s.aoe, s.fire = nil, true
	check(NX:Pick() == "Flame Shock", "Flame Shock nere")
	s.flame = 9
	check(NX:Pick() == "Stormstrike", "Flame Shock uppe: Stormstrike")
	s.busy = { Stormstrike = true }
	check(NX:Pick() == "Earth Shock", "Stormstrike på cooldown: Earth Shock")
	s.mw = 5
	check(NX:Pick() == "Lightning Bolt", "5 Maelstrom: Lightning Bolt före Earth Shock")
	s.mw = 4
	s.busy["Earth Shock"] = true
	local spell, why = NX:Pick()
	check(spell == "Fire Nova" and why == "off cooldown", "shock på cooldown: Fire Nova sist")
	cast("Fire Nova")
	check(NX:Pick() == nil, "allt på cooldown: inget förslag")
	check(NX:Ready("Fire Nova") == false, "Fire Nova räknas från din cast")
	MOCK.time = MOCK.time + 11
	check(NX:Ready("Fire Nova") == true, "redo igen efter cooldownen")
	-- Flera fiender: Fire Nova före Stormstrike, Chain Lightning vid 5 Maelstrom
	s.busy, s.aoe, s.mw = {}, 3, 0
	check(NX:Pick() == "Fire Nova", "flera fiender: Fire Nova före Stormstrike")
	cast("Fire Nova")
	check(NX:Pick() == "Stormstrike", "sedan Stormstrike")
	s.busy = { Stormstrike = true }
	s.mw = 5
	check(NX:Pick() == "Lightning Bolt", "5 Maelstrom med flera fiender: Lightning Bolt (Wowheads lista sedan v2.15)")
	c.aoe = false
	check(NX:Pick() == "Lightning Bolt", "AoE-ordningen avstängd: Lightning Bolt")
	-- Stormstrike utom räckvidd hoppas över
	s.busy, s.mw, s.aoe = {}, 0, nil
	local oldRange = MOCK.range.Stormstrike
	MOCK.range.Stormstrike = false
	check(NX:Pick() == "Earth Shock", "Stormstrike utom räckvidd: nästa i listan")
	MOCK.range.Stormstrike = oldRange
	-- Stora cooldowns bara när du har bett om dem
	check(NX:Pick() == "Stormstrike", "Rage of the Farseer föreslås inte som standard")
	c.cooldowns = true
	check(NX:Pick() == "Rage of the Farseer", "med stora cooldowns: Rage of the Farseer")
	cast("Rage of the Farseer")
	check(NX:Pick() == "Stormstrike", "castad: tillbaka till listan")
	MOCK.time = MOCK.time + 200
	undo()
	ns.assign(c, old)
	forget()
end)

test("v32: nästa spell för Elemental och utan spec", function()
	local forget = learn({ "Flame Shock", "Lightning Bolt", "Lava Burst", "Chain Lightning", "Fire Nova", "Searing Totem",
		"Magma Totem", "Lightning Mastery" })
	local c = ns.char.nextSpell
	local old = ns.copy(c)
	c.spec, c.totem, c.aoe, c.cooldowns = "elemental", true, true, false
	local s = { fire = true }
	local undo = scene(s)
	check(NX:Pick() == "Flame Shock", "Flame Shock först")
	s.flame = 10
	check(NX:Pick() == "Lava Burst", "Flame Shock uppe: Lava Burst")
	cast("Lava Burst")
	check(NX:Pick() == "Lightning Bolt", "Lava Burst på cooldown: Lightning Bolt")
	s.flame = 1
	s.busy = { ["Earth Shock"] = true }
	check(NX:Pick() == "Lightning Bolt", "Flame Shock går ut men shocken är inte redo: utfyllnad")
	s.busy = {}
	check(NX:Pick() == "Flame Shock", "Flame Shock läggs om innan den går ut")
	c.cooldowns = true
	s.flame = 10
	check(NX:Pick() == "Lightning Mastery", "med stora cooldowns: Lightning Mastery")
	cast("Lightning Mastery")
	c.cooldowns = false
	-- Flera fiender (v2.15, Wowheads lista): Fire Nova mot 5 eller fler, Chain Lightning, Flame Shock, Lightning Bolt
	s.aoe, s.flame = 5, 0
	check(NX:Pick() == "Fire Nova", "flera fiender: Fire Nova")
	cast("Fire Nova")
	check(NX:Pick() == "Chain Lightning", "sedan Chain Lightning")
	cast("Chain Lightning")
	check(NX:Pick() == "Flame Shock", "sedan Flame Shock")
	s.flame = 10
	check(NX:Pick() == "Lightning Bolt", "sedan Lightning Bolt")
	MOCK.time = MOCK.time + 300
	-- Automatiskt: följer specen. Restoration har en lista men inget förslag, okänd spec har ingen lista.
	c.spec = "auto"
	local undoSpec = stub(ns.Spec, { Current = function() return "restoration" end })
	check(NX:Spec() == "restoration" and NX:Pick() == nil, "Restoration: inget förslag")
	undoSpec()
	undoSpec = stub(ns.Spec, { Current = function() return nil end })
	check(NX:Spec() == nil and NX:Pick() == nil, "okänd spec: ingen lista")
	check(NX:ListText():find("No list", 1, true) ~= nil, "fliken säger att listan saknas")
	undoSpec()
	undoSpec = stub(ns.Spec, { Current = function() return "enhancement" end })
	check(NX:Spec() == "enhancement", "följer talangerna")
	check(NX:ListText():find("Stormstrike", 1, true) ~= nil, "listan i ord")
	undoSpec()
	undo()
	ns.assign(c, old)
	forget()
end)

test("v32: ikonen för nästa spell visas bara i strid mot ett fientligt mål", function()
	local forget = learn({ "Flame Shock", "Lightning Bolt", "Searing Totem" })
	local c, bar = ns.char.nextSpell, ns.char.bars.next
	local old, oldShow = ns.copy(c), bar.show
	c.spec, bar.show = "elemental", true
	local undo = scene({ fire = true })
	local oldTarget, oldCombat = MOCK.units.target, MOCK.combat
	local f = NX:Build()
	check(f ~= nil and _G.FarseerNextSpell == f, "ramen finns")
	MOCK.combat = false
	MOCK.units.target = { name = "Boar", hostile = true }
	NX:Update()
	check(NX:Shown() == nil, "utanför strid: dold")
	MOCK.combat = true
	NX:Update()
	check(NX:Shown() == "Flame Shock", "i strid: Flame Shock visas, fick " .. tostring(NX:Shown()))
	MOCK.units.target = { name = "Rogue", hostile = true, player = true }
	NX:Update()
	check(NX:Shown() == nil, "mot en spelare: dold")
	MOCK.units.target = nil
	NX:Update()
	check(NX:Shown() == nil, "inget target: dold")
	MOCK.units.target = { name = "Boar", hostile = true }
	bar.show = false
	NX:Update()
	check(NX:Shown() == nil, "avstängd: dold")
	bar.show = true
	MOCK.combat = false
	-- Förhandsvisning och upplåsta ramar visar ikonen även utanför strid
	NX:Preview(3)
	check(NX:Shown() ~= nil, "förhandsvisningen visar ikonen")
	MOCK.time = MOCK.time + 4
	MOCK.runTimers()
	check(NX:Shown() == nil, "och göms igen")
	check(NX:State():find("elemental list", 1, true) ~= nil, "debug-raden: " .. NX:State())
	bar.show = false
	check(NX:State() == "off", "debug-raden när den är av")
	MOCK.units.target, MOCK.combat, bar.show = oldTarget, oldCombat, oldShow
	undo()
	ns.assign(c, old)
	NX:Update()
	forget()
end)

---------------------------------------------------------------------------------------------------
test("v32: ljud när en stor cooldown är redo", function()
	local forget = learn({ "Nature's Swiftness", "Mana Tide Totem", "Lightning Bolt" })
	local rs = ns.char.readySound
	local old = ns.copy(rs)
	rs.on, rs.spells = true, {}
	local played, shown = {}, {}
	local hadSound, hadErrors = rawget(_G, "PlaySoundFile"), rawget(_G, "UIErrorsFrame")
	rawset(_G, "PlaySoundFile", function(file) table.insert(played, file) end)
	rawset(_G, "UIErrorsFrame", { AddMessage = function(_, text) table.insert(shown, text) end })
	MOCK.runTimers()
	check(RS:Cooldown("Nature's Swiftness") == 180 and RS:Cooldown("Mana Tide Totem") == 300, "tider ur tabellen")
	check(RS:Enabled("Nature's Swiftness") and not RS:Enabled("Lightning Bolt"), "bara de stora cooldownsen")
	cast("Lightning Bolt")
	check(RS:Pending("Lightning Bolt") == nil, "andra spells räknas inte")
	cast("Nature's Swiftness")
	check(RS:Pending("Nature's Swiftness") ~= nil, "räknar från din cast")
	check(RS:State():find("Nature's Swiftness", 1, true) ~= nil, "debug-raden: " .. RS:State())
	MOCK.runTimers()
	check(#played == 1 and played[1]:find("ReadyChime.ogg", 1, true) ~= nil, "ljudet spelas när tiden är ute (standardljudet sedan v2.16)")
	check(shown[1] == "Nature's Swiftness ready", "och namnet skrivs: " .. tostring(shown[1]))
	check(RS:Pending("Nature's Swiftness") == nil, "inget kvar att räkna")
	-- En ny cast under tiden: bara den senaste räknas
	cast("Mana Tide Totem")
	cast("Mana Tide Totem")
	MOCK.runTimers()
	check(#played == 2, "ett ljud per cooldown, inte per cast: " .. #played)
	-- Spelet säger att den inte är redo än: ljudet väntar på den riktiga tiden
	local id = MOCK.known["Nature's Swiftness"]
	cast("Nature's Swiftness")
	MOCK.cooldowns[id] = { MOCK.time, 60 }
	local before = #played
	local timers = MOCK.timers
	MOCK.timers = {}
	for _, fn in ipairs(timers) do fn() end
	check(#played == before and RS:Pending("Nature's Swiftness") ~= nil, "väntar på den riktiga cooldownen")
	MOCK.cooldowns[id] = nil
	MOCK.runTimers()
	check(#played == before + 1, "och spelar sedan")
	-- Avstängd spell, avstängt helt, utan text
	rs.spells["Nature's Swiftness"] = false
	cast("Nature's Swiftness")
	check(RS:Pending("Nature's Swiftness") == nil, "avstängd spell räknas inte")
	rs.spells, rs.on = {}, false
	cast("Mana Tide Totem")
	check(RS:Pending("Mana Tide Totem") == nil and RS:State() == "off", "avstängt helt")
	rs.on, rs.text = true, false
	local n = #shown
	RS:Play("Mana Tide Totem")
	check(#shown == n, "utan text: bara ljudet")
	rawset(_G, "PlaySoundFile", hadSound)
	rawset(_G, "UIErrorsFrame", hadErrors)
	ns.assign(rs, old)
	MOCK.runTimers()
	forget()
end)

---------------------------------------------------------------------------------------------------
-- Esc-menyn som i klienten: InitButtons bygger om knapparna varje gång menyn visas
local function fakeMenu()
	local m = { buttons = {}, nextLayoutIndex = 1, withClose = true }
	function m:AddSection() self.sectionSpacing = 20 end
	function m:AddButton(text, callback)
		local b = { text = text, callback = callback, layoutIndex = self.nextLayoutIndex, topPadding = self.sectionSpacing }
		self.nextLayoutIndex = self.nextLayoutIndex + 1
		self.sectionSpacing = nil
		table.insert(self.buttons, b)
		return b
	end
	function m:InitButtons()
		self.buttons, self.nextLayoutIndex, self.closeButton, self.sectionSpacing = {}, 1, nil, nil
		self:AddButton("Options")
		self:AddSection()
		self:AddButton("AddOns")
		self:AddButton("Macros")
		self:AddSection()
		self:AddButton("Log Out")
		self:AddButton("Exit Game")
		if self.withClose then
			self:AddSection()
			self.closeButton = self:AddButton("Return to Game")
		end
	end
	function m:Order()
		local list = {}
		for _, b in ipairs(self.buttons) do table.insert(list, b) end
		table.sort(list, function(a, b) return a.layoutIndex < b.layoutIndex end)
		local names = {}
		for _, b in ipairs(list) do table.insert(names, (b.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))) end
		return table.concat(names, ",")
	end
	return m
end

test("v32: Farseer-knapp i Esc-menyn", function()
	local hadHook, hadMenu, hadHide = rawget(_G, "hooksecurefunc"), rawget(_G, "GameMenuFrame"), rawget(_G, "HideUIPanel")
	if not hadHook then
		rawset(_G, "hooksecurefunc", function(t, name, fn)
			local orig = t[name]
			t[name] = function(...) orig(...); fn(...) end
		end)
	end
	local hidden = 0
	rawset(_G, "HideUIPanel", function() hidden = hidden + 1 end)
	local m = fakeMenu()
	rawset(_G, "GameMenuFrame", m)
	local oldSetting = ns.db.gameMenu
	ns.db.gameMenu = true
	check(OP:HookGameMenu() == true, "menyn hakas på")
	m:InitButtons()
	check(m:Order() == "Options,AddOns,Macros,Farseer,Log Out,Exit Game,Return to Game", "före Logout-sektionen: " .. m:Order())
	local mine = OP.menuButton
	check(mine ~= nil and mine.topPadding == nil, "ingen egen sektion")
	local logout
	for _, b in ipairs(m.buttons) do if b.text == "Log Out" then logout = b end end
	check(logout.topPadding == 20, "Logout behåller sitt mellanrum")
	-- Varje visning bygger om: knappen läggs till en gång per gång
	m:InitButtons()
	local count = 0
	for _, b in ipairs(m.buttons) do if b.text:find("Farseer", 1, true) then count = count + 1 end end
	check(count == 1, "en knapp per visning: " .. count)
	-- Utan "Return to Game" (handkontroll)
	m.withClose = false
	m:InitButtons()
	check(m:Order() == "Options,AddOns,Macros,Farseer,Log Out,Exit Game", "utan stängknapp: " .. m:Order())
	m.withClose = true
	-- Klicket stänger menyn och öppnar fönstret
	OP:Hide()
	OP.menuButton.callback()
	check(hidden == 1 and OP:Frame() ~= nil and OP:Frame():IsShown(), "menyn stängs och Farseer öppnas")
	OP:Hide()
	-- Avstängd på Settings-fliken
	OP:SetGameMenu(false)
	m:InitButtons()
	check(m:Order() == "Options,AddOns,Macros,Log Out,Exit Game,Return to Game", "avstängd: ingen knapp")
	check(OP:HookGameMenu() == true, "hakas inte på två gånger")
	ns.db.gameMenu = oldSetting
	rawset(_G, "GameMenuFrame", hadMenu)
	rawset(_G, "HideUIPanel", hadHide)
	if not hadHook then rawset(_G, "hooksecurefunc", nil) end
end)

---------------------------------------------------------------------------------------------------
test("v32: fönstrets ram: beskrivning, snabbknappar, skala och plats", function()
	OP:Open("layout")
	local main = OP:Frame()
	check(main ~= nil and main:IsShown(), "fönstret öppet")
	check(main.crumb:GetText() == "Frames" and main.desc:GetText() == UI.TAB_DESC.layout, "flikens namn och beskrivning")
	local errorsBefore = #ns.errors
	for _, id in ipairs({ "overview", "settings", "layout", "supplies", "profiles", "test", "situations", "advisor", "raid",
		"combat", "rotation", "procs", "character", "alerts", "healing", "macros", "bindings", "leveling", "t05", "bis" }) do
		check(type(UI.TAB_DESC[id]) == "string" and UI.TAB_ICONS[id] ~= nil, "beskrivning och ikon för " .. id)
		UI.SelectTab(id)
		check(main.desc:GetText() == UI.TAB_DESC[id], "fliken " .. id .. " öppnas")
	end
	check(#ns.errors == errorsBefore, "alla flikar byggs utan fel: " .. tostring(ns.errors[#ns.errors]))
	-- Lås upp / lås från titelraden
	local wasLocked, oldCombat = ns.char.locked, MOCK.combat
	MOCK.combat = false
	ns.setLocked(true)
	UI.SelectTab("layout")
	check(main.lock:GetText() == "Unlock frames", "låst: knappen låser upp")
	main.lock:Click()
	check(ns.char.locked == false and main.lock:GetText() == "Lock frames", "upplåst: knappen låser")
	check(main.status:GetText():find("unlocked", 1, true) ~= nil, "foten visar läget: " .. main.status:GetText())
	main.lock:Click()
	check(ns.char.locked == true and main.status:GetText():find("frames locked", 1, true) ~= nil, "låst igen")
	ns.setLocked(wasLocked)
	MOCK.combat = oldCombat
	-- Skala och plats
	local w = ns.db.window
	local old = ns.copy(w)
	local scales = {}
	local oldSetScale = rawget(main, "SetScale")
	rawset(main, "SetScale", function(_, v) table.insert(scales, v) end)
	w.scale = 0.8
	OP:ApplyWindow()
	check(scales[#scales] == 0.8, "skalan sätts")
	w.scale = 9
	OP:ApplyWindow()
	check(scales[#scales] == 1.5, "orimlig skala begränsas")
	w.point, w.x, w.y = "TOPLEFT", 40, -50
	OP:ApplyWindow()
	OP:ResetWindow()
	check(w.point == nil and w.x == nil and w.y == nil, "Center this window glömmer platsen")
	rawset(main, "SetScale", oldSetScale)
	ns.assign(w, old)
	OP:ApplyWindow()
	OP:Hide()
end)

test("v32: Frames-fliken: alla ramar och återställning", function()
	local keys = {}
	for _, f in ipairs(UI.LAYOUT_FRAMES) do keys[f[1]] = true end
	for key in pairs(ns.DEFAULTS.char.bars) do check(keys[key], "ramen " .. key .. " står i tabellen") end
	check(keys.alert, "varningsrutan står i tabellen")
	local oldCombat = MOCK.combat
	MOCK.combat = false
	local nx, al = ns.char.bars.next, ns.db.alert
	local oldNext, oldAlert = ns.copy(nx), ns.copy(al)
	nx.x, nx.y, nx.scale, nx.size = 99, 77, 1.4, 60
	al.x, al.scale = 123, 1.6
	UI.ResetPositions()
	local d = ns.DEFAULTS.char.bars.next
	check(nx.x == d.x and nx.y == d.y and nx.scale == d.scale, "plats och skala tillbaka")
	check(nx.size == 60, "storleken behålls")
	check(al.x == ns.DEFAULTS.account.alert.x and al.scale == 1, "varningsrutan också, med skalan")
	ns.assign(nx, oldNext)
	ns.assign(al, oldAlert)
	ns.fire("BARS_LAYOUT")
	check(ns.DEFAULTS.account.alert.sound == nil, "den oanvända ljudinställningen är borta")
	MOCK.combat = oldCombat
end)

test("v32: byggstenar: kort, stapel, stegare utan etikett, kryssruta", function()
	local parent = CreateFrame("Frame", nil, UIParent)
	local card = UI.Card(parent, "Title", 300, 200)
	check(card.title:GetText() == "Title" and card.note ~= nil, "kortet har titel och plats för en notis")
	local value = 1
	local st = UI.Stepper(card, nil, 0.5, 2, 0.25, function() return value end, function(v) value = v end, "%.2f")
	check(st.label == nil and st.value:GetText() == "1.00", "stegare utan etikett visar värdet")
	st.plus:Click()
	check(value == 1.25 and st.value:GetText() == "1.25", "plus ändrar")
	local named = UI.Stepper(card, "Scale", 0.5, 2, 0.25, function() return value end, function(v) value = v end)
	check(named.label ~= nil and named.label:GetText() == "Scale", "med etikett som förut")
	local on = false
	local cb = UI.Check(card, "Option", function() return on end, function(v) on = v end)
	local shown = {}
	rawset(cb.fill, "SetShown", function(_, v) table.insert(shown, v) end)
	cb:SetChecked(true)
	cb:GetScript("OnClick")(cb)
	check(on == true and shown[#shown] == true, "ikryssad: fyllningen visas")
	on = false
	cb:Refresh()
	check(cb:GetChecked() == false and shown[#shown] == false, "Refresh följer värdet")
	local stack = UI.Stack(card, 10)
	local a, b = UI.Note(card, "one", 200), UI.Note(card, "two", 200)
	stack:Add(a, 20)
	stack:Gap(6)
	stack:Add(b, 20, 8)
	check(stack.y == -UI.CARD_TOP - 46, "stapeln räknar höjder och mellanrum: " .. stack.y)
	local pb = UI.PrimaryButton(card, "Go", 100, 24, function() value = 2 end)
	pb:Click()
	check(value == 2 and pb:GetText() == "Go", "huvudknappen klickar")
end)

test("v32: testlistan, debug och rapport har de nya punkterna", function()
	local ids = {}
	for _, it in ipairs(ns.TEST_PLAN) do ids[it.id] = true end
	check(ids.nextspell and ids.readysound and ids.escmenu and ids.restorekeys and ids.framestab, "fem nya punkter")
	MOCK.printed = {}
	ns.Slash("debug")
	local text = table.concat(MOCK.printed, "\n")
	check(text:find("next spell:", 1, true) ~= nil and text:find("cooldown sounds:", 1, true) ~= nil, "debug-raderna finns")
end)
