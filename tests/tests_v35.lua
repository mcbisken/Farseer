-- v2.15: rotationen som en lista (Data\Rotation.lua efter Wowheads Forever-guider), motorn i NextSpell.lua
-- (Steps, Mode, Reference), listan på skärmen (RotationList.lua), fliken Rotation och /farseer rotation.

local ns = FARSEER_NS
local test, check = TEST, CHECK
local NX, RL, OP, UI = ns.NextSpell, ns.RotationList, ns.Options, ns.UI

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

local function stub(t, repl)
	local old = {}
	for k, v in pairs(repl) do old[k] = rawget(t, k); t[k] = v end
	return function()
		for k in pairs(repl) do t[k] = old[k] end
	end
end

-- Läget ställs med stubbar (eld-totem, Flame Shock, Maelstrom, antal fiender, klockor)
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

local function names(list)
	local out = {}
	for _, s in ipairs(list) do table.insert(out, s.spell or s.name) end
	return table.concat(out, ",")
end

local function step(list, spell)
	for _, s in ipairs(list) do if s.spell == spell then return s end end
end

local ENH = { "Flame Shock", "Earth Shock", "Stormstrike", "Lightning Bolt", "Fire Nova", "Searing Totem", "Magma Totem",
	"Chain Lightning", "Rage of the Farseer" }

