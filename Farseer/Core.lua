-- Farseer: kärna. Laddas först.
-- WoW: Forever kör retail-klienten med Midnights addon-begränsningar: i strid kan många värden vara
-- "secret". Att jämföra, räkna med eller ens testa ett secret-värde kastar fel, så ALL läsning av
-- spel-data går via ns.get / ns.getAll / ns.clean nedan, som byter secret-värden mot nil.

local ADDON, ns = ...
ns.ADDON = ADDON
ns.NAME = "Farseer"

local meta = C_AddOns and C_AddOns.GetAddOnMetadata
ns.VERSION = (meta and meta(ADDON, "Version")) or "dev"

local PREFIX = "|cff0070ddFarseer|r: "
function ns.print(fmt, ...)
	if select("#", ...) > 0 then fmt = string.format(fmt, ...) end
	print(PREFIX .. tostring(fmt))
end

---------------------------------------------------------------------------------------------------
-- Secret-säker läsning
---------------------------------------------------------------------------------------------------
local issecret = issecretvalue
function ns.isSecret(v)
	if issecret then return issecret(v) == true end
	return false
end
local isSecret = ns.isSecret

-- v om det är ett vanligt värde, annars nil
function ns.clean(v)
	if isSecret(v) then return nil end
	return v
end

-- Första returvärdet från fn(...) om anropet lyckades och värdet inte är secret
function ns.get(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(fn, ...)
	if ok and not isSecret(v) then return v end
	return nil
end

-- Alla returvärden; secret-värden blir nil. Första returvärdet är true om anropet lyckades.
function ns.getAll(fn, ...)
	if type(fn) ~= "function" then return false end
	local r = { n = 0 }
	local function pack(ok, ...)
		r.ok = ok
		r.n = select("#", ...)
		for i = 1, r.n do
			local v = select(i, ...)
			if isSecret(v) then v = nil end
			r[i] = v
		end
	end
	pack(pcall(fn, ...))
	if not r.ok then return false end
	return true, unpack(r, 1, r.n)
end

-- Fält ur en tabell som kan innehålla secret-värden
function ns.field(t, key)
	if type(t) ~= "table" or isSecret(t) then return nil end
	local ok, v = pcall(function() return t[key] end)
	if ok then return ns.clean(v) end
	return nil
end

function ns.inCombat()
	return InCombatLockdown() and true or false
end

---------------------------------------------------------------------------------------------------
-- Händelser
---------------------------------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local handlers = {}

-- Fel rapporteras via spelets felhanterare, men max 10 gånger per session: klienten slutar leverera
-- fel efter 100 och tickers som felar varje sekund skulle annars dränka allt.
local reported, seen = 0, {}
ns.errors = {}
local function report(err)
	err = tostring(err)
	if seen[err] then return end
	seen[err] = true
	if #ns.errors < 50 then table.insert(ns.errors, err) end
	reported = reported + 1
	if reported > 10 then
		if reported == 11 then ns.print("many errors — not showing more. /farseer debug lists them.") end
		return
	end
	local h = geterrorhandler and geterrorhandler()
	if h then h(err) else ns.print("error: %s", err) end
end
ns.report = report

---------------------------------------------------------------------------------------------------
-- Återkommande uppgifter: en ticker per intervall (uppgifter med samma intervall delar den), varje
-- uppgift skyddad med pcall och tidmätt. /farseer report visar vilka som kostar mest.
---------------------------------------------------------------------------------------------------
ns.tasks = {}
local buckets = {}
local clock = rawget(_G, "debugprofilestop")

local function runTask(t, ...)
	local t0 = clock and clock()
	local ok, err = pcall(t.fn, ...)
	if not ok then report(err) end
	if t0 then t.ms = t.ms + (clock() - t0) end
	t.runs = t.runs + 1
end
ns.runTask = runTask

function ns.every(interval, name, fn)
	local b = buckets[interval]
	if not b then
		b = {}
		buckets[interval] = b
		C_Timer.NewTicker(interval, function()
			for i = 1, #b do
				if not b[i].paused then runTask(b[i]) end
			end
		end)
	end
	local t = { name = name, interval = interval, fn = fn, ms = 0, runs = 0 }
	table.insert(b, t)
	table.insert(ns.tasks, t)
	return t
end

-- OnUpdate-funktioner som också ska tidmätas: returnerar en ersättare som anropar fn skyddat
function ns.timed(name, fn)
	local t = { name = name, interval = "frame", fn = fn, ms = 0, runs = 0 }
	table.insert(ns.tasks, t)
	return function(...) runTask(t, ...) end
end

-- ns.on(event, fn): fn(event, ...). Okända händelser kastar i Forever, så registreringen skyddas.
-- Laddningsskärm: strax före och efter kan klienten läsa tomt (totems, vapen-imbues)
local zoneAt = -100
function ns.zoning(window) return GetTime() - zoneAt < (window or 3) end

function ns.on(event, fn)
	if not handlers[event] then
		local ok = pcall(eventFrame.RegisterEvent, eventFrame, event)
		if not ok then return false end
		handlers[event] = {}
	end
	table.insert(handlers[event], fn)
	return true
end

eventFrame:RegisterEvent("PLAYER_LEAVING_WORLD")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:SetScript("OnEvent", function(_, event, ...)
	if event == "PLAYER_LEAVING_WORLD" or event == "PLAYER_ENTERING_WORLD" then zoneAt = GetTime() end
	local list = handlers[event]
	if not list then return end
	for i = 1, #list do
		local ok, err = pcall(list[i], event, ...)
		if not ok then report(err) end
	end
end)

-- Interna meddelanden mellan moduler
local listeners = {}
function ns.listen(msg, fn)
	listeners[msg] = listeners[msg] or {}
	table.insert(listeners[msg], fn)
end
function ns.fire(msg, ...)
	local list = listeners[msg]
	if not list then return end
	for i = 1, #list do
		local ok, err = pcall(list[i], ...)
		if not ok then report(err) end
	end
end

---------------------------------------------------------------------------------------------------
-- Efter strid: skyddade ändringar (säkra knappar, keybinds, makron) väntar tills striden är slut
---------------------------------------------------------------------------------------------------
local queue, order = {}, {}
function ns.afterCombat(key, fn)
	if not InCombatLockdown() then
		queue[key] = nil
		local ok, err = pcall(fn)
		if not ok then report(err) end
		return true
	end
	if not queue[key] then table.insert(order, key) end
	queue[key] = fn
	return false
end

ns.on("PLAYER_REGEN_ENABLED", function()
	local keys = order
	order = {}
	for _, key in ipairs(keys) do
		local fn = queue[key]
		queue[key] = nil
		if fn then
			local ok, err = pcall(fn)
			if not ok then report(err) end
		end
	end
	ns.fire("COMBAT_END")
end)
ns.on("PLAYER_REGEN_DISABLED", function() ns.fire("COMBAT_START") end)

---------------------------------------------------------------------------------------------------
-- Hjälpare
---------------------------------------------------------------------------------------------------
function ns.copy(t)
	if type(t) ~= "table" then return t end
	local out = {}
	for k, v in pairs(t) do out[k] = ns.copy(v) end
	return out
end

-- Fyller i saknade nycklar från defaults (rör aldrig det användaren har satt)
function ns.merge(dst, defaults)
	for k, v in pairs(defaults) do
		if dst[k] == nil then
			dst[k] = ns.copy(v)
		elseif type(v) == "table" and type(dst[k]) == "table" and not v[1] then
			ns.merge(dst[k], v)
		end
	end
	return dst
end

-- Gör dst till en kopia av src men behåller befintliga undertabeller: flikar, flyttbara ramar och moduler
-- håller referenser till dem, så de får inte bytas ut (t.ex. när en profil laddas).
function ns.assign(dst, src)
	for k in pairs(dst) do
		if src[k] == nil then dst[k] = nil end
	end
	for k, v in pairs(src) do
		if type(v) == "table" and type(dst[k]) == "table" then ns.assign(dst[k], v) else dst[k] = ns.copy(v) end
	end
	return dst
end

function ns.trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

function ns.colorText(text, r, g, b)
	return string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, text)
