-- Rotationslistan: hela prioritetslistan för din spec på skärmen, i guidens ordning (Data\Rotation.lua).
-- Steget som gäller nu har guldkant, steg som går att trycka lyser och resten är nedtonade. Vilket steg som
-- gäller avgör Modules\NextSpell.lua (NX:Steps), från dina egna casts. Med flera fiender nära dig byts listan
-- mot den för flera fiender; Restoration får grupplistan i en raid och ingen markering (vem som är skadad
-- går inte att se), bara eld-totemet.

local _, ns = ...
local RL = ns.module("RotationList")

local MAX = 8             -- rader som byggs (den längsta listan har 7 steg)
local GAP = 3
local HEAD = 14           -- raden överst som säger vilken lista som visas
local NAME_W = 124
local frame
local rows = {}
local previewUntil = 0
local capacity            -- antal rader ramen är byggd för (nil = räkna om)

local function cfg() return ns.char.nextSpell end
local function bar() return ns.char.bars.rotation end

-- "names" = kolumn med namn, "icons" = kolumn med bara ikoner, "row" = rad
function RL:Style()
	local v = cfg().list
	if v == "icons" or v == "row" then return v end
	return "names"
end

-- Ramen byggs för specens längsta lista, så att den inte hoppar när listan byts mitt i striden
function RL:Capacity()
	if capacity then return capacity end
	local NX = ns.NextSpell
	local spec = NX:Spec()
	local n = spec and math.max(NX:Count(spec, "single"), NX:Count(spec, "aoe")) or 0
	capacity = math.max(3, math.min(MAX, n))
	return capacity
end

local function makeRow(i)
	local T = ns.Theme
	local row = CreateFrame("Frame", nil, frame)
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetAllPoints()
	row.num = row:CreateFontString(nil, "OVERLAY", T.Font("FarseerFontKey"))
	row.num:SetPoint("TOPLEFT", 2, -2)
	row.num:SetText(i)
	row.key = row:CreateFontString(nil, "OVERLAY", T.Font("FarseerFontKey"))
	row.key:SetPoint("BOTTOMRIGHT", -2, 2)
	row.name = row:CreateFontString(nil, "OVERLAY", T.Font("FarseerFontLabel"))
	row.name:SetPoint("LEFT", row, "RIGHT", 6, 0)
	row.name:SetWidth(NAME_W)
	row.name:SetJustifyH("LEFT")
	if row.name.SetWordWrap then row.name:SetWordWrap(false) end
	T.SkinIcon(row)
	-- Guldkant runt steget som gäller nu
	row.hot = T.Border(row, { 1, 0.82, 0, 1 }, "OVERLAY", 1)
	row.hot:SetShown(false)
	row:Hide()
	return row
end

function RL:Build()
	if frame then return frame end
	local b = bar()
	frame = CreateFrame("Frame", "FarseerRotationList", UIParent)
	frame:SetFrameStrata("MEDIUM")
	frame.title = frame:CreateFontString(nil, "OVERLAY", ns.Theme.Font("FarseerFontLabel"))
	frame.title:SetPoint("TOPLEFT", 0, 0)
	frame.title:SetTextColor(0.75, 0.75, 0.75)
	for i = 1, MAX do rows[i] = makeRow(i) end
	ns.placeFrame(frame, b)
	ns.makeMovable(frame, b, "Farseer: rotation")
	frame:Hide()
	self:Layout()
	return frame
end

function RL:Layout()
	if not frame then return end
	local b = bar()
	local size = tonumber(b.size) or 30
	local style = self:Style()
	local n = self:Capacity()
	for i, row in ipairs(rows) do
		row:SetSize(size, size)
		row:ClearAllPoints()
		if style == "row" then
			row:SetPoint("TOPLEFT", frame, "TOPLEFT", (i - 1) * (size + GAP), -HEAD)
		else
			row:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -HEAD - (i - 1) * (size + GAP))
		end
		row.name:SetShown(style == "names")
		row.spell = nil   -- tangent och namn skrivs om
	end
	if style == "row" then
		frame:SetSize(n * (size + GAP) - GAP, HEAD + size)
	else
		frame:SetSize(size + (style == "names" and NAME_W + 6 or 0), HEAD + n * (size + GAP) - GAP)
	end
	ns.placeFrame(frame, b)
	self:Update()
