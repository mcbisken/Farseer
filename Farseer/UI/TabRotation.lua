-- Rotation: förslaget om nästa spell (Modules\NextSpell.lua) och ljud när en stor cooldown är redo
-- (Modules\ReadySound.lua).

local _, ns = ...
local UI = ns.UI

local widgets = {}
local function track(w) table.insert(widgets, w); return w end

local LW, RX, RW = 468, 480, 396
local SPECS = {
	{ text = "Automatic (your talents)", value = "auto" },
	{ text = "Enhancement", value = "enhancement" },
	{ text = "Elemental", value = "elemental" },
}
local listText

local function build(p)
	local c = ns.char.nextSpell
	local bar = ns.char.bars.next
	local function changed() ns.fire("BARS_LAYOUT") end

	local card = UI.Card(p, "Next spell", LW, 404)
	card:SetPoint("TOPLEFT", 0, 0)
	card.note:SetText("Enhancement  ·  Elemental")
	local s = UI.Stack(card, 6)
	s:Add(track(UI.Check(card, "Show the next spell", function() return bar.show end, function(v) bar.show = v; changed() end,
		"One icon with the spell the priority list says to press now. Shown in combat with a hostile target that is not "
			.. "a player. Move it by unlocking the frames.")), 30)
	local ll = UI.Label(card, "Priority list:", "GameFontNormalSmall")
	s:Add(ll, 32, 6)
	local drop = track(UI.Dropdown(card, 210, function()
		for _, it in ipairs(SPECS) do if it.value == (c.spec or "auto") then return it.text end end
		return SPECS[1].text
	end, function() return SPECS end, function(v) c.spec = v; changed(); UI.RefreshCurrent() end))
	drop:SetPoint("LEFT", ll, "LEFT", 110, 0)
	s:Add(track(UI.Check(card, "Fire totem first when none is standing", function() return c.totem ~= false end,
		function(v) c.totem = v end, "Searing Totem, or Magma Totem with several enemies. Fire Nova needs a fire totem.")))
	s:Add(track(UI.Check(card, "Other order with several enemies", function() return c.aoe ~= false end,
		function(v) c.aoe = v end,
		"With at least as many enemies close to you as set on the Around you tab: Fire Nova first, Chain Lightning instead of "
			.. "Lightning Bolt. Needs \"Several enemies close\" on the Warnings tab and enemy nameplates.")))
	s:Add(track(UI.Check(card, "Include big cooldowns", function() return c.cooldowns end, function(v) c.cooldowns = v end,
		"Lightning Mastery (Elemental) and Rage of the Farseer (Enhancement) are suggested when they are ready. Off: you decide when.")))
	s:Add(track(UI.Check(card, "Show the key", function() return c.key ~= false end,
		function(v) c.key = v; changed() end, "The key the spell is bound to, in the icon's corner.")))
	s:Add(track(UI.Check(card, "Show the spell's name under the icon", function() return c.label end,
		function(v) c.label = v; changed() end)), 32)
	s:Add(track(UI.Stepper(card, "Icon size", 24, 80, 2, function() return bar.size or 46 end,
		function(v) bar.size = v; changed() end)), 26, 6)
	s:Add(track(UI.Stepper(card, "Scale", 0.5, 2, 0.05, function() return bar.scale or 1 end,
		function(v) bar.scale = v; changed() end, "%.2f")), 34, 6)
	local preview = UI.PrimaryButton(card, "Show for 3 seconds", 170, 24, function() ns.NextSpell:Preview(3) end,
		"Shows the icon where it is now, so you can see its size and place.")
	s:Add(preview, 36, 6)
	listText = UI.Note(card, "", LW - 24)
	s:Add(listText, 60, 6)

	local how = UI.Note(p, "Cooldowns and debuffs can't be read in combat, so the suggestion counts from your own casts. "
		.. "It can't see a resisted Flame Shock, and a cooldown that was running when you logged in counts as ready. "
		.. "The lists follow Method's guides for WoW: Forever.", LW - 10)
	how:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 4, -10)

	-- Höger: ljud när cooldowns är redo
	local rs = ns.char.readySound
	local rc = UI.Card(p, "Sound when a cooldown is ready", RW, 300)
	rc:SetPoint("TOPLEFT", p, "TOPLEFT", RX, 0)
	local r = UI.Stack(rc, 6)
	r:Add(track(UI.Check(rc, "Play a sound when a big cooldown is ready again", function() return rs.on ~= false end,
		function(v) rs.on = v end, "Counted from your own cast, so it also works in combat.")), 30)
	for _, sp in ipairs(ns.ReadySound.SPELLS) do
		local name = sp[1]
		r:Add(track(UI.Check(rc, name, function() return rs.spells[name] ~= false end,
			function(v) rs.spells[name] = (v == false) and false or nil end)), 24, 18)
	end
	r:Gap(6)
	r:Add(track(UI.Check(rc, "Also write the spell's name on screen", function() return rs.text ~= false end,
		function(v) rs.text = v end, "A short line in the middle of the screen, where the game writes its red error texts.")), 32)
	local test = UI.Button(rc, "Play the sound", 150, 24, function() ns.ReadySound:Play("Nature's Swiftness") end)
	r:Add(test, 30, 6)
	local rnote = UI.Note(rc, "Only spells you know make a sound. The cooldown icons themselves are on the Combat tab.", RW - 24)
	r:Add(rnote, 30, 6)
end

local function refresh()
	for _, w in ipairs(widgets) do if w.Refresh then w:Refresh() end end
	if listText then listText:SetText(ns.NextSpell:ListText()) end
end

UI.AddTab("rotation", "Rotation", build, refresh)