end

-- Ikonen via spell-ID: uppslag på namn kräver klientens språk och fungerar bara för spells du kan.
-- Ordning: ID:t du kan -> känt ID ur Data/Spells.lua (ikonen är samma för alla ranker) -> klientens namn.
function ns.spellIcon(name)
	if not name or name == "" or not C_Spell then return 134400 end
	-- En färdig ikonfil (varningar som inte hör till en spell)
	if type(name) == "string" and name:find("^Interface\\") then return name end
	local SB = ns.Spellbook
	local id = SB and SB.KnownID and SB:KnownID(name)
	if not id then
		local seed = ns.SPELL_IDS and ns.SPELL_IDS[name]
		id = seed and seed[1]
	end
	local tex = id and ns.get(C_Spell.GetSpellTexture, id)
	if not tex then tex = ns.get(C_Spell.GetSpellTexture, ns.L and ns.L(name) or name) end
	return tex or 134400
end

---------------------------------------------------------------------------------------------------
-- Flyttbara ramar (bars, varningsrutan). Upplåsta visar de ett handtag som man drar i.
---------------------------------------------------------------------------------------------------
ns.movers = {}

function ns.placeFrame(frame, cfg)
	if frame.fsDragging then return end   -- dras just nu: släpp först, annars hoppar ramen tillbaka
	frame:ClearAllPoints()
	local p = cfg.point or "CENTER"
	frame:SetPoint(p, UIParent, cfg.relPoint or p, cfg.x or 0, cfg.y or 0)
	frame:SetScale(cfg.scale or 1)
