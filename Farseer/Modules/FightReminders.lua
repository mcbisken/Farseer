-- Egna påminnelser under en fight: en varning vid en fast tid i striden (Tremor Totem 0:45 in på
-- Magmadar) eller när bossen castar något (fear). Listan är din egen, gäller hela kontot
-- (ns.db.fightReminders) och redigeras på fliken Fight reminders.
--
-- Tiden räknas från ENCOUNTER_START (som bossmods gör), annars från att du går in i strid. Klockan är
-- addonets egen, så den går även i strid.
-- En cast kan ses på två sätt (combat-loggen är stängd för addons):
--   1. en DBM/BigWigs-timer vars text matchar: varningen kommer `lead` sekunder innan baren tar slut
--      (Modules/BossMods.lua frågar MatchCast och anropar TimerDue)
--   2. bossen (boss1-5, target, focus) börjar casta och spelet låter oss läsa castens namn eller ID
-- Bossen känns igen på encounterns namn, bossmoddens modulnamn eller namnet på boss1-5/target.

local _, ns = ...
local FR = ns.module("FightReminders")

local CLOCK = "Interface\\Icons\\INV_Misc_PocketWatch_01"
local LATE = 1.5          -- så sent får en tidpunkt upptäckas och ändå visas
local SHOW = 4            -- så länge står varningen kvar
local GLOW_AFTER = 6      -- så länge glöder totemets knapp efter varningen
local MIN_EVERY = 5       -- tätaste upprepningen
local MAX_TIME = 3600
local MAX_SEEN = 30
local IDLE_END = 10       -- en fight utan encounter och utan strid är slut efter så här länge
local BOSS_UNITS = { "boss1", "boss2", "boss3", "boss4", "boss5" }
local CAST_UNITS = { "boss1", "boss2", "boss3", "boss4", "boss5", "target", "focus" }

-- Spells att välja på i redigeraren utöver totems (bara de du kan visas)
FR.SPELLS = { "Nature's Swiftness", "Lightning Mastery", "Rage of the Farseer", "Earth Shock", "Frost Shock", "Purge",
	"Chain Heal", "Healing Wave", "Lesser Healing Wave", "Riptide", "Cure Poison", "Cure Disease", "Fire Nova",
	"Call of the Elements", "Totemic Call", "Totemic Recall", "Ghost Wolf" }

local fight               -- nil utanför en fight, annars { start, names, label, encounter, state }
local last                -- förra fighten: { label, seconds }
local wanted = {}         -- [totem] = { till, reason }: knappen glöder (rådgivaren läser listan)
local fired = {}          -- [påminnelse] = { at, kind }: mot dubbla varningar
local counts = { on = 0, time = 0, cast = 0, boss = 0 }

local function cfg() return ns.char and ns.char.procs end
local function enabled()
	local c = cfg()
	return c ~= nil and c.fight ~= false
end
local function list() return ns.db.fightReminders end

local function inCombat()
	return InCombatLockdown() and true or ns.get(UnitAffectingCombat, "player") == true
end

---------------------------------------------------------------------------------------------------
-- Text och tid
---------------------------------------------------------------------------------------------------
-- Text som hamnar i varningsrutan och i sparad data: inga styrtecken, inga "|" (färgkoder, länkar), och
-- kapad på en teckengräns (namn med å/ä/ö är flera byte).
local function cleanText(s, max)
	if type(s) == "number" then s = tostring(s) end
	if type(s) ~= "string" then return "" end
	s = ns.trim((s:gsub("%c", " "):gsub("|", "")))
	if #s > max then
		local cut = max
		while cut > 0 do
			local b = s:byte(cut + 1)
			if not b or b < 128 or b >= 192 then break end
			cut = cut - 1
		end
		s = ns.trim(s:sub(1, cut))
	end
	return s
end

local function finite(v, default)
	v = tonumber(v)
	if not v or v ~= v or v == math.huge or v == -math.huge then return default end
	return v
end

-- "1:30", "90", "90s", "1m30s", "2 min" -> sekunder (nil = går inte att tolka)
function FR.ParseTime(text)
	if type(text) == "number" then
		if text ~= text or text < 0 then return nil end
		return math.min(text, MAX_TIME)
	end
	if type(text) ~= "string" then return nil end
	text = ns.trim(text):lower()
	text = text:gsub(",", ".")
	local m, s = text:match("^(%d+):(%d%d?)$")
	if not m then m, s = text:match("^(%d+)%s*m%a*%s*(%d*)%s*s?%a*$") end
	local sec
	if m then
		sec = tonumber(m) * 60 + (tonumber(s) or 0)
	else
		sec = tonumber(text:match("^(%d+%.?%d*)%s*s?%a*$"))
	end
	if not sec then return nil end
	return math.min(sec, MAX_TIME)
