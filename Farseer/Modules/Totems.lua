-- Aktiva totems: följer dina egna casts (alltid läsbara) och klientens totemslottar (när de inte är
-- secret). Visar en timer-bar med en knapp per element; högerklick tar bort totemet.

local _, ns = ...
local TO = ns.module("Totems")

local state = {}   -- [slot] = { name, start, dur }
local lastCast, destroyed = {}, {}   -- [slot] = GetTime() för egen cast / högerklick-borttagning
local lastRecall = -100
local lastZone = -100         -- laddningsskärm: klienten tar bort totems
local lastTotemicCall = -100   -- Totemic Call flyttar totems: PLAYER_TOTEM_UPDATE då betyder inte att de dog
local bar, buttons = nil, {}   -- timer-baren (byggs i BuildBar)

local function baseName(name)
	if type(name) ~= "string" then return nil end
	-- Klassiska klienter lägger till rank i romerska siffror: "Searing Totem VI". Tillbaka till engelska.
	return ns.canon((name:gsub("%s+[IVXL]+$", "")))
end
TO.baseName = baseName

local function defaultDur(name)
	local learned = ns.char and ns.char.learnedDur[name]
	if learned then return learned end
	local t = ns.TOTEMS[name]
	return t and t.dur or 60
end

local function setSlot(slot, name, start, dur)
	if not name then state[slot] = nil return end
	state[slot] = { name = name, start = start or GetTime(), dur = dur or defaultDur(name) }
end

-- Står det ett totem i slotten? GetTotemDuration ger ett objekt för en upptagen slot och nil för en tom,
-- och har ingen secret-regel (läsbart i strid). nil = går inte att avgöra.
-- Ett objekt som läsbart mäter noll räknas som tom slot (dokumentationen säger inte att nil är möjligt).
local function liveDuration(slot)
	if not GetTotemDuration then return nil, false end
	local ok, d = pcall(GetTotemDuration, slot)
	if not ok then return nil, false end
	if d == nil then return nil, true end
	if type(d) ~= "table" and type(d) ~= "userdata" then return nil, false end
	local zok, zero = pcall(function() return d:IsZero() end)
	if zok and not ns.isSecret(zero) and zero == true then return nil, true end
	return d, true
end
local function occupied(slot)
	local d, known = liveDuration(slot)
	if not known then return nil end
	return d ~= nil
end
TO.Occupied = occupied

-- Läs klientens slot. Returnerar true om läsningen gick (inte secret). Andra värdet: true när klienten
-- säger att ett totem står där men namnet inte går att läsa.
function TO:ReadSlot(slot)
	if not GetTotemInfo then return false end
	local ok, have, name, start, dur, _, _, sid = ns.getAll(GetTotemInfo, slot)
	if not ok or have == nil then
		-- Oläsbar slot: duration-objektet säger ändå om något står där
		return false, occupied(slot) == true
	end
	-- Tom slot bara när klienten säger det: ett totem vars namn inte går att läsa (secret) är inte borta
	if have == false then
		state[slot] = nil
		return true
	end
	-- Slottens spell-ID före namnet: precis efter en cast kan namnet fortfarande vara det förra totemets
	-- (ShamanForever_Totems.lua). Och står din egen nyss castade post där, behålls den.
	if type(sid) == "number" and sid > 0 then
		name = baseName(ns.get(C_Spell.GetSpellName, sid)) or name
	end
	name = baseName(name)
	if not name or name == "" then return false, have == true or occupied(slot) == true end
	local s = state[slot]
	if s and s.name ~= name and GetTime() - (lastCast[slot] or -100) < 1 then return true end
	if start and dur and dur > 0 then
		setSlot(slot, name, start, dur)
		if not InCombatLockdown() then ns.char.learnedDur[name] = math.floor(dur + 0.5) end
	elseif not state[slot] or state[slot].name ~= name then
		setSlot(slot, name)
	end
	return true
end

function TO:ReadAll()
	for slot = 1, 4 do self:ReadSlot(slot) end
end

local function expire()
	local now = GetTime()
	for slot, s in pairs(state) do
		if s.start + s.dur < now then state[slot] = nil end
	end
end

-- Är ett totem med det namnet ute? Returnerar slot eller nil.
function TO:Active(name)
	expire()
	for slot, s in pairs(state) do
		if s.name == name then return slot end
	end
	return nil
end

function TO:SlotTotem(slot)
	expire()
	local s = state[slot]
	return s and s.name or nil
end

function TO:Remaining(slot)
	local s = state[slot]
	if not s then return nil end
	return math.max(0, s.start + s.dur - GetTime())
end

function TO:Count()
	expire()
	local n = 0
	for _ in pairs(state) do n = n + 1 end
	return n
end

-- Står något i slotten? Ett känt totem, eller en slot som spelets duration-objekt säger är upptagen.
function TO:SlotStanding(slot)
	expire()
	return state[slot] ~= nil or occupied(slot) == true
end

-- Står något totem? Även ett vars namn inte går att läsa (t.ex. lagt med Call i strid): duration-objektet
-- säger att slotten är upptagen.
function TO:AnyStanding()
	if self:Count() > 0 then return true end
	for slot = 1, 4 do
		if occupied(slot) == true then return true end
	end
	return false
end

-- Sekunder till Tremor Totems nästa puls (pulsar direkt när den sätts, sedan var 4:e sekund)
function TO:TremorPulse(now)
	local slot = self:Active("Tremor Totem")
	if not slot then return nil end
	local p = ns.TREMOR_PULSE or 4
	local since = (now or GetTime()) - state[slot].start
	return p - (since % p)
end

---------------------------------------------------------------------------------------------------
-- Totemet dog i förtid (förstört, eller Grounding åt en spell)
---------------------------------------------------------------------------------------------------
local IMPORTANT = { ["Grounding Totem"] = true, ["Tremor Totem"] = true, ["Earthbind Totem"] = true,
	["Poison Cleansing Totem"] = true, ["Disease Cleansing Totem"] = true, ["Windfury Totem"] = true,
	["Mana Spring Totem"] = true, ["Healing Stream Totem"] = true, ["Strength of Earth Totem"] = true,
	["Grace of Air Totem"] = true, ["Stoneclaw Totem"] = false, ["Searing Totem"] = false, ["Magma Totem"] = false }
