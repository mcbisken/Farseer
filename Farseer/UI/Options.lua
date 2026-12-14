-- Huvudfönstret (/farseer eller minimap-ikonen): titelrad, sidomeny med grupperade flikar (ikon + namn)
-- och en yta där flikarna byggs första gången de visas.

local _, ns = ...
local UI = ns.UI
local T = ns.Theme
local C = T.C
local OP = ns.module("Options")

local SIDE = 188            -- sidomenyns bredd
local TOP = 52              -- titelradens höjd
local BODY_W, BODY_H = 876, 572
-- 21 flikar i 5 grupper ska få plats ovanför sidomenyns fot: 5 * 19 + 21 * 22 + 10 = 567 av 572 px
local TAB_H, TAB_STEP, GROUP_STEP = 21, 22, 19
local W, H = SIDE + BODY_W + 28, TOP + BODY_H + 28
local main
local tabs, tabButtons = {}, {}
local current

-- Grupper och ikoner i sidomenyn (flikar som inte står här hamnar sist under "More")
local GROUPS = {
	{ "General", { "overview", "settings", "layout", "supplies", "profiles", "test" } },
	{ "Totems", { "situations", "advisor", "raid" } },
	{ "Combat", { "combat", "rotation", "procs", "character", "alerts", "fight", "healing" } },
	{ "Setup", { "macros", "bindings" } },
	{ "Progress", { "leveling", "t05", "bis" } },
}
local ICONS = {
	overview = "Interface\\Icons\\INV_Misc_Book_09",
	settings = "Interface\\Icons\\INV_Misc_Gear_01",
	layout = "Interface\\Icons\\INV_Misc_EngGizmos_17",
	rotation = "Interface\\Icons\\Ability_Shaman_Stormstrike",
	supplies = "Interface\\Icons\\INV_Misc_Bag_08",
	character = "Interface\\Icons\\Spell_Nature_Lightning",
	profiles = "Interface\\Icons\\INV_Misc_Note_02",
	test = "Interface\\Icons\\INV_Misc_Spyglass_02",
	situations = "Interface\\Icons\\Spell_Nature_StoneSkinTotem",
	advisor = "Interface\\Icons\\Spell_Nature_TremorTotem",
	raid = "Interface\\Icons\\Spell_Nature_GroundingTotem",
	combat = "Interface\\Icons\\Spell_Nature_EarthShock",
	procs = "Interface\\Icons\\Spell_Nature_LightningShield",
	alerts = "Interface\\Icons\\Ability_Warrior_BattleShout",
	fight = "Interface\\Icons\\INV_Misc_PocketWatch_01",
	healing = "Interface\\Icons\\Spell_Nature_HealingWaveGreater",
	macros = "Interface\\Icons\\INV_Misc_Note_01",
	bindings = "Interface\\Icons\\INV_Misc_Key_03",
	leveling = "Interface\\Icons\\INV_Misc_Map_01",
	t05 = "Interface\\Icons\\Spell_Nature_Lightning",
	bis = "Interface\\Icons\\INV_Misc_Bag_10",
}
UI.TAB_ICONS = ICONS

-- En rad under flikens namn i titelraden: vad fliken är till för
local DESC = {
	overview = "Status, one-click setup and quick actions",
	settings = "General options, reminders and maintenance",
	layout = "Every Farseer frame: show, scale, size and position",
	supplies = "Water, Ankhs, potions, totem items and repairs",
	profiles = "Save, load and share your whole setup",
	test = "Checklist for testing Farseer in the game",
	situations = "Totem sets for each situation, PvE and PvP",
	advisor = "Warnings that tell you which totem is needed",
	raid = "Who drops what: totem assignments for the raid",
	combat = "Cooldown HUD, range, timers and equipment sets",
	rotation = "Your rotation as a list, the next spell and sounds when cooldowns are ready",
	procs = "Maelstrom, Windfury and other procs",
	character = "What is drawn around your character",
	alerts = "Combat alerts, boss mods and totem alerts",
	fight = "Your own alerts at a set time in a fight or when a boss casts",
	healing = "Click-casting and downranking",
	macros = "Macros from templates, and your own",
	bindings = "Keybind templates and key binding mode",
	leveling = "Trainer, checklist and hit caps",
	t05 = "Tier 0.5 quest chain progress",
	bis = "Best in slot lists per spec and phase",
}
UI.TAB_DESC = DESC