end

function FR.FormatTime(sec)
	sec = math.max(0, math.floor((tonumber(sec) or 0) + 0.5))
	return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

-- En påminnelse med alla fält, rätt typer och rimliga gränser (ny tabell)
function FR.Normalize(r)
	if type(r) ~= "table" then r = {} end
	local every = finite(r.every, 0)
	if every <= 0 then every = 0 else every = math.max(MIN_EVERY, math.min(MAX_TIME, math.floor(every + 0.5))) end
	return {
		on = r.on ~= false,
		boss = cleanText(r.boss, 60),                  -- "" = varje fight
		trigger = r.trigger == "cast" and "cast" or "time",
		at = math.max(0, math.min(MAX_TIME, finite(r.at, 0))),   -- sekunder in i fighten
		every = every,                                 -- upprepa var N:e sekund (0 = en gång)
		cast = cleanText(r.cast, 60),                  -- bossens förmåga: namn, del av namnet eller spell-ID
		lead = math.max(0, math.min(15, math.floor(finite(r.lead, 4) + 0.5))),   -- sekunder före en bossmod-timer
		spell = cleanText(r.spell, 60),                -- din spell/ditt totem ("" = bara text)
		text = cleanText(r.text, 40),                  -- varningens rubrik ("" = spellens namn)
	}
end

-- Hela ord/fraser, som BossMods: "fear" träffar "Next Fear" men inte "Fearless"
local patterns = {}
local function wordPattern(w)
	local p = patterns[w]
	if not p then
		p = (w:find("^%w") and "%f[%w]" or "") .. w:gsub("%p", "%%%0") .. (w:find("%w$") and "%f[%W]" or "")
		patterns[w] = p
	end
	return p
end

local function normalize(s)
	s = s:gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	return (s:lower())
end

---------------------------------------------------------------------------------------------------
-- Listan
---------------------------------------------------------------------------------------------------
local function recount()
	counts.on, counts.time, counts.cast, counts.boss = 0, 0, 0, 0
	for _, r in ipairs(list()) do
		if r.on ~= false then
			counts.on = counts.on + 1
			counts[r.trigger] = (counts[r.trigger] or 0) + 1
			if r.boss ~= "" then counts.boss = counts.boss + 1 end
		end
	end
end

-- Listan ändrades: räkna om, och glöm vad som är schemalagt i den pågående fighten (tider som redan
-- har passerat hoppas över när de läggs upp igen)
function FR:Changed()
	recount()
	if fight then fight.state = {} end
	for r in pairs(fired) do
		if not self:Index(r) then fired[r] = nil end
	end
	ns.fire("FIGHT_REMINDERS_CHANGED")
end

function FR:List() return list() end
function FR:Counts() return counts end

function FR:Index(r)
	for i, x in ipairs(list()) do
		if x == r then return i end
	end
	return nil
end

function FR:Add(r)
	local n = FR.Normalize(r)
	table.insert(list(), n)
	self:Changed()
	return n
end

function FR:Remove(r)
	local i = self:Index(r)
	if not i then return false end
	table.remove(list(), i)
	self:Changed()
	return true
end

function FR:Copy(r)
	if not self:Index(r) then return nil end
	return self:Add(ns.copy(r))
end

-- Ändrar ett fält (värdet rättas till som i Normalize). Ger påminnelsen, eller nil om den inte finns.
function FR:Set(r, key, value)
	if not self:Index(r) then return nil end
	local draft = ns.copy(r)
	draft[key] = value
	ns.assign(r, FR.Normalize(draft))
	self:Changed()
	return r
end

-- Sorterad för visning: varje fight först, sedan boss för boss; tider i ordning före casts
function FR:Sorted()
	local out = {}
	for i, r in ipairs(list()) do table.insert(out, { r = r, i = i, boss = r.boss:lower() }) end
	table.sort(out, function(a, b)
		if a.boss ~= b.boss then return a.boss < b.boss end
		if a.r.trigger ~= b.r.trigger then return a.r.trigger == "time" end
		if a.r.trigger == "time" and a.r.at ~= b.r.at then return a.r.at < b.r.at end
		return a.i < b.i
	end)
	for i, e in ipairs(out) do out[i] = e.r end
	return out
