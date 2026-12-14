-- v2.15.1: rasförmågan (Blood Fury för orc, Berserking för troll) som ett steg i rotationen, direkt efter den
-- stora cooldownen. Raser utan en offensiv rasförmåga får inget sådant steg.

local ns = FARSEER_NS
local test, check = TEST, CHECK
local NX, RL = ns.NextSpell, ns.RotationList

local function cast(name) MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", MOCK.known[name]) end

-- Lär ut names och glömmer gone under testet; ger en funktion som ställer tillbaka
local function spells(names, gone)
	local learned, forgot = {}, {}
	for _, name in ipairs(names) do
		if not MOCK.known[name] then MOCK.learn(name); table.insert(learned, name) end
	end
	for _, name in ipairs(gone or {}) do
		if MOCK.known[name] then forgot[name] = MOCK.known[name]; MOCK.unlearn(name) end
	end
	ns.Spellbook:Scan()
	MOCK.runTimers()
	return function()
		for _, name in ipairs(learned) do MOCK.unlearn(name) end
		for name, id in pairs(forgot) do MOCK.learn(name, id) end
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
	"Rage of the Farseer" }

test("v36: Blood Fury i Enhancements rotation", function()
	local restore = spells(ENH, { "Blood Fury", "Berserking" })
	local c = ns.char.nextSpell
	local old = ns.copy(c)
	c.spec, c.totem, c.aoe, c.cooldowns, c.fireTotem = "enhancement", true, true, false, "auto"
	local s = { fire = true, flame = 9 }
	local undo = scene(s)
	-- Utan rasförmåga: inget steg, varken i listan eller på fliken
	check(step(NX:Steps(), "Blood Fury") == nil and NX:Count("enhancement", "single") == 7, "ingen rasförmåga: inget steg")
	check(not names(NX:Reference("enhancement", "single")):find("Blood Fury", 1, true), "och inget på fliken")
	-- Orc: Blood Fury direkt efter Rage of the Farseer
	MOCK.learn("Blood Fury")
	ns.Spellbook:Scan(); MOCK.runTimers()
	local list = NX:Steps()
	check(names(list) == "Magma Totem,Flame Shock,Rage of the Farseer,Blood Fury,Stormstrike,Lightning Bolt,Earth Shock,Fire Nova",
		"orc: " .. names(list))
	check(NX:Count("enhancement", "single") == 8 and NX:Count("enhancement", "aoe") == 8, "åtta steg i båda listorna")
	local bf = step(list, "Blood Fury")
	check(bf.manual == true and bf.lit == true and bf.pick == false, "cooldowns av: lyser men föreslås inte")
	check(NX:Pick() == "Stormstrike", "listan går vidare till Stormstrike")
	local ref = NX:Reference("enhancement", "single")
	check(ref[4].name == "Blood Fury" and ref[4].known == true and ref[4].text == "With your big cooldown", "på fliken, efter Rage")
	check(NX:ListText("enhancement"):find("Rage of the Farseer > Blood Fury > Stormstrike", 1, true) ~= nil, "och i chatten")
	-- Med stora cooldowns på: Rage, sedan Blood Fury, sedan resten
	c.cooldowns = true
	check(NX:Pick() == "Rage of the Farseer", "cooldowns på: Rage först")
	cast("Rage of the Farseer")
	local spell, why = NX:Pick()
	check(spell == "Blood Fury" and why == "cooldown", "sedan Blood Fury")
	cast("Blood Fury")
	check(NX:Pick() == "Stormstrike" and step(NX:Steps(), "Blood Fury").lit == false, "castad: nedtonad, vidare i listan")
	MOCK.time = MOCK.time + 121
	check(NX:Pick() == "Rage of the Farseer" and step(NX:Steps(), "Blood Fury").lit == true, "redo igen efter två minuter")
	check(NX.FALLBACK_CD["Blood Fury"] == 120 and NX.FALLBACK_CD["Berserking"] == 180, "reservtider för båda")
	-- Flera fiender: samma plats, efter Rage
	s.aoe = 4
	MOCK.time = MOCK.time + 30
	list = NX:Steps()
	check(names(list) == "Magma Totem,Fire Nova,Flame Shock,Rage of the Farseer,Blood Fury,Stormstrike,Lightning Bolt,Earth Shock",
		"flera fiender: " .. names(list))
	s.aoe = nil
	-- Listan på skärmen rymmer alla åtta
	local bar = ns.char.bars.rotation
	local oldBar, oldTarget, oldCombat, wasLocked = ns.copy(bar), MOCK.units.target, MOCK.combat, ns.char.locked
	bar.show, ns.char.locked, MOCK.combat = true, true, true
	MOCK.units.target = { name = "Boar", hostile = true }
	RL:Build()
	ns.fire("BARS_LAYOUT")
	RL:Update()
	local rows = RL:Rows()
	check(#rows == 8 and rows[4].spell == "Blood Fury", "åtta rader på skärmen, Blood Fury fyra: " .. names(rows))
	check(RL:Capacity() == 8, "ramen byggd för åtta")
	MOCK.units.target, MOCK.combat, ns.char.locked = oldTarget, oldCombat, wasLocked
	ns.assign(bar, oldBar)
	MOCK.time = MOCK.time + 300
	undo()
	ns.assign(c, old)
	MOCK.unlearn("Blood Fury")
	restore()
	ns.fire("BARS_LAYOUT")
end)

test("v36: Berserking, Elemental och Restoration", function()
	local restore = spells({ "Flame Shock", "Lightning Bolt", "Chain Lightning", "Fire Nova", "Searing Totem", "Magma Totem",
		"Lightning Mastery", "Riptide", "Healing Wave", "Chain Heal", "Berserking" }, { "Blood Fury", "Lava Burst" })
	local c = ns.char.nextSpell
	local old = ns.copy(c)
	c.spec, c.totem, c.aoe, c.cooldowns, c.fireTotem = "elemental", true, true, true, "auto"
	local s = { fire = true, flame = 10 }
	local undo = scene(s)
	-- Troll: Berserking efter Lightning Mastery (Wowhead: cooldownen tillsammans med rasförmågan)
	check(names(NX:Steps()) == "Searing Totem,Flame Shock,Lightning Mastery,Berserking,Lightning Bolt", "troll: " .. names(NX:Steps()))
	check(NX:Pick() == "Lightning Mastery", "Lightning Mastery först")
	cast("Lightning Mastery")
	check(NX:Pick() == "Berserking", "sedan Berserking")
	cast("Berserking")
	check(NX:Pick() == "Lightning Bolt", "sedan utfyllnaden")
	s.aoe = 5
	check(names(NX:Steps()) == "Magma Totem,Lightning Mastery,Berserking,Fire Nova,Chain Lightning,Flame Shock,Lightning Bolt",
		"flera fiender: " .. names(NX:Steps()))
	s.aoe = nil
	local ref = NX:Reference("elemental", "single")
	check(names(ref) == "Buff totems,Searing Totem,Flame Shock,Lightning Mastery,Berserking,Chain Lightning,Lightning Bolt", "fliken: " .. names(ref))
	-- Har du båda (går inte i spelet) väljs den första i listan
	MOCK.learn("Blood Fury")
	ns.Spellbook:Scan(); MOCK.runTimers()
	check(step(NX:Steps(), "Blood Fury") ~= nil and step(NX:Steps(), "Berserking") == nil, "bara en rasförmåga i listan")
	MOCK.unlearn("Blood Fury")
	ns.Spellbook:Scan(); MOCK.runTimers()
	-- Restoration: ingen rasförmåga i läkningslistorna
	c.spec = "restoration"
	check(names(NX:Steps()) == "Searing Totem,Riptide,Healing Wave", "Restoration oförändrad: " .. names(NX:Steps()))
	for _, mode in ipairs({ "single", "aoe" }) do
		for _, st in ipairs(ns.ROTATION.restoration[mode]) do check(not st.racial, "inget rasförmågesteg för Restoration") end
	end
	-- Steget står efter den stora cooldownen i alla fyra skadelistorna
	for _, spec in ipairs({ "enhancement", "elemental" }) do
		for _, mode in ipairs({ "single", "aoe" }) do
			local list = ns.ROTATION[spec][mode]
			local at
			for i, st in ipairs(list) do if st.racial then at = i end end
			check(at ~= nil and list[at].when == "cooldown" and list[at - 1].when == "cooldown" and not list[at - 1].racial,
				spec .. "/" .. mode .. ": rasförmågan direkt efter cooldownen")
		end
	end
	local ids = {}
	for _, it in ipairs(ns.TEST_PLAN) do ids[it.id] = true end
	check(ids.rotationracial, "ny punkt i testlistan")
	MOCK.time = MOCK.time + 300
	undo()
	ns.assign(c, old)
	restore()
end)
