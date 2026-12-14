-- Frames: alla Farseers ramar i en tabell (visa, skala, storlek), lås upp/lås, rutnät och toning.

local _, ns = ...
local UI = ns.UI

local widgets = {}
local function track(w) table.insert(widgets, w); return w end

-- Vad som ritas om när en ram ändras
local APPLY = {
	bars = function() ns.fire("BARS_LAYOUT") end,
	hud = function() ns.fire("HUD_CHANGED") end,
	procs = function() ns.fire("PROCS_CHANGED") end,
	gear = function() if ns.Gear then ns.Gear:Layout() end end,
}

-- key, namn, apply, { min, max, standard } för storlek (nil = ingen), tips
local FRAMES = {
	{ "situations", "Situation buttons", "bars", { 20, 64, 36 }, "One button per totem set. Left-click: next totem, right-click: the whole set." },
	{ "counter", "Counter totems", "bars", { 20, 64, 32 }, "Tremor, Grounding, Earthbind and the other reactive totems." },
	{ "totems", "Totem timers", "bars", { 20, 64, 34 }, "Your standing totems with time left. Right-click removes one." },
	{ "reminders", "Reminders (shield / imbue)", "bars", { 20, 64, 34 }, "Buttons that light up when your shield or weapon imbue is missing." },
	{ "rez", "Resurrect button", "bars", { 20, 64, 34 }, "Shown when someone in your group is dead." },
	{ "hud", "Combat HUD", "hud", { 18, 56, 30 }, "Cooldowns, range and timers. More on the Combat tab." },
	{ "procs", "Procs box", "procs", { 20, 64, 36 }, "Maelstrom, Windfury and other procs. More on the Procs tab." },
	{ "gear", "Equipment sets", "gear", { 18, 48, 28 }, "Buttons for your equipment sets. More on the Combat tab." },
	{ "next", "Next spell", "bars", { 24, 80, 46 }, "The suggested next spell. More on the Rotation tab." },
	{ "rotation", "Rotation list", "bars", { 20, 56, 30 }, "Your whole priority list, the step to press now marked. More on the Rotation tab." },
	{ "alert", "Warning box", "bars", nil, "The big warning with icon and text. Where it may appear is set on the Alerts tab." },
}
UI.LAYOUT_FRAMES = FRAMES

local function cfgFor(key)
	if key == "alert" then return ns.db.alert end
	return ns.char.bars[key]
end

local function resetPositions()
	for key, cfg in pairs(ns.char.bars) do
		local d = ns.DEFAULTS.char.bars[key]
		if d then cfg.point, cfg.relPoint, cfg.x, cfg.y, cfg.scale = d.point, nil, d.x, d.y, d.scale end
	end
	local a = ns.DEFAULTS.account.alert
	ns.db.alert.point, ns.db.alert.relPoint, ns.db.alert.x, ns.db.alert.y, ns.db.alert.scale = a.point, nil, a.x, a.y, a.scale
	for _, fn in pairs(APPLY) do fn() end
	UI.RefreshCurrent()
	ns.print("positions reset.")
end
UI.ResetPositions = resetPositions

local lockButton