TO.IMPORTANT = IMPORTANT

function TO:CheckDeath(slot, prev)
	if not prev then return end
	local now = GetTime()
	if now - lastZone < 5 or ns.get(UnitOnTaxi, "player") == true then return end   -- laddningsskärm/taxi
	-- Först: står något i slotten? Går slotten att läsa och står det ett totem där är allt som det ska:
	-- samma totem, eller ett nytt av samma element som ersatte det (bara ditt eget totem kan stå i din
	-- slot). I strid avgör duration-objektet (läsbart även när resten är secret).
	local readable, standing = self:ReadSlot(slot)
	local occ = occupied(slot)
	if (readable and state[slot]) or standing or occ == true then return end
	-- Går ingenting att läsa strax efter din cast vet vi inte: då står posten från casten kvar
	local recent = now - (lastCast[slot] or -100) < 1.5 or now - lastTotemicCall < 1.5
	if occ == nil and not readable and recent then return end
	-- Totemet är borta: glöm det, även när ingen varning ska visas (varningen avstängd, du förstörde det
	-- själv, eller det dog inom 1,5 s efter casten). Annars står det kvar på baren hela striden, och
	-- rådgivaren och bossmod-varningen tror att det står.
	if state[slot] then
		state[slot] = nil
		self:UpdateBar()
		ns.fire("TOTEMS_CHANGED")
	end
	local cfg = ns.char.totemAlerts
	if not cfg or not cfg.death then return end
	if prev.start + prev.dur - now < 2 then return end                 -- gick ut av sig själv
	-- Du satte ett nytt (utom när slotten säkert är tom: då dog det nya direkt, t.ex. Grounding åt en spell)
	if occ ~= false and now - (lastCast[slot] or -100) < 1.5 then return end
	if now - lastRecall < 1.5 or now - lastTotemicCall < 1.5 or now - (destroyed[slot] or -100) < 1.5 then return end
	if ns.get(UnitIsDeadOrGhost, "player") == true then return end
	if not cfg.allTotems and IMPORTANT[prev.name] ~= true then return end
	local grounding = prev.name == "Grounding Totem"
	local el = ns.Spellbook:TotemElement(prev.name)
	ns.Alert:Flash("died-" .. prev.name, prev.name,
		grounding and "GROUNDING ATE A SPELL!" or (prev.name:upper() .. " DIED!"),
		grounding and "Drop a new Grounding Totem (15 s cooldown)." or "The totem was destroyed early — recast it.",
		el and ns.ELEMENT_COLOR[el] or { 1, 0.4, 0.3 }, 3)
	ns.fire("TOTEM_DIED", prev.name, slot)
end

---------------------------------------------------------------------------------------------------
-- Utom räckhåll: ett buff-totem står kvar men dess buff finns inte på dig
-- Totemet väntar tills buffen setts på dig en gång (annars kan ett fel buff-ID ge falsklarm), och
-- auror som spelet gör secret (i strid) räknas som okänt: då ändras ingenting.
---------------------------------------------------------------------------------------------------
local range = {}   -- [slot] = { name, start, seen, miss, out, warned }

-- Solo utanför instanser med soloQuiet: inga räckvidds-/utgångsvarningar (markeringarna på baren finns kvar)
local function soloQuiet()
	local adv = ns.char and ns.char.advisor
	return adv and adv.soloQuiet and not ns.Alert:InGroupOrInstance() or false
end
TO.SoloQuiet = soloQuiet

-- Får auror läsas just nu? (spelet gör dem secret i strid)
local function aurasReadable()
	return not (C_Secrets and C_Secrets.ShouldAurasBeSecret and ns.get(C_Secrets.ShouldAurasBeSecret) ~= false)
end

-- true = buffen är på enheten (standard: dig), false = inte, nil = går inte att läsa.
-- Med true följer buffens spell-ID (om det går att läsa).
function TO:BuffState(name, unit)
	unit = unit or "player"
	local b = ns.TOTEM_BUFFS[name]
	local U = C_UnitAuras
	if not b or not U then return nil end
	if not aurasReadable() then return nil end
	local checked = false
	-- Per spell-ID: spelarens egen funktion, för andra enheter GetUnitAuraBySpellID om klienten har den
	local byID = unit == "player" and U.GetPlayerAuraBySpellID or U.GetUnitAuraBySpellID
	if byID then
		for _, id in ipairs(b.ids) do
			local ok, a
			if unit == "player" then ok, a = pcall(byID, id) else ok, a = pcall(byID, unit, id) end
			if not ok or ns.isSecret(a) then return nil end
			checked = true
			if a ~= nil then return true, id end
		end
	end
	if U.GetAuraDataBySpellName then
		local loc = ns.get(C_Spell.GetSpellName, b.ids[1])
		local names = (type(loc) == "string" and loc ~= b.name) and { loc, b.name } or { b.name }
		for _, n in ipairs(names) do
			local ok, a = pcall(U.GetAuraDataBySpellName, unit, n, "HELPFUL")
			if not ok or ns.isSecret(a) then return nil end
			checked = true
			if a ~= nil then return true, ns.field(a, "spellId") end
		end
	end
	-- Ingen uppslagning gick att göra: okänt, inte "saknas"
	if not checked then return nil end
	return false
end

function TO:OutOfRange(slot) return range[slot] and range[slot].out or false end

