-- Rotation: prioritetslistan för din spec som guiden skriver den (Data\Rotation.lua), vad som visas på
-- skärmen (listan i Modules\RotationList.lua, ikonen i Modules\NextSpell.lua) och ljud när en stor cooldown
-- är redo (Modules\ReadySound.lua).

local _, ns = ...
local UI = ns.UI

local widgets = {}
local function track(w) table.insert(widgets, w); return w end

local LW, RX, RW = 500, 512, 364
local COL_W, ROWS, ROW_H = 240, 8, 30
local SPECS = {
	{ text = "Automatic (your talents)", value = "auto" },
	{ text = "Enhancement", value = "enhancement" },
	{ text = "Elemental", value = "elemental" },
	{ text = "Restoration", value = "restoration" },
}
local STYLES = {
	{ text = "Column with names", value = "names" },
	{ text = "Column, icons only", value = "icons" },
	{ text = "Row of icons", value = "row" },
}
local FIRE = {
	{ text = "As the guide says", value = "auto" },
	{ text = "Searing Totem", value = "Searing Totem" },
	{ text = "Magma Totem", value = "Magma Totem" },
}
local function textOf(items, value)
	for _, it in ipairs(items) do if it.value == value then return it.text end end
	return items[1].text
end

local columns = {}        -- [1] = en fiende, [2] = flera: { head, rows = { num, icon, name, text } }
-- Ljudkortet: en rad per cooldown du kan (de andra göms), och det som står under raderna flyttas efter
local sound = { rows = {}, tail = {} }
UI.ROTATION_SOUND = sound
local emptyText
UI.ROTATION_COLUMNS = columns

local function makeColumn(card, x, y)
	local col = { rows = {} }
	col.head = UI.Label(card, "", "GameFontNormalSmall")
	col.head:SetPoint("TOPLEFT", card, "TOPLEFT", x, y)
	for i = 1, ROWS do
		local top = y - 20 - (i - 1) * ROW_H
		local r = {}
		r.num = UI.Label(card, i .. ".", "GameFontDisableSmall")
		r.num:SetPoint("TOPLEFT", card, "TOPLEFT", x, top - 5)
		r.icon = card:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(24, 24)
		r.icon:SetPoint("TOPLEFT", card, "TOPLEFT", x + 18, top)
		r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		r.name = UI.Label(card, "")
		r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 7, 1)
		r.text = UI.Note(card, "", COL_W - 54)
		r.text:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -1)
		if r.text.SetWordWrap then r.text:SetWordWrap(false) end
		col.rows[i] = r
	end
	return col
end

local function fillColumn(col, spec, mode)
	local list = spec and ns.NextSpell:Reference(spec, mode) or {}
	col.head:SetText(spec and ns.ROTATION_MODES[spec][mode] or "")
	local n = 0
	for i, r in ipairs(col.rows) do
		local it = list[i]
		local show = it ~= nil
		for _, part in pairs(r) do part:SetShown(show) end
		if it then
			-- Det addonet inte avgör (bufftotems, valfria steg) står med i listan men räknas inte som ett steg
			if it.note then r.num:SetText("·") else n = n + 1; r.num:SetText(n .. ".") end
			r.icon:SetTexture(it.icon)
			r.icon:SetDesaturated(not it.known)
			r.icon:SetAlpha(it.known and 1 or 0.5)
			r.name:SetText(it.known and it.name or (it.name .. "  |cff808080(not learned)|r"))
			r.name:SetTextColor(it.known and 1 or 0.6, it.known and 1 or 0.6, it.known and 1 or 0.6)
			r.text:SetText(it.text or "")
		end
	end
end