-- Titelradens knapp och sidomenyns fot följer läget (låst/upplåst, PvE/PvP)
local function updateChrome()
	if not main then return end
	local locked = ns.char.locked ~= false
	main.lock:SetText(locked and "Unlock frames" or "Lock frames")
	if locked then main.lock:UnlockHighlight() else main.lock:LockHighlight() end
	local mode = ns.Bars and ns.Bars:Mode() or "PVE"
	main.status:SetText((mode == "PVP" and "|cffff6060PvP|r" or "|cff60ff60PvE|r") .. " mode  ·  frames "
		.. (locked and "locked" or "|cffffd100unlocked|r"))
end

-- Flikmoduler registrerar sig här: build(panel) en gång, refresh(panel) varje gång fliken visas
function UI.AddTab(id, title, build, refresh)
	table.insert(tabs, { id = id, title = title, build = build, refresh = refresh })
end

local function paintTab(b, sel, hover)
	b.sel:SetShown(sel)
	b.bar:SetShown(sel)
	b.hover:SetShown(hover and not sel)
	if sel then
		b.text:SetTextColor(1, 1, 1)
		b.icon:SetDesaturated(false)
		b.icon:SetAlpha(1)
	else
		local c = hover and C.text or C.dim
		b.text:SetTextColor(c[1], c[2], c[3])
		b.icon:SetDesaturated(not hover)
		b.icon:SetAlpha(hover and 1 or 0.7)
	end
end

local function selectTab(id)
	for i, t in ipairs(tabs) do
		local sel = t.id == id
		if sel and not t.panel then
			t.panel = CreateFrame("Frame", nil, main.body)
			t.panel:SetAllPoints()
			local ok, err = pcall(t.build, t.panel)
			if not ok then ns.report(err) end
		end
		if t.panel then t.panel:SetShown(sel) end
		local b = tabButtons[i]
		b.selected = sel
		paintTab(b, sel, false)
		if sel then
			main.crumb:SetText(t.title)
			main.desc:SetText(DESC[t.id] or "")
			if sel and t.refresh then
				local ok, err = pcall(t.refresh, t.panel)
				if not ok then ns.report(err) end
			end
		end
	end
	current = id
	updateChrome()
end
UI.SelectTab = selectTab

-- Automatisk uppdatering (t.ex. PvE/PvP-byte vid zonbyte) får inte skriva över något man håller på att skriva
function UI.RefreshCurrent()
	if not (main and main:IsShown() and current) then return end
	-- Bara en ruta i det här fönstret räknas: chattrutan har fokus medan ett /farseer-kommando körs
	local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
	local hops = 0
	while type(focus) == "table" and focus.GetParent and hops < 30 do
		if focus == main then return end
		focus, hops = focus:GetParent(), hops + 1
	end
	selectTab(current)
end

-- Flikarna i sidomenyns ordning, med grupprubriker
local function ordered()
	local byId, used, out = {}, {}, {}
	for i, t in ipairs(tabs) do byId[t.id] = i end
	for _, g in ipairs(GROUPS) do
		local first = true
		for _, id in ipairs(g[2]) do
			if byId[id] then
				if first then table.insert(out, { group = g[1] }); first = false end
				table.insert(out, { index = byId[id] })
				used[id] = true
			end
		end
	end
	local rest = false
	for i, t in ipairs(tabs) do
		if not used[t.id] then
			if not rest then table.insert(out, { group = "More" }); rest = true end
			table.insert(out, { index = i })
		end
	end
	return out
end