-- Totemic Call eller lägga om? (som TotemWatch jämför.) names = totems som skulle läggas om; utan lista
-- räknas alla som står. Ger Totemic Calls kostnad, summan för att lägga om och antalet; nil = okänt.
function TO:CallVsRecast(names)
	local call = ns.Spellbook:Knows(ns.TOTEMIC_CALL) and ns.Bars:ManaCost(ns.TOTEMIC_CALL) or nil
	if not names then
		names = {}
		expire()
		for slot = 1, 4 do
			if state[slot] then table.insert(names, state[slot].name) end
		end
	end
	local recast = 0
	for _, name in ipairs(names) do
		local c = ns.Bars:ManaCost(name)
		if not c then return call, nil, #names end
		recast = recast + c
	end
	return call, recast, #names
end

-- En rad om vilket som är billigast, eller nil när kostnaderna inte går att läsa
function TO:CallAdvice(names)
	local call, recast, n = self:CallVsRecast(names)
	if not (call and recast) or n == 0 then return nil end
	local what = n == 1 and "recasting it" or ("recasting " .. n .. " totems")
	if recast < call then
		return string.format("Cheaper: %s (%d mana, Totemic Call %d).", what, recast, call), false
	end
	return string.format("Totemic Call costs %d mana, %s %d.", call, what, recast), true
end

function TO:AnyOutOfRange()
	for slot in pairs(range) do if range[slot].out then return true end end
	return false
end

---------------------------------------------------------------------------------------------------
-- Utom räckhåll i strid: där går buffarna inte att läsa, så spelet avgör själv (ns.AuraGate). Varje
-- bufftotem du kan får en grind på sin knapp i totembaren: ett rött "OOR" som bara syns medan buffen
-- saknas på dig. Addonet visar grinden för det totem som står i slotten; resten sköter spelet.
-- Bara totems vars buff har setts på dig förut (med det ID:t) får en grind, så ett okänt buff-ID ger
-- inga falsklarm. Grindarna byggs utanför strid.
---------------------------------------------------------------------------------------------------
local rangeGates = {}      -- [totemnamn] = { gate, sig, slot }
local rangeDirty = true    -- bygg (om) vid nästa tillfälle utanför strid
local rangeGateError       -- klienten kan inte: försök inte igen

local function rememberBuff(name, id)
	if type(id) ~= "number" then return end
	local seen = ns.char.totemBuffSeen
	if type(seen) ~= "table" then seen = {}; ns.char.totemBuffSeen = seen end
	local t = seen[name]
	if type(t) ~= "table" then t = {}; seen[name] = t end
	if not t[id] then
		t[id] = true
		rangeDirty = true
	end
end

-- Buff-ID:n för grinden: tabellens och de som setts. nil = buffen har aldrig setts på dig.
local function gateIDs(name)
	local seen = ns.char.totemBuffSeen and ns.char.totemBuffSeen[name]
	if type(seen) ~= "table" then return nil end
	local set, any = {}, false
	for id in pairs(seen) do
		if type(id) == "number" then set[id] = true; any = true end
	end
	if not any then return nil end
	for _, id in ipairs(ns.TOTEM_BUFFS[name].ids) do set[id] = true end
	local list = {}
	for id in pairs(set) do table.insert(list, id) end
	table.sort(list)
	return list
end

local function drawRangeMark(visual)
	local red = visual:CreateTexture(nil, "ARTWORK")
	red:SetPoint("TOPLEFT", 1, -1)
	red:SetPoint("BOTTOMRIGHT", -1, 1)
	red:SetColorTexture(1, 0, 0, 0.35)
	local fs = visual:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	fs:SetPoint("CENTER", visual, "CENTER", 0, 0)
	if not ns.Theme.Classic() then pcall(fs.SetFontObject, fs, ns.Theme.Font("FarseerFontLabel")) end
	fs:SetTextColor(1, 0.3, 0.3)
	fs:SetText("OOR")
end

function TO:SetupRangeGates()
	local AG = ns.AuraGate
	if not (bar and AG) or rangeGateError then return false end
	if AG.Locked() then return false end
	rangeDirty = false
	local size = ns.char.bars.totems.size or 34
	local scale = ns.get(bar.GetScale, bar)
	if type(scale) ~= "number" or scale <= 0 then scale = 1 end
	local want = {}
	if ns.char.totemAlerts.range then
		for name in pairs(ns.TOTEM_BUFFS) do
			local ids = ns.Spellbook:Knows(name) and gateIDs(name)
			local el = ids and ns.Spellbook:TotemElement(name)
			local slot = el and ns.SLOT[el]
			if slot and buttons[slot] then
				want[name] = { ids = ids, slot = slot, sig = table.concat(ids, ",") .. ":" .. size .. ":" .. scale }
			end
		end
	end
	for name, g in pairs(rangeGates) do
		if not want[name] or want[name].sig ~= g.sig then
			g.gate:Drop()
			rangeGates[name] = nil
		end
	end
	for name, w in pairs(want) do
		if not rangeGates[name] then
			local b = buttons[w.slot]
			local gate, err = AG.New({
				unit = "player", filter = "HELPFUL", ids = w.ids, active = false,
				width = size, height = size, scale = scale,
				strata = ns.get(bar.GetFrameStrata, bar), level = (ns.get(b.GetFrameLevel, b) or 1) + 10,
				place = function(host) host:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0) end,
			})
			if gate then
				drawRangeMark(gate.visual)
				rangeGates[name] = { gate = gate, sig = w.sig, slot = w.slot }
			elseif err == "locked" then
				rangeDirty = true
				break
			else
				rangeGateError = err
				break
			end
		end
	end
	return true
end

-- Visa grinden för det totem som står i slotten, när buffen inte går att läsa (annars sköter
-- CheckRange markeringen själv)
function TO:UpdateRangeGates(now)
	if next(rangeGates) == nil then return end
	local on = ns.char.totemAlerts.range and bar and bar:IsShown()
	for name, g in pairs(rangeGates) do
		local s = state[g.slot]
		local show = on and s and s.name == name and now - s.start >= 3 and self:BuffState(name) == nil
		g.gate:SetShown(show)
	end
end

function TO:RangeGate(name) return rangeGates[name] and rangeGates[name].gate or nil end
function TO:RangeGatesDirty() rangeDirty = true end
function TO:ResetRangeGates()
	if InCombatLockdown() then return false end
	for name, g in pairs(rangeGates) do
		g.gate:Drop()
		rangeGates[name] = nil
	end
	rangeGateError = nil
	rangeDirty = true
	return true