local function build(p)
	-- Vänster: tabellen
	local ROW = 28
	local card = UI.Card(p, "Frames", 500, UI.CARD_TOP + 22 + #FRAMES * ROW + 44)
	card:SetPoint("TOPLEFT", 0, 0)
	card.note:SetText("show  ·  scale  ·  size")
	local X_SCALE, X_SIZE = 270, 380
	local hs = UI.Label(card, "Scale", "GameFontDisableSmall")
	hs:SetPoint("TOPLEFT", card, "TOPLEFT", X_SCALE + 32, -UI.CARD_TOP)
	local hz = UI.Label(card, "Size", "GameFontDisableSmall")
	hz:SetPoint("TOPLEFT", card, "TOPLEFT", X_SIZE + 36, -UI.CARD_TOP)
	local y = -(UI.CARD_TOP + 20)
	for i, f in ipairs(FRAMES) do
		local key, apply = f[1], APPLY[f[3]]
		-- Varannan rad lite ljusare: lättare att följa raden till stegarna
		if i % 2 == 1 then
			local band = card:CreateTexture(nil, "BORDER")
			band:SetPoint("TOPLEFT", card, "TOPLEFT", 1, y + 2)
			band:SetPoint("TOPRIGHT", card, "TOPRIGHT", -1, y + 2)
			band:SetHeight(ROW)
			band:SetColorTexture(1, 1, 1, 0.025)
		end
		if key == "alert" then
			local l = UI.Label(card, f[2])
			l:SetPoint("TOPLEFT", card, "TOPLEFT", 33, y - 5)
		else
			local show = track(UI.Check(card, f[2], function() return cfgFor(key).show end,
				function(v) cfgFor(key).show = v; apply() end, f[5]))
			show:SetPoint("TOPLEFT", card, "TOPLEFT", 6, y)
		end
		local scale = track(UI.Stepper(card, nil, 0.5, 2, 0.05, function() return cfgFor(key).scale or 1 end,
			function(v) cfgFor(key).scale = v; apply() end, "%.2f"))
		scale:SetPoint("TOPLEFT", card, "TOPLEFT", X_SCALE, y)
		if f[4] then
			local s = f[4]
			local size = track(UI.Stepper(card, nil, s[1], s[2], 2, function() return cfgFor(key).size or s[3] end,
				function(v) cfgFor(key).size = v; apply() end))
			size:SetPoint("TOPLEFT", card, "TOPLEFT", X_SIZE, y)
		end
		y = y - ROW
	end
	local per = track(UI.Stepper(card, "Situation buttons per row", 1, 10, 1,
		function() return ns.char.bars.situations.perRow or 10 end,
		function(v) ns.char.bars.situations.perRow = v; APPLY.bars() end))
	per:SetPoint("TOPLEFT", card, "TOPLEFT", 12, y - 8)
	per.label:SetWidth(214)

	local info = UI.Note(p, "Secure buttons, keybinds and macros can't change in combat: Farseer applies the change when "
		.. "combat ends. The Maelstrom arcs, the alerts next to your character and the buffs from others are placed on the "
		.. "Around you tab.", 490)
	info:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 4, -10)

	-- Höger: flytta, rutnät, toning
	local RX, RW = 512, 364
	local move = UI.Card(p, "Move frames", RW, 142)
	move:SetPoint("TOPLEFT", p, "TOPLEFT", RX, 0)
	lockButton = UI.PrimaryButton(move, "Unlock frames", 150, 26, function() ns.setLocked(not ns.char.locked) end,
		"Unlocked: every Farseer frame gets a blue handle you can drag. Lock again when you are done.")
	lockButton:SetPoint("TOPLEFT", 12, -UI.CARD_TOP - 2)
	local reset = UI.Button(move, "Reset positions", 150, 26, function()
		UI.Confirm("Put every Farseer frame back where it was from the start?", resetPositions)
	end, "Position and scale of all frames back to the defaults. Sizes are kept.")
	reset:SetPoint("LEFT", lockButton, "RIGHT", 8, 0)
	local mnote = UI.Note(move, "Also: right-click the minimap icon, the button in the title bar, or /farseer lock. "
		.. "Hold Shift while dropping a frame to place it freely.", RW - 24)
	mnote:SetPoint("TOPLEFT", lockButton, "BOTTOMLEFT", 0, -10)

	local grid = ns.db.grid
	local gc = UI.Card(p, "Grid", RW, 122)
	gc:SetPoint("TOPLEFT", move, "BOTTOMLEFT", 0, -10)
	local gs = UI.Stack(gc, 6)
	gs:Add(track(UI.Check(gc, "Show grid when unlocked", function() return grid.show ~= false end,
		function(v) grid.show = v; ns.Grid:Update() end,
		"A grid over the screen while you move Farseer frames. Red lines mark the screen center.")))
	gs:Add(track(UI.Check(gc, "Snap frames to the grid", function() return grid.snap ~= false end,
		function(v) grid.snap = v end,
		"Frames snap to the nearest grid point when you let go. Hold Shift while dropping for free placement.")), 28)
	gs:Add(track(UI.Stepper(gc, "Grid size", 4, 64, 4, function() return grid.size or 16 end,
		function(v) grid.size = v; ns.Grid:Update() end)), 26, 6)

	local fd = ns.char.fade
	local fcard = UI.Card(p, "Fade out of combat", RW, 122)
	fcard:SetPoint("TOPLEFT", gc, "BOTTOMLEFT", 0, -10)
	local fs = UI.Stack(fcard, 6)
	fs:Add(track(UI.Check(fcard, "Fade totem bars out of combat", function() return fd.enabled end, function(v)
		fd.enabled = v
		ns.Bars:ApplyFade()
	end, "Situation, counter and timer bars are see-through out of combat. Full in combat and under the mouse.")), 28)
	fs:Add(track(UI.Stepper(fcard, "Faded opacity", 0, 0.9, 0.05, function() return fd.alpha or 0.35 end,
		function(v) fd.alpha = v; ns.Bars:ApplyFade() end, "%.2f")), 28, 6)
	local fnote = UI.Note(fcard, "0 hides the bars completely until you enter combat or point at them.", RW - 24)
	fs:Add(fnote, 20, 6)
end

local function refresh()
	for _, w in ipairs(widgets) do if w.Refresh then w:Refresh() end end
	if lockButton then lockButton:SetText(ns.char.locked ~= false and "Unlock frames" or "Lock frames") end
end

UI.AddTab("layout", "Frames", build, refresh)