local function makeTab(parent, i, t)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(SIDE - 16, TAB_H)
	b.sel = b:CreateTexture(nil, "BACKGROUND")
	b.sel:SetAllPoints()
	b.sel:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.14)
	b.hover = b:CreateTexture(nil, "BACKGROUND")
	b.hover:SetAllPoints()
	b.hover:SetColorTexture(1, 1, 1, 0.04)
	b.bar = b:CreateTexture(nil, "ARTWORK")
	b.bar:SetPoint("TOPLEFT")
	b.bar:SetPoint("BOTTOMLEFT")
	b.bar:SetWidth(3)
	b.bar:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(16, 16)
	b.icon:SetPoint("LEFT", 12, 0)
	b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b.icon:SetTexture(ICONS[t.id] or "Interface\\Icons\\INV_Misc_QuestionMark")
	b.text = b:CreateFontString(nil, "OVERLAY", T.Font("FarseerFontTab"))
	b.text:SetPoint("LEFT", b.icon, "RIGHT", 9, 0)
	b.text:SetText(t.title)
	b:SetScript("OnEnter", function(self) paintTab(self, self.selected, true) end)
	b:SetScript("OnLeave", function(self) paintTab(self, self.selected, false) end)
	b:SetScript("OnClick", function()
		PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
		selectTab(t.id)
	end)
	paintTab(b, false, false)
	tabButtons[i] = b
	return b
end

