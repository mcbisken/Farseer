-- Tredje genomgången: totemhändelser bara vid totem-casts, rådgivaren och element som redan är upptagna,
-- raidplan utan dubbla grupptotems, varningsrutan efter en flash, lägesbyte i strid, egna makroändringar,
-- sanering av importerade profiler, keybind-lager och keybind-läge, trainer/tome-ranker, ikoner via spell-ID.

local ns = FARSEER_NS
local test, check = TEST, CHECK

local function cast(name) MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", MOCK.known[name]) end

local function clearTotems()
	cast("Totemic Recall")
	for s = 1, 4 do MOCK.totems[s] = nil end
	MOCK.fire("PLAYER_TOTEM_UPDATE")
	MOCK.runTimers()
end

-- Lär spells som saknas; returnerar en återställning
local function learn(names)
	local did = {}
	for _, name in ipairs(names) do
		if not ns.Spellbook:Knows(name) then MOCK.learn(name); table.insert(did, name) end
	end
	ns.Spellbook:Scan()
	MOCK.runTimers()
	return function()
		for _, name in ipairs(did) do MOCK.unlearn(name) end
		ns.Spellbook:Scan()
		MOCK.runTimers()
	end
end

---------------------------------------------------------------------------------------------------
test("v24: bara casts som rör totems skickar TOTEMS_CHANGED", function()
	local restore = learn({ "Lightning Bolt", "Tremor Totem" })
	local n, casts = 0, 0
	local on = true
	ns.listen("TOTEMS_CHANGED", function() if on then n = n + 1 end end)
	ns.listen("PLAYER_CAST", function() if on then casts = casts + 1 end end)
	cast("Lightning Bolt")
	check(n == 0 and casts == 1, "Lightning Bolt: PLAYER_CAST men inget TOTEMS_CHANGED (" .. n .. "/" .. casts .. ")")
	cast("Tremor Totem")
	check(n == 1 and casts == 2, "totem: TOTEMS_CHANGED (" .. n .. ")")
	check(ns.Totems:Active("Tremor Totem") ~= nil, "totemet spåras")
	cast("Totemic Recall")
	check(n == 2, "Recall: TOTEMS_CHANGED")
	on = false
	clearTotems()
	restore()
end)

test("v24: rådgivaren byter inte fram och tillbaka mellan två totems av samma element", function()
	local restore = learn({ "Earthbind Totem", "Tremor Totem" })
	clearTotems()
	local oldMode, oldUnits = ns.char.mode, MOCK.units.target
	MOCK.units.target = { name = "Garrosh", class = "WARRIOR", hostile = true, player = true }
	ns.char.advisor.enabled, ns.char.advisor.pvpClass = true, true
	local recs = ns.Advisor:Evaluate()
	check(recs["Earthbind Totem"] and recs["Tremor Totem"], "båda föreslås innan något står")
	cast("Earthbind Totem")
	recs = ns.Advisor:Evaluate()
	check(recs["Earthbind Totem"] == nil, "Earthbind står: inget förslag")
	check(recs["Tremor Totem"] == nil, "Tremor (lägre prio, samma element) föreslås inte medan Earthbind står")
	-- Ett viktigare förslag i samma element går före det som står
	clearTotems()
	MOCK.units.target = { name = "Jaraxxus", class = "WARLOCK", hostile = true, player = true }
	local old = ns.PVP_CLASS_RULES.WARLOCK
	ns.PVP_CLASS_RULES.WARLOCK = { { "Tremor Totem", 75, "fear" }, { "Earthbind Totem", 40, "kite" } }
	cast("Earthbind Totem")
	recs = ns.Advisor:Evaluate()
	check(recs["Tremor Totem"] ~= nil, "Tremor (högre prio) föreslås fast Earthbind står")
	ns.PVP_CLASS_RULES.WARLOCK = old
	MOCK.units.target = oldUnits
	ns.char.mode = oldMode
	clearTotems()
	ns.Advisor:Evaluate()
	ns.Alert:Hide(true)
	restore()
end)

