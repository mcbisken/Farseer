-- v2.6: Maelstrom runt karaktären. Spelets aura-container ritar en blixtbåge på var sida vid 5 stackar
-- (även i strid); utan container ritas bågarna av vanliga ramar när stackarna går att läsa.

local ns = FARSEER_NS
local test, check = TEST, CHECK
local PC = ns.Procs

-- Falsk container: sparar varje container, dess slots och staplarna spelet skulle fylla
local function fakeContainers(made, opts)
	opts = opts or {}
	local realCreate = CreateFrame
	rawset(_G, "CreateFrame", function(kind, name, parent, template)
		if kind ~= "AuraContainer" then return realCreate(kind, name, parent, template) end
		if opts.fail then error("CreateFrame: unknown frame type 'AuraContainer'") end
		local c = realCreate("Frame", name, parent)
		c.template, c.slots = template, {}
		function c:SetUnit(u) self.unit = u end
		function c:SetEnabled(v) self.enabled = v end
		function c:AddAuraSlot(slot, filter, o)
			local b = realCreate("Frame", nil, c)
			local s = { name = slot, filter = filter, opts = o, button = b, bars = {} }
			function b:SetApplicationBar(bar, o2) table.insert(s.bars, { bar = bar, opts = o2 }) end
			function b:SetIcon() end
			function b:SetApplicationCount() end
			function b:SetDurationCooldown() end
			table.insert(self.slots, s)
			if not opts.noButton then o.initializeFrame(b) end
			return b
		end
		table.insert(made, c)
		return c
	end)
	return function() rawset(_G, "CreateFrame", realCreate) end
end

-- Bara overlayens containrar (den har slots som heter mwLeft/mwRight)
local function overlays(made)
	local out = {}
	for _, c in ipairs(made) do
		if c.slots[1] and c.slots[1].name == "mwLeft" then table.insert(out, c) end
	end
	return out
end

local function learnMW()
	MOCK.learn("Maelstrom Weapon")
	ns.Spellbook:Scan()
	MOCK.runTimers()
end

local function reset()
	MOCK.combat = false
	MOCK.auras.player = {}
	local c = ns.char.procs
	c.mwOverlay, c.mwOverlaySize, c.mwOverlayDist, c.mwOverlayY = true, 200, 130, 0
	PC:ResetMaelstromOverlay()
	MOCK.time = MOCK.time + 10
	MOCK.runTimers()
	PC:UpdateOverlayFallback()
end