local function build()
	main = CreateFrame("Frame", "FarseerOptions", UIParent, "BackdropTemplate")
	main:SetSize(W, H)
	OP:ApplyWindow()
	main:SetFrameStrata("DIALOG")
	main:SetToplevel(true)
	main:SetClampedToScreen(true)
	main:SetMovable(true)
	main:EnableMouse(true)
	T.Skin(main, C.bg, C.border, 0.97)
	T.Shadow(main, 8)
	table.insert(UISpecialFrames, "FarseerOptions")

	-- Titelrad (dra i den för att flytta fönstret)
	local bar = CreateFrame("Frame", nil, main)
	bar:SetPoint("TOPLEFT", 1, -1)
	bar:SetPoint("TOPRIGHT", -1, -1)
	bar:SetHeight(TOP)
	bar:EnableMouse(true)
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnDragStart", function() main:StartMoving() end)
	bar:SetScript("OnDragStop", function()
		main:StopMovingOrSizing()
		-- Fönstret öppnas där du lade det
		local p, _, rp, x, y = main:GetPoint()
		local w = ns.db.window
		if p and type(x) == "number" and type(y) == "number" then w.point, w.relPoint, w.x, w.y = p, rp, x, y end
	end)
	local barBg = bar:CreateTexture(nil, "BACKGROUND")
	barBg:SetAllPoints()
	barBg:SetColorTexture(1, 1, 1, 1)
	if not T.Gradient(barBg, "VERTICAL", { C.side[1], C.side[2], C.side[3], 1 }, { 0.07, 0.09, 0.13, 1 }) then
		barBg:SetColorTexture(C.side[1], C.side[2], C.side[3], 1)
	end
	local glowLine = bar:CreateTexture(nil, "ARTWORK")
	glowLine:SetPoint("BOTTOMLEFT")
	glowLine:SetPoint("BOTTOMRIGHT")
	glowLine:SetHeight(1)
	glowLine:SetColorTexture(1, 1, 1, 1)
	if not T.Gradient(glowLine, "HORIZONTAL", { C.accent[1], C.accent[2], C.accent[3], 0.9 }, { C.accent[1], C.accent[2], C.accent[3], 0.05 }) then
		glowLine:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.5)
	end

	local iconFrame = CreateFrame("Frame", nil, bar)
	iconFrame:SetSize(32, 32)
	iconFrame:SetPoint("LEFT", 14, 0)
	local icon = iconFrame:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexture("Interface\\Icons\\Spell_Nature_BloodLust")
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	T.Border(iconFrame, { C.accent[1], C.accent[2], C.accent[3], 0.9 }, "OVERLAY", 0)
	local title = bar:CreateFontString(nil, "OVERLAY", T.Font("FarseerFontTitle"))
	title:SetPoint("TOPLEFT", iconFrame, "TOPRIGHT", 12, -1)
	title:SetText("FARSEER")
	pcall(title.SetSpacing, title, 0)
	local sub = bar:CreateFontString(nil, "OVERLAY", T.Font("FarseerFontDim"))
	sub:SetPoint("BOTTOMLEFT", iconFrame, "BOTTOMRIGHT", 12, 0)
	sub:SetText("Shaman toolkit for WoW: Forever")
	-- Versionen i en liten bricka
	local pill = CreateFrame("Frame", nil, bar, "BackdropTemplate")
	T.Skin(pill, { C.accent[1] * 0.25, C.accent[2] * 0.25, C.accent[3] * 0.3 }, C.accentDim, 1)
	local ver = pill:CreateFontString(nil, "OVERLAY", T.Font("FarseerFontAccent"))
	ver:SetPoint("CENTER", 0, 0)
	ver:SetText("v" .. tostring(ns.VERSION))
	local vw = tonumber(ver:GetStringWidth()) or 40
	pill:SetSize(math.max(40, vw + 14), 18)
	pill:SetPoint("LEFT", title, "RIGHT", 10, 0)
	local close = UI.IconButton(bar, 28, "×", function() main:Hide() end, C.bad)
	close:SetPoint("RIGHT", -12, 0)
	-- Snabbknappar: tangentläget och lås upp/lås ramarna
	local keys = UI.Button(bar, "Keybind mode", 104, 22, function()
		-- Fönstret ligger över barerna: stäng det, annars binds tangenter till knappar som ligger under det
		if not ns.KeyMode:Active() and not InCombatLockdown() then OP:Hide() end
		ns.KeyMode:Toggle()
	end, "Hover any Farseer button and press a key to bind it. Escape is done. Also /farseer kb.")
	keys:SetPoint("RIGHT", close, "LEFT", -10, 0)
	main.lock = UI.Button(bar, "Unlock frames", 112, 22, function()
		ns.setLocked(not ns.char.locked)
		updateChrome()
	end, "Unlocked: drag any Farseer frame to move it. Lock again when you are done.")
	main.lock:SetPoint("RIGHT", keys, "LEFT", -6, 0)
	-- Var du är: flikens namn och en rad om vad den gör
	main.crumb = bar:CreateFontString(nil, "OVERLAY", T.Font("FarseerFontHeader"))
	main.crumb:SetPoint("BOTTOMRIGHT", main.lock, "LEFT", -16, 1)
	main.crumb:SetJustifyH("RIGHT")
	main.desc = bar:CreateFontString(nil, "OVERLAY", T.Font("FarseerFontDim"))
	main.desc:SetPoint("TOPRIGHT", main.lock, "LEFT", -16, -2)
	main.desc:SetJustifyH("RIGHT")

	-- Sidomeny
	local side = CreateFrame("Frame", nil, main)
	side:SetPoint("TOPLEFT", 1, -(TOP + 1))
	side:SetPoint("BOTTOMLEFT", 1, 1)
	side:SetWidth(SIDE)
	local sideBg = side:CreateTexture(nil, "BACKGROUND")
	sideBg:SetAllPoints()
	sideBg:SetColorTexture(C.side[1], C.side[2], C.side[3], 1)
	local sideEdge = side:CreateTexture(nil, "BORDER")
	sideEdge:SetPoint("TOPRIGHT")
	sideEdge:SetPoint("BOTTOMRIGHT")
	sideEdge:SetWidth(1)
	sideEdge:SetColorTexture(C.border[1], C.border[2], C.border[3], 1)

	local y = -10
	for _, row in ipairs(ordered()) do
		if row.group then
			local g = side:CreateFontString(nil, "OVERLAY", T.Font("FarseerFontGroup"))
			g:SetPoint("TOPLEFT", side, "TOPLEFT", 20, y - 6)
			g:SetText(string.upper(row.group))
			-- Tunn linje efter gruppnamnet
			local gl = side:CreateTexture(nil, "ARTWORK")
			gl:SetPoint("LEFT", g, "RIGHT", 8, 0)
			gl:SetPoint("RIGHT", side, "RIGHT", -12, 0)
			gl:SetHeight(1)
			gl:SetColorTexture(C.border[1], C.border[2], C.border[3], 0.8)
			y = y - GROUP_STEP
		else
			local b = makeTab(side, row.index, tabs[row.index])
			b:SetPoint("TOPLEFT", side, "TOPLEFT", 8, y)
			y = y - TAB_STEP
		end
	end

	-- Fot i sidomenyn
	local footLine = side:CreateTexture(nil, "ARTWORK")
	footLine:SetPoint("BOTTOMLEFT", side, "BOTTOMLEFT", 12, 26)
	footLine:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -12, 26)
	footLine:SetHeight(1)
	footLine:SetColorTexture(C.border[1], C.border[2], C.border[3], 0.8)
	main.status = side:CreateFontString(nil, "OVERLAY", T.Font("FarseerFontGroup"))
	main.status:SetPoint("BOTTOMLEFT", side, "BOTTOMLEFT", 20, 9)
	main.status:SetJustifyH("LEFT")

	-- Flikarnas yta
	main.body = CreateFrame("Frame", nil, main)
	main.body:SetPoint("TOPLEFT", main, "TOPLEFT", SIDE + 14, -(TOP + 14))
	main.body:SetSize(BODY_W, BODY_H)

	-- Mjuk intoning
	local ok, fade = pcall(function()
		local g = main:CreateAnimationGroup()
		local a = g:CreateAnimation("Alpha")
		a:SetFromAlpha(0)
		a:SetToAlpha(1)
		a:SetDuration(0.14)
		return g
	end)
	main.fadeIn = ok and fade or nil
	main:SetScript("OnShow", function()
		if main.fadeIn then main.fadeIn:Play() end
		PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_OPEN or 839)
	end)
	main:SetScript("OnHide", function()
		UI.HideMenu()
		PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_CLOSE or 840)
	end)
	main:Hide()