test("v24: avstängd rådgivare släcker den gröna rekommendationen", function()
	local calls = {}
	local real = ns.Bars.Recommend
	ns.Bars.Recommend = function(self, index, why) table.insert(calls, { index = index }); return real(self, index, why) end
	local a = ns.char.advisor
	local enabled, groupComp = a.enabled, a.groupComp
	a.enabled = false
	ns.Advisor:Evaluate()
	check(#calls == 1 and calls[1].index == nil, "avstängd: Recommend(nil)")
	a.enabled, a.groupComp = true, false
	calls = {}
	ns.Advisor:Evaluate()
	check(#calls == 1 and calls[1].index == nil, "groupComp av: Recommend(nil)")
	a.enabled, a.groupComp = enabled, groupComp
	ns.Bars.Recommend = real
	ns.Alert:Hide(true)
end)

test("v24: ett totem utan läsbart namn räknas som att något står", function()
	clearTotems()
	check(ns.Totems:AnyStanding() == false, "inget ute")
	local real = GetTotemDuration
	rawset(_G, "GetTotemDuration", function(slot) if slot == 3 then return { slot = 3 } end return nil end)
	check(ns.Totems:Count() == 0 and ns.Totems:AnyStanding() == true, "slot 3 upptagen enligt duration-objektet")
	rawset(_G, "GetTotemDuration", real)
end)

test("v24: raidplan ger inte två shamans i samma grupp samma grupptotem", function()
	local plan = ns.RaidTotems:Plan({
		{ name = "A1", group = 1, class = "SHAMAN" }, { name = "W1", group = 1, class = "WARRIOR" },
		{ name = "B1", group = 2, class = "SHAMAN", me = true }, { name = "B2", group = 2, class = "SHAMAN" },
		{ name = "W2", group = 2, class = "WARRIOR" }, { name = "R2", group = 2, class = "ROGUE" },
	})
	check(#plan == 3, "tre shamans")
	local b1, b2 = plan[2], plan[3]
	check(b1.group == 2 and b2.group == 2, "grupp 2 har två")
	local seen, dup = {}, nil
	for _, p in ipairs({ b1, b2 }) do
		for _, t in ipairs(p.totems) do
			if seen[t] and not ns.RaidTotems.STACKS[t] then dup = t end
			seen[t] = true
		end
	end
	check(dup == nil, "ingen dubblett i gruppen: " .. tostring(dup))
	check(b1.totems[2] == "Searing Totem" and b2.totems[2] == "Searing Totem", "Searing får stå dubbelt")
end)

test("v24: en varning som kommer tillbaka efter en flash låter inte igen", function()
	local AL = ns.Alert
	local mode, sound, quiet = ns.db.alert.mode, ns.char.advisor.sound, ns.db.alert.quietInfo
	ns.db.alert.mode, ns.char.advisor.sound, ns.db.alert.quietInfo = "always", true, true
	MOCK.runTimers()
	AL:Hide(true)
	MOCK.time = MOCK.time + 60
	MOCK.played = 0
	check(AL:Show("v24-advice", "Tremor Totem", "TREMOR TOTEM!", "x") == true, "rådet visas")
	check(MOCK.played == 1, "ljud första gången")
	MOCK.time = MOCK.time + 20
	check(AL:Flash("v24-info", "Mana Spring Totem", "TOTEM EXPIRES", "y", nil, 3, "info") == true, "info-flash över rådet")
	MOCK.time = MOCK.time + 4
	MOCK.runTimers()   -- flashen är slut
	check(AL:Current() == nil, "flashen borta")
	check(AL:Show("v24-advice", "Tremor Totem", "TREMOR TOTEM!", "x") == true, "rådet tillbaka")
	check(MOCK.played == 1, "inget nytt ljud: " .. MOCK.played)
	-- Försvann rådet under flashen är samma råd senare nytt igen
	AL:Hide()
	MOCK.time = MOCK.time + 20
	AL:Show("v24-advice", "Tremor Totem", "TREMOR TOTEM!", "x")
	check(MOCK.played == 2, "nytt efter att det varit borta: " .. MOCK.played)
	AL:Hide(true)
	ns.db.alert.mode, ns.char.advisor.sound, ns.db.alert.quietInfo = mode, sound, quiet
end)

test("v24: ett köat lägesbyte i strid går att ångra", function()
	local BA = ns.Bars
	MOCK.combat = false
	BA:SetMode("PVE", true)
	MOCK.combat = true
	BA:SetMode("PVP", true)
	check(BA:Mode() == "PVE" and BA:WantedMode() == "PVP", "väntar på PvP")
	BA:SetMode("PVE", true)
	check(BA:WantedMode() == "PVE", "ångrat")
	MOCK.combat = false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	MOCK.runTimers()
	check(BA:Mode() == "PVE", "fortfarande PvE efter striden")
	-- och utan ånger byts det
	MOCK.combat = true
	BA:SetMode("PVP", true)
	MOCK.combat = false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	MOCK.runTimers()
	check(BA:Mode() == "PVP" and BA:WantedMode() == "PVP", "byter efter striden")
	BA:SetMode("PVE", true)
end)

---------------------------------------------------------------------------------------------------
test("v24: makron du har ändrat skrivs inte över av den automatiska uppdateringen", function()
	local ME = ns.MacroEngine
	MOCK.combat = false
	ns.db.macros.perCharacter = false
	ns.db.macros.owner = nil
	local t = ns.MACRO_TEMPLATES[1]
	check(ME:CreateFromTemplate(t.id, true), "skapad")
	local idx = ME:Exists(t.name)
	check(not ME:IsEdited(t.name), "nyskapad: inte ändrad")
	EditMacro(idx, t.name, nil, "/say mitt eget")
	check(ME:IsEdited(t.name), "ändrad i spelets makrofönster")
	local n, kept = ME:RefreshExisting(true)
	check(ns.trim(GetMacroBody(t.name)) == "/say mitt eget" and kept >= 1, "auto låter den vara (kept " .. tostring(kept) .. ")")
	n = ME:RefreshExisting()
	check(n >= 1 and ns.trim(GetMacroBody(t.name)) ~= "/say mitt eget", "Update macros skriver över")
	check(not ME:IsEdited(t.name), "inte ändrad längre")
	-- Makron-flikens Create-knapp med ändrad text
	check(ME:SaveEdited(t.name, "/say från fliken", false), "sparad från fliken")
	check(ME:IsEdited(t.name), "räknas som din")
	ME:RefreshExisting(true)
	check(ns.trim(GetMacroBody(t.name)) == "/say från fliken", "auto låter den vara")
	-- En ändrad inställning når de andra makrona men inte det ändrade
	ns.db.macros.mouseover = not ns.db.macros.mouseover
	n, kept = ME:RefreshExisting(true)
	check(kept >= 1 and ns.trim(GetMacroBody(t.name)) == "/say från fliken", "fortfarande din efter ändrad inställning")
	ns.db.macros.mouseover = not ns.db.macros.mouseover
	ME:CreateFromTemplate(t.id, true)
	check(not ME:IsEdited(t.name), "mallens Create återställer")
end)

test("v24: ändrad makroinställning uppdaterar befintliga makron efter en stund", function()
	local ME = ns.MacroEngine
	MOCK.combat = false
	ns.db.macros.owner = nil
	local t = ME:Template("ele_bolt")
	ns.db.macros.mouseover = true
	ME:CreateFromTemplate(t.id, true)
	check(GetMacroBody(t.name):find("@mouseover", 1, true), "med mouseover")
	ns.db.macros.mouseover = false
	ME:RefreshSoon(1)
	MOCK.runTimers()
	check(not GetMacroBody(t.name):find("@mouseover", 1, true), "uppdaterat utan mouseover")
	ns.db.macros.mouseover = true
	ME:RefreshExisting()
end)

test("v24: downrank är alltid ett heltal (även från en importerad profil)", function()
	local ME = ns.MacroEngine
	local old = ns.db.macros.ranks["Healing Wave"]
	ns.db.macros.ranks["Healing Wave"] = "4)\n/gquit\n/cast X(Rank 1"
	check(type(ME:DownRank("Healing Wave")) == "number", "text -> standardranken")
	local body = ME:Render(ME:Template("res_hw_low"))
	check(not body:find("gquit", 1, true), "ingen extra rad i makrot: " .. body)
	ns.db.macros.ranks["Healing Wave"] = 3.7
	check(ME:DownRank("Healing Wave") == 3, "heltal")
	ns.db.macros.ranks["Healing Wave"] = 1e300
	check(ME:DownRank("Healing Wave") == 20, "tak")
	ns.db.macros.ranks["Healing Wave"] = -5
	check(ME:DownRank("Healing Wave") == 1, "golv")
	ns.db.macros.ranks["Healing Wave"] = old
end)

test("v24: FS DropAll tar bara totems du kan", function()
	local ME = ns.MacroEngine
	local restore = learn({ "Strength of Earth Totem", "Searing Totem", "Healing Stream Totem", "Grace of Air Totem" })
	local had = { ms = MOCK.known["Mana Spring Totem"], wf = MOCK.known["Windfury Totem"] }
	MOCK.unlearn("Mana Spring Totem"); MOCK.unlearn("Windfury Totem")
	ns.Spellbook:Scan(); MOCK.runTimers()
	local body = ME:Render(ME:Template("tot_drop"))
	check(not body:find("Windfury Totem", 1, true) and not body:find("Mana Spring Totem", 1, true), "okända totems är inte med: " .. body)
	check(body:find("Healing Stream Totem", 1, true) and body:find("Grace of Air Totem", 1, true), "ersättare: " .. body)
	check(#body <= 255, "längd")
	if had.ms then MOCK.learn("Mana Spring Totem", had.ms) end
	if had.wf then MOCK.learn("Windfury Totem", had.wf) end
	restore()
	body = ME:Render(ME:Template("tot_drop"))
	if had.wf then check(body:find("Windfury Totem", 1, true), "Windfury tillbaka: " .. body) end
end)

---------------------------------------------------------------------------------------------------
test("v24: importerade profiler saneras", function()
	local P = ns.Profiles
	local evil = {
		v = 1,
		char = {
			seqReset = 9,
			bars = { hud = 5, situations = { point = "FOO", x = 10, y = 20, scale = 0, show = "yes", size = 5000 } },
			situations = { PVE = { 5, { name = "Ok\n/run x", desc = 7, totems = { "Tremor Totem", 7, "Grounding Totem\n/gquit" } },
				{ totems = {} } }, JUNK = { 1 } },
			counterTotems = { "Tremor Totem", 3, { "x" } },
			advisor = { enabled = "ja", fear = false },
		},
		macros = { mouseover = false, focus = "x", owner = "Player-1-ABC", ranks = { ["Healing Wave"] = "4)\n/gquit", ["Chain Heal"] = 2.9 } },
		custom = { { name = "Mitt makro med för långt namn", body = "/cast A\n/cast B", perChar = 1 }, "skräp", { name = 5, body = "x" } },
		fearMobs = { ["Bad\nMob"] = "Bad\nMob", ok = 5 },
		bossRules = { boss = { name = "Boss", totem = "Fire Resistance Totem" }, bad = { name = "Bad" }, worse = "x" },
	}
	local p, err = P:Decode("FS1:" .. P.ToBase64(P.Serialize(evil)))
	check(p ~= nil, "avkodad: " .. tostring(err))
	check(p.char.seqReset == 9, "vanliga värden kvar")
	check(p.char.bars.hud == nil, "bar som inte är en tabell: borta")
	local sb = p.char.bars.situations
	check(sb.point == nil and sb.x == 10 and sb.scale == 0.3 and sb.show == nil and sb.size == 100,
		"bar-fält: ogiltig punkt/typ borta, skala och storlek inom gränser")
	check(#p.char.situations.PVE == 1 and p.char.situations.JUNK == nil, "bara riktiga situationer")
	local s = p.char.situations.PVE[1]
	check(not s.name:find("\n", 1, true) and s.desc == nil, "namn utan radbrytning, fel typ på desc borta")
	check(#s.totems == 2 and not s.totems[2]:find("\n", 1, true), "totems: bara strängar, inga radbrytningar")
	check(#p.char.counterTotems == 1, "counterTotems: bara strängar")
	check(p.char.advisor.enabled == nil and p.char.advisor.fear == false, "fel typ borta, rätt typ kvar")
	check(p.macros.owner == nil and p.macros.focus == nil and p.macros.mouseover == false, "makroinställningar: bara kända fält med rätt typ")
	check(p.macros.ranks["Healing Wave"] == nil and p.macros.ranks["Chain Heal"] == 2, "ranker: bara tal")
	check(#p.custom == 1 and #p.custom[1].name <= 16 and p.custom[1].body == "/cast A\n/cast B" and p.custom[1].perChar == false,
		"egna makron: rätt form, texten får ha radbrytningar")
	local mobs = 0
	for k, v in pairs(p.fearMobs) do
		mobs = mobs + 1
		check(not k:find("\n", 1, true) and not v:find("\n", 1, true), "fear-mob utan radbrytning")
	end
	check(mobs == 1, "fear-mobs: bara strängar")
	check(p.bossRules.boss and p.bossRules.bad == nil and p.bossRules.worse == nil, "bossregler med namn och totem")
	-- Ladda den: ramarnas tabeller finns kvar och standardvärden fyller i det som togs bort
	local before = P:Snapshot()
	MOCK.combat = false
	check(P:Apply(p), "går att ladda")
	check(type(ns.char.bars.hud) == "table" and ns.char.bars.hud.point ~= nil, "HUD-baren är hel")
	check(ns.char.bars.situations.point ~= nil and ns.char.bars.situations.show ~= nil, "situationsbaren har punkt och show")
	check(ns.char.advisor.enabled ~= nil, "advisor.enabled har ett värde")
	check(P:Apply(before), "tillbaka till det gamla")
end)

test("v24: export utan karaktärens GUID, import skriver inte över", function()
	local P = ns.Profiles
	ns.db.macros.owner = "Player-1-ABCDEF"
	check(P:Snapshot().macros.owner == nil, "ägaren är inte med i en ny profil")
	-- En profil sparad av en äldre version
	ns.db.profiles["v24 gammal"] = { v = 1, char = { seqReset = 5 }, macros = { mouseover = true, owner = "Player-1-ABCDEF" } }
	local text = P:Export("v24 gammal")
	local p = P:Decode(text)
	check(p and p.macros.owner == nil, "ägaren tas bort vid export")
	check(ns.db.profiles["v24 gammal"].macros.owner ~= nil, "den sparade profilen är orörd")
	check(P:Export("finns inte") == nil, "okänt namn: ingen export av nuvarande läge")
	check(type(P:Export()) == "string", "utan namn: nuvarande läge")
	local ok, name = P:Import(text, "v24 gammal")
	check(ok and name == "v24 gammal 2", "import med upptaget namn får eget namn: " .. tostring(name))
	ok, name = P:Import(text, "v24 gammal")
	check(ok and name == "v24 gammal 3", "och nästa: " .. tostring(name))
	for _, n in ipairs({ "v24 gammal", "v24 gammal 2", "v24 gammal 3" }) do P:Delete(n) end
end)

---------------------------------------------------------------------------------------------------
test("v24: /farseer bind utan val använder mallens eget lager", function()
	local BE = ns.BindingEngine
	MOCK.combat = false
	BE:Restore()
	local saved = ns.copy(ns.char.bindLayer)
	ns.char.bindLayer.mod, ns.char.bindLayer.keep = "CTRL", false   -- det som senast valdes på fliken
	SetBinding("3", "ACTIONBUTTON3")
	ns.Slash("bind totems")
	check(GetBindingAction("SHIFT-3") == "SPELL Earthbind Totem", "Totems & counters hamnar på Shift: " .. GetBindingAction("SHIFT-3"))
	check(GetBindingAction("3") == "ACTIONBUTTON3" and GetBindingAction("CTRL-3") == "", "varken 3 eller Ctrl+3 rörs")
	-- "Behåll mina": en spell Farseer själv band räknas som Farseers
	local plan = BE:Plan("totems", { mod = "SHIFT", keep = true })
	local e3
	for _, e in ipairs(plan) do if e.key == "SHIFT-3" then e3 = e end end
	check(e3 and e3.skip == nil, "Shift+3 (Farseers spell) får uppdateras: " .. tostring(e3 and e3.skip))
	-- ...men inte en spell du har bundit själv
	SetBindingSpell("SHIFT-9", "Ghost Wolf")
	plan = BE:Plan("totems", { mod = "SHIFT", keep = true })
	BE:Restore()
	check(GetBindingAction("SHIFT-3") == "", "återställt")
	SetBinding("3")
	SetBinding("SHIFT-9")
	ns.char.bindLayer.mod, ns.char.bindLayer.keep = saved.mod, saved.keep
end)

test("v24: keybind-läget lämnar tillbaka tangenten när knappen flyttas", function()
	local KM, BE = ns.KeyMode, ns.BindingEngine
	MOCK.combat = false
	BE:Restore()
	local b = _G.FarseerSit1
	SetBinding("F9", "TARGETSELF")
	check(KM:Bind(b, "F9") == true and ns.char.bindBackup["F9"] == "TARGETSELF", "bunden, originalet sparat")
	check(KM:Bind(b, "F10") == true, "flyttad till F10")
	check(GetBindingAction("F9") == "TARGETSELF", "F9 gör det den gjorde förut: " .. GetBindingAction("F9"))
	check(ns.char.bindBackup["F9"] == nil, "F9 är inte längre ändrad")
	check(GetBindingAction("F10") == "CLICK FarseerSit1:LeftButton", "F10 pekar på knappen")
	KM:Clear(b)
	check(GetBindingAction("F10") == "" and ns.char.bindBackup["F10"] == nil, "Delete: F10 var ledig och är det igen")
	SetBinding("F9")
	-- Stoppas när striden börjar, även för andra klasser (lyssnaren ligger i OnLogin)
	check(KM:Start() == true and KM:Active(), "startad")
	MOCK.fire("PLAYER_REGEN_DISABLED")
	check(not KM:Active(), "stridsstart stänger läget")
end)

---------------------------------------------------------------------------------------------------
test("v24: trainerlistan: en tome-rank döljer inte ranken trainern säljer", function()
	local SB = ns.Spellbook
	local hw = {}
	for _, r in ipairs(ns.TRAINER.ranks) do if r.spell == "Healing Wave" then hw[r.rank] = r end end
	check(hw[8] and hw[9] and hw[10] and hw[10].source == "tome", "tabellen har rank 8-10, 10 från tome")
	local oldID, oldLevel = MOCK.known["Healing Wave"], MOCK.level
	MOCK.learn("Healing Wave", hw[8].id)
	MOCK.level = 60
	SB:Scan(); MOCK.runTimers()
	local got = {}
	local missing = SB:TrainerMissing(60)
	for _, r in ipairs(missing) do if r.spell == "Healing Wave" then got[r.rank] = true end end
	check(got[9] and got[10], "både 9 (trainer) och 10 (tome) listas")
	local train = {}
	for _, r in ipairs(SB:FromTrainer(missing)) do
		check(r.source == nil, "FromTrainer: bara trainer-rader (" .. r.spell .. ")")
		if r.spell == "Healing Wave" then train[r.rank] = true end
	end
	check(train[9] and not train[10], "trainern: 9 men inte 10")
	-- Bara tome-ranken kvar: inget "waiting at the trainer"
	MOCK.learn("Healing Wave", hw[9].id)
	SB:Scan(); MOCK.runTimers()
	local only = {}
	for _, r in ipairs(SB:TrainerMissing(60)) do if r.spell == "Healing Wave" then table.insert(only, r) end end
	check(#only == 1 and only[1].rank == 10 and #SB:FromTrainer(only) == 0, "rank 10 listas som tome, inte som trainer")
	if oldID then MOCK.learn("Healing Wave", oldID) else MOCK.unlearn("Healing Wave") end
	MOCK.level = oldLevel
	SB:Scan(); MOCK.runTimers()
end)

test("v24: ikoner via spell-ID", function()
	local restore = learn({ "Tremor Totem" })
	check(ns.spellIcon("Tremor Totem") == 1000 + MOCK.known["Tremor Totem"], "känd spell: ID:t du kan")
	-- En spell du inte kan: känt ID ur Data/Spells.lua (namnuppslag ger inget för okända spells)
	local name, seed
	for n, ids in pairs(ns.SPELL_IDS) do
		if ids[1] and not MOCK.known[n] then name, seed = n, ids[1] break end
	end
	if name then check(ns.spellIcon(name) == 1000 + seed, "okänd spell: " .. name) end
	check(ns.spellIcon("") == 134400 and ns.spellIcon(nil) == 134400, "tomt: frågetecknet")
	restore()
end)

test("v24: Flame Shock på mouseover följer det målet, inte ditt target", function()
	local restore = learn({ "Flame Shock" })
	local h = ns.char.hud
	local oldFS, oldTarget = h.flameShock, MOCK.units.target
	h.flameShock = true
	MOCK.combat = false
	local function fsBar()
		local found
		local function walk(w)
			for _, c in ipairs(w.__children or {}) do
				if c.__kind == "StatusBar" and c.text and type(c.text.__text) == "string" and c.text.__text:find("Flame Shock", 1, true) then
					found = c
				end
				walk(c)
			end
		end
		walk(_G.FarseerHUD)
		return found
	end
	MOCK.units.target = { name = "Mob A", hostile = true, guid = "guid-A" }
	MOCK.fire("UNIT_SPELLCAST_SENT", "player", "Mob B", "castFS", MOCK.known["Flame Shock"])
	MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "castFS", MOCK.known["Flame Shock"])
	ns.HUD:UpdateTimers()
	local bar = fsBar()
	check(not (bar and bar:IsShown()), "castad på Mob B: ingen timer på Mob A")
	MOCK.units.target = { name = "Mob B", hostile = true, guid = "guid-B" }
	ns.HUD:UpdateTimers()
	bar = fsBar()
	check(bar and bar:IsShown(), "target Mob B: timern visas")
	-- Castad på ditt target: som förut (GUID)
	MOCK.fire("UNIT_SPELLCAST_SENT", "player", "Mob B", "castFS2", MOCK.known["Flame Shock"])
	MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "castFS2", MOCK.known["Flame Shock"])
	MOCK.units.target = { name = "Mob B", hostile = true, guid = "guid-B2" }   -- en annan mob med samma namn
	ns.HUD:UpdateTimers()
	check(not fsBar():IsShown(), "annat GUID: göms")
	MOCK.time = MOCK.time + 20
	ns.HUD:UpdateTimers()
	MOCK.units.target = oldTarget
	h.flameShock = oldFS
	restore()
end)

test("v24: skölden du castar i strid släcker 'No shield up!'", function()
	local restore = learn({ "Lightning Shield" })
	local RE = ns.Reminders
	MOCK.combat = false
	RE:Refresh()
	local b = _G.FarseerShieldButton
	local oldLock = MOCK.auraLock
	MOCK.auraLock = false
	RE:Check()
	if b and b.why == "No shield up!" then
		MOCK.combat, MOCK.auraLock = true, true   -- i strid kastar varje auraläsning ett fel
		RE:Check()
		check(b.why == "No shield up!", "okänt i strid: senaste läget gäller")
		cast("Lightning Shield")
		check(b.why == nil, "egen cast: skölden är uppe (" .. tostring(b.why) .. ")")
	else
		check(false, "förutsättning: ingen sköld uppe utanför strid (" .. tostring(b and b.why) .. ")")
	end
	MOCK.combat, MOCK.auraLock = false, oldLock
	RE:Check()
	restore()
end)

test("v24: Situationer-fliken sparar aldrig varningstexten som beskrivning", function()
	MOCK.combat = false
	local list = ns.char.situations.PVE
	local saved = ns.copy(list[1])
	-- Två jord-totems: raden får en röd varning i beskrivningens ställe
	list[1].desc = "Min beskrivning"
	list[1].totems = { "Tremor Totem", "Earthbind Totem" }
	ns.Bars:SetMode("PVE", true)
	ns.Options:Open("situations")
	local box
	local function walk(w)
		for _, c in ipairs(w.__children or {}) do
			if c.__kind == "EditBox" and type(c.__text) == "string" and c.__text:find("only the first one is used", 1, true) then box = box or c end
			walk(c)
		end
	end
	walk(_G.FarseerOptions or UIParent)
	check(box ~= nil, "varningen visas i beskrivningsrutan")
	if box then
		-- Klick i rutan: din egen text. Enter/Escape: den sparas, varningen sparas aldrig.
		local gained, lost = box.__scripts.OnEditFocusGained, box.__scripts.OnEditFocusLost
		if gained then gained(box) end
		check(box.__text == "Min beskrivning", "med fokus: din text (" .. tostring(box.__text) .. ")")
		if lost then lost(box) end
		check(list[1].desc == "Min beskrivning", "sparad beskrivning är orörd: " .. tostring(list[1].desc))
		check(box.__text:find("only the first one is used", 1, true), "varningen visas igen")
		-- Även om fokus-händelsen uteblir: varningstexten sparas inte
		if lost then lost(box) end
		check(list[1].desc == "Min beskrivning", "varningen blev inte beskrivning")
	end
	list[1].name, list[1].desc, list[1].totems, list[1].hidden = saved.name, saved.desc, saved.totems, saved.hidden
	ns.Bars:ApplySituations()
	ns.Options:Hide()
end)