end

function ns.makeMovable(frame, cfg, label)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	local h = CreateFrame("Frame", nil, frame, "BackdropTemplate")
	h:SetAllPoints()
	h:SetFrameLevel(frame:GetFrameLevel() + 20)
	h:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
	h:SetBackdropColor(0, 0.4, 0.8, 0.28)
	h:SetBackdropBorderColor(0, 0.56, 1, 1)
	local t = h:CreateFontString(nil, "OVERLAY", ns.Theme and ns.Theme.Font("FarseerFontLabel") or "GameFontNormalSmall")
	t:SetPoint("BOTTOM", h, "TOP", 0, 2)
	t:SetText(label or "")
	h:EnableMouse(true)
	h:RegisterForDrag("LeftButton")
	h:SetScript("OnDragStart", function()
		if InCombatLockdown() then return end
		frame.fsDragging = true
		frame:StartMoving()
	end)
	h:SetScript("OnDragStop", function()
		-- Draget startade inte (t.ex. i strid): rör inte ramen, bars med säkra knappar är låsta i strid
		if not frame.fsDragging then return end
		frame:StopMovingOrSizing()
		frame.fsDragging = nil
		if InCombatLockdown() then
			local p, _, rp, x, y = frame:GetPoint()
			cfg.point, cfg.relPoint, cfg.x, cfg.y = p, rp, x, y
			return
		end
		-- Snäpp mot rutnätet (håll Shift för fri placering)
		if ns.Grid:SnapOn() and not (IsShiftKeyDown and IsShiftKeyDown()) and ns.Grid:Snap(frame, cfg) then return end
		local p, _, rp, x, y = frame:GetPoint()
		cfg.point, cfg.relPoint, cfg.x, cfg.y = p, rp, x, y
	end)
	h:Hide()
	table.insert(ns.movers, h)
	return h
end

function ns.setLocked(locked)
	if InCombatLockdown() then
		ns.print("can't unlock/lock in combat.")
		return
	end
	ns.char.locked = locked and true or false
	for _, h in ipairs(ns.movers) do h:SetShown(not ns.char.locked) end
	ns.Grid:Update()
	ns.fire("LOCK_CHANGED", ns.char.locked)
end

---------------------------------------------------------------------------------------------------
-- Rutnät: visas när ramarna är upplåsta, och ramar som släpps snäpper mot det
---------------------------------------------------------------------------------------------------
local Grid = {}
ns.Grid = Grid
local gridFrame, gridLines, gridBuilt = nil, {}, nil

function Grid:Config() return (ns.db and ns.db.grid) or { show = true, snap = true, size = 16 } end
function Grid:Size()
	local s = tonumber(self:Config().size) or 16
	return math.max(4, math.min(64, s))
end
function Grid:SnapOn() return self:Config().snap ~= false end

local function line(i)
	local t = gridLines[i]
	if not t then
		t = gridFrame:CreateTexture(nil, "BACKGROUND")
		gridLines[i] = t
	end
	t:ClearAllPoints()
	t:Show()
	return t
end

