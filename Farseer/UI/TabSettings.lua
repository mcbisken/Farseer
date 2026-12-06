-- Inställningar: allmänt (minimap, Esc-meny, fönstret, utseende), påminnelser och underhåll.
-- Ramarna (visa, skala, storlek, lås upp, rutnät, toning) står på fliken Frames (UI\TabLayout.lua).

local _, ns = ...
local UI = ns.UI

local widgets = {}
local function track(w) table.insert(widgets, w); return w end

local LW, RX, RW = 428, 440, 436

local function imbueItems(first)
	local items = { { text = first, value = "auto" } }
	for _, s in ipairs(ns.IMBUES) do
		local k = ns.Spellbook:Knows(s)
		table.insert(items, { text = s, value = s, icon = ns.spellIcon(s), color = k and nil or { 0.55, 0.55, 0.55 } })
	end
	return items
end

local function resetCharacter()
	if InCombatLockdown() then ns.print("can't reset in combat."); return end
	UI.Confirm("Reset ALL Farseer settings for this character (situations, bars, warnings)? "
		.. "Macros and keybinds in the game are not touched. Type /reload afterwards.", function()
		if InCombatLockdown() then ns.print("can't reset in combat."); return end
		-- Säkerhetskopiorna av spelets keybinds och click-cast ska finnas kvar, annars går de inte att återställa
		local keep = { bindBackup = ns.copy(FarseerCharDB.bindBackup), bindSet = ns.copy(FarseerCharDB.bindSet),
			clickBackup = ns.copy(FarseerCharDB.clickBackup), lastPreset = FarseerCharDB.lastPreset }
		ns.assign(FarseerCharDB, ns.DEFAULTS.char)
		for k, v in pairs(keep) do FarseerCharDB[k] = v end
		if type(FarseerCharDB.bindBackup) ~= "table" then FarseerCharDB.bindBackup = {} end
		ns.Bars:OnLoad()
		ns.BindingEngine:OnLoad()
		ns.print("settings reset — type /reload.")
	end)
end