end
function TO:RangeGateState()
	if not ns.char.totemAlerts.range then return "off" end
	if rangeGateError then return "unavailable: " .. tostring(rangeGateError) end
	local n = 0
	for _ in pairs(rangeGates) do n = n + 1 end
	if n == 0 then return "no totem buff seen on you yet (stand by a buff totem out of combat once)" end
	return n .. " totem buff(s) watched by the game"
end

function TO:CheckRange()
	local cfg = ns.char.totemAlerts
	local now = GetTime()
	expire()
	for slot = 1, 4 do
		local s = state[slot]
		local r = range[slot]
		if not s or not ns.TOTEM_BUFFS[s.name] or not cfg.range then
			range[slot] = nil
		else
			if not r or r.name ~= s.name or math.abs(r.start - s.start) > 1 then
				r = { name = s.name, start = s.start, seen = false, miss = 0, out = false }
				range[slot] = r
			end
			-- Efter Totemic Call kommer buffen först vid nästa puls: samma respit som för ett nytt totem
			if now - s.start >= 3 and now >= (r.grace or 0) then
				local st, buffID = self:BuffState(s.name)
				if st == true then
					r.seen, r.miss, r.out = true, 0, false
					rememberBuff(s.name, buffID)
				elseif st == false and r.seen then
					r.miss = r.miss + 1
					if r.miss >= 2 and not r.out then
						r.out = true
						if cfg.rangeAlert and not r.warned then
							r.warned = true
							local el = ns.Spellbook:TotemElement(s.name)
							local call = ns.Spellbook:Knows(ns.TOTEMIC_CALL)
							-- Totemic Call eller lägga om: det som är utom räckhåll (det här och de som redan är det)
							local far = { s.name }
							for other = 1, 4 do
								if other ~= slot and range[other] and range[other].out and state[other] then table.insert(far, state[other].name) end
							end
							local advice, callWins = self:CallAdvice(far)
							local how = "Move closer or recast it."
							if call and callWins == false then
								how = "Recast it or move closer."
							elseif call then
								how = "Press Totemic Call (moves your totems " .. self:CallWhere() .. ") or move closer."
							end
							if call and advice then how = how .. " " .. advice end
							if not soloQuiet() then ns.Alert:Flash("range-" .. slot, (call and callWins ~= false) and ns.TOTEMIC_CALL or s.name, "OUT OF TOTEM RANGE",
								s.name .. " isn't reaching you. " .. how,
								el and ns.ELEMENT_COLOR[el] or { 1, 0.5, 0.2 }, 3) end
							ns.fire("TOTEM_OUT_OF_RANGE", s.name, slot)
						end
					end
				end
			end
		end
	end
	self:UpdateRangeMarks()
	if rangeDirty then self:SetupRangeGates() end
	self:UpdateRangeGates(now)
end

---------------------------------------------------------------------------------------------------
-- Totems som snart går ut: en varning per totem (per cast), totems som går ut samtidigt i samma ruta
---------------------------------------------------------------------------------------------------
local expWarned = {}   -- [slot] = start för totemet som redan varnats
local EXPIRE_GROUP = 5 -- totems som går ut inom så här många sekunder efter tröskeln tas med i samma varning

function TO:CheckExpiry(now)
	local cfg = ns.char.totemAlerts
	if not cfg or not cfg.expire then return nil end
	now = now or GetTime()
	expire()
	if ns.get(UnitIsDeadOrGhost, "player") == true or ns.get(UnitOnTaxi, "player") == true then return nil end
	local sec = tonumber(cfg.expireSec) or 20
	local function eligible(slot, s)
		if expWarned[slot] and math.abs(expWarned[slot] - s.start) < 1 then return false end
		if cfg.expireLongOnly ~= false and s.dur < 60 then return false end
		-- Totemet når dig inte ändå (OOR): ingen utgångsvarning för det
		if range[slot] and range[slot].out then return false end
		return true
	end
	local trigger = false
	for slot, s in pairs(state) do
		local left = s.start + s.dur - now
		if left > 0 and left <= sec and eligible(slot, s) then trigger = true end
	end
	if not trigger then return nil end
	local list = {}
	for slot = 1, 4 do
		local s = state[slot]
		local left = s and s.start + s.dur - now
		if s and left > 0 and left <= sec + EXPIRE_GROUP and eligible(slot, s) then
			expWarned[slot] = s.start
			table.insert(list, { name = s.name, slot = slot, remaining = left })
		end
	end
	table.sort(list, function(a, b) return a.remaining < b.remaining end)
	local names = {}
	for i, e in ipairs(list) do names[i] = e.name end
	local secs = math.max(1, math.ceil(list[1].remaining))
	local title = #list == 1 and string.format("TOTEM EXPIRES IN %ds", secs) or string.format("TOTEMS EXPIRE IN %ds", secs)
	local hint = (ns.Bars and ns.Bars.CallSpell and ns.Bars:CallSpell()) and "Right-click a situation to re-drop the set"
		or "Recast them before they run out"
	if ns.Spellbook:Knows(ns.TOTEMIC_CALL) then hint = hint .. " (Totemic Call doesn't refresh the timer)" end
	local el = ns.Spellbook:TotemElement(list[1].name)
	if not soloQuiet() then
		ns.Alert:Flash("expire", list[1].name, title, table.concat(names, ", ") .. ". " .. hint .. ".",
			el and ns.ELEMENT_COLOR[el] or { 1, 0.82, 0 }, 3)
	end
	ns.fire("TOTEMS_EXPIRING", list)
	return list
end

