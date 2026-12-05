-- v2.10: Totemic Call utan sikt-klick, gift/sjukdom i strid, Riptide- och Frost Shock-varningar,
-- Flame Shocks riktiga tid från spelet.

local ns = FARSEER_NS
local test, check = TEST, CHECK
local TO, CA, HU, ME = ns.Totems, ns.CharAlerts, ns.HUD, ns.MacroEngine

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

-- Falsk aura-container (slots och grupper)
local function fakeContainers(made, opts)
	opts = opts or {}
	local realCreate = CreateFrame
	local hadAnchor = rawget(_G, "AnchorUtil")
	rawset(_G, "AnchorUtil", { FlowLayoutAxis = { Horizontal = 1, Vertical = 2 } })
	rawset(_G, "CreateFrame", function(kind, name, parent, template)
		if kind ~= "AuraContainer" then return realCreate(kind, name, parent, template) end
		local c = realCreate("Frame", name, parent)
		c.template, c.slots, c.groups = template, {}, {}
		function c:SetUnit(u) self.unit = u end
		function c:SetEnabled(v) self.enabled = v end
		function c:AddAuraSlot(slot, filter, o)
			local b = realCreate("Frame", nil, c)
			local s = { name = slot, filter = filter, opts = o, button = b }
			function b:SetIcon(t) s.icon = t end
			function b:SetDurationText(fs) s.durationText = fs end
			function b:SetDurationCooldown(cd) s.cooldown = cd end
			function b:SetDurationBar(bar)
				if opts.noDurationBar then error("no SetDurationBar") end
				s.durationBar = bar
			end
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

local function containerOf(made, gate)
	for _, c in ipairs(made) do if c == gate.container then return c end end
end

---------------------------------------------------------------------------------------------------
test("v29: Totemic Call utan sikt-klick", function()
	local ta = ns.char.totemAlerts
	check(ns.DEFAULTS.char.totemAlerts.callAt == "player", "standard: vid dig")
	local old = ta.callAt
	MOCK.combat = false
	local cb = _G.FarseerTotemicCall
	-- Vid dig: makro med [@player], ingen ren spell-cast (den ger ett sikte)
	ta.callAt = "player"
	TO:ApplyCallButton()
	check(cb:GetAttribute("type1") == "macro" and cb:GetAttribute("macrotext1") == "/cast [@player] Totemic Call",
		"knappen: " .. tostring(cb:GetAttribute("macrotext1")))
	check(cb:GetAttribute("spell1") == nil, "ingen spell-cast kvar på vänsterklick")
	check(cb:GetAttribute("type2") == "spell" and cb:GetAttribute("spell2") == "Totemic Recall", "högerklick: Totemic Recall som förut")
	check(TO:CallTarget() == "@player" and TO:CallWhere() == "to you", "mål: dig")
	-- Under muspekaren
	ta.callAt = "cursor"
	TO:ApplyCallButton()
	check(cb:GetAttribute("macrotext1") == "/cast [@cursor] Totemic Call", "muspekaren: " .. tostring(cb:GetAttribute("macrotext1")))
	-- Sikte som förut
	ta.callAt = "aim"
	TO:ApplyCallButton()
	check(cb:GetAttribute("macrotext1") == "/cast Totemic Call" and TO:CallTarget() == nil, "sikte: inget mål i makrot")
	-- I strid ändras knappen inte (skyddad): ändringen väntar
	ta.callAt = "player"
	MOCK.combat = true
	TO:ApplyCallButton()
	check(cb:GetAttribute("macrotext1") == "/cast Totemic Call", "i strid: knappen väntar")
	MOCK.combat = false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	MOCK.runTimers()
	check(cb:GetAttribute("macrotext1") == "/cast [@player] Totemic Call", "efter striden: ändrad")
	-- Makromallen följer inställningen; Alt ger den andra platsen, Shift Totemic Recall
	local tpl = ME:TemplateByName("FS TotemCall")
	check(tpl ~= nil, "mallen finns")
	local body = ME:Render(tpl)
	check(body:find("[mod:shift] Totemic Recall", 1, true), "Shift: Totemic Recall (" .. body .. ")")
	check(body:find("[mod:alt,@cursor] Totemic Call", 1, true) and body:find("; [@player] Totemic Call", 1, true),
		"standard vid dig, Alt under muspekaren")
	ta.callAt = "cursor"
	body = ME:Render(tpl)
	check(body:find("[mod:alt,@player] Totemic Call", 1, true) and body:find("; [@cursor] Totemic Call", 1, true),
		"standard under muspekaren, Alt vid dig")
	ta.callAt = "aim"
	body = ME:Render(tpl)
	check(body:find("; Totemic Call$") and body:find("[mod:alt,@cursor] Totemic Call", 1, true), "sikte: utan mål, Alt under muspekaren")
	check(#body <= 255, "makrot ryms")
	ta.callAt = old
	TO:ApplyCallButton()
	-- Inställningen finns på Alerts-fliken
	ns.Options:Open("alerts")
	local found
	local function walk(w)
		if w.__text == "Totemic Call moves totems:" then found = true end
		for _, ch in ipairs(w.__children or {}) do walk(ch) end
	end
	walk(_G.FarseerOptions or UIParent)
	check(found, "Alerts: valet för Totemic Call")
	ns.Options:Hide()
end)

---------------------------------------------------------------------------------------------------
test("v29: gift och sjukdom i strid", function()
	local forget = learn({ "Poison Cleansing Totem", "Cure Disease", "Flame Shock" })
	local hadDiseaseTotem = MOCK.known["Disease Cleansing Totem"]
	MOCK.unlearn("Disease Cleansing Totem")
	ns.Spellbook:Scan()
	MOCK.runTimers()
	local c = ns.char.charAlerts
	local d = ns.DEFAULTS.char.charAlerts
	check(d.poison == true and d.disease == true and d.frost == true and d.riptide == true, "standardvärden finns")
	local saved = ns.copy(c)
	for _, k in ipairs({ "flame", "frost", "stormstrike", "firenova", "shield", "clearcast", "riptide", "received" }) do c[k] = false end
	c.poison, c.disease, c.size, c.dist, c.y = true, true, 40, 220, 0
	MOCK.combat, MOCK.auraLock = false, false
	CA:Reset()
	local made = {}
	local restore = fakeContainers(made)
	CA:Update()
	-- En grind per enhet: du och de fyra i gruppen, på samma plats ytterst till höger
	local list = CA:Gates("poison")
	check(#list == 5, "fem grindar för gift (" .. #list .. ")")
	local units = {}
	for _, g in ipairs(list) do
		local cont = containerOf(made, g)
		units[cont.unit] = true
		local grp = cont.groups[1]
		check(grp.filter == "HARMFUL", cont.unit .. ": debuffar")
		check(grp.opts.candidateFilters.includeDispelTypes and grp.opts.candidateFilters.includeDispelTypes.Poison == true
			and grp.opts.candidateFilters.includeSpellIDs == nil, cont.unit .. ": spelet filtrerar på typen gift")
		check(g.clip.__points[#g.clip.__points][4] == -(64 + 1), cont.unit .. ": \"finns\"-grind")
		check(g.visual.caption:GetText() == "POISON", "texten POISON")
	end
	check(units.player and units.party1 and units.party2 and units.party3 and units.party4, "du och party1-4")
	local dl = CA:Gates("disease")
	check(#dl == 5 and containerOf(made, dl[1]).groups[1].opts.candidateFilters.includeDispelTypes.Disease == true, "sjukdom: egen typ")
	local sp, sd = CA:Slot("poison"), CA:Slot("disease")
	check(sp and sd and sp.x == 220 + 64 + 10 and sd.x == sp.x and sp.y == 44 and sd.y == -44, "yttre högra kolumnen: " .. tostring(sp and sp.x))
	-- Spelet avgör om den syns: addonet håller den framme i och utanför strid
	CA:Update()
	check(list[1].visual:IsShown() and list[5].visual:IsShown() and dl[3].visual:IsShown(), "framme utanför strid")
	MOCK.combat, MOCK.auraLock = true, true
	CA:Update()
	check(list[2].visual:IsShown(), "framme i strid")
	MOCK.combat, MOCK.auraLock = false, false
	-- Ikonen är totemet om du kan det, annars cure-spellen
	check(CA.ALERTS ~= nil, "varningslistan finns")
	local poisonDef, diseaseDef
	for _, def in ipairs(CA.ALERTS) do
		if def.key == "poison" then poisonDef = def elseif def.key == "disease" then diseaseDef = def end
	end
	check(poisonDef.spell() == "Poison Cleansing Totem", "gift: totemet")
	check(diseaseDef.spell() == "Cure Disease", "sjukdom utan totemet: Cure Disease")
	-- Kan du varken totem eller cure finns ingen varning
	local cure = MOCK.known["Cure Disease"]
	MOCK.unlearn("Cure Disease")
	ns.Spellbook:Scan()
	MOCK.runTimers()
	CA:Dirty()
	CA:Update()
	check(CA:Slot("disease") == nil and #CA:Gates("disease") == 0 and dl[1].dropped, "inget botemedel: ingen sjukdomsvarning")
	check(CA:Slot("poison").y == 0, "gift ensam i kolumnen")
	MOCK.learn("Cure Disease", cure)
	if hadDiseaseTotem then MOCK.learn("Disease Cleansing Totem", hadDiseaseTotem) end
	-- Avstängd
	c.poison = false
	CA:Dirty()
	CA:Update()
	check(#CA:Gates("poison") == 0, "avstängd: inga grindar")
	restore()
	CA:Reset()
	for k in pairs(c) do c[k] = nil end
	for k, v in pairs(saved) do c[k] = v end
	forget()
	restore = fakeContainers(made)
	rawset(_G, "AnchorUtil", nil)
	CA:Update()
	restore()
	CA:Reset()
end)

---------------------------------------------------------------------------------------------------
test("v29: Riptide på focus och Frost Shock mot spelare", function()
	local forget = learn({ "Flame Shock", "Frost Shock", "Riptide" })
	local c = ns.char.charAlerts
	local saved = ns.copy(c)
	for _, k in ipairs({ "stormstrike", "firenova", "shield", "clearcast", "poison", "disease", "received" }) do c[k] = false end
	c.flame, c.frost, c.riptide, c.size, c.dist, c.y = true, true, true, 40, 220, 0
	local oldTarget, oldFocus = MOCK.units.target, MOCK.units.focus
	MOCK.units.target, MOCK.units.focus = nil, nil
	local hadAssist = rawget(_G, "UnitCanAssist")
	rawset(_G, "UnitCanAssist", function(_, unit) local u = MOCK.units[unit]; return u ~= nil and not u.hostile end)
	MOCK.combat, MOCK.auraLock = false, false
	CA:Reset()
	local made = {}
	local restore = fakeContainers(made)
	CA:Update()
	-- Frost Shock delar plats med Flame Shock
	local sf, sr = CA:Slot("flame"), CA:Slot("frost")
	check(sf and sr and sf.x == sr.x and sf.y == sr.y and sf.y == 0, "Frost Shock står på Flame Shocks plats")
	local gf, gr, gt = CA:Gate("flame"), CA:Gate("frost"), CA:Gate("riptide")
	local cr = containerOf(made, gr)
	check(cr.unit == "target" and cr.groups[1].filter == "HARMFUL|PLAYER" and cr.groups[1].opts.candidateFilters.includeSpellIDs[8056],
		"Frost Shock: din debuff på target")
	check(gr.visual.caption:GetText() == "NO FROST SHOCK", "texten")
	local ct = containerOf(made, gt)
	check(ct.unit == "focus" and ct.groups[1].filter == "HELPFUL|PLAYER" and ct.groups[1].opts.candidateFilters.includeSpellIDs[408521],
		"Riptide: din egen på focus")
	check(gt.clip.__points[#gt.clip.__points][4] == -1 and gt.visual.caption:GetText() == "NO RIPTIDE", "Riptide: \"saknas\"-grind")
	check(CA:Slot("riptide").x == 220, "Riptide till höger")
	-- I strid mot en mob: Flame Shock, inte Frost Shock
	MOCK.combat, MOCK.auraLock = true, true
	MOCK.units.target = { exists = true, hostile = true, name = "Boar" }
	CA:Update()
	check(gf.visual:IsShown() and not gr.visual:IsShown(), "mob: Flame Shock")
	-- Mot en spelare: Frost Shock i stället
	MOCK.units.target = { exists = true, hostile = true, name = "Rogue", player = true }
	CA:Update()
	check(gr.visual:IsShown() and not gf.visual:IsShown(), "spelare: Frost Shock i stället för Flame Shock")
	-- Riptide: bara med ett vänligt focus i strid
	check(not gt.visual:IsShown(), "inget focus: ingen Riptide-varning")
	MOCK.units.focus = { exists = true, hostile = false, name = "Tank" }
	CA:Update()
	check(gt.visual:IsShown(), "vänligt focus i strid: varningen är aktuell")
	MOCK.units.focus = { exists = true, hostile = true, name = "Mage" }
	CA:Update()
	check(not gt.visual:IsShown(), "fientligt focus: ingen varning")
	MOCK.units.focus = { exists = true, hostile = false, name = "Tank", dead = true }
	CA:Update()
	check(not gt.visual:IsShown(), "dött focus: ingen varning")
	MOCK.units.focus = { exists = true, hostile = false, name = "Tank" }
	MOCK.combat, MOCK.auraLock = false, false
	CA:Update()
	check(not gt.visual:IsShown() and not gr.visual:IsShown(), "utanför strid: inget")
	-- Frost Shock-varningen av: Flame Shock gäller även mot spelare
	c.frost = false
	CA:Dirty()
	CA:Update()
	check(CA:Slot("frost") == nil and CA:Gate("frost") == nil, "Frost Shock av")
	MOCK.combat, MOCK.auraLock = true, true
	MOCK.units.target = { exists = true, hostile = true, name = "Rogue", player = true }
	CA:Update()
	check(CA:Gate("flame").visual:IsShown(), "utan Frost Shock-varningen: Flame Shock även mot spelare")
	MOCK.combat, MOCK.auraLock = false, false
	-- Frost Shock ensam (Flame Shock av) får en egen plats
	c.frost, c.flame = true, false
	CA:Dirty()
	CA:Update()
	check(CA:Slot("frost") ~= nil and CA:Slot("flame") == nil, "Frost Shock ensam har egen plats")
	restore()
	CA:Reset()
	MOCK.units.target, MOCK.units.focus = oldTarget, oldFocus
	rawset(_G, "UnitCanAssist", hadAssist)
	for k in pairs(c) do c[k] = nil end
	for k, v in pairs(saved) do c[k] = v end
	forget()
	restore = fakeContainers(made)
	rawset(_G, "AnchorUtil", nil)
	CA:Update()
	restore()
	CA:Reset()
end)

---------------------------------------------------------------------------------------------------
test("v29: Flame Shocks riktiga tid ritas av spelet", function()
	local forget = learn({ "Flame Shock" })
	local h = ns.char.hud
	check(ns.DEFAULTS.char.hud.flameReal == true, "på som standard")
	local oldFS, oldReal, oldTarget = h.flameShock, h.flameReal, MOCK.units.target
	h.flameShock, h.flameReal = true, true
	MOCK.combat, MOCK.auraLock = false, false
	HU:ResetFlameBox()
	local made = {}
	local restore = fakeContainers(made)
	-- Byggs inte i strid
	MOCK.combat = true
	check(HU:SetupFlameBox() == nil, "i strid: byggs inte")
	MOCK.combat = false
	local box = HU:SetupFlameBox()
	check(type(box) == "table", "byggd")
	local c = made[#made]
	check(c.unit == "target", "containern följer target")
	local s = c.slots[1]
	check(s.filter == "HARMFUL|PLAYER", "din egen debuff")
	check(s.opts.candidateFilters.includeSpellIDs[MOCK.known["Flame Shock"]] and s.opts.candidateFilters.includeSpellIDs[8050],
		"filter på Flame Shocks ID:n")
	check(s.durationBar ~= nil and s.durationText ~= nil, "spelet fyller stapeln och skriver tiden")
	check(HU:FlameBox() == box and HU:FlameBoxState() == "active (the game draws the real time)", "debug: " .. HU:FlameBoxState())
	check(HU:SetupFlameBox() == box and #made == 1, "byggs en gång")
	-- Den egna klockan är nu en svag skugga utan text
	local function ownBar()
		local found
		local function walk(w)
			for _, ch in ipairs(w.__children or {}) do
				if ch.__kind == "StatusBar" and ch.text and ch ~= s.durationBar and ch.bg and ch:GetHeight() == 12 then found = found or ch end
				walk(ch)
			end
		end
		walk(_G.FarseerHUD)
		return found
	end
	MOCK.units.target = { name = "Mob A", hostile = true, guid = "guid-A" }
	MOCK.fire("UNIT_SPELLCAST_SENT", "player", "Mob A", "castF1", MOCK.known["Flame Shock"])
	MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "castF1", MOCK.known["Flame Shock"])
	HU:UpdateTimers()
	local bar = ownBar()
	check(bar and bar:IsShown(), "egna stapeln finns kvar under")
	check(bar and bar:GetAlpha() == 0.3 and bar.text:GetText() == "", "som en svag skugga utan text")
	-- Inställningen av: egna klockan som förut, containern dold
	h.flameReal = false
	HU:Layout()
	HU:UpdateTimers()
	check(bar:GetAlpha() == 1 and bar.text:GetText():find("Flame Shock", 1, true), "av: egen klocka med text")
	check(not c:IsShown() and HU:FlameBoxState():find("off", 1, true), "av: containern dold")
	h.flameReal = true
	HU:Layout()
	check(c:IsShown(), "på igen: containern visas")
	restore()
	-- Klienten har ingen tidsstapel: egna klockan gäller
	HU:ResetFlameBox()
	restore = fakeContainers(made, { noDurationBar = true })
	HU:SetupFlameBox()
	check(HU:FlameBox() == nil and HU:FlameBoxState():find("no duration bar", 1, true), "utan SetDurationBar: unavailable")
	HU:UpdateTimers()
	check(bar:GetAlpha() == 1 and bar.text:GetText():find("Flame Shock", 1, true), "egen klocka med text")
	restore()
	HU:ResetFlameBox()
	MOCK.time = MOCK.time + 20
	HU:UpdateTimers()
	MOCK.units.target = oldTarget
	h.flameShock, h.flameReal = oldFS, oldReal
	HU:Layout()
	HU:ResetFlameBox()
	forget()
	-- Inställningen och debug-raden finns
	ns.Options:Open("combat")
	local found
	local function walk(w)
		if w.__text == "...real time from the game" then found = true end
		for _, ch in ipairs(w.__children or {}) do walk(ch) end
	end
	walk(_G.FarseerOptions or UIParent)
	check(found, "Combat: kryssrutan för riktig tid")
	ns.Options:Hide()
	local ok, text = pcall(function() return ns.Report:Text() end)
	check(ok and text:find("Flame Shock timer:", 1, true), "rapporten har raden")
end)

test("v29: fliken Around you har de nya varningarna", function()
	ns.Options:Open("character")
	local found = {}
	local function walk(w)
		if type(w.__text) == "string" then found[w.__text] = true end
		for _, ch in ipairs(w.__children or {}) do walk(ch) end
	end
	walk(_G.FarseerOptions or UIParent)
	check(found["Frost Shock missing on a player"] and found["Riptide missing on your focus"], "Frost Shock och Riptide")
	check(found["Poison on you or your party"] and found["Disease on you or your party"], "gift och sjukdom")
	check(found["Buffs from others"] and found["Maelstrom around your character"] and found["Alerts next to your character"], "de tre delarna")
	ns.Options:Hide()
	local ids = {}
	for _, it in ipairs(ns.TEST_PLAN) do ids[it.id] = true end
	check(ids.callat and ids.cleanse and ids.flamereal, "testlistan har de nya punkterna")
end)
