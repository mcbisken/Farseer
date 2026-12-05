-- v2.8: buffar från andra (rad ovanför karaktären, ljud som spelet spelar) och förrådsvarningen.

local ns = FARSEER_NS
local test, check = TEST, CHECK
local CA, SU = ns.CharAlerts, ns.Supplies

-- Falsk aura-container (slots och grupper), som i tests_v26
local function fakeContainers(made, opts)
	opts = opts or {}
	local realCreate = CreateFrame
	local hadAnchor = rawget(_G, "AnchorUtil")
	rawset(_G, "AnchorUtil", { FlowLayoutAxis = { Horizontal = 1, Vertical = 2 } })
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
			function b:SetDurationText(fs) s.durationText = fs end
			function b:SetDurationCooldown(cd) s.cooldown = cd end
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

local function receivedContainer(made)
	local box = CA:Received()
	if not box then return nil end
	for _, c in ipairs(made) do if c == box.container then return c end end
end

-- Spelets aura-ljud: sparar registreringarna
local function fakeAuraSounds(regs)
	local U = C_UnitAuras
	local old = { U.AddAuraSound, U.RemoveAuraSound, rawget(_G, "Enum") }
	local e = old[3] or {}
	local hadTrigger = e.UnitAuraSoundTrigger
	e.UnitAuraSoundTrigger = { Added = "added", ApplicationsIncreased = "more", Removed = "removed" }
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

local function count(t)
	local n = 0
	for _ in pairs(t) do n = n + 1 end
	return n
end