function Grid:Build()
	if not gridFrame then
		gridFrame = CreateFrame("Frame", "FarseerGrid", UIParent)
		gridFrame:SetAllPoints(UIParent)
		gridFrame:SetFrameStrata("BACKGROUND")
		gridFrame:EnableMouse(false)
		gridFrame:Hide()
		gridFrame:SetScript("OnSizeChanged", function() gridBuilt = nil; if gridFrame:IsShown() then Grid:Build() end end)
	end
	local size = self:Size()
	local w, h = UIParent:GetWidth(), UIParent:GetHeight()
	if gridBuilt == size .. ":" .. w .. ":" .. h then return end
	gridBuilt = size .. ":" .. w .. ":" .. h
	local n = 0
	local function draw(vertical, offset)
		n = n + 1
		local t = line(n)
		local center = offset == 0
		local major = (offset / size) % 4 == 0
		if center then t:SetColorTexture(1, 0.25, 0.25, 0.75)
		elseif major then t:SetColorTexture(0.3, 0.65, 1, 0.35)
		else t:SetColorTexture(1, 1, 1, 0.12) end
		if vertical then
			t:SetWidth(center and 2 or 1)
			t:SetPoint("TOP", gridFrame, "TOP", offset, 0)
			t:SetPoint("BOTTOM", gridFrame, "BOTTOM", offset, 0)
		else
			t:SetHeight(center and 2 or 1)
			t:SetPoint("LEFT", gridFrame, "LEFT", 0, offset)
			t:SetPoint("RIGHT", gridFrame, "RIGHT", 0, offset)
		end
	end
	-- Linjerna utgår från skärmens mitt, så att mittlinjen och snäppet stämmer överens
	for k = 0, math.floor(w / 2 / size) do
		draw(true, k * size)
		if k > 0 then draw(true, -k * size) end
	end
	for k = 0, math.floor(h / 2 / size) do
		draw(false, k * size)
		if k > 0 then draw(false, -k * size) end
	end
	for i = n + 1, #gridLines do gridLines[i]:Hide() end
end

function Grid:Update()
	local show = ns.char and not ns.char.locked and self:Config().show ~= false and not InCombatLockdown()
	if show then
		self:Build()
		gridFrame:Show()
	elseif gridFrame then
		gridFrame:Hide()
	end
end

-- Flyttar ramens mitt till närmaste rutnätspunkt (räknat från skärmens mitt) och sparar positionen
function Grid:Snap(frame, cfg)
	local cx, cy = frame:GetCenter()
	local ux, uy = UIParent:GetCenter()
	if not (cx and cy and ux and uy) then return false end
	local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
	local size = self:Size()
	local dx = math.floor((cx * s - ux) / size + 0.5) * size
	local dy = math.floor((cy * s - uy) / size + 0.5) * size
	cfg.point, cfg.relPoint, cfg.x, cfg.y = "CENTER", "CENTER", dx / s, dy / s
	frame:ClearAllPoints()
	frame:SetPoint("CENTER", UIParent, "CENTER", cfg.x, cfg.y)
	return true
end

-- I strid kan ramarna inte flyttas: göm rutnätet så länge
ns.listen("COMBAT_START", function() if gridFrame then gridFrame:Hide() end end)
ns.listen("COMBAT_END", function() Grid:Update() end)

---------------------------------------------------------------------------------------------------
-- Moduler
---------------------------------------------------------------------------------------------------
ns.modules = {}
function ns.module(name)
	local m = { name = name }
	table.insert(ns.modules, m)
	ns[name] = m
	return m
end

local function runAll(method)
	for _, m in ipairs(ns.modules) do
		if m[method] then
			local ok, err = pcall(m[method], m)
			if not ok then report(err) end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Sparad data