local function build(p)
	-- Vänster: allmänt
	local gen = UI.Card(p, "General", LW, 230)
	gen:SetPoint("TOPLEFT", 0, 0)
	local g = UI.Stack(gen, 6)
	g:Add(track(UI.Check(gen, "Minimap icon", function() return ns.db.minimap ~= false end,
		function(v) ns.Options:SetMinimapShown(v) end, "Left-click: settings. Right-click: unlock. Middle-click: PvE/PvP.")))
	g:Add(track(UI.Check(gen, "Farseer button in the Esc menu", function() return ns.db.gameMenu ~= false end,
		function(v) ns.Options:SetGameMenu(v) end, "A Farseer button in the game menu (Escape) that opens this window.")))
	g:Add(track(UI.Check(gen, "Auto PvE/PvP by zone", function() return ns.char.autoMode end,
		function(v) ns.char.autoMode = v; if v and ns.isShaman then ns.Bars:AutoMode() end end,
		"PvP sets in battlegrounds and arenas, PvE sets in dungeons and raids.")))
	g:Add(track(UI.Check(gen, "Classic look (Blizzard style, needs /reload)", function() return ns.db.classicUI == true end,
		function(v)
			ns.db.classicUI = v
			ns.print("look: %s after /reload.", v and "classic" or "Farseer")
		end, "Blizzard's own buttons, checkboxes, dropdowns and fonts, and no Farseer borders on the bars (the window frames keep their dark look). Use it if the new controls render badly.")), 30)
	g:Add(track(UI.Stepper(gen, "Window scale", 0.6, 1.5, 0.05, function() return ns.db.window.scale or 1 end,
		function(v) ns.db.window.scale = v; ns.Options:ApplyWindow() end, "%.2f",
		"Size of this window. It opens where you last dragged it.")), 30, 6)
	local center = UI.Button(gen, "Center this window", 170, 24, function() ns.Options:ResetWindow() end,
		"Puts the window back in the middle of the screen.")
	g:Add(center, 30, 6)
	local gnote = UI.Note(gen, "Show, scale and size of every frame: the Frames tab.", LW - 24)
	g:Add(gnote, 18, 6)

	-- Vänster: underhåll
	local mt = UI.Card(p, "Maintenance", LW, 136)
	mt:SetPoint("TOPLEFT", gen, "BOTTOMLEFT", 0, -10)
	local dbg = UI.Button(mt, "Test report", 128, 24, function() ns.Report:Show() end,
		"Client features, test list, load and errors in one box to copy. Also /farseer report.")
	dbg:SetPoint("TOPLEFT", 12, -UI.CARD_TOP - 2)
	local wiz = UI.Button(mt, "Setup wizard", 128, 24, function()
		if InCombatLockdown() then ns.print("setup opens after combat.") return end
		ns.Options:Hide()
		ns.Setup:Show()
	end, "The first-time questions again: spec, keybinds, alerts, look. Nothing changes until Finish.")
	wiz:SetPoint("LEFT", dbg, "RIGHT", 8, 0)
	local wipeChar = UI.Button(mt, "Reset character", 128, 24, resetCharacter,
		"All Farseer settings for this character back to the defaults. Asks first.")
	wipeChar:SetPoint("LEFT", wiz, "RIGHT", 8, 0)
	local info = UI.Note(mt, "The test report is what to copy when something looks wrong. Reset character keeps the "
		.. "backups of your keybinds and click-cast, so they can still be restored.", LW - 24)
	info:SetPoint("TOPLEFT", dbg, "BOTTOMLEFT", 0, -12)

	-- Höger: påminnelser
	local rem = ns.char.reminders
	local rc = UI.Card(p, "Reminders (shield and weapon imbue)", RW, 340)
	rc:SetPoint("TOPLEFT", p, "TOPLEFT", RX, 0)
	local r = UI.Stack(rc, 6)
	r:Add(track(UI.Check(rc, "Remind about shield", function() return rem.shield end, function(v) rem.shield = v end)))
	r:Add(track(UI.Check(rc, "Prefer Water Shield", function() return rem.preferWaterShield end, function(v)
		rem.preferWaterShield = v
		ns.Reminders:Refresh()
		ns.MacroEngine:RefreshSoon(1.5)   -- FS Shield
	end, "The shield button and the FS Shield macro use Water Shield (if you have the talent).")), 24, 18)
	r:Add(track(UI.Check(rc, "Water Shield in groups", function() return rem.waterInGroup end, function(v)
		rem.waterInGroup = v
		ns.Reminders:Refresh()
	end, "Solo: Lightning Shield. In a group: Water Shield (if you have it). Switches after combat.")), 32, 18)
	r:Add(track(UI.Check(rc, "Remind about weapon imbue", function() return rem.imbue end, function(v) rem.imbue = v end,
		"Automatic: Windfury > Flametongue > Rockbiter for Enhancement. Elemental and Restoration get no imbue reminder — pick an imbue below to get one.")))
	r:Add(track(UI.Check(rc, "Remind about off-hand imbue", function() return rem.offhand ~= false end, function(v)
		rem.offhand = v
		ns.Reminders:Refresh()
	end, "Dual wield: a third button lights up when your off-hand weapon has no imbue. Click it to cast the imbue on the off-hand.")), 24, 18)
	r:Add(track(UI.Check(rc, "Weapon oil/stone in checklist", function() return rem.oil ~= false end,
		function(v) rem.oil = v end,
		"In Forever oils and sharpening stones stack with imbues. Casters: Wizard/Mana Oil. Enhancement: sharpening stones or weightstones.")), 30, 18)
	r:Add(track(UI.Stepper(rc, "Warn when imbue < (min)", 1, 30, 1, function() return rem.imbueMinutes or 5 end,
		function(v) rem.imbueMinutes = v end)), 36, 6)
	local il = UI.Label(rc, "Imbue button casts:", "GameFontNormalSmall")
	r:Add(il, 28, 6)
	local drop = track(UI.Dropdown(rc, 200, function()
		return rem.imbueSpell == "auto" and "Automatic (best)" or rem.imbueSpell
	end, function() return imbueItems("Automatic (best)") end, function(v) rem.imbueSpell = v; ns.Reminders:Refresh() end))
	drop:SetPoint("LEFT", il, "LEFT", 150, 0)
	-- Off-hand: samma lista, "auto" = Flametongue Weapon. Dropdownerna står i linje under varandra.
	local ol = UI.Label(rc, "Off-hand casts:", "GameFontNormalSmall")
	r:Add(ol, 32, 6)
	local odrop = track(UI.Dropdown(rc, 200, function()
		return rem.offhandSpell == "auto" and "Automatic (Flametongue)" or rem.offhandSpell
	end, function() return imbueItems("Automatic (Flametongue)") end, function(v) rem.offhandSpell = v; ns.Reminders:Refresh() end))
	odrop:SetPoint("LEFT", ol, "LEFT", 150, 0)
	local rnote = UI.Note(rc, "The reminder buttons are the frame \"Reminders (shield / imbue)\" on the Frames tab. "
		.. "Click a lit button to cast what is missing.", RW - 24)
	r:Add(rnote, 30, 6)
end

local function refresh()
	for _, w in ipairs(widgets) do if w.Refresh then w:Refresh() end end
end

UI.AddTab("settings", "Settings", build, refresh)
