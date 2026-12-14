-- Totemrådgivaren: läser situationen och varnar om vilket totem som behövs.
-- Regler (var och en kan stängas av):
--   fear      du är fearad/charmad/sövd (C_LossOfControl)            -> Tremor Totem
--   fearMobs  target/nameplate är en mob som fearar/charmar/söver och är i strid med dig -> Tremor Totem
--   pvpClass  fientlig spelare: klassen styr kontratotemet            -> Grounding/Tremor/Poison...
--   dispel    gift/sjukdom på dig eller gruppen (när auror går att läsa) -> Cleansing-totems
--   boss      boss/zon med eld-/frost-/naturskada                     -> resist-totems (ruta bara i strid)
--   noTotems  i strid en stund utan ett enda totem                    -> påminnelse (inte solo med soloQuiet)
--   groupComp gruppens sammansättning (PvE, utanför strid)            -> grön markerad situation
-- Totems som redan är ute, eller vars buff du redan har från någon annan, ger ingen varning.
-- Allt som kan vara secret läses skyddat.

local _, ns = ...
local AD = ns.module("Advisor")

local plates = {}
local fearNames, bossRules, dispelMobs = {}, {}, {}
local locHold = 0
local combatStart
local dispelCache = { poison = 0, disease = 0, whoPoison = nil, whoDisease = nil, dirty = true }
local lastTop

function AD:RebuildLists()
	wipe(fearNames)
	local removed = ns.db.fearMobsRemoved or {}
	for _, n in ipairs(ns.FEAR_MOBS) do
		if not removed[n:lower()] then fearNames[n:lower()] = n end
	end
	for k, v in pairs(ns.db.fearMobs) do fearNames[k] = v end
	wipe(bossRules)
	for _, r in ipairs(ns.BOSS_RULES) do bossRules[r[1]:lower()] = { totem = r[2], reason = r[3] } end
	for k, v in pairs(ns.db.bossRules) do bossRules[k] = { totem = v.totem, reason = v.name .. ": custom rule" } end
	wipe(dispelMobs)
	for name, list in pairs(ns.DISPEL_MOBS or {}) do dispelMobs[name:lower()] = list end
end

function AD:FearList()
	local out = {}
	for k, v in pairs(fearNames) do table.insert(out, { key = k, name = v, own = ns.db.fearMobs[k] ~= nil }) end
	table.sort(out, function(a, b) return a.key < b.key end)
	return out
end

function AD:AddFearMob(name)
	name = ns.trim(name)
	if name == "" then return end
	local k = name:lower()
	ns.db.fearMobsRemoved[k] = nil
	local seeded = false
	for _, n in ipairs(ns.FEAR_MOBS) do if n:lower() == k then seeded = true end end
	if not seeded then ns.db.fearMobs[k] = name end
	self:RebuildLists()
end

function AD:RemoveFearMob(key)
	ns.db.fearMobs[key] = nil
	for _, n in ipairs(ns.FEAR_MOBS) do if n:lower() == key then ns.db.fearMobsRemoved[key] = true end end
	self:RebuildLists()
end

function AD:AddBossRule(name, totem)
	name = ns.trim(name)
	if name == "" or not totem then return end
	ns.db.bossRules[name:lower()] = { name = name, totem = totem }
	self:RebuildLists()
end
function AD:RemoveBossRule(key)
	ns.db.bossRules[key] = nil
	self:RebuildLists()
end

---------------------------------------------------------------------------------------------------
-- Läsning
---------------------------------------------------------------------------------------------------
local function unitInfo(unit)
	if ns.get(UnitExists, unit) ~= true then return nil end
	if C_Secrets and C_Secrets.ShouldUnitIdentityBeSecret
		and ns.get(C_Secrets.ShouldUnitIdentityBeSecret, unit) == true then
		return nil
	end
	local info = {
		hostile = ns.get(UnitCanAttack, "player", unit) == true,
		dead = ns.get(UnitIsDeadOrGhost, unit) == true,
		player = ns.get(UnitIsPlayer, unit) == true,
		name = ns.get(UnitName, unit),
	}
	local _, _, class = ns.getAll(UnitClass, unit)
	info.class = class
	return info
end

