-- Aura-grindar: låter spelet självt avgöra om en buff/debuff finns på en enhet, även i strid.
--
-- I strid kan ett addon inte läsa auror i Forever. Spelets egen aura-container kan, och den ändrar
-- storlek efter sitt innehåll. En grind bygger på det (som ShamanAlerts gör): containern rymmer högst
-- ett element som är lika brett som bilden och ligger osynlig på bildens plats. Ett urklipp hänger i
-- containerns högra kant:
--   saknas (active = false): utan aura ligger urklippet över bilden. Kommer auran växer containern en
--                            bildbredd och urklippet glider av bilden.
--   finns  (active = true):  urklippet ligger en bildbredd till vänster och glider in över bilden
--                            först när auran finns.
-- Addonet läser aldrig auran: det ritar i grindens innehåll och spelet avgör om det syns. Det addonet
-- själv vet (strid, target, vilket totem som står) styr grindens "visual" med SetShown.
-- Grindar byggs bara utanför strid och när auror går att läsa.

local _, ns = ...
local AG = {}
ns.AuraGate = AG

local CONTAINER_ADDON = "Blizzard_AuraContainer"
local TEMPLATE = "CustomAuraContainerTemplate"
local HOST = "DisableUntrustedLayoutScriptsTemplate"   -- ramar vars läge beror på en aura-knapp

-- Är aurorna låsta just nu (strid, encounter, PvP-match)? Ett secret svar räknas som ja.
function AG.AurasSecret()
	if not (C_Secrets and C_Secrets.ShouldAurasBeSecret) then return false end
	local ok, v = pcall(C_Secrets.ShouldAurasBeSecret)
	if not ok then return false end
	return ns.isSecret(v) or v == true
end

-- Får en grind byggas nu?
function AG.Locked() return (InCombatLockdown() and true or false) or AG.AurasSecret() end

-- Mallen ligger i Blizzards addon: ladda det om det inte redan är laddat (utanför strid)
function AG.Load()
	if InCombatLockdown() or not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.LoadAddOn) then return end
	if ns.get(C_AddOns.IsAddOnLoaded, CONTAINER_ADDON) then return end
	pcall(C_AddOns.LoadAddOn, CONTAINER_ADDON)
end

local function quiet(f)
	pcall(f.EnableMouse, f, false)
	pcall(f.SetMouseClickEnabled, f, false)
	pcall(f.SetMouseMotionEnabled, f, false)
end

-- En ram med layout-mallen (vanlig ram om klienten saknar den)
function AG.Frame(parent)
	local ok, f = pcall(CreateFrame, "Frame", nil, parent, HOST)
	if not ok or not f then f = CreateFrame("Frame", nil, parent) end
	quiet(f)
	return f
end

-- Filter per spell-ID (en egen tabell per container). nil = spelet väljer själv via filtersträngen.
function AG.Filter(ids)
	if not ids then return nil end
	local set, any = {}, false
	for _, id in ipairs(ids) do set[id] = true; any = true end
	if not any then return nil end
	return { includeSpellIDs = set }
end

local Gate = {}
Gate.__index = Gate

-- Det addonet själv vet: visa eller dölj (spelet avgör resten)
function Gate:SetShown(show)
	show = show and true or false
	if self.shown == show then return end
	self.shown = show
	self.visual:SetShown(show)
end

-- Stäng grinden (utanför strid). Ramar kan inte tas bort, bara stängas av och döljas.
function Gate:Drop()
	self.dropped = true
	pcall(self.container.SetEnabled, self.container, false)
	pcall(self.container.Hide, self.container)
	for _, f in ipairs(self.frames) do pcall(f.Hide, f) end
end