end

-- Fönstrets skala och plats (ns.db.window): där du lade det senast, annars mitt på skärmen
function OP:ApplyWindow()
	if not main then return end
	local w = ns.db.window
	local scale = tonumber(w.scale) or 1
	main:SetScale(math.min(1.5, math.max(0.6, scale)))
	main:ClearAllPoints()
	if w.point and type(w.x) == "number" and type(w.y) == "number" then
		main:SetPoint(w.point, UIParent, w.relPoint or w.point, w.x, w.y)
	else
		main:SetPoint("CENTER")
	end
end
function OP:ResetWindow()
	local w = ns.db.window
	w.point, w.relPoint, w.x, w.y = nil, nil, nil, nil
	self:ApplyWindow()
end
function OP:Frame() return main end

function OP:Toggle(tab)
	if not main then build() end
	if main:IsShown() and (not tab or tab == current) then
		main:Hide()
		return
	end
	main:Show()
	selectTab(tab or current or tabs[1].id)
end
function OP:Hide() if main then main:Hide() end end
function OP:Open(tab)
	if not main then build() end
	main:Show()
	selectTab(tab or current or tabs[1].id)
end

UI.WIDTH, UI.HEIGHT = BODY_W, BODY_H - 28

---------------------------------------------------------------------------------------------------
-- Minimap-ikon (egen, dras runt kartan)
---------------------------------------------------------------------------------------------------
local mini
local function placeMini()
	local a = math.rad(ns.db.minimapAngle or 215)
	local r = (Minimap:GetWidth() / 2) + 6
	mini:ClearAllPoints()
	mini:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

function OP:BuildMinimap()
	if mini or not Minimap then return end
	mini = CreateFrame("Button", "FarseerMinimapButton", Minimap)
	mini:SetSize(31, 31)
	mini:SetFrameStrata("MEDIUM")
	mini:SetFrameLevel(8)
	mini:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
	mini:RegisterForDrag("LeftButton")
	mini:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local bg = mini:CreateTexture(nil, "BACKGROUND")
	bg:SetSize(20, 20)
	bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	bg:SetPoint("TOPLEFT", 7, -5)
	local ic = mini:CreateTexture(nil, "ARTWORK")
	ic:SetSize(18, 18)
	ic:SetTexture("Interface\\Icons\\Spell_Nature_BloodLust")
	ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	ic:SetPoint("TOPLEFT", 7, -6)
	local border = mini:CreateTexture(nil, "OVERLAY")
	border:SetSize(53, 53)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetPoint("TOPLEFT")
	mini:SetScript("OnClick", function(_, button)
		if button == "RightButton" then
			ns.setLocked(not ns.char.locked)
			ns.print(ns.char.locked and "bars locked." or "bars unlocked — drag to move, right-click the icon again to lock.")
		elseif button == "MiddleButton" then
			if ns.Bars then ns.Bars:SetMode(ns.Bars:WantedMode() == "PVP" and "PVE" or "PVP") end
		else
			OP:Toggle()
		end
	end)
	mini:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function()
			local mx, my = Minimap:GetCenter()
			local cx, cy = GetCursorPosition()
			local s = Minimap:GetEffectiveScale()
			ns.db.minimapAngle = math.deg(math.atan2(cy / s - my, cx / s - mx))
			placeMini()
		end)
	end)
	mini:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	mini:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		Farseer_OnCompartmentEnter(nil, self, true)
	end)
	mini:SetScript("OnLeave", function() GameTooltip:Hide() end)
	placeMini()
	mini:SetShown(ns.db.minimap ~= false)
