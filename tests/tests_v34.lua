-- v2.14.1: totemregler för Forevers första raider (Hyjal Summit, Barrow Deeps): fear-bossar, naturskada
-- och gift, och "dreadful screech" bland bossmod-orden.

local ns = FARSEER_NS
local test, check = TEST, CHECK
local AD, BM = ns.Advisor, ns.BossMods

local TOTEMS = { "Tremor Totem", "Nature Resistance Totem", "Poison Cleansing Totem", "Fire Resistance Totem",
	"Frost Resistance Totem", "Disease Cleansing Totem" }

local function learn()
	local did = {}
	for _, name in ipairs(TOTEMS) do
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

test("v34: totemregler för de första raiderna", function()
	local forget = learn()
	local cfg = ns.char.advisor
	local old = { enabled = cfg.enabled, fearMobs = cfg.fearMobs, boss = cfg.boss, dispel = cfg.dispel }
	cfg.enabled, cfg.fearMobs, cfg.boss, cfg.dispel = true, true, true, true
	local oldTarget = MOCK.units.target
	MOCK.combat = true
	-- Bossen har dig som target: i strid med dig
	local function recs(name)
		MOCK.units.target = { name = name, hostile = true, target = "player" }
		return AD:Evaluate()
	end
	local r = recs("Kathris the Haunted")
	check(r["Tremor Totem"] and r["Tremor Totem"].reason:find("Aura of Fear", 1, true), "Kathris: Tremor, Aura of Fear: "
		.. tostring(r["Tremor Totem"] and r["Tremor Totem"].reason))
	r = recs("The Wild King")
	check(r["Tremor Totem"] and r["Tremor Totem"].reason:find("Dreadful Screech", 1, true), "The Wild King: Tremor")
	check(r["Nature Resistance Totem"] == nil, "ingen resistregel för The Wild King")
	r = recs("Gharalis the Abyssal")
	check(r["Nature Resistance Totem"] and r["Nature Resistance Totem"].reason:find("Rotting Spit", 1, true), "Gharalis: Nature Resistance")
	check(r["Tremor Totem"] == nil, "Gharalis fearar inte")
	r = recs("Elder Tangleclaw")
	check(r["Nature Resistance Totem"] and r["Nature Resistance Totem"].reason:find("Chain Lightning", 1, true), "Tangleclaw: Nature Resistance")
	r = recs("Khalith the Dreadspinner")
	check(r["Poison Cleansing Totem"] ~= nil, "Khalith: Poison Cleansing")
	r = recs("Broodweaver Arrax")
	check(r["Poison Cleansing Totem"] ~= nil and r["Tremor Totem"] == nil, "Arrax: Poison Cleansing")
	-- Bossar utan säkra uppgifter har ingen regel än
	for _, name in ipairs({ "Chillhowl", "Ancient of Decay", "Ravus", "Darlissa", "Umbrinoth", "Anara Chillwind", "Bandalar" }) do
		r = recs(name)
		check(next(r) == nil, name .. ": ingen regel")
	end
	-- Fear-bossarna står i listan på Around you och går att ta bort som de andra
	local listed = {}
	for _, m in ipairs(AD:FearList()) do listed[m.name] = m end
	check(listed["Kathris the Haunted"] and listed["The Wild King"] and not listed["The Wild King"].own, "inbyggda fear-mobs")
	-- Varje namn i FEAR_INFO finns i FEAR_MOBS (annars visas förklaringen aldrig)
	local fear = {}
	for _, n in ipairs(ns.FEAR_MOBS) do
		check(fear[n] == nil, "en gång i listan: " .. n)
		fear[n] = true
	end
	for n in pairs(ns.FEAR_INFO) do check(fear[n], "FEAR_INFO utan fear-mob: " .. n) end
	local seen = {}
	for _, b in ipairs(ns.BOSS_RULES) do
		check(seen[b[1]] == nil, "en bossregel per boss: " .. b[1])
		seen[b[1]] = true
		check(ns.Spellbook:IsTotem(b[2]), "bossregelns totem finns: " .. tostring(b[2]))
	end
	for name, list in pairs(ns.DISPEL_MOBS) do
		for _, d in ipairs(list) do check(ns.Spellbook:IsTotem(d[1]), name .. ": totemet finns") end
	end
	MOCK.units.target = oldTarget
	MOCK.combat = false
	for k, v in pairs(old) do cfg[k] = v end
	AD:Evaluate()
	ns.Alert:Hide(true)
	MOCK.runTimers()
	forget()
end)

test("v34: bossmod-timers för de nya raiderna", function()
	local function totem(...)
		local rule = BM:Match(...)
		return rule and rule.totem
	end
	check(totem("Dreadful Screech") == "Tremor Totem" and totem("Dreadful Screech (2)") == "Tremor Totem", "Dreadful Screech: Tremor")
	check(totem("Aura of Fear") == "Tremor Totem", "Aura of Fear: Tremor")
	check(totem("Piercing Screech") == nil and totem("Sonic Screech CD") == nil, "andra screech: ingenting")
	check(totem("Paralyzing Venom") == "Poison Cleansing Totem", "Paralyzing Venom: Poison Cleansing")
	check(totem("Chain Lightning") == nil and totem("Rotting Spit") == nil and totem("Starfall") == nil, "ingen regel för skadespells")
	local ids = {}
	for _, it in ipairs(ns.TEST_PLAN) do ids[it.id] = true end
	check(ids.raidrules, "ny punkt i testlistan")
end)