end

-- Bossar att välja på: de som setts i en fight (nyast först) och de som redan står i listan
function FR:Bosses()
	local out, seen = {}, {}
	local function add(name)
		if type(name) == "string" and name ~= "" and not seen[name:lower()] then
			seen[name:lower()] = true
			table.insert(out, name)
		end
	end
	for _, name in ipairs(ns.db.fightSeen) do add(name) end
	for _, r in ipairs(self:Sorted()) do add(r.boss) end
	return out
end

-- Ditt target som boss: namnet på en enhet som inte är en spelare (nil om det inte går att läsa)
function FR:TargetName()
	if ns.get(UnitExists, "target") ~= true or ns.get(UnitIsPlayer, "target") == true then return nil end
	local name = ns.get(UnitName, "target")
	if type(name) ~= "string" or name == "" then return nil end
	return name
end

---------------------------------------------------------------------------------------------------
-- Texterna
---------------------------------------------------------------------------------------------------
function FR:Title(r)
	if r.text ~= "" then return r.text end
	if r.spell ~= "" then return r.spell:upper() .. "!" end
	return "REMINDER"
end

-- När den kommer, i ord: "0:45", "0:45, then every 30 s", "cast: Fear (4 s before)"
function FR:When(r)
	if r.trigger == "cast" then
		return "cast: " .. (r.cast ~= "" and r.cast or "?") .. (r.lead > 0 and (" (" .. r.lead .. " s before)") or "")
	end
	local s = FR.FormatTime(r.at)
	if r.every > 0 then s = s .. ", then every " .. r.every .. " s" end
	return s
end

-- Vad den säger, i ord: spellen och/eller din text
function FR:What(r)
	if r.text ~= "" and r.spell ~= "" then return r.spell .. " (\"" .. r.text .. "\")" end
	if r.text ~= "" then return "\"" .. r.text .. "\"" end
	if r.spell ~= "" then return r.spell end
	return "(nothing chosen)"
end

---------------------------------------------------------------------------------------------------
-- Fighten
---------------------------------------------------------------------------------------------------
local function remember(name)
	local seen = ns.db.fightSeen
	for i = #seen, 1, -1 do
		if type(seen[i]) ~= "string" or seen[i]:lower() == name:lower() then table.remove(seen, i) end
	end
	table.insert(seen, 1, name)
	for i = #seen, MAX_SEEN + 1, -1 do table.remove(seen, i) end
end

-- Ett namn på det du slåss mot. keep = spara det bland bossarna att välja på.
function FR:AddName(name, keep)
	name = cleanText(ns.clean(name), 60)
	if name == "" or not fight then return end
	local key = name:lower()
	if not fight.names[key] then
		fight.names[key] = name
		fight.label = fight.label or name
	end
	if keep then remember(name) end
end

-- Namnen på bossenheterna, och på ditt target om det är i strid med dig (bossar utan bossram)
function FR:ScanNames()
	if not fight then return end
	local identity = C_Secrets and C_Secrets.ShouldUnitIdentityBeSecret
	local function name(unit)
		if ns.get(UnitExists, unit) ~= true then return nil end
		if identity and ns.get(identity, unit) == true then return nil end
		return ns.get(UnitName, unit)
	end
	for _, unit in ipairs(BOSS_UNITS) do
		local n = name(unit)
		if type(n) == "string" then self:AddName(n, true) end
	end
	local n = name("target")
	if type(n) == "string" and ns.get(UnitIsPlayer, "target") ~= true and ns.get(UnitCanAttack, "player", "target") == true
		and ns.get(UnitIsDeadOrGhost, "target") ~= true
		and (ns.get(UnitAffectingCombat, "target") == true or ns.get(UnitIsUnit, "targettarget", "player") == true) then
		self:AddName(n, false)
	end
end

function FR:End()
	if not fight then return end
	local seconds = GetTime() - fight.start
	if seconds >= 5 then last = { label = fight.label, seconds = seconds } end
	fight = nil
	wipe(wanted)
end

-- En fight börjar (klockan nollställs). name = encounterns namn om den är känd.
function FR:Begin(name, encounter)
	if fight then self:End() end
	fight = { start = GetTime(), names = {}, state = {}, encounter = encounter and true or false }
	wipe(fired)
	if name ~= nil then self:AddName(name, true) end
	self:ScanNames()