-- En fiende i närheten räknas bara om du har den som target/focus eller om den har dig som target.
-- Okänt (secret) räknas som nej, så att spelare som bara står i närheten inte ger varningar.
function AD:Engaged(unit)
	if unit == "target" or unit == "focus" then return true end
	if ns.get(UnitIsUnit, unit, "target") == true or ns.get(UnitIsUnit, unit, "focus") == true then return true end
	return ns.get(UnitIsUnit, unit .. "target", "player") == true
end

-- Är en mob (fear-mob) faktiskt i strid med dig? I strid (UnitAffectingCombat) eller har dig som target.
-- Att bara ha den som target/focus räcker inte (du planerar en pull), och en nameplate i närheten
-- räcker inte heller. Secret/okänt = nej.
function AD:EngagedMob(unit)
	if ns.get(UnitAffectingCombat, unit) == true then return true end
	return ns.get(UnitIsUnit, unit .. "target", "player") == true
end

-- Är du i strid? (InCombatLockdown eller UnitAffectingCombat; secret = nej)
local function playerInCombat()
	return InCombatLockdown() and true or ns.get(UnitAffectingCombat, "player") == true
end

local function lossOfControl()
	local C = C_LossOfControl
	if not C then return false end
	local n = ns.get(C.GetActiveLossOfControlDataCount)
	if type(n) ~= "number" then return false end
	for i = 1, n do
		local d = ns.get(C.GetActiveLossOfControlData, i)
		local t = ns.field(d, "locType")
		local id = ns.field(d, "spellID")
		if t and ns.TREMOR_LOC_TYPES[t] and not (id and ns.TREMOR_LOC_IGNORE[id]) then
			return true, ns.field(d, "displayText")
		end
	end
	return false
end

local function scanDispels()
	dispelCache.dirty = false
	dispelCache.poison, dispelCache.disease, dispelCache.whoPoison, dispelCache.whoDisease = 0, 0, nil, nil
	if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
	-- I strid kan auror vara secret: läsningen kastar då och ns.get ger nil, så loopen bryts
	-- (bästa möjliga: auror som spelet låter oss läsa räknas ändå).
	local units = { "player" }
	for i = 1, 4 do table.insert(units, "party" .. i) end
	for _, unit in ipairs(units) do
		if ns.get(UnitExists, unit) == true then
			for i = 1, 40 do
				local a = ns.get(C_UnitAuras.GetAuraDataByIndex, unit, i, "HARMFUL")
				if not a then break end
				local dn = ns.field(a, "dispelName")
				local an = ns.field(a, "name")
				if type(an) == "string" and ns.NEVER_CLEANSE and ns.NEVER_CLEANSE[an] then dn = nil end
				if dn == "Poison" then
					dispelCache.poison = dispelCache.poison + 1
					dispelCache.whoPoison = dispelCache.whoPoison or ns.get(UnitName, unit)
				elseif dn == "Disease" then
					dispelCache.disease = dispelCache.disease + 1
					dispelCache.whoDisease = dispelCache.whoDisease or ns.get(UnitName, unit)
				end
			end
		end
	end
end

local function groupComposition()
	local melee, caster, total = 0, 0, 0
	local raid = ns.get(IsInRaid) == true
	local n = ns.get(GetNumGroupMembers) or 0
	if n == 0 then return nil end
	for i = 1, n do
		local unit = raid and ("raid" .. i) or (i == n and "player" or ("party" .. i))
		local _, _, class = ns.getAll(UnitClass, unit)
		if class then
			total = total + 1
			if ns.MELEE_CLASSES[class] then melee = melee + 1 end
			if ns.CASTER_CLASSES[class] then caster = caster + 1 end
		end
	end
	return melee, caster, total
end

---------------------------------------------------------------------------------------------------
-- Utvärdering
---------------------------------------------------------------------------------------------------
-- Två eller fler av Call-setets totems är nere (som Max Shaman Suite föreslår): ett tryck på Call lägger
-- hela setet igen. Räknar element där ingenting står; ett annat totem i samma element (Tremor i stället
-- för Strength of Earth) är ett val, inte en lucka. Ger { call, sit, down = {totemnamn} } eller nil.
function AD:CallDown()
	local call = ns.Bars:CallSpell()
	local idx = call and ns.Bars:LoadedIndex()
	local sit = idx and ns.Bars:Situation(idx)
	if not sit then return nil end
	local down, seen = {}, {}
	for _, totem in ipairs(ns.Bars:KnownTotems(sit)) do
		local el = ns.Spellbook:TotemElement(totem)
		local slot = el and ns.SLOT[el]
		if slot and not seen[slot] then
			seen[slot] = true
			if not ns.Totems:SlotStanding(slot) then table.insert(down, totem) end
		end
	end
	if #down < 2 then return nil end
	return { call = call, sit = sit, down = down }