---------------------------------------------------------------------------------------------------
-- Gruppens täckning (utanför strid): vilka i gruppen saknar buffen från dina buff-totems
-- Bara medlemmar som finns, är online, lever och är inom räckhåll (UnitInRange, ~40 m) räknas; allt som
-- inte går att läsa hoppas över. Ett totem rapporteras bara om dess buff setts på någon (dig eller
-- gruppen), så ett okänt buff-ID inte ger falsklarm.
---------------------------------------------------------------------------------------------------
local coverage, coverageCount = nil, 0
local coverageAt = -100

local function memberOK(u)
	if ns.get(UnitExists, u) ~= true then return false end
	if ns.get(UnitIsConnected, u) == false then return false end
	if ns.get(UnitIsDeadOrGhost, u) ~= false then return false end
	-- UnitInRange är alltid secret i Forever (SecretReturns i API-dokumentationen): då mäts avståndet med
	-- Healing Wave (40 m, C_Spell.IsSpellInRange är aldrig secret), samma avstånd som UnitInRange
	local ok, inRange, checked = ns.getAll(UnitInRange, u)
	if ok and inRange ~= nil then
		return inRange == true and checked ~= false
	end
	local hw = C_Spell and C_Spell.IsSpellInRange and ns.get(C_Spell.IsSpellInRange, ns.L("Healing Wave"), u)
	return hw == true or hw == 1
end
TO.MemberOK = memberOK

-- Lista med { totem, slot, missing = { namn } } (bara totems där någon saknar buffen), {} om alla har
-- den, nil om det inte går att avgöra (i strid, secret auror, avstängt)
function TO:PartyCoverage()
	local cfg = ns.char.totemAlerts
	if not cfg or not cfg.party or InCombatLockdown() or not aurasReadable() then return nil end
	expire()
	local units = {}
	for i = 1, 4 do
		local u = "party" .. i
		if memberOK(u) then table.insert(units, u) end
	end
	local out = {}
	if #units == 0 then return out end
	local now = GetTime()
	for slot = 1, 4 do
		local s = state[slot]
		-- Nysatt totem: buffen kommer vid första pulsen
		if s and ns.TOTEM_BUFFS[s.name] and now - s.start >= 3 then
			local r = range[slot]
			local verified = (r and r.name == s.name and math.abs(r.start - s.start) <= 1 and r.seen)
				or self:BuffState(s.name) == true
			local missing = {}
			for _, u in ipairs(units) do
				local st = self:BuffState(s.name, u)
				if st == true then
					verified = true
				elseif st == false then
					table.insert(missing, ns.get(UnitName, u) or u)
				end
			end
			if verified and #missing > 0 then table.insert(out, { totem = s.name, slot = slot, missing = missing }) end
		end
	end
	return out
end

function TO:Coverage() return coverage end
function TO:CoverageCount() return coverageCount end

-- off = true: töm (striden börjar; PLAYER_REGEN_DISABLED kommer innan InCombatLockdown blir sant)
function TO:UpdateCoverage(off)
	coverageAt = GetTime()
	local list = not off and self:PartyCoverage() or nil
	coverage = list
	local n = 0
	for _, c in ipairs(list or {}) do n = n + #c.missing end
	coverageCount = n
	if bar and bar.cover then
		bar.cover.text:SetText(n == 1 and "1 missing buff" or (n .. " missing buffs"))
		bar.cover:SetShown(n > 0)
	end
	self:UpdateRangeMarks()
	return list
end

local function coverageTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
	GameTooltip:SetText("Missing totem buffs")
	for _, c in ipairs(coverage or {}) do
		GameTooltip:AddLine(c.totem .. ": " .. table.concat(c.missing, ", "), 1, 1, 1, true)
	end
	GameTooltip:AddLine("Party members within ~40 yd who don't have the buff (totems reach 20-30 yd). Out of combat only.",
		0.6, 0.8, 1, true)
	GameTooltip:Show()
end

-- Ordningen knapparna RITAS i på Blizzards multicast-bar (Earth, Fire, Water, Air). Bara för visning:
-- actionslotten är alltid sidan + totemslotten (Blizzard_ActionBar/Shared/MultiCastActionBarFrame.lua:
-- "actionId = pageOffset + slot"; ShamanForever gör likadant och är testat i klienten).
local WRATH_ORDER = { 2, 1, 3, 4 }
function TO:SlotOrder()
	-- Shamanens egen ordning först (den allmänna kan vara 1,2,3,4); bara en riktig permutation av 1-4 godtas
	for _, name in ipairs({ "SHAMAN_TOTEM_PRIORITIES", "TOTEM_PRIORITIES" }) do
		local p = rawget(_G, name)
		if type(p) == "table" and #p == 4 then
			local seen, ok = {}, true
			for i = 1, 4 do
				local v = p[i]
				if type(v) ~= "number" or v < 1 or v > 4 or seen[v] then ok = false break end
				seen[v] = true
			end
			if ok then return p end
		end
	end
	return WRATH_ORDER
end

-- Plats (1-4) i multicast-setet för en totemslot: samma som slotten (se ovan)
function TO:SlotOffset(slot)
	return slot
end

-- Multicast-actionslotten för Call-set (1-3) och totemslot (1-4)
function TO:MultiCastAction(set, slot)
	local bar = C_ActionBar and ns.get(C_ActionBar.GetMultiCastBarIndex)
	if type(bar) ~= "number" then bar = 12 end
	return (bar - 1) * 12 + (set - 1) * 4 + self:SlotOffset(slot)
end

-- Vad Call-setet innehåller just nu: [slot] = totemnamn
function TO:CallSetContents(set)
	local out = {}
	for slot = 1, 4 do
		local ok, kind, id = ns.getAll(GetActionInfo, self:MultiCastAction(set, slot))
		if ok and kind == "spell" and type(id) == "number" then
			out[slot] = baseName(ns.get(C_Spell.GetSpellName, id))
		end
	end
	return out
end