local function build(p)
	local c = ns.char.nextSpell
	local list, icon = ns.char.bars.rotation, ns.char.bars.next
	local function changed() ns.fire("BARS_LAYOUT") end

	-- Vänster: listan som guiden skriver den
	local card = UI.Card(p, "Your rotation", LW, UI.CARD_TOP + 58 + ROWS * ROW_H + 4)
	card:SetPoint("TOPLEFT", 0, 0)
	card.note:SetText("Wowhead  ·  WoW: Forever")
	local ll = UI.Label(card, "Priority list:", "GameFontNormalSmall")
	ll:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -UI.CARD_TOP - 5)
	local drop = track(UI.Dropdown(card, 210, function() return textOf(SPECS, c.spec or "auto") end,
		function() return SPECS end, function(v) c.spec = v; changed(); UI.RefreshCurrent() end))
	drop:SetPoint("LEFT", ll, "LEFT", 96, 0)
	columns[1] = makeColumn(card, 12, -UI.CARD_TOP - 36)
	columns[2] = makeColumn(card, 12 + COL_W + 6, -UI.CARD_TOP - 36)
	emptyText = UI.Note(card, "Farseer can't tell your spec yet (no talent points spent?). Pick a list above.", LW - 24)
	emptyText:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -UI.CARD_TOP - 36)

	-- Vänster nedtill: hur listan följs
	local rules = UI.Card(p, "How the list is followed", LW, 150)
	rules:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -10)
	local rs = UI.Stack(rules, 6)
	rs:Add(track(UI.Check(rules, "Fire totem first when none is standing", function() return c.totem ~= false end,
		function(v) c.totem = v end, "Off: the totem step still shows in the list, but is never the step to press.")), 26)
	local fl = UI.Label(rules, "Fire totem against one enemy:", "GameFontNormalSmall")
	rs:Add(fl, 30, 6)
	local fdrop = track(UI.Dropdown(rules, 170, function() return textOf(FIRE, c.fireTotem or "auto") end,
		function() return FIRE end, function(v) c.fireTotem = v; changed(); UI.RefreshCurrent() end))
	fdrop:SetPoint("LEFT", fl, "LEFT", 196, 0)
	rs:Add(track(UI.Check(rules, "Switch to the list for several enemies", function() return c.aoe ~= false end,
		function(v) c.aoe = v end,
		"With at least as many enemies close to you as set on the Around you tab. Needs \"Several enemies close\" on the "
			.. "Warnings tab and enemy nameplates. Restoration gets the group healing list in a raid.")), 26)
	rs:Add(track(UI.Check(rules, "Suggest big cooldowns", function() return c.cooldowns end, function(v) c.cooldowns = v end,
		"Lightning Mastery (Elemental), Rage of the Farseer (Enhancement) and your racial (Blood Fury, Berserking) are "
			.. "the step to press when they are ready. Off: they light up in the list and you decide when.")))

	local how = UI.Note(p, "Cooldowns and debuffs can't be read in combat, so Farseer counts from your own casts: it can't see "
		.. "a resisted Flame Shock, and a cooldown that was running when you logged in counts as ready. Healing has no "
		.. "marked step, because Farseer can't see who is hurt.", LW - 10)
	how:SetPoint("TOPLEFT", rules, "BOTTOMLEFT", 4, -8)

	-- Höger: vad som visas på skärmen
	local sc = UI.Card(p, "On screen", RW, 234)
	sc:SetPoint("TOPLEFT", p, "TOPLEFT", RX, 0)
	local s = UI.Stack(sc, 6)
	s:Add(track(UI.Check(sc, "Show the rotation list", function() return list.show end, function(v) list.show = v; changed() end,
		"Your whole priority list, in combat. Gold edge: press this now. Lit: ready. Dim: not now. Move it by unlocking "
			.. "the frames; its size and scale are on the Frames tab.")), 26)
	local sl = UI.Label(sc, "List layout:", "GameFontNormalSmall")
	s:Add(sl, 30, 6)
	local sdrop = track(UI.Dropdown(sc, 190, function() return textOf(STYLES, c.list or "names") end,
		function() return STYLES end, function(v) c.list = v; changed() end))
	sdrop:SetPoint("LEFT", sl, "LEFT", 96, 0)
	s:Add(track(UI.Check(sc, "Show the list out of combat too", function() return c.listAlways end,
		function(v) c.listAlways = v; changed() end, "Everything is lit out of combat: the list is then only a reminder.")), 26)
	s:Add(track(UI.Check(sc, "Show the next spell icon", function() return icon.show end, function(v) icon.show = v; changed() end,
		"One icon with the step to press now, for Enhancement and Elemental. Shown in combat with a hostile target that "
			.. "is not a player.")), 26)
	s:Add(track(UI.Check(sc, "Show the spell's name under the icon", function() return c.label end,
		function(v) c.label = v; changed() end)), 26)
	s:Add(track(UI.Check(sc, "Show the key on the icons", function() return c.key ~= false end,
		function(v) c.key = v; changed() end, "The key each spell is bound to, in the icon's corner.")), 30)
	local preview = UI.PrimaryButton(sc, "Show for 3 seconds", 170, 24, function()
		ns.RotationList:Preview(3)
		ns.NextSpell:Preview(3)
	end, "Shows the list and the icon where they are now, so you can see their size and place.")
	s:Add(preview, 30, 6)

	-- Höger nedtill: ljud när cooldowns är redo
	local rsnd = ns.char.readySound
	local RS = ns.ReadySound
	local rc = UI.Card(p, "Sound when a cooldown is ready", RW, 318)
	rc:SetPoint("TOPLEFT", sc, "BOTTOMLEFT", 0, -10)
	local r = UI.Stack(rc, 6)
	r:Add(track(UI.Check(rc, "Play a sound when a big cooldown is ready again", function() return rsnd.on ~= false end,
		function(v) rsnd.on = v end, "Counted from your own cast, so it also works in combat.")), 28)
	-- Standardljudet: valet spelas upp direkt, så att du kan lyssna dig igenom listan
	local dl = UI.Label(rc, "Sound:", "GameFontNormalSmall")
	r:Add(dl, 30, 6)
	local ddrop = track(UI.Dropdown(rc, 204, function() return RS:Name(RS:Choice()) end, function() return RS:Menu() end,
		function(v) rsnd.sound = v; RS:Preview(v) end))
	ddrop:SetPoint("LEFT", dl, "LEFT", 54, 0)
	local play = UI.Button(rc, "Play", 64, 22, function() RS:Preview(RS:Choice()) end,
		"Plays the sound. Farseer's own sounds and the game's play on the Master channel, so they are heard even with "
			.. "sound effects turned down.")
	play:SetPoint("LEFT", ddrop, "RIGHT", 6, 0)
	-- Per spell: av/på och valfritt ett eget ljud, så att du hör vilken cooldown det är
	sound.card, sound.top, sound.height = rc, r.y, 318
	for _, sp in ipairs(RS.SPELLS) do
		local name = sp[1]
		local ck = track(UI.Check(rc, name, function() return rsnd.spells[name] ~= false end,
			function(v) rsnd.spells[name] = (v == false) and false or nil end))
		local sdrop = track(UI.Dropdown(rc, 164, function()
			local own = rsnd.sounds[name]
			return own and RS:Name(own) or "Same as above"
		end, function() return RS:Menu(true) end, function(v)
			if v == "default" then rsnd.sounds[name] = nil else rsnd.sounds[name] = v end
			RS:Preview(RS:Choice(name))
		end))
		sdrop:SetPoint("LEFT", ck, "LEFT", 182, 0)
		table.insert(sound.rows, { name = name, check = ck, drop = sdrop })
	end
	sound.none = UI.Note(rc, "You don't know any of the big cooldowns yet.", RW - 24)
	local function tail(w, h, dx) table.insert(sound.tail, { w = w, h = h, dx = dx or 0 }) end
	tail(track(UI.Check(rc, "Say the spell's name aloud", function() return rsnd.speak end, function(v)
		rsnd.speak = v
		if v then ns.Alert:Speak("Nature's Swiftness ready") end
	end, "The game's text-to-speech reads \"Nature's Swiftness ready\" after the sound. The voice is the one set in the "
		.. "game's accessibility options.")), 24)
	tail(track(UI.Check(rc, "Also write the spell's name on screen", function() return rsnd.text ~= false end,
		function(v) rsnd.text = v end, "A short line in the middle of the screen, where the game writes its red error texts.")), 28)
	tail(UI.Note(rc, "Only the cooldowns you know are listed. Sound packs from other addons (LibSharedMedia) show up in the "
		.. "lists.", RW - 24), 30, 6)