end

function RL:Frame() return frame end

-- Raderna som visas nu: { spell, state } med state = "now" (tryck), "ready" (går att trycka) eller "wait"
function RL:Rows()
	local out = {}
	if not (frame and frame:IsShown()) then return out end
	for _, row in ipairs(rows) do
		if row:IsShown() then table.insert(out, { spell = row.spell, state = row.state }) end
	end
	return out
end

local function paint(row, s, live)
	if row.spell ~= s.spell then
		row.spell = s.spell
		row.icon:SetTexture(ns.spellIcon(s.spell))
		local key = cfg().key ~= false and ns.BindingEngine:SpellKey(s.spell) or nil
		row.key:SetText(key and ns.BindingEngine:ShortKey(key) or "")
		row.name:SetText(s.spell)
	end
	-- Utanför strid (förhandsvisning, "även utanför strid") lyser allt: listan är då bara en påminnelse
	local now = live and s.pick
	local lit = not live or s.lit
	row.state = now and "now" or (lit and "ready" or "wait")
	row:SetAlpha(lit and 1 or 0.4)
	row.icon:SetDesaturated(not lit)
	-- Utom räckvidd: röd ikon på steget som gäller (du behöver gå närmare, inte trycka)
	if now and ns.HUD.InRange(s.spell) == false then row.icon:SetVertexColor(1, 0.35, 0.35) else row.icon:SetVertexColor(1, 1, 1) end
	row.hot:SetShown(now)
	if now then row.name:SetTextColor(1, 0.82, 0) else row.name:SetTextColor(1, 1, 1) end
	row:Show()
end

function RL:Update()
	if not frame then return end
	local b = bar()
	if not b.show or not ns.isShaman then frame:Hide() return end
	local NX = ns.NextSpell
	local now = GetTime()
	local spec = NX:Spec()
	local demo = now < previewUntil or not ns.char.locked
	local combat = InCombatLockdown() and true or false
	local show = demo or (spec ~= nil and (combat or cfg().listAlways == true))
	-- Listorna gäller PvE: inte mot en fientlig spelare
	if show and not demo and ns.get(UnitIsPlayer, "target") == true and ns.get(UnitCanAttack, "player", "target") == true then
		show = false
	end
	if not show then frame:Hide() return end
	local steps, _, mode = NX:Steps(now, spec)
	-- Markeringen gäller i strid: mot ett fientligt mål, eller för en healer (bara eld-totemet markeras då)
	local live = combat and not demo and (spec == "restoration" or NX.HostileTarget())
	for i, row in ipairs(rows) do
		local s = steps and steps[i]
		if s then paint(row, s, live) else row:Hide(); row.spell = nil end
	end
	frame.title:SetText(spec and ns.ROTATION_MODES[spec][mode] or "Rotation")
	frame:Show()
end

function RL:Preview(seconds)
	self:Build()
	previewUntil = GetTime() + (seconds or 3)
	self:Update()
	C_Timer.After((seconds or 3) + 0.05, function() RL:Update() end)
end

function RL:State()
	if not bar().show then return "off" end
	local NX = ns.NextSpell
	local spec = NX:Spec()
	if not spec then return "no list: spec unknown (pick one on the Rotation tab)" end
	local steps, _, mode = NX:Steps(nil, spec)
	local names = {}
	for _, s in ipairs(steps) do table.insert(names, s.pick and ("[" .. s.spell .. "]") or s.spell) end
	return string.format("%s, %s: %s", spec, ns.ROTATION_MODES[spec][mode]:lower(),
		#names > 0 and table.concat(names, " > ") or "no spells learned yet")
end

function RL:OnShamanLogin()
	self:Build()
	ns.every(0.1, "rotation-list", function() RL:Update() end)
	ns.listen("PLAYER_CAST", function() RL:Update() end)
	for _, msg in ipairs({ "BARS_LAYOUT", "PROFILE_LOADED", "LOCK_CHANGED", "SPELL_KEYS_CHANGED", "SPEC_CHANGED", "SPELLS_CHANGED" }) do
		ns.listen(msg, function() capacity = nil; RL:Layout() end)
	end
end