end

-- Bossmodden säger att en boss är pullad: ett namn till (och en fight, om ingen redan går)
function FR:BossPull(name)
	if type(name) ~= "string" or name == "" then return end
	if not fight then self:Begin(name, false) else self:AddName(name, true) end
end

function FR:InFight() return fight ~= nil end
function FR:Elapsed() return fight and (GetTime() - fight.start) or nil end
function FR:Label() return fight and fight.label or nil end
function FR:Last() return last end

-- Gäller påminnelsen den här fighten? Utan boss: alltid. Med boss: namnet ska stå i något av fightens namn.
function FR:Matches(r)
	if r.boss == "" then return true end
	if not fight then return false end
	local want = r.boss:lower()
	for name in pairs(fight.names) do
		if name:find(want, 1, true) then return true end
	end
	return false
end

---------------------------------------------------------------------------------------------------
-- Varningen
---------------------------------------------------------------------------------------------------
-- Totems som en påminnelse just nu ber om (rådgivaren tänder knappen, som för bossmod-timers)
function FR:Wanted()
	local out = {}
	if not enabled() then return out end
	local now = GetTime()
	for totem, w in pairs(wanted) do
		if now >= w.till then wanted[totem] = nil else out[totem] = w.reason end
	end
	return out
end

local function want(r, left, reason)
	if r.spell ~= "" and ns.Spellbook:IsTotem(r.spell) and ns.Spellbook:Knows(r.spell) then
		wanted[r.spell] = { till = GetTime() + left + GLOW_AFTER, reason = reason }
	end
end

-- Visar påminnelsen. kind: "time" (info.at = sekunder in), "timer" (info.label, info.left: bossmod-bar),
-- "cast" (info.name, info.who) eller "test". also = fler påminnelser som blev aktuella samtidigt.
function FR:Fire(r, kind, info, also)
	info = info or {}
	local now = GetTime()
	local title = self:Title(r)
	local left = 0
	local why
	if kind == "timer" then
		left = math.max(0, math.floor((tonumber(info.left) or 0) + 0.5))
		if left > 0 then title = string.format("%s IN %ds", title, left) end
		why = tostring(info.label or r.cast) .. " (boss timer)"
	elseif kind == "cast" then
		why = tostring(info.who or (fight and fight.label) or "The boss") .. " casts " .. tostring(info.name or r.cast)
	elseif kind == "test" then
		why = "Test: " .. (r.boss ~= "" and r.boss or "every fight") .. ", " .. self:When(r)
	else
		why = ((fight and fight.label) or "Fight") .. " " .. FR.FormatTime(info.at or r.at)
	end
	local text = why
	if r.spell ~= "" then
		local key = ns.BindingEngine:ShortKey(ns.BindingEngine:SpellKey(r.spell))
		text = text .. "  ·  " .. r.spell .. (key ~= "" and (" [" .. key .. "]") or "")
	end
	if also and #also > 0 then
		local names = {}
		for _, x in ipairs(also) do table.insert(names, self:Title(x)) end
		text = text .. "  ·  also: " .. table.concat(names, ", ")
	end
	-- Ikonen: spellens, eller en klocka när ingen spell är vald eller den inte går att slå upp
	local icon = r.spell ~= "" and r.spell or CLOCK
	if icon ~= CLOCK and ns.spellIcon(icon) == 134400 then icon = CLOCK end
	local el = r.spell ~= "" and ns.Spellbook:TotemElement(r.spell)
	local color = (el and ns.ELEMENT_COLOR and ns.ELEMENT_COLOR[el]) or { 1, 0.82, 0 }
	fired[r] = { at = now, kind = kind }
	want(r, left, why)
	for _, x in ipairs(also or {}) do
		fired[x] = { at = now, kind = kind }
		want(x, left, why)
	end
	local key = "fight-" .. tostring(self:Index(r) or 0)
	ns.Alert:ResetSound(key)   -- en påminnelse som upprepas tätare än ljudspärren ska låta varje gång
	return ns.Alert:Flash(key, icon, title, text, color, SHOW + left, "critical")
end

-- Testknappen: visas direkt, oavsett var varningar annars får visas
function FR:Test(r)
	if type(r) ~= "table" then return false end
	return ns.Alert:Testing(function() FR:Fire(r, "test") end)
end