-- Bygg en grind. opts:
--   unit, filter           enheten och filtersträngen ("HELPFUL", "HARMFUL|PLAYER", ...)
--   ids                    spell-ID:n som räknas (lista), eller nil = allt som filtret släpper igenom.
--                          Spelet matchar bara ID:n för buffar på vänliga enheter och debuffar på fiender.
--   candidates             spelets egna kandidatfilter i stället för ids, t.ex.
--                          { includeDispelTypes = { Poison = true } } (Blizzard_CustomAuraContainer.lua)
--   active                 true = innehållet syns när auran finns, false = när den saknas
--   width, height          innehållets storlek (fast: en ny storlek kräver en ny grind)
--   place(host)            sätter innehållets plats (SetPoint på värdramen)
--   strata, level          lager för urklippet (valfritt)
--   scale                  skala (när platsen följer en skalad ram)
-- Ger grinden (gate.visual = ramen att rita i), eller nil och orsaken.
function AG.New(opts)
	if AG.Locked() then return nil, "locked" end
	local axis = AnchorUtil and AnchorUtil.FlowLayoutAxis and AnchorUtil.FlowLayoutAxis.Horizontal
	if axis == nil then return nil, "AnchorUtil.FlowLayoutAxis is missing in this client" end
	local w, h = opts.width, opts.height
	local g = setmetatable({ frames = {}, shown = false, opts = opts }, Gate)
	local ok, err = pcall(function()
		local scale = type(opts.scale) == "number" and opts.scale > 0 and opts.scale or 1
		local host = AG.Frame(UIParent)
		host:SetScale(scale)
		host:SetSize(w, h)
		opts.place(host)
		table.insert(g.frames, host)
		g.host = host

		local c = CreateFrame("AuraContainer", nil, UIParent, TEMPLATE .. "," .. HOST)
		g.container = c
		c:SetScale(scale)
		c:SetEnabled(false)
		c:Hide()
		c:SetAlpha(0)
		c:ClearAllPoints()
		c:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)

		local clip = AG.Frame(UIParent)
		table.insert(g.frames, clip)
		if opts.strata then pcall(clip.SetFrameStrata, clip, opts.strata) end
		if opts.level then pcall(clip.SetFrameLevel, clip, opts.level) end
		clip:SetScale(scale)
		clip:SetClipsChildren(true)
		clip:SetSize(w, h)
		clip:ClearAllPoints()
		clip:SetPoint("TOPLEFT", c, "TOPRIGHT", opts.active and -(w + 1) or -1, 0)
		g.clip = clip

		-- Innehållet sitter på den fasta värdramen: bara urklippet rör sig
		local content = AG.Frame(clip)
		content:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
		content:SetSize(w, h)
		local visual = AG.Frame(content)
		visual:SetAllPoints(content)
		visual:Hide()
		g.content, g.visual = content, visual

		c:SetFlowLayoutAxis(axis)
		c:SetFlowLayoutAnchorPoint("TOPLEFT")
		c:SetFlowLayoutGrowthDirection(1, -1)
		c:SetFlowLayoutPadding(0, 0, 0, 0)
		c:SetFlowLayoutMaximumLineSize(w + 2)
		c:AddAuraGroup("present", opts.filter, {
			maxFrameCount = 1,
			candidateFilters = opts.candidates or AG.Filter(opts.ids),
			layout = { elementWidth = w + 1, elementHeight = h, elementSpacing = 0, lineSpacing = 0,
				groupSpacing = 0, groupLineSpacing = 0 },
			initializeFrame = function(button)
				button:SetSize(1, 1)
				button:EnableMouse(false)
			end,
		})
		if c.SetAuraGroupMaxFrameCount then pcall(c.SetAuraGroupMaxFrameCount, c, "present", 1) end
		c:SetUnit(opts.unit)
		c:SetEnabled(true)
		c:Show()
		c:UpdateAllAuras()
	end)
	if not ok then
		if g.container then
			pcall(g.container.SetEnabled, g.container, false)
			pcall(g.container.Hide, g.container)
		end
		for _, f in ipairs(g.frames) do pcall(f.Hide, f) end
		return nil, tostring(err)
	end
	return g
end