---------------------------------------------------------------------------------------------------
test("v35: listorna i Data/Rotation.lua", function()
	local WHEN = { nofire = 1, flame = 1, cooldown = 1, strike = 1, maelstrom = 1, shock = 1, nova = 1, ready = 1, lava = 1,
		filler = 1, manual = 1 }
	-- Spells utan ID i Data/Spells.lua (finns bara hos den som har talangen)
	local UNLISTED = { ["Lava Burst"] = true, ["Elemental Mastery"] = true }
	local count = 0
	for _, spec in ipairs({ "enhancement", "elemental", "restoration" }) do
		check(type(ns.ROTATION[spec]) == "table" and ns.ROTATION_MODES[spec] ~= nil, "lista och rubriker för " .. spec)
		for _, mode in ipairs({ "single", "aoe" }) do
			local list = ns.ROTATION[spec][mode]
			check(type(list) == "table" and #list >= 3 and #list <= 8, spec .. "/" .. mode .. ": 3-8 steg")
			check(type(ns.ROTATION_MODES[spec][mode]) == "string", "rubrik för " .. spec .. "/" .. mode)
			for i, s in ipairs(list) do
				count = count + 1
				local where = spec .. "/" .. mode .. " " .. i
				local spell = s.totem or s.spell
				check(s.note or WHEN[s.when], where .. ": känt villkor " .. tostring(s.when))
				check(spell ~= nil or s.racial or (s.note and s.name and s.icon), where .. ": spell, rasförmåga eller namn + ikon")
				if spell then
					check(ns.SPELL_IDS[spell] ~= nil or ns.TOTEMS[spell] ~= nil or UNLISTED[spell], where .. ": " .. spell .. " finns i Data/Spells.lua")
				end
				check(type(s.text) == "string" and #s.text <= 30, where .. ": text som får plats på fliken")
			end
		end
	end
	check(count > 25, "alla steg gicks igenom: " .. count)
	-- Wowheads ordning för Enhancement, ord för ord (cooldownen är vår placering)
	local order = {}
	for _, s in ipairs(ns.ROTATION.enhancement.single) do table.insert(order, s.totem or s.spell) end
	check(table.concat(order, ",") == "Magma Totem,Flame Shock,Rage of the Farseer,Stormstrike,Lightning Bolt,Earth Shock,Fire Nova",
		"Enhancement, en fiende: " .. table.concat(order, ","))
	check(ns.ROTATION.enhancement.aoe[2].spell == "Fire Nova", "flera fiender: Fire Nova på andra plats")
	local d = ns.DEFAULTS.char
	check(d.bars.rotation ~= nil and d.bars.rotation.show == true, "ramen finns i standardvärdena")
	check(d.nextSpell.fireTotem == "auto" and d.nextSpell.list == "names" and d.nextSpell.listAlways == false, "nya inställningar")
	check(ns.char.bars.rotation ~= nil and ns.char.nextSpell.list ~= nil, "och fylls i för en befintlig karaktär")
end)

test("v35: stegen för Enhancement: lyser, gäller nu, eget val", function()
	local forget = learn(ENH)
	local c = ns.char.nextSpell
	local old = ns.copy(c)
	c.spec, c.totem, c.aoe, c.cooldowns, c.fireTotem = "enhancement", true, true, false, "auto"
	local s = { fire = true, flame = 9 }
	local undo = scene(s)
	local list, spec, mode = NX:Steps()
	check(spec == "enhancement" and mode == "single", "listan för en fiende")
	check(names(list) == "Magma Totem,Flame Shock,Rage of the Farseer,Stormstrike,Lightning Bolt,Earth Shock,Fire Nova",
		"alla sju steg i ordning: " .. names(list))
	check(step(list, "Stormstrike").pick == true, "Stormstrike gäller nu")
	check(step(list, "Magma Totem").lit == false and step(list, "Flame Shock").lit == false, "totemet står och Flame Shock är uppe: nedtonade")
	check(step(list, "Lightning Bolt").lit == false, "utan 5 Maelstrom: nedtonad")
	check(step(list, "Earth Shock").lit == true and step(list, "Earth Shock").pick == false, "Earth Shock lyser men står på tur")
	local rage = step(list, "Rage of the Farseer")
	check(rage.manual == true and rage.lit == true and rage.pick == false, "cooldowns av: lyser men föreslås inte")
	local n = 0
	for _, r in ipairs(list) do if r.pick then n = n + 1 end end
	check(n == 1, "exakt ett steg gäller: " .. n)
	c.cooldowns = true
	list = NX:Steps()
	check(step(list, "Rage of the Farseer").pick == true and step(list, "Stormstrike").pick == false, "cooldowns på: Rage gäller nu")
	c.cooldowns = false
	-- Eld-totemet: guidens (Magma), ditt eget val mot en fiende, och avstängt
	s.fire = false
	check(NX:Pick() == "Magma Totem", "inget eld-totem: guidens Magma")
	c.fireTotem = "Searing Totem"
	check(NX:Pick() == "Searing Totem", "eget val: Searing mot en fiende")
	s.aoe = 3
	local _, _, m2 = NX:Steps()
	check(m2 == "aoe" and NX:Pick() == "Magma Totem", "flera fiender: Magma även med eget val")
	s.aoe = nil
	c.totem = false
	list = NX:Steps()
	local totem = step(list, "Searing Totem")
	check(totem ~= nil and totem.manual == true and totem.lit == true and totem.pick == false, "totemsteget av: lyser men föreslås inte")
	check(NX:Pick() == "Stormstrike", "och listan går vidare")
	c.totem, c.fireTotem = true, "auto"
	-- Okända spells står inte i listan; eld-totemet du inte kan byts mot det andra
	local magma = MOCK.known["Magma Totem"]
	MOCK.unlearn("Magma Totem"); MOCK.unlearn("Fire Nova")
	ns.Spellbook:Scan(); MOCK.runTimers()
	list = NX:Steps()
	check(names(list) == "Searing Totem,Flame Shock,Rage of the Farseer,Stormstrike,Lightning Bolt,Earth Shock",
		"utan Magma och Fire Nova: " .. names(list))
	check(NX:Count("enhancement", "single") == 6 and NX:Count("enhancement", "aoe") == 6, "antal steg du kan")
	MOCK.learn("Magma Totem", magma); MOCK.learn("Fire Nova")
	ns.Spellbook:Scan(); MOCK.runTimers()
	undo()
	ns.assign(c, old)
	forget()
end)

test("v35: Elemental och Restoration", function()
	local forget = learn({ "Flame Shock", "Lightning Bolt", "Chain Lightning", "Fire Nova", "Searing Totem", "Magma Totem",
		"Lightning Mastery", "Riptide", "Healing Wave", "Chain Heal" })
	local hadLava = MOCK.known["Lava Burst"]
	if hadLava then MOCK.unlearn("Lava Burst"); ns.Spellbook:Scan(); MOCK.runTimers() end
	local c = ns.char.nextSpell
	local old = ns.copy(c)
	c.spec, c.totem, c.aoe, c.cooldowns, c.fireTotem = "elemental", true, true, false, "auto"
	local s = { fire = false, flame = 0 }
	local undo = scene(s)
	check(NX:Pick() == "Searing Totem", "Elemental mot en fiende: Searing")
	s.fire = true
	check(names(NX:Steps()) == "Searing Totem,Flame Shock,Lightning Mastery,Lightning Bolt", "utan Lava Burst: " .. names(NX:Steps()))
	-- Fliken visar även det addonet inte avgör (bufftotems, valfri Chain Lightning), men inte Lava Burst du inte kan
	local ref = NX:Reference("elemental", "single")
	check(names(ref) == "Buff totems,Searing Totem,Flame Shock,Lightning Mastery,Chain Lightning,Lightning Bolt", "fliken: " .. names(ref))
	check(ref[1].note == true and ref[5].note == true and ref[2].note == false, "bufftotems och Chain Lightning är upplysningar")
	MOCK.learn("Lava Burst")
	ns.Spellbook:Scan(); MOCK.runTimers()
	s.flame = 10
	check(NX:Pick() == "Lava Burst", "med Lava Burst: den castas medan Flame Shock är uppe")
	check(#NX:Reference("elemental", "single") == 7, "och står då på fliken")
	MOCK.unlearn("Lava Burst")
	if hadLava then MOCK.learn("Lava Burst", hadLava) end
	ns.Spellbook:Scan(); MOCK.runTimers()
	-- Flera fiender: Fire Nova först från 5
	s.aoe, s.flame = 3, 10
	local list = NX:Steps()
	check(step(list, "Fire Nova").lit == false and NX:Pick() == "Chain Lightning", "3 fiender: Fire Nova väntar, Chain Lightning")
	s.aoe = 5
	check(NX:Pick() == "Fire Nova", "5 fiender: Fire Nova")
	s.aoe = nil
	-- Restoration: listan för ett mål, grupplistan i en raid, och inget steg gäller utom eld-totemet
	c.spec = "restoration"
	s.fire = false
	list = NX:Steps()
	check(names(list) == "Searing Totem,Riptide,Healing Wave", "ett mål: " .. names(list))
	check(NX:Pick() == "Searing Totem", "eld-totemet är det enda som föreslås")
	s.fire = true
	list = NX:Steps()
	check(NX:Pick() == nil and step(list, "Riptide").manual == true and step(list, "Riptide").lit == true, "läkningen väljer du själv")
	cast("Riptide")
	check(step(NX:Steps(), "Riptide").lit == false, "Riptide på cooldown: nedtonad")
	MOCK.time = MOCK.time + 30
	check(step(NX:Steps(), "Riptide").lit == true, "och redo igen")
	local oldRaid = rawget(_G, "IsInRaid")
	rawset(_G, "IsInRaid", function() return true end)
	local _, _, mode = NX:Steps()
	check(mode == "aoe" and names(NX:Steps()) == "Riptide,Chain Heal,Magma Totem,Fire Nova", "raid: grupplistan " .. names(NX:Steps()))
	rawset(_G, "IsInRaid", oldRaid)
	check(NX:Mode("restoration") == "single", "utanför raid: ett mål")
	-- Listan i ord, för chatten
	local text = NX:ListText("enhancement")
	check(text:find("One enemy: Magma Totem > Flame Shock", 1, true) ~= nil and text:find("Several enemies: Magma Totem > Fire Nova", 1, true) ~= nil,
		"listan i ord: " .. text)
	check(NX:ListText("restoration"):find("Group healing: Riptide > Chain Heal", 1, true) ~= nil, "Restoration i ord")
	undo()
	ns.assign(c, old)
	forget()
end)

---------------------------------------------------------------------------------------------------
test("v35: rotationslistan på skärmen", function()
	local forget = learn(ENH)
	local c, bar = ns.char.nextSpell, ns.char.bars.rotation
	local old, oldBar = ns.copy(c), ns.copy(bar)
	c.spec, c.totem, c.aoe, c.cooldowns, c.fireTotem, c.list, c.listAlways = "enhancement", true, true, false, "auto", "names", false
	bar.show, bar.size = true, 30
	local s = { fire = true, flame = 9 }
	local undo = scene(s)
	local oldTarget, oldCombat, wasLocked = MOCK.units.target, MOCK.combat, ns.char.locked
	ns.char.locked = true
	local f = RL:Build()
	check(f ~= nil and _G.FarseerRotationList == f, "ramen finns")
	ns.fire("BARS_LAYOUT")
	MOCK.combat = false
	MOCK.units.target = { name = "Boar", hostile = true }
	RL:Update()
	check(not f:IsShown() and #RL:Rows() == 0, "utanför strid: dold")
	MOCK.combat = true
	RL:Update()
	local rows = RL:Rows()
	check(f:IsShown() and #rows == 7, "i strid: sju rader, fick " .. #rows)
	check(names(rows) == "Magma Totem,Flame Shock,Rage of the Farseer,Stormstrike,Lightning Bolt,Earth Shock,Fire Nova", "i guidens ordning")
	check(step(rows, "Stormstrike").state == "now", "Stormstrike är markerad")
	check(step(rows, "Flame Shock").state == "wait" and step(rows, "Earth Shock").state == "ready", "nedtonad respektive redo")
	check(f.title:GetText() == "One enemy", "rubriken säger vilken lista: " .. tostring(f.title:GetText()))
	local h1, w1 = f:GetHeight(), f:GetWidth()
	-- Markeringen följer läget: Stormstrike castad, sedan 5 Maelstrom
	s.busy = { Stormstrike = true }
	RL:Update()
	rows = RL:Rows()
	check(step(rows, "Earth Shock").state == "now" and step(rows, "Stormstrike").state == "wait", "nästa steg tar över")
	s.mw = 5
	RL:Update()
	check(step(RL:Rows(), "Lightning Bolt").state == "now", "5 Maelstrom: Lightning Bolt")
	-- Flera fiender: listan byts men ramen behåller sin storlek
	s.aoe, s.busy, s.mw = 4, {}, 0
	MOCK.time = MOCK.time + 30
	RL:Update()
	rows = RL:Rows()
	check(f.title:GetText() == "Several enemies" and rows[2].spell == "Fire Nova" and rows[2].state == "now", "flera fiender: Fire Nova tvåa och markerad")
	check(f:GetHeight() == h1 and f:GetWidth() == w1, "ramen hoppar inte när listan byts")
	check(RL:State():find("several enemies: Magma Totem > [Fire Nova]", 1, true) ~= nil, "debug-raden: " .. RL:State())
	s.aoe = nil
	-- Utan mål lyser stegen men inget är markerat; mot en spelare göms listan
	MOCK.units.target = nil
	RL:Update()
	local marked = 0
	for _, r in ipairs(RL:Rows()) do if r.state == "now" then marked = marked + 1 end end
	check(f:IsShown() and marked == 0, "inget mål: ingen markering")
	MOCK.units.target = { name = "Rogue", hostile = true, player = true }
	RL:Update()
	check(not f:IsShown(), "mot en spelare: dold")
	MOCK.units.target = { name = "Boar", hostile = true }
	-- Även utanför strid: allt lyser, inget markerat
	MOCK.combat = false
	c.listAlways = true
	RL:Update()
	rows = RL:Rows()
	local ready = 0
	for _, r in ipairs(rows) do if r.state == "ready" then ready = ready + 1 end end
	check(f:IsShown() and ready == #rows and #rows == 7, "utanför strid med valet på: en påminnelse")
	c.listAlways = false
	RL:Update()
	check(not f:IsShown(), "valet av: dold igen")
	-- Förhandsvisning
	RL:Preview(3)
	check(f:IsShown() and #RL:Rows() == 7, "förhandsvisningen visar listan")
	MOCK.time = MOCK.time + 4
	MOCK.runTimers()
	check(not f:IsShown(), "och göms igen")
	-- Utseende: kolumn med namn, bara ikoner, rad
	MOCK.combat = true
	c.list = "icons"
	ns.fire("BARS_LAYOUT")
	check(RL:Style() == "icons" and f:GetWidth() == 30 and f:GetHeight() == h1, "bara ikoner: smalare")
	c.list = "row"
	ns.fire("BARS_LAYOUT")
	check(f:GetWidth() == 7 * 33 - 3 and f:GetHeight() < h1, "rad: bred och låg, " .. f:GetWidth() .. "x" .. f:GetHeight())
	c.list = "something else"
	check(RL:Style() == "names", "okänt värde: kolumn med namn")
	-- Avstängd, och utan känd spec
	bar.show = false
	RL:Update()
	check(not f:IsShown() and RL:State() == "off", "avstängd")
	bar.show = true
	c.spec = "auto"
	local undoSpec = stub(ns.Spec, { Current = function() return nil end })
	RL:Update()
	check(not f:IsShown() and RL:State():find("spec unknown", 1, true) ~= nil, "okänd spec: ingen lista")
	undoSpec()
	MOCK.units.target, MOCK.combat, ns.char.locked = oldTarget, oldCombat, wasLocked
	undo()
	ns.assign(c, old)
	ns.assign(bar, oldBar)
	ns.fire("BARS_LAYOUT")
	forget()
end)

test("v35: fliken Rotation visar listorna", function()
	local forget = learn({ "Flame Shock", "Earth Shock", "Stormstrike", "Lightning Bolt", "Searing Totem", "Magma Totem" })
	local hadNova = MOCK.known["Fire Nova"]
	if hadNova then MOCK.unlearn("Fire Nova"); ns.Spellbook:Scan(); MOCK.runTimers() end
	local c = ns.char.nextSpell
	local old = ns.copy(c)
	c.spec, c.fireTotem = "enhancement", "auto"
	local errorsBefore = #ns.errors
	OP:Open("rotation")
	UI.SelectTab("rotation")
	check(#ns.errors == errorsBefore, "fliken byggs utan fel: " .. tostring(ns.errors[#ns.errors]))
	local cols = UI.ROTATION_COLUMNS
	check(cols[1] ~= nil and cols[2] ~= nil, "två kolumner")
	check(cols[1].head:GetText() == "One enemy" and cols[2].head:GetText() == "Several enemies", "rubrikerna")
	local r = cols[1].rows
	check(r[1].name:GetText() == "Magma Totem" and r[1].num:GetText() == "1." and r[1].text:GetText() == "Keep a fire totem up", "första steget")
	check(r[4].name:GetText() == "Stormstrike" and r[5].name:GetText() == "Lightning Bolt", "guidens ordning")
	check(r[7].name:GetText():find("Fire Nova", 1, true) ~= nil and r[7].name:GetText():find("not learned", 1, true) ~= nil,
		"olärd spell står kvar, märkt: " .. tostring(r[7].name:GetText()))
	check(r[7].name:IsShown() and not r[8].name:IsShown(), "sju rader visas")
	check(cols[2].rows[2].name:GetText():find("Fire Nova", 1, true) ~= nil, "flera fiender: Fire Nova tvåa")
	-- Elemental: bufftotems står som en upplysning utan nummer
	c.spec = "elemental"
	UI.SelectTab("rotation")
	r = cols[1].rows
	check(r[1].name:GetText() == "Buff totems" and r[1].num:GetText() ~= "1." and r[2].num:GetText() == "1.", "upplysningar numreras inte")
	check(cols[2].head:GetText() == "Several enemies", "Elementals rubriker")
	c.spec = "restoration"
	UI.SelectTab("rotation")
	check(cols[1].head:GetText() == "One target" and cols[2].head:GetText() == "Group healing", "Restorations rubriker")
	-- Okänd spec: en förklaring i stället för listorna
	c.spec = "auto"
	local undoSpec = stub(ns.Spec, { Current = function() return nil end })
	UI.SelectTab("rotation")
	check(cols[1].head:GetText() == "" and not cols[1].rows[1].name:IsShown(), "okänd spec: tomma kolumner")
	undoSpec()
	check(#ns.errors == errorsBefore, "inga fel under tiden: " .. tostring(ns.errors[#ns.errors]))
	OP:Hide()
	ns.assign(c, old)
	if hadNova then MOCK.learn("Fire Nova", hadNova) end
	ns.Spellbook:Scan(); MOCK.runTimers()
	forget()
end)

test("v35: /farseer rotation, debug, rapport, Frames och testlista", function()
	MOCK.printed = {}
	ns.Slash("rotation enh")
	local text = table.concat(MOCK.printed, "\n")
	check(text:find("Enhancement", 1, true) ~= nil and text:find("Stormstrike > Lightning Bolt > Earth Shock", 1, true) ~= nil,
		"listan skrivs i chatten: " .. text)
	MOCK.printed = {}
	ns.Slash("rotation resto")
	check(table.concat(MOCK.printed, "\n"):find("Group healing", 1, true) ~= nil, "en annan spec går att be om")
	MOCK.printed = {}
	ns.Slash("debug")
	check(table.concat(MOCK.printed, "\n"):find("rotation list:", 1, true) ~= nil, "debug-raden finns")
	MOCK.printed = {}
	ns.Slash("help")
	check(table.concat(MOCK.printed, "\n"):find("/farseer rotation", 1, true) ~= nil, "hjälpen nämner kommandot")
	local keys = {}
	for _, f in ipairs(UI.LAYOUT_FRAMES) do keys[f[1]] = true end
	check(keys.rotation, "ramen står på Frames-fliken")
	local ids = {}
	for _, it in ipairs(ns.TEST_PLAN) do ids[it.id] = true end
	check(ids.rotationlist and ids.rotationtab, "två nya punkter i testlistan")
	check(ns.Report == nil or ns.Report.Text == nil or ns.Report:Text():find("Rotation list:", 1, true) ~= nil, "rapportraden finns")
end)