test("v27: buffar från andra ritas av spelet ovanför karaktären", function()
	local c = ns.char.charAlerts
	local d = ns.DEFAULTS.char.charAlerts
	check(d.received == true and d.receivedSound == true and d.ry == 260, "standardvärden finns")
	local saved = ns.copy(c)
	c.received, c.receivedSound, c.size, c.rx, c.ry = true, true, 40, 0, 260
	MOCK.combat, MOCK.auraLock = false, false
	CA:Reset()
	local made, regs = {}, {}
	local restore = fakeContainers(made)
	local restoreSounds = fakeAuraSounds(regs)
	CA:Update()
	local box = CA:Received()
	check(box ~= nil, "raden byggd")
	local cont = receivedContainer(made)
	check(cont and cont.unit == "player" and cont.enabled == true and cont:IsShown(), "containern på dig, påslagen")
	check(cont and #cont.slots == 4, "en plats per buff")
	local want = { innervate = 29166, powerinfusion = 10060, protection = 10278, freedom = 1044 }
	for i, s in ipairs(cont and cont.slots or {}) do
		check(s.filter == "HELPFUL" and s.opts.candidateFilters.includeSpellIDs[want[s.name]], s.name .. ": filter på buffens ID")
		check(s.icon ~= nil and s.durationText ~= nil and s.cooldown ~= nil, s.name .. ": spelet sätter ikon, tid och svep")
		local p = box.hosts[i].__points[#box.hosts[i].__points]
		check(p[5] == 260, s.name .. ": i raden ovanför karaktären")
	end
	local x1 = box.hosts[1].__points[1][4]
	local x4 = box.hosts[4].__points[1][4]
	check(x1 == -81 and x4 == 81, "raden är centrerad (" .. tostring(x1) .. " .. " .. tostring(x4) .. ")")
	check(box.hosts[1]:GetWidth() == 44 and box.hosts[1]:GetHeight() == 60, "ikon 40 + kant, textrad under")
	-- Ljudet: spelet får en registrering per buff-ID, för "kom" på dig
	check(count(regs) == 6, "sex buff-ID:n har ljud (" .. count(regs) .. ")")
	local any
	for _, r in pairs(regs) do any = any or r end
	check(any and any.trigger == "added" and any.info.unitToken == "player" and any.info.outputChannel == "Master"
		and any.info.soundFileName == "Interface\\AddOns\\Farseer\\Media\\Received.ogg", "ljudfilen spelas när buffen kommer")
	check(CA:ReceivedState() == "active (drawn by the game), sound: 6 sound(s) played by the game", "debug: " .. CA:ReceivedState())
	-- Förhandsvisning: vanliga ramar på samma platser, släcks efteråt
	CA:Preview(3)
	local pv = CA:ReceivedPreview()
	check(pv ~= nil and pv[1].__points[#pv[1].__points][4] == -81, "förhandsvisning på radens platser")
	MOCK.time = MOCK.time + 4
	MOCK.runTimers()
	check(CA:ReceivedPreview() == nil, "förhandsvisningen släcks")
	-- Ljudet av: registreringarna tas bort, raden står kvar
	c.receivedSound = false
	CA:Changed()
	MOCK.time = MOCK.time + 4
	MOCK.runTimers()
	CA:Update()
	check(count(regs) == 0 and CA:Received() == box, "ljud av: inga registreringar, samma rad")
	check(CA:ReceivedState():find("sound: off", 1, true), "debug: sound off")
	c.receivedSound = true
	-- Flyttad rad: byggs om (utanför strid), ljuden registreras igen
	c.ry = 200
	CA:Changed()
	check(CA:ReceivedPreview() ~= nil and CA:ReceivedPreview()[1].__points[#CA:ReceivedPreview()[1].__points][5] == 200,
		"förhandsvisningen följer den nya höjden")
	MOCK.time = MOCK.time + 4
	MOCK.runTimers()
	CA:Update()
	local box2 = CA:Received()
	check(box2 ~= nil and box2 ~= box and cont.enabled == false, "ny höjd: raden byggs om, den gamla stängs")
	check(count(regs) == 6, "ljuden är registrerade igen")
	-- I strid byggs inget om och ljuden rörs inte
	MOCK.combat, MOCK.auraLock = true, true
	c.ry = 100
	CA:Changed()
	MOCK.time = MOCK.time + 4
	MOCK.runTimers()
	CA:Update()
	check(CA:Received() == box2, "i strid: raden står kvar")
	MOCK.combat, MOCK.auraLock = false, false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	MOCK.runTimers()
	CA:Update()
	check(CA:Received() ~= box2 and CA:Received().hosts[1].__points[1][5] == 100, "efter striden: ombyggd")
	-- Avstängd: raden och ljuden bort
	c.received = false
	CA:Changed()
	check(CA:ReceivedPreview() == nil, "av: ingen förhandsvisning av raden")
	MOCK.time = MOCK.time + 4
	MOCK.runTimers()
	CA:Update()
	check(CA:Received() == nil and count(regs) == 0 and CA:ReceivedState() == "off", "av: ingen rad, inga ljud")
	c.received = true
	restoreSounds()
	-- Klienten kan inte spela aura-ljud: raden byggs ändå
	CA:Reset()
	CA:Update()
	check(CA:Received() ~= nil and CA:ReceivedState():find("cannot play aura sounds", 1, true), "utan aura-ljud: rad utan ljud")
	restore()
	-- Klienten saknar containern
	CA:Reset()
	restore = fakeContainers(made, { fail = true })
	CA:Update()
	check(CA:Received() == nil and CA:ReceivedState():find("unavailable", 1, true), "utan container: unavailable")
	restore()
	CA:Reset()
	for k in pairs(c) do c[k] = nil end
	for k, v in pairs(saved) do c[k] = v end
	restore = fakeContainers(made, { fail = true })
	CA:Update()
	restore()
	CA:Reset()
end)

---------------------------------------------------------------------------------------------------
-- Förråd
---------------------------------------------------------------------------------------------------
local function alertText()
	local f = _G.FarseerAlert
	local out = {}
	local function walk(w)
		if type(w.__text) == "string" then table.insert(out, w.__text) end
		for _, ch in ipairs(w.__children or {}) do walk(ch) end
	end
	if f then walk(f) end
	return table.concat(out, " | ")
end

test("v27: förrådsvarning", function()
	local s = ns.char.supplies
	check(ns.DEFAULTS.char.supplies.on == true and ns.DEFAULTS.char.supplies.noInstances == true, "standardvärden finns")
	local saved = ns.copy(s)
	for k in pairs(s) do s[k] = nil end
	s.on, s.noInstances = true, true
	s.totems, s.hearth = false, false   -- v2.12: totemföremål och Hearthstone testas i tests_v31
	local oldLevel, oldCounts, oldDur, oldInst = MOCK.level, MOCK.itemCounts, MOCK.durability, MOCK.instanceType
	local oldMode = ns.db.alert.mode
	ns.db.alert.mode = "always"
	MOCK.level, MOCK.instanceType = 60, "none"
	MOCK.combat = false
	MOCK.learn("Reincarnation")
	ns.Spellbook:Scan()
	MOCK.runTimers()
	-- 60: Morning Glory Dew (45) och magikerns kristallvatten (55) räknas, Sweet Nectar (25) inte
	MOCK.itemCounts = { [8766] = 12, [8079] = 3, [1708] = 20, [17030] = 4, [13444] = 1, [13443] = 0, [6149] = 9 }
	MOCK.durability = { [1] = { 80, 100 }, [5] = { 50, 100 } }
	local st = {}
	for _, x in ipairs(SU:Status()) do st[x.def.key] = x end
	check(st.water and st.water.value == 15 and not st.water.low, "vatten: 15 som passar level 60 (" .. tostring(st.water and st.water.value) .. ")")
	check(st.ankh and st.ankh.value == 4 and not st.ankh.low, "Ankh: 4")
	check(st.repair and st.repair.value == 50 and not st.repair.low, "hållbarhet: lägsta 50 %")
	check(st.potion == nil and st.stone == nil, "potions och stenar är av som standard")
	SU:Forget()
	ns.Alert:Hide(true)
	check(SU:Check() == nil, "inget lågt: ingen varning")
	-- Vattnet tar slut: en varning, en gång
	MOCK.itemCounts[8766], MOCK.itemCounts[8079] = 4, 0
	local before = #MOCK.printed
	local low = SU:Check()
	check(low and #low == 1 and low[1].def.key == "water", "vatten under gränsen")
	check(ns.Alert:Current() == "supplies", "varningsrutan visas (" .. tostring(ns.Alert:Current()) .. ")")
	check(alertText():find("LOW SUPPLIES", 1, true) and alertText():find("Water 4", 1, true), "rutan säger vad som är lågt")
	check(#MOCK.printed == before + 1 and MOCK.printed[#MOCK.printed]:find("Water 4", 1, true), "en rad i chatten")
	ns.Alert:Hide(true)
	check(SU:Check() == nil and #MOCK.printed == before + 1, "samma brist varnar inte igen")
	-- En ny brist (Ankh) varnar, och nämner båda
	MOCK.itemCounts[17030] = 1
	low = SU:Check()
	check(low and #low == 2, "ny brist: varning med båda")
	check(alertText():find("Ankh 1", 1, true) and alertText():find("Water 4", 1, true), "båda i rutan")
	ns.Alert:Hide(true)
	-- I stan / hos handlaren: påminnelse om det som fortfarande är lågt, högst en gång i minuten
	check(SU:Check("town") == nil, "påminnelse direkt efter varningen: tyst")
	MOCK.time = MOCK.time + 61
	low = SU:Check("town")
	check(low and #low == 2 and alertText():find("in town", 1, true), "i stan: påminnelse")
	ns.Alert:Hide(true)
	MOCK.time = MOCK.time + 61
	check(SU:Check("merchant") ~= nil and alertText():find("Stock up here", 1, true), "hos handlaren: påminnelse")
	ns.Alert:Hide(true)
	-- Händelserna: handlaren öppnas (räknas när väskorna lugnat sig)
	MOCK.time = MOCK.time + 61
	before = #MOCK.printed
	MOCK.fire("MERCHANT_SHOW")
	MOCK.fire("BAG_UPDATE_DELAYED")   -- ett köp direkt efter tar inte bort påminnelsen
	check(#MOCK.printed == before, "väntar tills väskorna lugnat sig")
	MOCK.runTimers()   -- (kör också varningsrutans egen släckning, så raden i chatten får visa det)
	check(#MOCK.printed == before + 1 and MOCK.printed[#MOCK.printed]:find("low supplies", 1, true), "MERCHANT_SHOW ger påminnelsen")
	ns.Alert:Hide(true)
	-- Påfyllt: tyst, och nästa gång det tar slut varnar den igen
	MOCK.itemCounts[8766], MOCK.itemCounts[17030] = 20, 5
	check(SU:Check() == nil, "påfyllt: tyst")
	MOCK.itemCounts[8766] = 2
	check(SU:Check() ~= nil, "slut igen: ny varning")
	ns.Alert:Hide(true)
	-- Hållbarhet under 30 %
	MOCK.itemCounts[8766] = 20
	SU:Check()
	MOCK.durability[5] = { 20, 100 }
	low = SU:Check()
	check(low and low[1].def.key == "repair" and alertText():find("Durability 20 %", 1, true), "hållbarhet 20 %: varning")
	ns.Alert:Hide(true)
	MOCK.durability[5] = { 90, 100 }
	SU:Check()
	-- Egna gränser och av/på per förråd
	s.waterMin = 30
	check(SU:Check() ~= nil, "höjd gräns (30): 20 vatten är lågt")
	ns.Alert:Hide(true)
	s.water = false
	SU:Forget()
	check(SU:Check() == nil, "vatten av: tyst")
	s.water, s.waterMin = nil, nil
	-- Manapotions (av som standard): bara de som passar din level
	s.potion = true
	st = {}
	for _, x in ipairs(SU:Status()) do st[x.def.key] = x end
	check(st.potion and st.potion.value == 1 and st.potion.low, "potions: Major 1 + Superior 0, Greater räknas inte på 60")
	s.potion = nil
	-- Tyst i strid, i instanser (om inte påslaget), under level 10 och när funktionen är av
	MOCK.itemCounts[8766] = 0
	SU:Forget()
	MOCK.combat = true
	check(SU:Check() == nil, "i strid: tyst")
	MOCK.combat = false
	MOCK.instanceType = "party"
	check(SU:Check() == nil, "i en dungeon: tyst")
	s.noInstances = false
	check(SU:Check() ~= nil, "med instanser påslagna: varnar")
	ns.Alert:Hide(true)
	s.noInstances = true
	MOCK.instanceType = "none"
	SU:Forget()
	MOCK.level = 8
	check(SU:Check() == nil, "under level 10: tyst")
	MOCK.level = 60
	s.on = false
	check(SU:Check() == nil, "funktionen av: tyst")
	s.on = true
	-- Utan Reincarnation bevakas inte Ankh
	MOCK.unlearn("Reincarnation")
	ns.Spellbook:Scan()
	MOCK.runTimers()
	st = {}
	for _, x in ipairs(SU:Status()) do st[x.def.key] = x end
	check(st.ankh == nil, "utan Reincarnation: ingen Ankh-bevakning")
	-- Sammanfattningen (fliken och /farseer supplies)
	local sum = SU:Summary()
	check(sum:find("Water 0", 1, true) and sum:find("Durability 80 %", 1, true), "sammanfattning: " .. sum)
	before = #MOCK.printed
	SlashCmdList.FARSEER("supplies")
	check(#MOCK.printed == before + 1 and MOCK.printed[#MOCK.printed]:find("supplies:", 1, true), "/farseer supplies")
	-- En ikonfil går rakt igenom ikonuppslaget
	check(ns.spellIcon("Interface\\Icons\\INV_Misc_Bag_08") == "Interface\\Icons\\INV_Misc_Bag_08", "ikonfil som ikon")
	MOCK.level, MOCK.itemCounts, MOCK.durability, MOCK.instanceType = oldLevel, oldCounts, oldDur, oldInst
	ns.db.alert.mode = oldMode
	for k in pairs(s) do s[k] = nil end
	for k, v in pairs(saved) do s[k] = v end
	SU:Forget()
	ns.Alert:Hide(true)
	MOCK.runTimers()
end)

test("v27: flikarna Around you och Supplies", function()
	local function texts(tab)
		ns.Options:Open(tab)
		local out = {}
		local function walk(w)
			if type(w.__text) == "string" then out[w.__text] = w end
			for _, ch in ipairs(w.__children or {}) do walk(ch) end
		end
		walk(_G.FarseerOptions or UIParent)
		return out
	end
	local t = texts("character")
	check(t["Buffs from others"] and t["Innervate, Power Infusion, Blessings"] and t["Sound when one arrives"], "Around you: buffar från andra")
	check(t["Maelstrom around your character"] and t["Alerts next to your character"], "Around you: bågarna och varningarna")
	t = texts("supplies")
	check(t["Warn when supplies run low"] and t["Water"] and t["Ankh"] and t["Mana potions"] and t["Durability"], "Supplies: förråden")
	check(t["Not inside dungeons and raids"] and t["Warn below (%)"], "Supplies: gränser och instanser")
	-- Raden "Right now" skrivs om när fliken visas
	local oldCounts, oldLevel = MOCK.itemCounts, MOCK.level
	MOCK.level = 60
	MOCK.itemCounts = { [8766] = 7 }
	t = texts("supplies")
	local found
	for text in pairs(t) do if text:find("Water 7", 1, true) then found = true end end
	check(found, "Right now visar det du har")
	MOCK.itemCounts, MOCK.level = oldCounts, oldLevel
	t = texts("procs")
	local moved = t["Maelstrom around your character"]
	check(moved == nil or not moved:IsVisible(), "Procs-fliken visar inte längre raderna")
	check(t["Show procs box"] and t["Show procs box"]:IsVisible(), "Procs-fliken har kvar sina egna rader")
	local ok, text = pcall(function() return ns.Report:Text() end)
	check(ok and text:find("Buffs from others", 1, true), "rapporten har raden")
	local ids = {}
	for _, it in ipairs(ns.TEST_PLAN) do ids[it.id] = true end
	check(ids.received and ids.supplies, "testlistan har de nya punkterna")
	ns.Options:Hide()
end)

test("v27: drycker känns igen på use-effekten i väskorna", function()
	local s = ns.char.supplies
	local saved = ns.copy(s)
	for k in pairs(s) do s[k] = nil end
	s.on, s.noInstances, s.potion = true, true, true
	local oldLevel, oldCounts = MOCK.level, MOCK.itemCounts
	MOCK.level, MOCK.itemCounts = 60, {}
	-- Väskorna: ett Forever-vatten som inte står i listan (use-effekt "Drink", level 55), känt vatten för
	-- låg level, en okänd manapotion, mat och en dryck vars level inte går att läsa än
	local bags = {
		[0] = {
			{ itemID = 900001, stackCount = 14 },   -- nytt vatten, level 55
			{ itemID = 1708, stackCount = 20 },     -- Sweet Nectar (25): för låg
			{ itemID = 900002, stackCount = 5 },    -- ny manapotion, level 50
			{ itemID = 900003, stackCount = 10 },   -- mat
			{ itemID = 900004, stackCount = 2 },    -- dryck, level okänd
			{ itemID = 8766, stackCount = 3 },      -- Morning Glory Dew (45)
		},
	}
	local spells = { [900001] = "Drink", [900002] = "Restore Mana", [900003] = "Food", [900004] = "Drink" }
	local levels = { [900001] = 55, [900002] = 50, [900003] = 55 }
	local oldC = rawget(_G, "C_Container")
	rawset(_G, "C_Container", {
		GetContainerNumSlots = function(bag) return bags[bag] and #bags[bag] or 0 end,
		GetContainerItemInfo = function(bag, slot) return bags[bag] and bags[bag][slot] or nil end,
	})
	local oldSpell, oldInfo = C_Item.GetItemSpell, C_Item.GetItemInfo
	C_Item.GetItemSpell = function(id) return spells[id] end
	C_Item.GetItemInfo = function(id) return "Item " .. id, "|Hitem:" .. id .. "|h[Item]|h", 1, 60, levels[id] end
	local st = {}
	for _, x in ipairs(SU:Status()) do st[x.def.key] = x end
	check(st.water and st.water.value == 19, "vatten: 14 nya + 2 med okänd level + 3 kända, inte de 20 för låg level ("
		.. tostring(st.water and st.water.value) .. ")")
	check(st.potion and st.potion.value == 5, "manapotion som inte står i listan räknas (" .. tostring(st.potion and st.potion.value) .. ")")
	-- På level 30 passar Sweet Nectar, inte level 55-vattnet
	MOCK.level = 30
	st = {}
	for _, x in ipairs(SU:Status()) do st[x.def.key] = x end
	check(st.water and st.water.value == 22, "level 30: Sweet Nectar 20 + 2 med okänd level (" .. tostring(st.water and st.water.value) .. ")")
	C_Item.GetItemSpell, C_Item.GetItemInfo = oldSpell, oldInfo
	rawset(_G, "C_Container", oldC)
	MOCK.level, MOCK.itemCounts = oldLevel, oldCounts
	for k in pairs(s) do s[k] = nil end
	for k, v in pairs(saved) do s[k] = v end
	SU:Forget()
end)