end

function OP:SetMinimapShown(show)
	ns.db.minimap = show and true or false
	if mini then mini:SetShown(show) end
end

---------------------------------------------------------------------------------------------------
-- Spelets Settings-panel och addon-facket
---------------------------------------------------------------------------------------------------
function OP:RegisterSettings()
	if not (Settings and Settings.RegisterCanvasLayoutCategory) then return end
	local panel = CreateFrame("Frame")
	local function leave(fn)
		return function()
			if InCombatLockdown() then ns.print("not in combat.") return end
			if SettingsPanel and SettingsPanel.Close then pcall(SettingsPanel.Close, SettingsPanel, true) end
			fn()
		end
	end
	local iconFrame = CreateFrame("Frame", nil, panel)
	iconFrame:SetSize(44, 44)
	iconFrame:SetPoint("TOPLEFT", 16, -16)
	local icon = iconFrame:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexture("Interface\\Icons\\Spell_Nature_BloodLust")
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	T.Border(iconFrame, { C.accent[1], C.accent[2], C.accent[3], 0.9 }, "OVERLAY", 0)
	local t = UI.Label(panel, "Farseer", "GameFontNormalHuge", { 0.2, 0.6, 1 })
	t:SetPoint("TOPLEFT", iconFrame, "TOPRIGHT", 12, -2)
	local v = UI.Label(panel, "Shaman toolkit for WoW: Forever  ·  v" .. tostring(ns.VERSION), "GameFontHighlightSmall")
	v:SetPoint("BOTTOMLEFT", iconFrame, "BOTTOMRIGHT", 12, 2)
	local d = UI.Label(panel, "All settings are in Farseer's own window. Open it from here, from the minimap icon, "
		.. "from the Esc menu or with /farseer.")
	d:SetPoint("TOPLEFT", iconFrame, "BOTTOMLEFT", 0, -14)
	d:SetWidth(520)
	local b = UI.PrimaryButton(panel, "Open Farseer", 160, 28, leave(function() OP:Open() end))
	b:SetPoint("TOPLEFT", d, "BOTTOMLEFT", 0, -14)
	local kb = UI.Button(panel, "Keybind mode", 130, 28, leave(function() ns.KeyMode:Toggle() end),
		"Hover any Farseer button and press a key to bind it. Escape is done.")
	kb:SetPoint("LEFT", b, "RIGHT", 8, 0)
	local lk = UI.Button(panel, "Unlock / lock frames", 160, 28, leave(function() ns.setLocked(not ns.char.locked) end),
		"Unlocked: drag any Farseer frame to move it.")
	lk:SetPoint("LEFT", kb, "RIGHT", 8, 0)
	local cmds = UI.Label(panel, "|cffffd100/farseer|r  open this window\n|cffffd100/farseer kb|r  keybind mode\n"
		.. "|cffffd100/farseer lock|r  unlock or lock the frames\n|cffffd100/farseer setup|r  the first-time questions again\n"
		.. "|cffffd100/farseer report|r  a report to copy when something looks wrong\n|cffffd100/farseer help|r  every command",
		"GameFontHighlightSmall")
	cmds:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -18)
	pcall(cmds.SetSpacing, cmds, 4)
	local ok, cat = pcall(Settings.RegisterCanvasLayoutCategory, panel, "Farseer")
	if ok and cat then pcall(Settings.RegisterAddOnCategory, cat) end
end

---------------------------------------------------------------------------------------------------
-- Esc-menyn: en Farseer-knapp. Menyn bygger om sina knappar varje gång den visas (InitButtons), så
-- knappen läggs till efteråt och flyttas till före Logout-sektionen (annars hamnar den under
-- "Return to Game"). Äldre meny utan InitButtons: en egen knapp under menyn.
---------------------------------------------------------------------------------------------------
local menuHooked, menuOwn
local function openFromMenu()
	PlaySound(SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION or 852)
	local menu = rawget(_G, "GameMenuFrame")
	if menu and HideUIPanel then pcall(HideUIPanel, menu) end
	OP:Open()