-- Värdets x-led i ramens första ankare (CENTER, UIParent, CENTER, x, y)
local function anchor(f)
	local p = f.__points[#f.__points]
	return p and p[4], p and p[5]
end

test("v25: Maelstrom runt karaktären byggs i spelets container", function()
	learnMW()
	reset()
	check(ns.DEFAULTS.char.procs.mwOverlay == true, "på som standard")
	local made = {}
	local restore = fakeContainers(made)
	local ov = PC:SetupMaelstromOverlay()
	restore()
	check(type(ov) == "table", "overlayen byggd")
	local c = overlays(made)[1]
	check(c ~= nil and #overlays(made) == 1, "en container")
	check(c.template == "CustomAuraContainerTemplate", "rätt template")
	check(c.unit == "player", "följer spelaren")
	check(c.enabled == true and c:IsShown(), "påslagen och synlig")
	check(#c.slots == 2 and c.slots[2].name == "mwRight", "en slot per sida")
	for i, s in ipairs(c.slots) do
		check(s.filter == "HELPFUL", "buffar (" .. s.name .. ")")
		check(s.opts.candidateFilters.includeSpellIDs[408505], "filter på Maelstrom-buffen (" .. s.name .. ")")
		check(#s.bars == 1 and s.bars[1].opts.maxApplications == 5, "stapeln blir full vid 5 (" .. s.name .. ")")
		check(s.bars[1].opts.minApplications == nil, "stapeln räknar från 0, så 1-4 står utanför urklippet")
		-- Stapeln är fem steg bred (bildens bredd 100 + marginal 8) och ligger i ett urklipp på knappen
		check(s.bars[1].bar:GetWidth() == (100 + 8) * 5, "fem steg bred (" .. tostring(s.bars[1].bar:GetWidth()) .. ")")
		local host = ov.hosts[i]
		local x, y = anchor(host)
		check(x == (i == 1 and -130 or 130) and y == 0, "sidan " .. s.name .. " står " .. tostring(x) .. " från mitten")
		check(host:GetWidth() == 100 and host:GetHeight() == 200, "bågen är 100 x 200")
	end
	check(c.slots[1].opts.candidateFilters ~= c.slots[2].opts.candidateFilters, "varje slot har sitt eget filter")
	check(PC:MaelstromOverlayState() == "active (drawn by the game)", "debug: " .. PC:MaelstromOverlayState())
	check(PC:MaelstromOverlay() == ov, "aktiv")
	-- Byggs bara en gång
	restore = fakeContainers(made)
	check(PC:SetupMaelstromOverlay() == ov, "samma overlay nästa gång")
	PC:SetupBoxes()
	restore()
	check(#overlays(made) == 1, "ingen ny container utan ändrade mått")
	-- Spelet ritar: de vanliga ramarna används inte
	MOCK.auras.player = { { name = "Maelstrom Weapon", spellId = 408505, applications = 5, auraInstanceID = 77 } }
	PC:UpdateOverlayFallback()
	check(PC:MaelstromOverlayPreview() == nil, "ingen dubbel båge när spelet ritar")
	reset()
	MOCK.unlearn("Maelstrom Weapon")
end)

test("v25: overlayen väntar i strid och med låsta auror, och stängs av", function()
	learnMW()
	reset()
	local made = {}
	local restore = fakeContainers(made)
	MOCK.combat = true
	check(PC:SetupMaelstromOverlay() == nil, "i strid: byggs inte")
	MOCK.combat = false
	local oldSecrets = rawget(_G, "C_Secrets")
	rawset(_G, "C_Secrets", { ShouldAurasBeSecret = function() return true end })
	check(PC:SetupMaelstromOverlay() == nil, "auror secret: byggs inte")
	rawset(_G, "C_Secrets", oldSecrets)
	check(#overlays(made) == 0, "ingen container än")
	check(PC:MaelstromOverlayState() == "not built", "debug: not built")
	-- Utan talangen
	MOCK.unlearn("Maelstrom Weapon")
	ns.Spellbook:Scan()
	MOCK.runTimers()
	check(PC:SetupMaelstromOverlay() == nil and #overlays(made) == 0, "utan Maelstrom Weapon: inget")
	learnMW()
	-- Byggs efter striden (COMBAT_END bygger containrarna)
	MOCK.combat = true
	MOCK.fire("PLAYER_REGEN_DISABLED")
	MOCK.combat = false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	MOCK.runTimers()
	check(#overlays(made) == 1 and PC:MaelstromOverlay() ~= nil, "byggd när striden är över")
	local c = overlays(made)[1]
	-- Av: containern stängs
	ns.char.procs.mwOverlay = false
	check(PC:SetupMaelstromOverlay() == nil, "avstängd")
	check(c.enabled == false and not c:IsShown(), "containern avstängd och dold")
	check(PC:MaelstromOverlay() == nil and PC:MaelstromOverlayState() == "off", "debug: off")
	-- På igen: en ny
	ns.char.procs.mwOverlay = true
	check(type(PC:SetupMaelstromOverlay()) == "table" and #overlays(made) == 2, "på igen: byggs på nytt")
	restore()
	reset()
	MOCK.unlearn("Maelstrom Weapon")
end)

test("v25: ändrade mått visas direkt och bygger om containern en gång", function()
	learnMW()
	reset()
	local made = {}
	local restore = fakeContainers(made)
	local first = PC:SetupMaelstromOverlay()
	local old = overlays(made)[1]
	-- Tre klick på stegaren: förhandsvisning direkt, en enda ombyggnad efteråt
	local c = ns.char.procs
	for _, d in ipairs({ 140, 150, 160 }) do
		c.mwOverlayDist = d
		PC:MaelstromOverlayChanged()
	end
	local pv = PC:MaelstromOverlayPreview()
	check(pv ~= nil, "bågarna visas direkt")
	local x = anchor(pv.tex[1])
	local x2 = anchor(pv.tex[2])
	check(x == -160 and x2 == 160, "förhandsvisningen står på det nya avståndet (" .. tostring(x) .. ")")
	check(#overlays(made) == 1, "ingen ombyggnad medan man klickar")
	MOCK.time = MOCK.time + 4
	MOCK.runTimers()
	check(#overlays(made) == 2, "en ombyggnad efteråt (" .. #overlays(made) .. ")")
	check(old.enabled == false and not old:IsShown(), "den gamla containern är avstängd")
	check(not first.hosts[1]:IsShown(), "de gamla platserna är dolda")
	local now = PC:MaelstromOverlay()
	check(now ~= first and anchor(now.hosts[2]) == 160, "nya platser 160 från mitten")
	check(PC:MaelstromOverlayPreview() == nil, "förhandsvisningen släcks efter 3 s")
	-- Storlek och höjdled, och gränser för trasiga värden
	c.mwOverlaySize, c.mwOverlayY = 300, 40
	check(PC:SetupMaelstromOverlay() ~= now, "ny storlek bygger om")
	local h = PC:MaelstromOverlay().hosts[1]
	local _, y = anchor(h)
	check(h:GetWidth() == 150 and h:GetHeight() == 300 and y == 40, "150 x 300, 40 uppåt")
	c.mwOverlaySize, c.mwOverlayDist, c.mwOverlayY = "x", 9999, -9999
	local w, hh, dist, yy = PC.MaelstromOverlayDims()
	check(w == 100 and hh == 200 and dist == 500 and yy == -300, "trasiga värden hålls inom gränserna")
	-- I strid: förhandsvisningen går, ombyggnaden väntar
	c.mwOverlaySize, c.mwOverlayDist, c.mwOverlayY = 200, 130, 0
	PC:SetupMaelstromOverlay()
	local n = #overlays(made)
	MOCK.combat = true
	c.mwOverlayDist = 200
	PC:MaelstromOverlayChanged()
	check(PC:MaelstromOverlayPreview() ~= nil, "förhandsvisning även i strid")
	MOCK.time = MOCK.time + 4
	MOCK.runTimers()
	check(#overlays(made) == n, "ingen ombyggnad i strid")
	MOCK.combat = false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	MOCK.runTimers()
	check(#overlays(made) == n + 1 and anchor(PC:MaelstromOverlay().hosts[2]) == 200, "ombyggd efter striden")
	-- Avstängd i inställningarna: förhandsvisningen släcks genast
	PC:PreviewMaelstromOverlay(3)
	c.mwOverlay = false
	PC:MaelstromOverlayChanged()
	check(PC:MaelstromOverlayPreview() == nil, "av: inget visas")
	MOCK.time = MOCK.time + 4
	MOCK.runTimers()
	check(PC:MaelstromOverlay() == nil, "av: containern borta")
	restore()
	reset()
	MOCK.unlearn("Maelstrom Weapon")
end)

test("v25: utan container tänds bågarna när stackarna går att läsa", function()
	learnMW()
	reset()
	local made = {}
	local restore = fakeContainers(made, { fail = true })
	check(PC:SetupMaelstromOverlay() == false, "ingen container -> false")
	check(PC:SetupMaelstromOverlay() == false, "försöker inte igen varje gång")
	restore()
	check(PC:MaelstromOverlayState():find("unavailable", 1, true), "debug: unavailable")
	local function stacks(n)
		MOCK.auras.player = n and { { name = "Maelstrom Weapon", spellId = 408505, applications = n, auraInstanceID = 78 } } or {}
		MOCK.tick(1)
	end
	stacks(4)
	check(PC:MaelstromOverlayPreview() == nil, "4 stackar: inget")
	stacks(5)
	local pv = PC:MaelstromOverlayPreview()
	check(pv ~= nil, "5 stackar: bågarna tänds")
	check(anchor(pv.tex[1]) == -130 and anchor(pv.tex[2]) == 130, "en på var sida")
	check(pv.tex[1]:GetWidth() == 100 and pv.tex[1]:GetHeight() == 200, "100 x 200")
	stacks(nil)
	check(PC:MaelstromOverlayPreview() == nil, "använda: släcks")
	-- Gömd procs-ruta: bågarna följer ändå stackarna
	local was = ns.char.bars.procs.show
	PC:SetShown(false)
	stacks(5)
	check(PC:MaelstromOverlayPreview() ~= nil, "procs-rutan gömd: bågarna tänds ändå")
	stacks(nil)
	PC:SetShown(was)
	-- Avstängd: tänds inte
	stacks(5)
	ns.char.procs.mwOverlay = false
	MOCK.tick(1)
	check(PC:MaelstromOverlayPreview() == nil, "avstängd: inget")
	reset()
	MOCK.unlearn("Maelstrom Weapon")
end)

test("v25: fliken Around you har reglagen och rapporten nämner overlayen", function()
	learnMW()
	reset()
	ns.Options:Open("character")
	local found = {}
	local function walk(w)
		local t = w.__text
		-- Knappen själv går före sin text (det är knappen som klickas); den första med texten gäller
		if type(t) == "string" and (not found[t] or (w.__kind == "Button" and found[t].__kind ~= "Button")) then found[t] = w end
		for _, ch in ipairs(w.__children or {}) do walk(ch) end
	end
	walk(_G.FarseerOptions or UIParent)
	check(found["Maelstrom around your character"] ~= nil, "rubriken finns")
	check(found["Lightning arcs at 5 stacks"] ~= nil, "kryssrutan finns")
	check(found["Distance from the middle"] ~= nil, "avståndet finns")
	local b = found["Show for 3 seconds"]
	check(b ~= nil, "knappen finns")
	if b then
		b:Click()
		check(PC:MaelstromOverlayPreview() ~= nil, "knappen visar bågarna")
	end
	local ok, text = pcall(function() return ns.Report:Text() end)
	check(ok and type(text) == "string" and text:find("Maelstrom around character", 1, true), "rapporten har raden")
	local planned
	for _, it in ipairs(ns.TEST_PLAN) do if it.id == "mwoverlay" then planned = true end end
	check(planned, "testlistan har punkten")
	ns.Options:Hide()
	reset()
	MOCK.unlearn("Maelstrom Weapon")
end)