---------------------------------------------------------------------------------------------------
ns.DEFAULTS = {
	account = {
		macros = {
			mouseover = true,     -- [@mouseover] i skada/heal-makron
			focus = true,         -- [@focus] i interrupt/purge
			selfcast = true,      -- heal faller tillbaka på dig själv
			downrankKick = false, -- Earth Shock(Rank 1) som interrupt (experimentellt)
			perCharacter = false, -- karaktärsmakron (bara 18 platser) i stället för kontomakron (120)
			ranks = {},           -- downranking: [spell] = rank (tomt = Data/ClickCast.lua DOWNRANK_DEFAULT)
		},
		custom = {},              -- egna makron: { name, body, perChar }
		macroWritten = {},        -- [makronamn] = texten Farseer skrev (annan text i spelet = du har ändrat den)
		alert = { point = "TOP", x = 0, y = -160, scale = 1,
			mode = "always",          -- var varningar visas: always / group / instance / off
			quietInfo = true,         -- inget ljud för upplysningar (totem dog/gick ut, purge ...)
			speak = "off",            -- läs upp varningar: off / critical / advice (råd + kritiska)
		},
		grid = { show = true, snap = true, size = 16 },   -- rutnät + snäpp när ramarna är upplåsta
		fearMobs = {},            -- egna tillägg: [lowername] = "Namn"
		fearMobsRemoved = {},
		bossRules = {},           -- egna: [lowername] = { name = "...", totem = "..." }
		-- Egna påminnelser under en fight (Modules/FightReminders.lua): lista med
		-- { on, boss, trigger = "time"/"cast", at, every, cast, lead, spell, text }
		fightReminders = {},
		fightSeen = {},           -- bossar som setts i en fight (nyast först), att välja på i redigeraren
		minimap = true,
		gameMenu = true,          -- Farseer-knapp i Esc-menyn
		window = { scale = 1 },   -- inställningsfönstret: skala och var du lade det (point, x, y)
		classicUI = false,        -- Blizzards knappar/typsnitt i stället för Farseers tema (gäller efter /reload)
		testlist = {},            -- testlistan: [id] = "ok" / "bad" (Data/TestPlan.lua)
		profiles = {},            -- sparade profiler: [namn] = ögonblicksbild (Modules/Profiles.lua)
	},
	char = {
		mode = "PVE",
		autoMode = true,          -- PvP i BG/arena, PvE i dungeon/raid
		locked = true,
		situations = nil,         -- fylls från Data/Situations vid första inloggning
		callSet = 1,              -- vilken Call-spell addonet får skriva totems till (1-3)
		seqReset = 10,            -- /castsequence reset (sekunder)
		bars = {
			situations = { point = "BOTTOM", x = 0, y = 210, scale = 1, show = true, size = 36, perRow = 10 },
			counter = { point = "BOTTOM", x = 0, y = 256, scale = 1, show = true, size = 32 },
			totems = { point = "BOTTOM", x = -260, y = 210, scale = 1, show = true, size = 34 },
			reminders = { point = "BOTTOM", x = 260, y = 210, scale = 1, show = true, size = 34 },
			hud = { point = "BOTTOM", x = 0, y = 310, scale = 1, show = true, size = 30 },
			gear = { point = "BOTTOM", x = -260, y = 262, scale = 1, show = true, size = 28 },
			procs = { point = "BOTTOM", x = 0, y = 392, scale = 1, show = true, size = 36 },
			rez = { point = "BOTTOM", x = 260, y = 262, scale = 1, show = true, size = 34 },
			next = { point = "CENTER", x = 0, y = 120, scale = 1, show = true, size = 46 },
			rotation = { point = "CENTER", x = -330, y = 40, scale = 1, show = true, size = 30 },
		},
		-- Rotationen (Modules/NextSpell.lua, RotationList.lua): spec = "auto" följer talangerna, fireTotem = eld-totemet
		-- mot en fiende ("auto" = guidens), list = listans utseende (names / icons / row), listAlways = även utanför strid
		nextSpell = { spec = "auto", totem = true, aoe = true, cooldowns = false, key = true, label = false,
			fireTotem = "auto", list = "names", listAlways = false },
		-- Ljud när en stor cooldown blir redo igen (Modules/ReadySound.lua): spells[spell] = false stänger av en,
		-- sound = standardljudet, sounds[spell] = ett eget ljud för den spellen, speak = läs upp namnet
		readySound = { on = true, spells = {}, sound = "chime", sounds = {}, speak = false },
		fade = { enabled = false, alpha = 0.35 },   -- tona ned totembarerna utanför strid (musen över = full)
		counterTotems = {
			"Tremor Totem", "Poison Cleansing Totem", "Disease Cleansing Totem", "Grounding Totem",
			"Earthbind Totem", "Stoneclaw Totem", "Fire Resistance Totem", "Frost Resistance Totem",
			"Nature Resistance Totem", "Windwall Totem",
		},
		advisor = {
			enabled = true,
			fear = true,          -- fear/charm/sleep på dig -> Tremor
			fearMobs = true,      -- fear-mobs på target/nameplates -> Tremor
			pvpClass = true,      -- fiendens klass i PvP -> kontratotem
			pvpNearby = false,    -- även fiender som bara syns i närheten (annars: bara target/focus/de som targetar dig)
			dispel = true,        -- gift/sjukdom på gruppen -> Cleansing
			boss = true,          -- boss/zon -> resist-totem
			noTotems = true,      -- i strid utan totems
			callMissing = true,   -- föreslå Call när två eller fler av setets totems är nere
			aoe = true,           -- flera fiender nära: Magma Totem glöder och AoE-setet markeras
			aoeMin = 3,           -- ...från så här många fiender inom 10 yd
			groupComp = true,     -- rekommendera situation efter gruppens sammansättning
			sound = true,
			showText = true,
			soloQuiet = true,     -- solo utanför instanser: inget "DROP TOTEMS!", ingen räckvidds-/utgångsvarning
		},
		reminders = {
			shield = true,
			imbue = true,
			imbueMinutes = 5,
			preferWaterShield = false,
			waterInGroup = false,     -- Water Shield i grupp, Lightning Shield solo
			imbueSpell = "auto",
			offhand = true,           -- påminn om imbue på off-hand (dual wield)
			offhandSpell = "auto",    -- "auto" = Flametongue Weapon om du har den, annars samma som main hand
			oil = true,               -- vapenolja/slipsten (checklistan + påminnelse före pull)
		},
		hud = {
			cooldowns = true,     -- cooldown-ikoner
			hidden = {},          -- [spell eller "trinket13"] = true: dölj ikonen
			range = true,         -- räckvidd mot target (text + röda ikoner)
			flameShock = true,    -- Flame Shock-timer på target
			flameReal = true,     -- ...med den riktiga tiden från spelet (annars räknad från din cast)
			riptide = true,       -- Riptide per mål
			chainHealHint = true, -- "Chain Heal +25 %" när Riptide är ute
			swing = true,         -- swing timer
			swingCombatOnly = true,
			offSwing = true,      -- off-hand-swing (dual wield) under main hand
			flurrySwing = true,   -- Flurry-laddningar på swing-baren
			readyGlow = true,     -- Earth Shock/Stormstrike/Lava Burst glöder när de är redo (i strid, fientligt target)
		},
		totemAlerts = {
			death = true,         -- varna när ett totem dör i förtid (Grounding åt en spell ...)
			allTotems = false,    -- alla totems, inte bara de viktiga
			tremorPulse = true,   -- nedräkning till Tremor Totems nästa puls
			range = true,         -- markera totems vars buff inte når dig (utom räckhåll)
			rangeAlert = true,    -- ...och varna en gång per totem
			callButton = true,    -- Totemic Call-knapp på totembaren
			expire = true,        -- varna innan totems går ut
			expireSec = 20,       -- ...så här många sekunder innan
			expireLongOnly = true,-- bara totems som varar minst en minut (inte Searing/Magma)
			party = true,         -- vilka i gruppen saknar dina totembuffar (utanför strid)
			manaDim = true,       -- tona ned totemknappar du inte har mana till
			callAt = "player",    -- Totemic Call lägger totemen: "player" (vid dig), "cursor" (muspekaren), "aim" (sikte)
		},
		procs = {
			maelstrom = true,     -- Maelstrom Weapon-stackar
			maelstromSound = true,-- ljud vid 5 stackar
			-- Ljud som spelet spelar självt (även i strid): skölden faller av, Clearcasting, ny Maelstrom-stack
			soundShield = true, soundClearcast = false, soundMaelstrom = false,
			mwOverlay = true,     -- blixtbågar runt karaktären vid 5 stackar
			mwOverlaySize = 200,  -- ...bågarnas höjd
			mwOverlayDist = 130,  -- ...avstånd från skärmens mitt
			mwOverlayY = 0,       -- ...höjdled
			shield = true,        -- laddningar på Lightning/Water Shield
			shieldLow = 1,        -- varna vid så här få laddningar
			windfury = true,      -- "WINDFURY!" när det procar
			windfurySound = false,
			purge = true,         -- target har en buff som kan purgas
			purgeAlertPvp = true, -- ...och varna i PvP-läge
			mana = true,          -- låg mana: förslag (Mana Tide, Water Shield ...)
			manaPct = 25,
			enemyCasts = true,    -- target/focus castar: castbar + "Earth Shock!"
			enemyCastAlertPvp = true,
			dr = true,            -- diminishing returns på target
			assisted = true,      -- Blizzards förslag på nästa spell (om klienten har det)
			clearcast = true,     -- Elemental Focus (Clearcasting)
			stormstrike = true,   -- Stormstrike-buffen (nästa shock/bolt +20 %)
			flash = true,         -- blinka: Maelstrom vid 5, Stormstrike, Clearcasting och Flurry medan de är uppe
			flurry = false,       -- Flurry
			cdTimers = true,      -- nedräkning för Mana Tide Totem och Rage of the Farseer
			announce = false,     -- ...och meddelande i grupp-/raidchatten
			bossmods = true,      -- DBM/BigWigs: lys upp Tremor/Cleansing innan bossens fear/gift
			bossLead = 4,         -- ...så här många sekunder innan
			pullCheck = true,     -- pull-timer: påminnelse om totems, imbue och sköld
			fight = true,         -- egna påminnelser under en fight (listan är kontots: fightReminders)
			breath = true,        -- under vatten: Water Breathing / andning tar slut
		},
		spec = {
			auto = true,          -- känn av spec (talanger) och byt BiS-spec + profil
			setBis = true,
			profiles = { elemental = "", enhancement = "", restoration = "" },
			last = nil,           -- senast avkända spec
		},
		clickBackup = nil,        -- spelets click-cast-profil innan Farseer ändrade den
		gear = { auto = false, pve = "", pvp = "" },
		leveling = {
			announce = true,      -- skriv i chatten när nya ranker väntar hos trainern
			reagents = true,      -- varna när reagens tar slut
			readyCheck = true,    -- checklistan vid ready check
			checklist = true,     -- checklistan när du går in i en raid
			hitSpell = 17,
			hitMelee = 8,
		},
		profile = nil,            -- senast laddade/sparade profil
		bisSpec = "elemental",
		bisPhase = "prebis",
		learnedDur = {},          -- totemtider inlärda utanför strid
		bindLayer = { mod = "", keep = false },  -- keybind-mallar: lägg på Shift/Ctrl/Alt, behåll egna bindningar
		macroWritten = {},        -- som kontots macroWritten, för karaktärsmakron
		-- Varningar bredvid karaktären: vilka som är på, ikonstorlek, avstånd från mitten, höjdled.
		-- shieldSeen sätts när sköldens buff har lästs med ett känt ID.
		-- received = buffar från andra (rad ovanför karaktären, mitt i rx/ry), receivedSound = ljud när en kommer.
		-- keys = tangenten som castar spellen står på varningen.
		charAlerts = { flame = true, frost = true, stormstrike = true, firenova = true, shield = true, clearcast = true, riptide = true,
			poison = true, disease = true, size = 40, dist = 220, y = 0,
			received = true, receivedSound = true, rx = 0, ry = 260, keys = true },
		-- Förråd: on = varna, noInstances = inte i instanser. Per förråd: [key] = på/av och [key .. "Min"] = gräns
		-- (saknas de gäller standardvärdena i Modules/Supplies.lua).
		supplies = { on = true, noInstances = true },
		mwCost = {},              -- Lightning Bolts kostnad utan Maelstrom (id, zero) och om regeln 20 %/stack är bekräftad (ok)
		totemBuffSeen = {},       -- [totemnamn] = { [buffens spell-ID] = true }: buffar som setts på dig (räckvidd i strid)
	},
}

ns.on("ADDON_LOADED", function(_, name)
	if name ~= ADDON then return end
	-- Ny karaktär (inget sparat än): första-gången-fönstret visas
	ns.freshChar = type(FarseerCharDB) ~= "table" or next(FarseerCharDB) == nil
	FarseerDB = ns.merge(type(FarseerDB) == "table" and FarseerDB or {}, ns.DEFAULTS.account)
	FarseerCharDB = ns.merge(type(FarseerCharDB) == "table" and FarseerCharDB or {}, ns.DEFAULTS.char)
	ns.db = FarseerDB
	ns.char = FarseerCharDB
	runAll("OnLoad")
end)

ns.on("PLAYER_LOGIN", function()
	local _, class = UnitClass("player")
	ns.isShaman = (class == "SHAMAN")
	runAll("OnLogin")
	if ns.isShaman then
		runAll("OnShamanLogin")
		-- Upplåst vid /reload: visa handtagen och rutnätet igen
		if not ns.char.locked and not InCombatLockdown() then ns.setLocked(false) end
		ns.print("v%s loaded. Type |cffffd100/farseer|r for settings.", ns.VERSION)
	else
		ns.print("you're not playing a shaman: bars and warnings are disabled (macros and BiS still work).")
	end
end)