---------------------------------------------------------------------------------------------------
-- Tid: en gång var 0,25 s under en fight
---------------------------------------------------------------------------------------------------
-- Nästa tillfälle efter t för en upprepad påminnelse (nil = ingen upprepning)
local function nextAfter(r, t)
	if r.every <= 0 then return nil end
	if t < r.at then return r.at end
	return r.at + (math.floor((t - r.at) / r.every) + 1) * r.every
end

function FR:Update()
	if not fight then return end
	local now = GetTime()
	local t = now - fight.start
	-- En fight som aldrig fick sitt slut (ingen ENCOUNTER_END, ingen strid): stäng den
	local fighting = inCombat()
	if fight.encounter then
		local inProgress = rawget(_G, "IsEncounterInProgress")
		if (not fighting and inProgress and ns.get(inProgress) == false and t > IDLE_END) or t > MAX_TIME + 60 then
			self:End()
			return
		end
	elseif fighting then
		fight.idle = nil
	else
		fight.idle = fight.idle or now
		if now - fight.idle > IDLE_END then self:End() return end
	end
	if not enabled() then return end
	-- Namnen behövs också av cast-påminnelser med en boss
	if counts.boss > 0 then self:ScanNames() end
	if counts.time == 0 then return end
	local due
	for _, r in ipairs(list()) do
		if r.on ~= false and r.trigger == "time" and self:Matches(r) then
			local st = fight.state[r]
			if not st then
				-- Kom med sent (bossens namn blev känt först nu, eller listan ändrades): det som har passerat hoppas över
				st = { next = r.at }
				if t - st.next > LATE then st.next = nextAfter(r, t) end
				fight.state[r] = st
			end
			if st.next and t >= st.next then
				if t - st.next <= LATE then
					due = due or {}
					table.insert(due, { r = r, at = st.next })
				end
				st.next = nextAfter(r, t)
			end
		end
	end
	if not due then return end
	-- Död: inget att göra. Utan encounter gäller påminnelserna bara i strid.
	if ns.get(UnitIsDeadOrGhost, "player") == true or not (fight.encounter or fighting) then return end
	local also = {}
	for i = 2, #due do table.insert(also, due[i].r) end
	self:Fire(due[1].r, "time", { at = due[1].at }, also)
end

---------------------------------------------------------------------------------------------------
-- Casts
---------------------------------------------------------------------------------------------------
-- Påslagna cast-påminnelser som matchar ett spell-ID eller någon av texterna (barens text, spellens namn).
-- Bossen kontrolleras först när varningen ska visas: en bossmod-timer kan starta innan fighten är känd.
function FR:MatchCast(spellID, ...)
	if not enabled() or counts.cast == 0 then return nil end
	local id = ns.clean(spellID)
	if type(id) ~= "number" then id = nil end
	local texts = {}
	for i = 1, select("#", ...) do
		local s = ns.clean((select(i, ...)))
		if type(s) == "string" and s ~= "" then table.insert(texts, normalize(s)) end
	end
	local out
	for _, r in ipairs(list()) do
		if r.on ~= false and r.trigger == "cast" and r.cast ~= "" then
			local hit = false
			if r.cast:find("^%d+$") then
				hit = id ~= nil and id == tonumber(r.cast)
			else
				local p = wordPattern(r.cast:lower())
				for _, s in ipairs(texts) do
					if s:find(p) then hit = true break end
				end
			end
			if hit then
				out = out or {}
				table.insert(out, r)
			end
		end
	end
	return out
end

local function live(r) return r.on ~= false and FR:Index(r) ~= nil and FR:Matches(r) end

-- Den första i listan som gäller den här fighten (nil = ingen)
function FR:Pick(candidates)
	if not enabled() then return nil end
	for _, r in ipairs(candidates or {}) do
		if live(r) then return r end
	end
	return nil
end

-- En bossmod-timer har `left` sekunder kvar och påminnelsens ledtid är inne. Ger true om den visades.
function FR:TimerDue(r, label, left)
	if not enabled() or not live(r) then return false end
	local f = fired[r]
	if f and GetTime() - f.at < 2 then return false end   -- DBM och BigWigs samtidigt: samma förmåga
	self:Fire(r, "timer", { label = label, left = left })
	return true
end