---------------------------------------------------------------------------------------------------
-- Egna casts
---------------------------------------------------------------------------------------------------
local totemCastAt = {}   -- [totem] = när det senast lades (cooldown-totems som Call inte kan lägga om)
local function onCast(spellID)
	if type(spellID) ~= "number" or ns.isSecret(spellID) then return end
	local name = baseName(ns.get(C_Spell.GetSpellName, spellID))
	if not name then return end
	local now = GetTime()
	-- changed = casten rör totems. Alla andra casts (Lightning Bolt, heals ...) ritar inte om baren och
	-- skickar inget TOTEMS_CHANGED: lyssnarna läser då gruppens buffar och tömmer cachar i onödan.
	local changed = false
	if name == ns.RECALL then
		wipe(state)
		lastRecall = now
		changed = true
	elseif name == ns.TOTEMIC_CALL then
		-- Totemen flyttas till dig: räckvidden börjar om (buffen kommer vid nästa puls)
		lastTotemicCall = now
		for _, r in pairs(range) do r.out, r.miss, r.warned, r.grace = false, 0, false, now + 3 end
		changed = true
	elseif ns.Spellbook:IsTotem(name) then
		local el = ns.Spellbook:TotemElement(name)
		if el then
			setSlot(ns.SLOT[el], name)
			lastCast[ns.SLOT[el]] = now
			totemCastAt[name] = now
			changed = true
		end
	else
		for set, call in ipairs(ns.CALLS) do
			if name == call then
				-- Call ersätter totems i alla slottar: inga "DIED!" för dem, även om setet inte gick att läsa
				for slot = 1, 4 do lastCast[slot] = now end
				for slot, totem in pairs(TO:CallSetContents(set)) do
					-- Ett totem med egen cooldown (Earthbind, Grounding, Stoneclaw) som fortfarande har den
					-- läggs inte av Call: det som står där behåller sin tid, och inget påhittat totem ritas
					local cd = ns.COOLDOWN_TOTEMS and ns.COOLDOWN_TOTEMS[totem]
					if not (cd and now - (totemCastAt[totem] or -100) < cd) then
						setSlot(slot, totem)
						totemCastAt[totem] = now
					end
				end
				changed = true
			end
		end
	end
	ns.fire("PLAYER_CAST", name, spellID)
	if not changed then return end
	TO:UpdateBar()
	ns.fire("TOTEMS_CHANGED")
end

local castFrame = CreateFrame("Frame")
castFrame:SetScript("OnEvent", function(_, event, unit, _, spellID)
	if event == "UNIT_SPELLCAST_SUCCEEDED" and not ns.isSecret(unit) and unit == "player" then
		local ok, err = pcall(onCast, spellID)
		if not ok then ns.report(err) end
	end
end)

---------------------------------------------------------------------------------------------------
-- Timer-bar
---------------------------------------------------------------------------------------------------
local function fmtTime(s)
	if s >= 60 then return string.format("%d:%02d", math.floor(s / 60), math.floor(s % 60)) end
	return string.format("%d", math.floor(s + 0.5))
end

function TO:BuildBar()
	local cfg = ns.char.bars.totems
	bar = CreateFrame("Frame", "FarseerTotemBar", UIParent)
	local size = cfg.size or 34
	bar:SetSize(size * 4 + 3 * 3, size)
	ns.placeFrame(bar, cfg)
	ns.makeMovable(bar, cfg, "Farseer: totem timers")
	for i, el in ipairs(ns.ELEMENTS) do
		local slot = ns.SLOT[el]
		local b = CreateFrame("Button", "FarseerTotem" .. el, bar, "SecureActionButtonTemplate")
		b:SetSize(size, size)
		b:SetPoint("LEFT", bar, "LEFT", (i - 1) * (size + 3), 0)
		b:RegisterForClicks("AnyUp", "AnyDown")
		b:SetAttribute("*type2", "destroytotem")
		b:SetAttribute("totem-slot", slot)
		local c = ns.ELEMENT_COLOR[el]
		b.bg = b:CreateTexture(nil, "BACKGROUND")
		b.bg:SetAllPoints()
		b.bg:SetColorTexture(c[1] * 0.3, c[2] * 0.3, c[3] * 0.3, 0.8)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetPoint("TOPLEFT", 1, -1)
		b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
		b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		b.edge = b:CreateTexture(nil, "BORDER")
		b.edge:SetAllPoints()
		b.edge:SetColorTexture(c[1], c[2], c[3], 0.9)
		b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
		b.cd:SetAllPoints(b.icon)
		b.cd:SetDrawEdge(false)
		pcall(b.cd.SetHideCountdownNumbers, b.cd, true)
		b.time = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
		b.time:SetPoint("BOTTOM", b, "BOTTOM", 0, 2)
		b.slot, b.el = slot, el
		b.pulse = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		b.pulse:SetPoint("TOP", b, "TOP", 0, -2)
		b:SetScript("PreClick", function(self, button)
			if button == "RightButton" then destroyed[self.slot] = GetTime() end
		end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			local name = TO:SlotTotem(self.slot)
			if not (GameTooltip.SetTotem and pcall(GameTooltip.SetTotem, GameTooltip, self.slot)) or not name then
				GameTooltip:SetText(ns.ELEMENT_NAME[self.el] .. " totem")
				GameTooltip:AddLine(name or "No totem out", 1, 1, 1)
			end
			GameTooltip:AddLine("Right-click: destroy the totem", 0.6, 0.8, 1)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		b.range = b:CreateTexture(nil, "OVERLAY")
		b.range:SetAllPoints(b.icon)
		b.range:SetColorTexture(1, 0, 0, 0.35)
		b.range:Hide()
		b.rangeText = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		b.rangeText:SetPoint("CENTER", b, "CENTER", 0, 0)
		-- 1 px elementfärg (b.edge bakom ikonen) + svart ram utanför
		if not ns.Theme.Classic() then
			ns.Theme.Border(b, { 0, 0, 0, 1 }, "OVERLAY", 1)
			pcall(b.time.SetFontObject, b.time, ns.Theme.Font("FarseerFontTimer"))
			pcall(b.pulse.SetFontObject, b.pulse, ns.Theme.Font("FarseerFontLabel"))
			pcall(b.rangeText.SetFontObject, b.rangeText, ns.Theme.Font("FarseerFontLabel"))
			pcall(b.cd.SetSwipeColor, b.cd, 0, 0, 0, 0.7)
		end
		-- Färgen efter typsnittet (SetFontObject återställer färgen)
		b.rangeText:SetTextColor(1, 0.3, 0.3)
		-- Timertexten ovanför cooldown-svepet
		ns.Theme.LiftText(b, b.cd, { "time", "pulse", "rangeText" })
		buttons[slot] = b
	end
	-- Totemic Call (flytta totems till dig), högerklick Totemic Recall
	local cb = CreateFrame("Button", "FarseerTotemicCall", bar, "SecureActionButtonTemplate")
	cb:SetSize(size, size)
	cb:SetPoint("LEFT", bar, "LEFT", 4 * (size + 3) + 4, 0)
	cb:RegisterForClicks("AnyUp", "AnyDown")
	cb.icon = cb:CreateTexture(nil, "ARTWORK")
	cb.icon:SetAllPoints()
	cb.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	cb.glow = ns.addGlow(cb, 1, 0.3, 0.3)
	ns.Theme.SkinIcon(cb)
	cb:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Totemic Call")
		GameTooltip:AddLine("Click: move your active totems " .. TO:CallWhere() .. ". Glows when one of your totems isn't reaching you.",
			1, 1, 1, true)
		GameTooltip:AddLine("Right-click: Totemic Recall (pick them up)", 0.6, 0.8, 1)
		local advice = TO:CallAdvice()
		if advice then GameTooltip:AddLine(advice, 1, 0.82, 0, true) end
		GameTooltip:Show()
	end)
	cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
	cb:Hide()
	self.callButton = cb
	_G["BINDING_NAME_CLICK FarseerTotemicCall:LeftButton"] = "Totemic Call"
	_G["BINDING_NAME_CLICK FarseerTotemicCall:RightButton"] = "Totemic Recall"
	-- "2 missing buffs" under baren (vanlig ram, får visas/döljas i strid); håll musen över för namnen
	local cover = CreateFrame("Frame", nil, bar)
	cover:SetSize(140, 14)
	cover:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -2)
	cover.text = cover:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	cover.text:SetPoint("LEFT", cover, "LEFT", 0, 0)
	cover.text:SetTextColor(1, 0.6, 0.2)
	cover:EnableMouse(true)
	cover:SetScript("OnEnter", coverageTooltip)
	cover:SetScript("OnLeave", function() GameTooltip:Hide() end)
	cover:Hide()
	bar.cover = cover
	bar:SetShown(cfg.show)
	self:ApplyCallButton()
	-- Timertext uppdateras ofta, ikoner/cooldown bara vid ändringar
	ns.every(0.25, "totem-timers", function() TO:UpdateTimes() end)
	ns.every(1, "totem-checks", function()
		local ok, err = pcall(TO.CheckRange, TO)
		if not ok then ns.report(err) end
		ok, err = pcall(TO.CheckExpiry, TO)
		if not ok then ns.report(err) end
		-- Gruppens buffar: var 2:a sekund
		if GetTime() - coverageAt >= 2 then
			ok, err = pcall(TO.UpdateCoverage, TO)
			if not ok then ns.report(err) end
		end
	end)