end
OP.OpenFromMenu = openFromMenu

local function addMenuButton(menu)
	if ns.db.gameMenu == false then return end
	local list = menu.buttons
	local n = type(list) == "table" and #list or 0
	local b = menu:AddButton("|cff3da5ffFarseer|r", openFromMenu)
	if not b then return end
	OP.menuButton = b
	if n == 0 or type(b.layoutIndex) ~= "number" then return end
	-- Logout är första knappen i den sista sektionen före "Return to Game"
	local stop = n
	if menu.closeButton then
		for i = n, 1, -1 do
			if list[i] == menu.closeButton then stop = i - 1 break end
		end
	end
	local first
	for i = stop, 1, -1 do
		if list[i].topPadding then first = list[i] break end
	end
	local at = first and first.layoutIndex
	if type(at) ~= "number" then return end
	for i = 1, n do
		local x = list[i]
		if type(x.layoutIndex) == "number" and x.layoutIndex >= at then x.layoutIndex = x.layoutIndex + 1 end
	end
	b.layoutIndex = at
	b.topPadding = nil
	if menu.MarkDirty then pcall(menu.MarkDirty, menu) end
end

function OP:HookGameMenu()
	local menu = rawget(_G, "GameMenuFrame")
	if menuHooked or type(menu) ~= "table" then return menuHooked == true end
	menuHooked = true
	if type(menu.InitButtons) == "function" and type(menu.AddButton) == "function" and hooksecurefunc then
		hooksecurefunc(menu, "InitButtons", function(self)
			local ok, err = pcall(addMenuButton, self)
			if not ok then ns.report(err) end
		end)
	else
		menuOwn = UI.Button(menu, "Farseer", 150, 24, openFromMenu)
		menuOwn:SetPoint("TOP", menu, "BOTTOM", 0, -4)
		menuOwn:SetShown(ns.db.gameMenu ~= false)
		if menu.HookScript then
			menu:HookScript("OnShow", function() menuOwn:SetShown(ns.db.gameMenu ~= false) end)
		end
		OP.menuButton = menuOwn
	end
	return true
end

function OP:SetGameMenu(on)
	ns.db.gameMenu = on and true or false
	if menuOwn then menuOwn:SetShown(on and true or false) end
end

function Farseer_OnCompartmentClick(_, button)
	if button == "RightButton" then ns.setLocked(not ns.char.locked) else OP:Toggle() end
end

function Farseer_OnCompartmentEnter(_, frame, owned)
	if not owned then GameTooltip:SetOwner(frame or UIParent, "ANCHOR_LEFT") end
	GameTooltip:SetText("Farseer")
	local mode = ns.Bars and ns.Bars:Mode() or "PVE"
	GameTooltip:AddLine("Mode: " .. (mode == "PVP" and "|cffff6060PvP|r" or "|cff60ff60PvE|r"), 1, 1, 1)
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Left-click: settings", 0.6, 0.8, 1)
	GameTooltip:AddLine("Right-click: unlock / lock bars", 0.6, 0.8, 1)
	GameTooltip:AddLine("Middle-click: toggle PvE/PvP", 0.6, 0.8, 1)
	GameTooltip:AddLine("Drag: move the icon", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end

function Farseer_OnCompartmentLeave() GameTooltip:Hide() end

function OP:OnLogin()
	self:BuildMinimap()
	self:RegisterSettings()
	-- Esc-menyn kan laddas senare än Farseer
	if not self:HookGameMenu() then
		ns.on("ADDON_LOADED", function() OP:HookGameMenu() end)
	end
	-- Den öppna fliken visar annars gamla värden efter en laddad profil, ett spec-byte eller lås/lås upp
	for _, msg in ipairs({ "MODE_CHANGED", "PROFILE_LOADED", "SPEC_CHANGED", "LOCK_CHANGED" }) do
		ns.listen(msg, function() UI.RefreshCurrent() end)
	end
end