-- En boss (eller ditt target/focus) börjar casta
function FR:OnCast(unit, spellID)
	if not enabled() or counts.cast == 0 then return end
	if ns.get(UnitCanAttack, "player", unit) == false then return end   -- en vän castar
	local id = ns.clean(spellID)
	if type(id) ~= "number" then id = nil end
	local c = ns.Procs and ns.Procs.ReadCast and ns.Procs:ReadCast(unit)
	local name = c and c.name
	local byId = id and C_Spell and C_Spell.GetSpellName and ns.get(C_Spell.GetSpellName, id) or nil
	local r = self:Pick(self:MatchCast(id, name, byId))
	if not r then return end
	-- Samma cast på target och boss1, eller varningen kom redan från bossmoddens timer
	local f = fired[r]
	if f and GetTime() - f.at < (f.kind == "timer" and r.lead + 3 or 1.5) then return end
	local who = ns.get(UnitName, unit)
	self:Fire(r, "cast", { name = type(name) == "string" and name or byId, who = type(who) == "string" and who or nil })
end

---------------------------------------------------------------------------------------------------
-- /farseer remind [tid] [spell eller text]
---------------------------------------------------------------------------------------------------
-- Spellens rätta namn för en text ("tremor totem" -> "Tremor Totem"), bland totems och FR.SPELLS
function FR:SpellNamed(text)
	text = ns.trim(text):lower()
	if text == "" then return nil end
	for name in pairs(ns.TOTEMS or {}) do
		if name:lower() == text or name:lower() == text .. " totem" then return name end
	end
	for _, name in ipairs(FR.SPELLS) do
		if name:lower() == text then return name end
	end
	return nil
end

-- Lägger till en tidspåminnelse för ditt target (annars varje fight). Ger påminnelsen eller nil, fel.
function FR:Quick(rest)
	local when, what = ns.trim(rest):match("^(%S+)%s*(.-)$")
	local at = when and FR.ParseTime(when)
	if not at then return nil, "say when, like: /farseer remind 1:30 Tremor Totem" end
	local spell = self:SpellNamed(what)
	return self:Add({ boss = self:TargetName() or "", trigger = "time", at = at, spell = spell or "",
		text = spell and "" or what })
end

---------------------------------------------------------------------------------------------------
function FR:State()
	if not enabled() then return "off" end
	local s = string.format("%d on (%d timed, %d on a cast)", counts.on, counts.time, counts.cast)
	if fight then
		return s .. string.format(", fight: %s %s%s", fight.label or "no name yet", FR.FormatTime(GetTime() - fight.start),
			fight.encounter and " (encounter)" or "")
	elseif last then
		return s .. string.format(", last fight: %s %s", last.label or "no name", FR.FormatTime(last.seconds))
	end
	return s .. ", no fight yet"
end

-- Sparad data kan vara redigerad för hand eller komma från en äldre version: rätta till den
function FR:OnLoad()
	local db = ns.db
	if type(db.fightReminders) ~= "table" then db.fightReminders = {} end
	if type(db.fightSeen) ~= "table" then db.fightSeen = {} end
	local good = {}
	for _, r in ipairs(db.fightReminders) do
		if type(r) == "table" then table.insert(good, FR.Normalize(r)) end
	end
	wipe(db.fightReminders)
	for i, r in ipairs(good) do db.fightReminders[i] = r end
	recount()
end

function FR:OnShamanLogin()
	ns.on("ENCOUNTER_START", function(_, _, name) FR:Begin(ns.clean(name), true) end)
	ns.on("ENCOUNTER_END", function() FR:End() end)
	ns.on("PLAYER_ENTERING_WORLD", function() FR:End() end)
	ns.listen("COMBAT_START", function() if not fight then FR:Begin(nil, false) end end)
	-- Under en encounter tar striden inte slut för att du dör (Reincarnation, soulstone)
	ns.listen("COMBAT_END", function() if fight and not fight.encounter then FR:End() end end)
	ns.listen("PROFILE_LOADED", function() FR:Changed() end)
	-- En ram per enhet: varje ram får bara sin egen enhets casts
	for _, unit in ipairs(CAST_UNITS) do
		local f = CreateFrame("Frame")
		f:SetScript("OnEvent", function(_, _, who, _, spellID)
			if ns.isSecret(who) or who ~= unit then return end
			local ok, err = pcall(FR.OnCast, FR, unit, spellID)
			if not ok then ns.report(err) end
		end)
		pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_START", unit)
		pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_CHANNEL_START", unit)
	end
	ns.every(0.25, "fight-reminders", function() FR:Update() end)
end