end

-- Totemic Call riktas mot en plats inom 30 yd (Methods Forever-guider castar den med [@cursor]): utan mål
-- ger den ett sikte som måste klickas ut. [@player] lägger totemen vid dig på ett tryck, [@cursor] under
-- muspekaren, och "aim" behåller siktet. Ger målet för makron ("@player", "@cursor" eller nil).
function TO:CallTarget()
	local at = ns.char.totemAlerts.callAt
	if at == "cursor" then return "@cursor" end
	if at == "aim" then return nil end
	return "@player"
end
function TO:CallMacro()
	local t = self:CallTarget()
	return "/cast " .. (t and ("[" .. t .. "] ") or "") .. ns.L(ns.TOTEMIC_CALL)
end
function TO:CallWhere()
	local t = self:CallTarget()
	return t == "@cursor" and "to the mouse cursor" or t == "@player" and "to you" or "to where you click"
end

-- Totemic Call-knappen: spells och synlighet (skyddad knapp: bara utanför strid)
function TO:ApplyCallButton()
	local cb = self.callButton
	if not cb then return end
	ns.afterCombat("totemic-call", function()
		local show = ns.char.totemAlerts.callButton and ns.Spellbook:Knows(ns.TOTEMIC_CALL)
		-- Makro i stället för spell: bara så går målet (@player/@cursor) att ange
		cb:SetAttribute("type1", show and "macro" or nil)
		cb:SetAttribute("macrotext1", show and TO:CallMacro() or nil)
		cb:SetAttribute("spell1", nil)
		local recall = ns.Spellbook:Knows(ns.RECALL)
		cb:SetAttribute("type2", recall and "spell" or nil)
		cb:SetAttribute("spell2", recall and ns.L(ns.RECALL) or nil)
		cb.icon:SetTexture(ns.spellIcon(ns.TOTEMIC_CALL))
		cb:SetShown(show and true or false)
		local size = ns.char.bars.totems.size or 34
		bar:SetSize(size * 4 + 3 * 3 + (show and (size + 4) or 0), size)
	end)
end

function TO:UpdateRangeMarks()
	if not bar then return end
	for slot, b in pairs(buttons) do
		local out = self:OutOfRange(slot)
		b.range:SetShown(out)
		b.rangeText:SetText(out and "OOR" or "")
	end
	-- Totemic Call lyser bara när ett totem inte når dig. Gruppens täckning tänder den inte: UnitInRange
	-- (~40 m) är längre än totemens räckvidd (20-30 m) och Totemic Call hjälper inte någon långt bort.
	if self.callButton then
		if self:AnyOutOfRange() then self.callButton.glow:On() else self.callButton.glow:Off() end
	end
end

