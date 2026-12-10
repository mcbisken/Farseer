-- DBM/BigWigs: lyser upp Tremor/Cleansing strax innan en boss fearar eller förgiftar, och påminner om
-- totems/imbue/sköld när en pull-timer startar. Båda addonen kan laddas efter Farseer, så kopplingen
-- görs vid PLAYER_LOGIN och vid deras ADDON_LOADED. Allt deras anrop går genom pcall.
-- Samma barer driver också dina egna påminnelser om bossens casts (Modules/FightReminders.lua).

local _, ns = ...
local BM = ns.module("BossMods")

-- Nyckelord (hela ord, små bokstäver) i barens text eller spellnamn -> kontratotem. Flera ord ("mind
-- control") matchas som en fras. Hela ord: "chains" träffar Chains of Kel'Thuzad men inte Chain Lightning.
BM.COUNTERS = {
	{ totem = "Tremor Totem", label = "TREMOR", color = { 1, 0.6, 0.1 },
		-- Tremor tar bort fear, charm och sleep, inte horror (Death Coil): därför inga "horror"/"death coil".
		-- Inte heller mind control (Dominate Mind, Shadow Command, Chains of Kel'Thuzad, Cause Insanity): den
		-- styrda spelaren blir fientlig och Tremor-pulsen når bara vänner, så totemet tar bara jordplatsen.
		words = { "fear", "roar", "scream", "psychic scream", "terrify", "terrifying", "howl", "panic",
			"intimidating", "charm", "seduce", "seduction", "sleep",
			-- The Wild King (Hyjal Summit). Som fras: andra "screech" tystar eller avbryter, de fearar inte.
			"dreadful screech" } },
	{ totem = "Poison Cleansing Totem", label = "POISON CLEANSING", color = { 0.3, 0.9, 0.3 },
		words = { "poison", "venom", "sting" } },
	{ totem = "Disease Cleansing Totem", label = "DISEASE CLEANSING", color = { 0.75, 0.6, 0.3 },
		words = { "disease", "plague", "blight" } },
}

-- Spell-ID (Classic) -> totem. Matchas före texten. Bara ID:n vi är säkra på; osäkra är kommenterade.
BM.SPELLS = {
	[19408] = "Tremor Totem",   -- Magmadar: Panic
	[18431] = "Tremor Totem",   -- Onyxia: Bellowing Roar
	[22686] = "Tremor Totem",   -- Nefarian: Bellowing Roar
	-- Mind control (Lucifron 20604, Victor Nefarius 22667, Kel'Thuzad 28410, Hakkar 24327): Tremor hjälper inte
	-- Princess Huhuran: Wyvern Sting är ett gift som söver. Osäkert vilket totem som hjälper bäst (Poison
	-- Cleansing tar bort giftet men det smäller när det försvinner); samma som "sting"-ordet tills vidare.
	[26180] = "Poison Cleansing Totem",
}

local bars = {}          -- [bar-id] = { token, totem, delay, ends } (schemalagd varning)
local meta = {}          -- [bar-id] = { rule, label, paused, remaining } (matchad bar tills den stoppas)
local token = 0
local hooked = { dbm = false, bw = false }
local lastPull = -100
local PULL_GAP = 3       -- DBM och BigWigs samtidigt = samma pull
local owner = {}         -- BigWigs vill ha en ägare för RegisterMessage

local function cfg() return ns.char and ns.char.procs end

local function inCombat()
	return InCombatLockdown() and true or ns.get(UnitAffectingCombat, "player") == true
end

---------------------------------------------------------------------------------------------------
-- Matchning
---------------------------------------------------------------------------------------------------
-- Färgkoder (|cAARRGGBB ... |r) och texturer (|T...|t) bort, små bokstäver
local function normalize(s)
	s = s:gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	return (s:lower())
end
BM.normalize = normalize

-- Hela ord: %f[%a]ord%f[%A]
local patterns = {}
local function pattern(w)
	local p = patterns[w]
	if not p then
		p = "%f[%a]" .. w:gsub("%p", "%%%0") .. "%f[%A]"
		patterns[w] = p
	end
	return p
end

-- Kontraregeln för en text (eller nil)
function BM:Match(...)
	for i = 1, select("#", ...) do
		local s = ns.clean((select(i, ...)))
		if type(s) == "string" and s ~= "" then
			s = normalize(s)
			for _, rule in ipairs(self.COUNTERS) do
				for _, w in ipairs(rule.words) do
					if s:find(pattern(w)) then return rule end
				end
			end
		end
	end
	return nil
end

-- Kontraregeln för ett spell-ID (eller nil)
function BM:MatchSpell(id)
	id = ns.clean(id)
	local totem = type(id) == "number" and self.SPELLS[id]
	if not totem then return nil end
	for _, rule in ipairs(self.COUNTERS) do
		if rule.totem == totem then return rule end
	end
	return nil
end

-- DBM:s timertyper: bara kommande casts (cd/next/cast och deras count/source/special/np-varianter).
-- "target", "active", "fades" (något som pågår), "ai", "stage", "break" m.fl. ignoreras. nil = okänd typ.
local UPCOMING = { cd = true, next = true, cast = true }
local SUFFIXES = { "count", "source", "special", "np" }
function BM.Upcoming(timerType)
	local t = ns.clean(timerType)
	if type(t) ~= "string" then return true end
	t = t:lower()
	if UPCOMING[t] then return true end
	for _, suf in ipairs(SUFFIXES) do
		if #t > #suf and t:sub(-#suf) == suf then return UPCOMING[t:sub(1, -#suf - 1)] == true end
	end
	return false
end

local function spellName(id)
	id = ns.clean(id)
	if type(id) ~= "number" or not (C_Spell and C_Spell.GetSpellName) then return nil end
	return ns.get(C_Spell.GetSpellName, id)
end

---------------------------------------------------------------------------------------------------
-- Barer
---------------------------------------------------------------------------------------------------
-- Schemalägg varningarna för en bar som har `seconds` kvar. En bar kan ha två: den inbyggda regeln
-- (kontratotem, `bossLead` sekunder innan baren tar slut) och dina egna påminnelser
-- (Modules/FightReminders.lua, var och en med sin ledtid). En egen påminnelse som gäller den här bossen
-- går före: då visas inte den inbyggda varningen för samma bar.
function BM:Schedule(id, seconds)
	local m = meta[id]
	if not m then return end
	local c = cfg()
	local FR = ns.FightReminders
	token = token + 1
	local lead = tonumber(c and c.bossLead) or 4
	if not m.rule then lead = m.own[1].lead end
	local b = { token = token, totem = m.rule and m.rule.totem, delay = math.max(0, seconds - lead),
		ends = GetTime() + seconds, waiting = 0 }
	bars[id] = b
	local function after(delay, fn)
		b.waiting = b.waiting + 1
		C_Timer.After(delay, function()
			if bars[id] ~= b then return end             -- baren stoppades, pausades eller startades om
			b.waiting = b.waiting - 1
			if b.waiting <= 0 then bars[id] = nil end
			if not inCombat() then return end            -- wipe/kill: inga gamla varningar
			fn()
		end)
	end
	if m.rule then
		after(b.delay, function()
			if b.own or (m.own and FR:Pick(m.own)) then return end   -- din egen påminnelse tar den här baren
			BM:Fire(m.rule, m.label, math.min(lead, seconds))
		end)
	end
	for _, r in ipairs(m.own or {}) do
		after(math.max(0, seconds - r.lead), function()
			if b.own then return end                     -- en varning per bar
			if FR:TimerDue(r, m.label, math.min(r.lead, seconds)) then b.own = true end
		end)
	end
end

-- En bar startade
function BM:StartBar(id, text, seconds, spellID)
	id, text, seconds = ns.clean(id), ns.clean(text), ns.clean(seconds)
	if id == nil then return end
	bars[id], meta[id] = nil, nil   -- omstart: den gamla schemaläggningen gäller inte längre
	if type(seconds) ~= "number" then return end
	local c = cfg()
	local name = spellName(spellID)
	local rule = c and c.bossmods and (self:MatchSpell(spellID) or self:Match(text, name)) or nil
	if rule and not ns.Spellbook:Knows(rule.totem) then rule = nil end
	-- Dina egna påminnelser om bossens casts (bossen kontrolleras när varningen ska visas)
	local FR = ns.FightReminders
	local own = FR and FR:MatchCast(spellID, text, name) or nil
	if not rule and not own then return end
	meta[id] = { rule = rule, own = own, label = type(text) == "string" and text or (rule and rule.totem) or "Boss timer" }
	self:Schedule(id, seconds)
end

-- Totems som en bossmod-timer just nu ber om: knappen ska glöda medan varningen gäller (rådgivaren
-- läser listan). Gäller från varningen till en stund efter att förmågan kommit, eller tills totemet står.
local GLOW_AFTER = 3
local wanted = {}        -- [totem] = { till, reason }

function BM:Wanted()
	local out = {}
	local c = cfg()
	if not (c and c.bossmods) then return out end
	local now = GetTime()
	for totem, w in pairs(wanted) do
		if now >= w.till then
			wanted[totem] = nil
		else
			out[totem] = w.reason
		end
	end
	return out
end

function BM:Fire(rule, text, left)
	local c = cfg()
	if not (c and c.bossmods) or not ns.Spellbook:Knows(rule.totem) then return end
	if ns.Totems and ns.Totems.Active and ns.Totems:Active(rule.totem) then return end   -- redan nere
	wanted[rule.totem] = { till = GetTime() + left + GLOW_AFTER,
		reason = string.format("%s in %d s (boss timer)", tostring(text), math.floor(left + 0.5)) }
	ns.Alert:Flash("boss-" .. rule.totem, rule.totem, string.format("%s IN %ds", rule.label, math.floor(left + 0.5)),
		tostring(text) .. " — drop " .. rule.totem .. ".", rule.color, 3, "critical")
end

function BM:StopBar(id)
	id = ns.clean(id)
	if id ~= nil then bars[id], meta[id] = nil, nil end
end

-- Pausad bar (DBM_TimerPause): ingen varning, men kom ihåg tiden kvar till resume
function BM:PauseBar(id)
	id = ns.clean(id)
	local m = id ~= nil and meta[id]
	if not m then return end
	local b = bars[id]
	m.paused = true
	m.remaining = b and math.max(0, b.ends - GetTime()) or nil
	bars[id] = nil
end

function BM:ResumeBar(id)
	id = ns.clean(id)
	local m = id ~= nil and meta[id]
	if not (m and m.paused) then return end
	m.paused = false
	local r = m.remaining
	m.remaining = nil
	if type(r) == "number" and r > 0 then self:Schedule(id, r) end
end

-- Ny tid på en bar (DBM_TimerUpdate): kvar = total - förfluten
function BM:UpdateBar(id, elapsed, total)
	id, elapsed, total = ns.clean(id), ns.clean(elapsed), ns.clean(total)
	local m = id ~= nil and meta[id]
	if not m or type(elapsed) ~= "number" or type(total) ~= "number" then return end
	local left = total - elapsed
	if m.paused then m.remaining = left return end
	if left <= 0 then bars[id] = nil return end
	self:Schedule(id, left)
end

-- Alla barer vars id börjar med prefix (BigWigs_StopBars: alla barer för en modul)
function BM:StopPrefix(prefix)
	for id in pairs(meta) do
		if type(id) == "string" and id:sub(1, #prefix) == prefix then meta[id] = nil end
	end
	for id in pairs(bars) do
		if type(id) == "string" and id:sub(1, #prefix) == prefix then bars[id] = nil end
	end
end

-- Wipe/kill (ENCOUNTER_END, ur strid): alla väntande varningar bort
function BM:ClearAll()
	wipe(bars)
	wipe(meta)
	wipe(wanted)
end

function BM:Pending(id) return bars[id] end

---------------------------------------------------------------------------------------------------
-- Pull: vad saknas?
---------------------------------------------------------------------------------------------------
-- Lista med det som saknas: { { spell, text } }. Okänt (secret) räknas inte som saknat.
function BM:Missing()
	local out = {}
	local RE, rc = ns.Reminders, ns.char.reminders or {}
	local shield = RE and RE.ShieldSpell and RE:ShieldSpell()
	if shield and rc.shield ~= false and RE:ShieldUp() == false then
		table.insert(out, { spell = shield, text = "no shield" })
	end
	local imbue = RE and RE.ImbueSpell and RE:ImbueSpell()
	if imbue and rc.imbue ~= false and RE:Imbue() == false then
		table.insert(out, { spell = imbue, text = "no weapon imbue" })
	end
	-- Off-hand: bara med ett vapen i off-hand (true; nil = okänt) och en imbue som säkert saknas (false)
	local off = RE and RE.OffhandSpell and RE:OffhandSpell()
	if off and rc.offhand ~= false and RE.OffhandWeapon and RE:OffhandWeapon() == true
		and RE.OffhandImbue and RE:OffhandImbue() == false then
		table.insert(out, { spell = off, text = "no off-hand imbue" })
	end
	if ns.Totems and ns.Totems.Count and ns.Totems:Count() == 0 then
		table.insert(out, { spell = "Call of the Elements", text = "no totems" })
	end
	return out
end

function BM:Pull(seconds)
	local c = cfg()
	if not (c and c.pullCheck) then return end
	local now = GetTime()
	if now - lastPull < PULL_GAP then return end   -- en varning per pull
	lastPull = now
	local missing = self:Missing()
	if #missing == 0 then return end
	local parts = {}
	for _, m in ipairs(missing) do table.insert(parts, m.text) end
	seconds = ns.clean(seconds)
	local title = type(seconds) == "number" and string.format("PULL IN %ds", math.floor(seconds + 0.5)) or "PULL TIMER"
	local spell = missing[1].spell
	if spell == "Call of the Elements" and not ns.Spellbook:Knows(spell) then spell = "Stoneskin Totem" end
	ns.Alert:Flash("pull", spell, title, "Missing: " .. table.concat(parts, ", ") .. ".", { 1, 0.82, 0 }, 4, "advice")
end

---------------------------------------------------------------------------------------------------
-- Kopplingen
---------------------------------------------------------------------------------------------------
local function guard(fn)
	return function(...)
		local ok, err = pcall(fn, ...)
		if not ok then ns.report(err) end
	end
end

local function isPull(id, msg, timerType)
	if ns.clean(timerType) == "pull" or ns.clean(id) == "pull" then return true end
	msg = ns.clean(msg)
	-- DBM:s pull-bar heter "Pull in" (börjar med Pull; "Magnetic Pull" är en bossförmåga)
	return type(msg) == "string" and msg:lower():find("^pull") ~= nil
end

local function dbmID(id)
	id = ns.clean(id)
	if id == nil then return nil end
	return "dbm:" .. tostring(id)
end

-- Bossens namn ur en bossmod-modul: DBM (combatInfo.name, localization.general.name) eller BigWigs
-- (displayName, moduleName). Dina egna påminnelser känner igen bossen på det (Modules/FightReminders.lua).
local function modName(mod)
	if type(mod) ~= "table" or ns.isSecret(mod) then return nil end
	local n = ns.field(ns.field(mod, "combatInfo"), "name")
	if type(n) ~= "string" then n = ns.field(ns.field(ns.field(mod, "localization"), "general"), "name") end
	if type(n) ~= "string" then n = ns.field(mod, "displayName") end
	if type(n) ~= "string" then n = ns.field(mod, "moduleName") end
	if type(n) ~= "string" or n == "" then return nil end
	return n
end
BM.ModName = modName

local function bossPull(mod)
	local FR = ns.FightReminders
	local name = modName(mod)
	if FR and name then FR:BossPull(name) end
end

-- DBM-callbacks (egen tabell så testerna kan anropa dem direkt). Pause/Resume/Update finns inte i alla
-- DBM-versioner: då kommer de helt enkelt aldrig.
BM.DBM_HANDLERS = {
	DBM_Pull = function(_, mod) bossPull(mod) end,
	DBM_TimerStart = function(_, id, msg, timer, _, timerType, spellId)
		if isPull(id, msg, timerType) then BM:Pull(timer) return end
		if not BM.Upcoming(timerType) then return end
		BM:StartBar(dbmID(id), msg, timer, spellId)
	end,
	DBM_TimerStop = function(_, id) BM:StopBar(dbmID(id)) end,
	DBM_TimerPause = function(_, id) BM:PauseBar(dbmID(id)) end,
	DBM_TimerResume = function(_, id) BM:ResumeBar(dbmID(id)) end,
	DBM_TimerUpdate = function(_, id, elapsed, total) BM:UpdateBar(dbmID(id), elapsed, total) end,
}
local DBM_ORDER = { "DBM_TimerStart", "DBM_TimerStop", "DBM_TimerPause", "DBM_TimerResume", "DBM_TimerUpdate", "DBM_Pull" }

function BM:HookDBM()
	if hooked.dbm then return true end
	local D = rawget(_G, "DBM")
	if type(D) ~= "table" or type(D.RegisterCallback) ~= "function" then return false end
	local ok = {}
	for _, ev in ipairs(DBM_ORDER) do
		ok[ev] = pcall(D.RegisterCallback, D, ev, guard(BM.DBM_HANDLERS[ev]))
	end
	hooked.dbm = ok.DBM_TimerStart or ok.DBM_TimerStop
	return hooked.dbm
end

function BM:HookBigWigs()
	if hooked.bw then return true end
	local L = rawget(_G, "BigWigsLoader")
	if type(L) ~= "table" or type(L.RegisterMessage) ~= "function" then return false end
	local function barID(module, text) return "bw:" .. tostring(module) .. ":" .. tostring(ns.clean(text)) end
	local ok1 = pcall(L.RegisterMessage, owner, "BigWigs_StartBar", guard(function(_, module, key, text, time)
		BM:StartBar(barID(module, text), text, time, key)
	end))
	local ok2 = pcall(L.RegisterMessage, owner, "BigWigs_StopBar", guard(function(_, module, text)
		BM:StopBar(barID(module, text))
	end))
	pcall(L.RegisterMessage, owner, "BigWigs_StopBars", guard(function(_, module)
		BM:StopPrefix("bw:" .. tostring(module) .. ":")
	end))
	pcall(L.RegisterMessage, owner, "BigWigs_StartPull", guard(function(_, _, seconds)
		BM:Pull(seconds)
	end))
	pcall(L.RegisterMessage, owner, "BigWigs_OnBossEngage", guard(function(_, module)
		bossPull(module)
	end))
	hooked.bw = ok1 or ok2
	return hooked.bw
end

function BM:Hooked() return hooked.dbm, hooked.bw end

function BM:TryHook()
	if not ns.isShaman then return end
	self:HookDBM()
	self:HookBigWigs()
end

local ADDONS = { ["DBM-Core"] = true, ["BigWigs"] = true, ["BigWigs_Core"] = true, ["BigWigs_Plugins"] = true }
ns.on("ADDON_LOADED", function(_, name)
	if ADDONS[ns.clean(name)] then BM:TryHook() end
end)

-- Wipe/kill: DBM stoppar oftast sina timers (DBM_TimerStop) och BigWigs skickar BigWigs_StopBars, men
-- för säkerhets skull rensas allt vid ENCOUNTER_END och när du lämnar strid, och den schemalagda
-- varningen visas bara i strid.
-- Under en encounter rensas inget när du lämnar strid: död + Reincarnation/soulstone ska inte tappa
-- väntande varningar (de visas ändå bara i strid)
local encounter = false
function BM:InEncounter() return encounter end
function BM:OnShamanLogin()
	self:TryHook()
	ns.on("ENCOUNTER_START", function() encounter = true end)
	ns.on("ENCOUNTER_END", function() encounter = false; BM:ClearAll() end)
	ns.on("PLAYER_REGEN_ENABLED", function() if not encounter then BM:ClearAll() end end)
	ns.on("PLAYER_ENTERING_WORLD", function() encounter = false end)
end