end
local callDownSince      -- när luckorna först sågs (en kort väntan: du kanske håller på att lägga dem)

-- Flera fiender nära dig (som ShamanAlerts villkor på antal fiender): i strid, minst aoeMin stycken inom
-- 10 yd enligt namnskyltarna. Ger antalet, eller nil (för få, inte i strid, avstängt eller går inte att räkna).
-- always: räkna även när AoE-tipset är avstängt (Fire Nova-varningen bredvid karaktären har sin egen kryssruta).
function AD:AoeCount(always)
	local cfg = ns.char.advisor
	if (cfg.aoe == false and not always) or not InCombatLockdown() or not ns.Enemies then return nil end
	local n = ns.Enemies:Near(10)
	local min = tonumber(cfg.aoeMin) or 3
	if n and n >= min then return n end
	return nil
end
local aoeMarked = false                 -- AoE-setet är grönmarkerat av oss
local groupRec = { idx = nil, why = nil }   -- gruppens rekommenderade set (att gå tillbaka till)
local CALL_DOWN_WAIT = 2

function AD:Evaluate()
	local cfg = ns.char.advisor
	if not cfg.enabled or not ns.isShaman then
		ns.Bars:Highlight({})
		ns.Bars:Recommend(nil)
		ns.Alert:Hide()
		return {}
	end
	local recs = {}
	-- [element] = högsta prio bland föreslagna totems som redan står. Två förslag i samma element kan inte
	-- stå samtidigt: utan det här byter rutan fram och tillbaka mellan dem (Earthbind ute -> "TREMOR!",
	-- Tremor ute -> "EARTHBIND!" ...).
	local held = {}
	local function hold(totem, prio)
		local el = ns.Spellbook:TotemElement(totem)
		if el and (not held[el] or prio > held[el]) then held[el] = prio end
	end
	-- kind: "critical" (varningsrutan med prio critical), "quiet" (bara glöd, ingen ruta utanför strid), nil = advice
	local function add(totem, prio, reason, extra, kind)
		if not totem or not ns.Spellbook:Knows(totem) then return end
		if ns.Totems:Active(totem) then hold(totem, prio) return end
		-- Buffen finns redan på dig från någon annan (t.ex. en annan shamans Fire Resistance i Molten Core).
		-- Den upptar inte din egen slot, så den håller inte elementet.
		if ns.Totems:BuffState(totem) == true then return end
		local r = recs[totem]
		if not r or prio > r.prio then
			recs[totem] = { totem = totem, prio = prio, reason = reason, extra = extra, kind = kind }
		end
	end

	local now = GetTime()
	local cantAct = ns.get(UnitIsDeadOrGhost, "player") == true or ns.get(UnitOnTaxi, "player") == true
	-- Zon-/bossregler (resist) visas som ruta bara i strid; utanför strid är de bara glöd
	local resistKind = not playerInCombat() and "quiet" or nil

	-- 1. Fear/charm/sleep på dig
	if cfg.fear then
		local feared, text = lossOfControl()
		if feared then locHold = now + 6 end
		if feared or now < locHold then
			-- Medan du är fearad kan du inte casta: texten säger att det är när fearen släpper
			add("Tremor Totem", 100, feared and ("You are " .. (text and text:lower() or "feared") .. " — drop Tremor the moment it ends")
				or "You were just feared", nil, "critical")
		end
	end

	-- 2. Target och nameplates
	local units = { "target", "focus" }
	for unit in pairs(plates) do table.insert(units, unit) end
	for _, unit in ipairs(units) do
		local u = unitInfo(unit)
		if u and u.hostile and not u.dead then
			local bonus = unit == "target" and 10 or 0
			local lname = u.name and u.name:lower()
			if not u.player and lname then
				-- Bara en fear-mob som är i strid med dig (inte varje nameplate i närheten)
				if cfg.fearMobs and fearNames[lname] and AD:EngagedMob(unit) then
					local what = ns.FEAR_INFO and ns.FEAR_INFO[fearNames[lname]]
					add("Tremor Totem", 70 + bonus, fearNames[lname] .. (what and (": " .. what) or " can fear/charm/sleep"))
				end
				if cfg.dispel and dispelMobs[lname] then
					-- Som fear-mobs: ruta och ljud bara när mobben är i strid med dig, annars bara glöd
					local kind = not AD:EngagedMob(unit) and "quiet" or nil
					for _, d in ipairs(dispelMobs[lname]) do add(d[1], 40 + bonus, d[2], nil, kind) end
				end
				if cfg.boss and bossRules[lname] then
					add(bossRules[lname].totem, 50 + bonus, bossRules[lname].reason, nil, resistKind)
				end
			elseif u.player and u.class and cfg.pvpClass and (cfg.pvpNearby or AD:Engaged(unit)) then
				for _, rule in ipairs(ns.PVP_CLASS_RULES[u.class] or {}) do
					add(rule[1], rule[2] - 10 + bonus, rule[3])
				end
			end
		end
	end

	-- 3. Zon
	if cfg.boss then
		local zone = ns.get(GetInstanceInfo)
		local z = zone and ns.ZONE_RULES[zone]
		if z then add(z[1], 35, z[2], nil, resistKind) end
	end

	-- 4. Gift/sjukdom
	if cfg.dispel then
		if dispelCache.dirty then scanDispels() end
		if dispelCache.poison > 0 then
			add("Poison Cleansing Totem", 45 + math.min(dispelCache.poison, 5) * 3,
				string.format("Poison on %s%s", dispelCache.whoPoison or "the group",
					dispelCache.poison > 1 and (" (+" .. (dispelCache.poison - 1) .. ")") or ""))
		end
		if dispelCache.disease > 0 then
			add("Disease Cleansing Totem", 45 + math.min(dispelCache.disease, 5) * 3,
				string.format("Disease on %s%s", dispelCache.whoDisease or "the group",
					dispelCache.disease > 1 and (" (+" .. (dispelCache.disease - 1) .. ")") or ""))
		end
	end

	-- 4a. Bossmod-timers (DBM/BigWigs): kontratotemets knapp glöder medan varningen gäller. Rutan visar
	-- BossMods själv, så förslaget är tyst här.
	if ns.BossMods and ns.BossMods.Wanted then
		for totem, reason in pairs(ns.BossMods:Wanted()) do add(totem, 70, reason, nil, "quiet") end
	end
	-- 4a. Dina egna påminnelser under en fight: samma sak, rutan visar FightReminders själv
	if ns.FightReminders and ns.FightReminders.Wanted then
		for totem, reason in pairs(ns.FightReminders:Wanted()) do add(totem, 70, reason, nil, "quiet") end
	end

	-- 4b. AoE: flera fiender nära dig i strid -> Magma Totem glöder (ingen ruta: det händer i varje pack).
	-- Lägst prio: ett eld-totem som behövs av ett annat skäl (Fire Resistance mot en boss) går före.
	local aoeCount = self:AoeCount()
	if aoeCount then
		add("Magma Totem", 1, aoeCount .. " enemies close — Magma Totem, then Fire Nova", nil, "quiet")
	end

	-- Ett förslag vars element redan hålls av ett minst lika viktigt förslag som står: inget att göra
	for totem, r in pairs(recs) do
		local el = ns.Spellbook:TotemElement(totem)
		if el and held[el] and held[el] >= r.prio then recs[totem] = nil end
	end

	-- Markera knappar (alla förslag glöder; "quiet" ger ingen varningsruta)
	local want = {}
	local top
	for totem, r in pairs(recs) do
		want[totem] = r.reason
		if r.kind ~= "quiet" and (not top or r.prio > top.prio) then top = r end
	end
	ns.Bars:Highlight(want)

	-- 5. Inga totems i strid (solo utanför instanser: tyst om soloQuiet)
	local noTotems
	local soloQuiet = cfg.soloQuiet and not ns.Alert:InGroupOrInstance()
	if cfg.noTotems and not soloQuiet and combatStart and now - combatStart > 8 and not ns.Totems:AnyStanding() then
		local rec = ns.Bars:LoadedIndex() or 1
		noTotems = ns.Bars:Situation(rec)
	end
	-- 6. Två eller fler av Call-setets totems nere (alla nere = "DROP TOTEMS!" ovan)
	local callDown
	if cfg.callMissing ~= false and not soloQuiet and not noTotems and combatStart and now - combatStart > 8 then
		callDown = self:CallDown()
	end
	if callDown then
		callDownSince = callDownSince or now
		if now - callDownSince < CALL_DOWN_WAIT then callDown = nil end
	else
		callDownSince = nil
	end

	-- Visa varning
	if cantAct then
		ns.Alert:Hide()
	elseif top then
		local el = ns.Spellbook:TotemElement(top.totem)
		local c = el and ns.ELEMENT_COLOR[el]
		local _, sit = ns.Bars:SituationFor(top.totem)
		local text = top.reason .. (sit and ("  ·  button: " .. sit.name) or "")
		ns.Alert:Show(top.totem, top.totem, top.totem:upper() .. "!", text, c, nil, top.kind == "critical" and "critical" or "advice")
		if lastTop ~= top.totem then ns.fire("ADVICE", top) end
	elseif noTotems then
		ns.Alert:Show("nototems", noTotems.totems and noTotems.totems[1], "DROP TOTEMS!",
			"No totems down — right-click \"" .. noTotems.name .. "\" for the full set.", { 0.4, 0.8, 1 })
	elseif callDown then
		local names = {}
		for _, t in ipairs(callDown.down) do table.insert(names, (t:gsub(" Totem$", ""))) end
		ns.Alert:Show("calldown", callDown.call, "CALL: " .. #callDown.down .. " TOTEMS DOWN",
			table.concat(names, ", ") .. " — right-click \"" .. callDown.sit.name .. "\" to drop the set again.", { 0.4, 0.8, 1 })
	else
		ns.Alert:Hide()
	end
	lastTop = top and top.totem

	-- 7. Flera fiender nära dig i strid (PvE): AoE-setet markeras grönt. Efter striden tar gruppens
	-- sammansättning över igen (nedan).
	local aoeIdx, aoeWhy
	if aoeCount and InCombatLockdown() and ns.Bars:Mode() == "PVE" then
		aoeIdx = ns.Bars:FindByName("AoE")
		aoeWhy = aoeCount .. " enemies close"
	end
	if aoeIdx then
		ns.Bars:Recommend(aoeIdx, aoeWhy)
		aoeMarked = true
	elseif aoeMarked then
		-- Packet är nere: tillbaka till det som gällde före (gruppens set, satt utanför strid)
		aoeMarked = false
		ns.Bars:Recommend(groupRec.idx, groupRec.why)
	end

	-- 6. Gruppsammansättning (grön markering, bara PvE och utanför strid)
	if cfg.groupComp and not InCombatLockdown() then
		local idx, why
		if ns.Bars:Mode() == "PVE" then
			local melee, caster, total = groupComposition()
			if total and total > 1 then
				if melee >= caster and melee > 0 then
					idx = ns.Bars:FindByName("Melee")
					why = melee .. " melee in the group"
				elseif caster > 0 then
					idx = ns.Bars:FindByName("Caster")
					why = caster .. " casters in the group"
				end
			end
		end
		groupRec.idx, groupRec.why = idx, why
		ns.Bars:Recommend(idx, why)
	elseif not cfg.groupComp then
		groupRec.idx, groupRec.why = nil, nil
		if not aoeIdx then ns.Bars:Recommend(nil) end
	end
	return recs
end

---------------------------------------------------------------------------------------------------
function AD:OnShamanLogin()
	self:RebuildLists()
	ns.on("NAME_PLATE_UNIT_ADDED", function(_, unit)
		if type(unit) == "string" and not ns.isSecret(unit) then plates[unit] = true end
	end)
	ns.on("NAME_PLATE_UNIT_REMOVED", function(_, unit)
		if type(unit) == "string" and not ns.isSecret(unit) then plates[unit] = nil end
	end)
	ns.on("UNIT_AURA", function(_, unit)
		if ns.isSecret(unit) or type(unit) ~= "string" then return end
		if unit == "player" or unit:find("^party") then
			dispelCache.dirty = true
		end
	end)
	ns.on("GROUP_ROSTER_UPDATE", function() dispelCache.dirty = true end)
	ns.listen("COMBAT_START", function() combatStart = GetTime() end)
	ns.listen("COMBAT_END", function()
		combatStart = nil
		dispelCache.dirty = true
	end)
	ns.every(0.4, "advisor", function() AD:Evaluate() end)
end