function TO:UpdateTimes()
	if not bar then return end
	expire()
	local now = GetTime()
	local pulseOn = ns.char.totemAlerts == nil or ns.char.totemAlerts.tremorPulse ~= false
	for slot, b in pairs(buttons) do
		local r = self:Remaining(slot)
		b.time:SetText(r and fmtTime(r) or "")
		-- Vit > 30 s, gul 11-30 s, röd 10 s och mindre; de sista 5 sekunderna blinkar den
		if r and r <= 10 then
			if r <= 5 and math.floor(now * 4) % 2 == 0 then
				b.time:SetTextColor(1, 0.85, 0.85)
			else
				b.time:SetTextColor(1, 0.2, 0.2)
			end
		elseif r and r <= 30 then
			b.time:SetTextColor(1, 0.85, 0.2)
		else
			b.time:SetTextColor(1, 1, 1)
		end
		local s = state[slot]
		if pulseOn and s and s.name == "Tremor Totem" then
			b.pulse:SetText(string.format("|cffffd100%.1f|r", self:TremorPulse(now)))
		else
			b.pulse:SetText("")
		end
	end
end

function TO:UpdateBar()
	if not bar then return end
	expire()
	for slot, b in pairs(buttons) do
		local s = state[slot]
		local d = liveDuration(slot)
		if not s and d and b.cd.SetCooldownFromDurationObject then
			-- Ett totem vi inte vet namnet på (t.ex. lagt med Call i strid): spelets ikon och nedräkning,
			-- båda tar emot secret värden (ikonen jämförs aldrig: den kan vara secret)
			local okI, _, _, _, _, icon = pcall(GetTotemInfo, slot)
			local drawn = false
			if okI and (ns.isSecret(icon) or type(icon) == "number" or type(icon) == "string") then
				drawn = pcall(b.icon.SetTexture, b.icon, icon)
			end
			if not drawn then b.icon:SetTexture(nil) end
			b.icon:SetDesaturated(false)
			b:SetAlpha(1)
			pcall(b.cd.SetCooldownFromDurationObject, b.cd, d)
			pcall(b.cd.SetHideCountdownNumbers, b.cd, false)
		elseif s then
			pcall(b.cd.SetHideCountdownNumbers, b.cd, true)
			b.icon:SetTexture(ns.spellIcon(s.name))
			b.icon:SetDesaturated(false)
			b:SetAlpha(1)
			local done = false
			if d and b.cd.SetCooldownFromDurationObject then
				done = pcall(b.cd.SetCooldownFromDurationObject, b.cd, d)
			end
			if not done then pcall(b.cd.SetCooldown, b.cd, s.start, s.dur) end
		else
			b.icon:SetTexture(nil)
			b:SetAlpha(0.35)
			pcall(b.cd.Clear, b.cd)
		end
	end
	self:UpdateTimes()
end

---------------------------------------------------------------------------------------------------
function TO:OnShamanLogin()
	self:ReadAll()
	self:BuildBar()
	self:UpdateBar()
	castFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
	ns.on("PLAYER_TOTEM_UPDATE", function(_, slot)
		if type(slot) == "number" and not ns.isSecret(slot) then
			local prev = state[slot] and ns.copy(state[slot])
			TO:ReadSlot(slot)
			-- Kolla strax efteråt: castens händelse kan komma efter slot-uppdateringen
			if prev then C_Timer.After(0.25, function() TO:CheckDeath(slot, prev) end) end
		else
			TO:ReadAll()
		end
		TO:UpdateBar()
		ns.fire("TOTEMS_CHANGED")
	end)
	ns.on("PLAYER_LEAVING_WORLD", function() lastZone = GetTime() end)
	-- I strid går buffarna inte att läsa, så en "utom räckhåll"-markering från före pullen skulle stå kvar hela
	-- striden (och hålla tillbaka utgångsvarningen). Spelets egna grindar tar över markeringen i strid.
	ns.listen("COMBAT_START", function()
		for _, r in pairs(range) do r.out, r.miss = false, 0 end
		TO:UpdateRangeMarks()
	end)
	ns.on("PLAYER_ENTERING_WORLD", function()
		lastZone = GetTime()
		TO:ReadAll()
		TO:UpdateBar()
	end)
	ns.on("PLAYER_DEAD", function()
		wipe(state)
		TO:UpdateBar()
		ns.fire("TOTEMS_CHANGED")
	end)
	ns.listen("COMBAT_END", function()
		TO:ReadAll()
		TO:UpdateBar()
	end)
	ns.listen("BARS_LAYOUT", function()
		ns.afterCombat("totembar-layout", function()
			local cfg = ns.char.bars.totems
			-- Knapparna följer storleken på Frames-fliken (förut växte bara ramen, knapparna först efter /reload)
			local size = cfg.size or 34
			for i, el in ipairs(ns.ELEMENTS) do
				local b = buttons[ns.SLOT[el]]
				if b then
					b:SetSize(size, size)
					b:ClearAllPoints()
					b:SetPoint("LEFT", bar, "LEFT", (i - 1) * (size + 3), 0)
				end
			end
			local cb = TO.callButton
			if cb then
				cb:SetSize(size, size)
				cb:ClearAllPoints()
				cb:SetPoint("LEFT", bar, "LEFT", 4 * (size + 3) + 4, 0)
			end
			ns.placeFrame(bar, cfg)
			bar:SetShown(cfg.show)
			rangeDirty = true
		end)
		TO:ApplyCallButton()
	end)
	ns.listen("SPELLS_CHANGED", function() TO:ApplyCallButton(); rangeDirty = true end)
	-- Täckningen gäller bara utanför strid: töm direkt när striden börjar
	ns.listen("COMBAT_START", function() TO:UpdateCoverage(true) end)
	ns.listen("TOTEMS_CHANGED", function() TO:UpdateCoverage() end)
	ns.on("GROUP_ROSTER_UPDATE", function() TO:UpdateCoverage() end)
end

function TO:SetShown(show)
	ns.char.bars.totems.show = show
	ns.afterCombat("totembar-show", function() if bar then bar:SetShown(show) end end)
end