end

-- Raderna för cooldowns du kan, uppifrån och ned; resten göms (Lightning Mastery eller Elemental Mastery,
-- rasförmågan bara för orc och troll)
local function layoutSound()
	local rc = sound.card
	if not rc then return end
	local y, n = sound.top, 0
	for _, row in ipairs(sound.rows) do
		local known = ns.Spellbook:Knows(row.name)
		row.known = known
		row.check:SetShown(known)
		row.drop:SetShown(known)
		if known then
			row.check:ClearAllPoints()
			row.check:SetPoint("TOPLEFT", rc, "TOPLEFT", 10, y)
			y, n = y - 26, n + 1
		end
	end
	sound.none:SetShown(n == 0)
	if n == 0 then
		sound.none:ClearAllPoints()
		sound.none:SetPoint("TOPLEFT", rc, "TOPLEFT", 12, y - 4)
		y = y - 26
	end
	y = y - 4
	for _, t in ipairs(sound.tail) do
		t.w:ClearAllPoints()
		t.w:SetPoint("TOPLEFT", rc, "TOPLEFT", 6 + t.dx, y)
		y = y - t.h
	end
	sound.bottom = y
	-- Kortet följer innehållet (fem rader ryms i grundhöjden, en sjätte gör det högre)
	rc:SetHeight(math.max(sound.height or 318, 10 - y))
end

local function refresh()
	for _, w in ipairs(widgets) do if w.Refresh then w:Refresh() end end
	layoutSound()
	local spec = ns.NextSpell:Spec()
	if columns[1] then
		fillColumn(columns[1], spec, "single")
		fillColumn(columns[2], spec, "aoe")
		emptyText:SetShown(spec == nil)
	end
end

UI.AddTab("rotation", "Rotation", build, refresh)
