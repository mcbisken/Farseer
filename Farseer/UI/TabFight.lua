-- Fight reminders: dina egna varningar vid en tid i fighten eller när bossen castar
-- (Modules\FightReminders.lua). Listan till vänster (grupperad per boss), redigeraren till höger.
-- Allt du ändrar sparas direkt.

local _, ns = ...
local UI = ns.UI
local FR = ns.FightReminders
local C = ns.Theme.C

local LW, RX, RW, CARD_H = 468, 480, 396, 540
local LIST_W, LIST_H, ROW_H = 428, 372, 24
local LABEL_X, FIELD_X = 14, 112

local TRIGGERS = {
	{ text = "At a time in the fight", value = "time" },
	{ text = "When the boss casts an ability", value = "cast" },
}

local selected            -- påminnelsen som redigeras (tabellen i listan)
local rows = {}
local fields = {}         -- redigerarens textfält
local content, emptyNote, status, master
local ed = {}             -- redigerarens kontroller
local refresh

-- Ett textfält behåller markören när du klickar på något annat, så det du har skrivit utan att trycka
-- Enter sparas här innan något annat händer (annars skrivs fältet över med det gamla värdet).
local function flush()
	for _, e in ipairs(fields) do
		if e.dirty then e.Commit() end
	end
end

-- En åtgärd från en knapp, meny eller rad: spara det som skrivits, gör den, rita om
local function act(fn)
	return function(...)
		flush()
		fn(...)
		refresh()
	end
end

---------------------------------------------------------------------------------------------------
-- Listan
---------------------------------------------------------------------------------------------------
local function makeRow(i)
	local r = CreateFrame("Button", nil, content)
	r:SetSize(LIST_W, ROW_H)
	r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
	r.sel = r:CreateTexture(nil, "BACKGROUND")
	r.sel:SetAllPoints()
	r.sel:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.2)
	r.hl = r:CreateTexture(nil, "HIGHLIGHT")
	r.hl:SetAllPoints()
	r.hl:SetColorTexture(1, 1, 1, 0.05)
	-- Rubrikrad: bossens namn
	r.head = UI.Label(r, "", "GameFontNormalSmall")
	r.head:SetPoint("LEFT", 4, -2)
	-- Påminnelse: av/på, ikon, när, vad
	r.check = UI.Check(r, "", function() return r.item ~= nil and r.item.on ~= false end, act(function(v)
		if r.item then FR:Set(r.item, "on", v) end
	end))
	r.check:SetPoint("LEFT", 0, 0)
	-- Kryssrutans klickyta räknar med en text till höger: här är det radens yta
	pcall(r.check.SetHitRectInsets, r.check, 0, 0, 0, 0)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(16, 16)
	r.icon:SetPoint("LEFT", 30, 0)
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.when = UI.Label(r, "", "GameFontHighlightSmall")
	r.when:SetPoint("LEFT", 52, 0)
	r.when:SetWidth(176)
	r.what = UI.Label(r, "", "GameFontHighlightSmall")
	r.what:SetPoint("LEFT", 232, 0)
	r.what:SetWidth(LIST_W - 236)
	for _, fs in ipairs({ r.when, r.what }) do
		if fs.SetWordWrap then fs:SetWordWrap(false) end
	end
	r:SetScript("OnClick", act(function(self)
		if not self.item then return end
		PlaySound(SOUNDKIT and SOUNDKIT.U_CHAT_SCROLL_BUTTON or 1115)
		selected = self.item
	end))
	rows[i] = r
	return r
end

local function iconFor(item)
	local icon = item.spell ~= "" and ns.spellIcon(item.spell) or nil
	if not icon or icon == 134400 then icon = "Interface\\Icons\\INV_Misc_PocketWatch_01" end
	return icon
end

local function refreshList()
	local n, boss = 0, nil
	local function row()
		n = n + 1
		return rows[n] or makeRow(n)
	end
	for _, item in ipairs(FR:Sorted()) do
		local key = item.boss:lower()
		if key ~= boss then
			boss = key
			local h = row()
			h.item = nil
			h.head:SetText(item.boss ~= "" and item.boss or "Every fight")
			h.head:Show()
			h.check:Hide()
			h.icon:Hide()
			h.when:SetText("")
			h.what:SetText("")
			h.sel:Hide()
			h:Show()
		end
		local r = row()
		r.item = item
		r.head:Hide()
		r.check:Show()
		r.check:Refresh()
		r.icon:SetTexture(iconFor(item))
		r.icon:Show()
		r.when:SetText(FR:When(item))
		r.what:SetText(FR:What(item))
		local alpha = item.on ~= false and 1 or 0.45
		r.icon:SetAlpha(alpha)
		r.when:SetAlpha(alpha)
		r.what:SetAlpha(alpha)
		r.sel:SetShown(item == selected)
		r:Show()
	end
	for i = n + 1, #rows do rows[i]:Hide() end
	content:SetHeight(math.max(10, n * ROW_H))
	emptyNote:SetShown(n == 0)
end

---------------------------------------------------------------------------------------------------
-- Redigeraren
---------------------------------------------------------------------------------------------------
-- Bossar att välja på: varje fight, ditt target, de du har slagits mot och de som står i listan
local function bossItems()
	local items = { { text = "Every fight", value = "" } }
	local target = FR:TargetName()
	if target then table.insert(items, { text = "My target: " .. target, value = target }) end
	local bosses = FR:Bosses()
	if #bosses > 0 then table.insert(items, { text = "Bosses", header = true }) end
	for i, name in ipairs(bosses) do
		if i > 40 then break end
		table.insert(items, { text = name, value = name })
	end
	return items
end

-- Spells att välja på: inget, dina totems per element och några andra spells du kan
local function spellItems()
	local items = { { text = "No spell (text only)", value = "" } }
	local seen = {}
	local function add(name)
		if not seen[name] then
			seen[name] = true
			table.insert(items, { text = name, value = name, icon = ns.spellIcon(name) })
		end
	end
	for _, el in ipairs(ns.ELEMENTS) do
		for _, name in ipairs(ns.Spellbook:KnownTotems(el)) do add(name) end
	end
	for _, name in ipairs(FR.SPELLS) do
		if ns.Spellbook:Knows(name) then add(name) end
	end
	-- Den valda spellen står alltid med (en påminnelse från en annan karaktär eller en importerad profil)
	if selected and selected.spell ~= "" then add(selected.spell) end
	return items
end

local function refreshEditor()
	local r = selected
	ed.body:SetShown(r ~= nil)
	ed.none:SetShown(r == nil)
	if not r then return end
	ed.boss:SetText(r.boss)
	ed.trigger:Refresh()
	ed.timeBox:SetShown(r.trigger == "time")
	ed.castBox:SetShown(r.trigger == "cast")
	ed.at:SetText(FR.FormatTime(r.at))
	ed.every:SetText(r.every > 0 and tostring(r.every) or "")
	ed.cast:SetText(r.cast)
	ed.lead:Refresh()
	ed.spell:Refresh()
	ed.text:SetText(r.text)
	ed.on:Refresh()
end

-- Ett textfält som sparar vid Enter, när fältet lämnas och före nästa åtgärd (flush). parse(text) ->
-- värde, eller nil när texten inte går att tolka (fältet går då tillbaka till det som gällde).
local function textField(parent, w, key, parse)
	local e
	local function commit()
		e.dirty = nil
		if not selected then return end
		local v = e:GetText() or ""
		if parse then
			v = parse(v)
			if v == nil then return end
		end
		if selected[key] ~= v then FR:Set(selected, key, v) end
	end
	e = UI.EditBox(parent, w, function()
		commit()
		refresh()
	end)
	e:HookScript("OnTextChanged", function(_, user)
		if user then e.dirty = true end
	end)
	e:HookScript("OnEditFocusLost", function()
		if e.dirty then
			commit()
			refresh()
		end
	end)
	e.Commit = commit
	table.insert(fields, e)
	return e
end

local function label(parent, text, y)
	local l = UI.Label(parent, text, "GameFontNormalSmall")
	l:SetPoint("TOPLEFT", parent, "TOPLEFT", LABEL_X, y - 4)
	return l
end

local function hint(parent, text, x, y, w)
	local n = UI.Note(parent, text, w)
	n:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	return n
end

-- Ny påminnelse för en boss (utan: samma boss som den valda, annars varje fight). Den blir vald.
local function newReminder(boss)
	flush()
	selected = FR:Add({ boss = boss or (selected and selected.boss) or "", trigger = "time", at = 30 })
	refresh()
	return selected
end

local function set(key)
	return act(function(v)
		if selected then FR:Set(selected, key, v) end
	end)
end

local function buildEditor(card)
	ed.none = hint(card, "Pick a reminder in the list, or make one with New reminder.", LABEL_X, -44, RW - 28)
	local body = CreateFrame("Frame", nil, card)
	body:SetAllPoints()
	ed.body = body

	-- Boss
	label(body, "Boss", -40)
	ed.boss = textField(body, 176, "boss")
	ed.boss:SetPoint("TOPLEFT", body, "TOPLEFT", FIELD_X, -40)
	ed.pick = UI.Button(body, "Pick", 84, 22, function(self)
		flush()
		refresh()
		UI.Menu(self, bossItems(), set("boss"))
	end, "Bosses you have fought show up here: the name comes from the encounter, your boss mod or the boss frames.")
	ed.pick:SetPoint("LEFT", ed.boss, "RIGHT", 6, 0)
	hint(body, "Empty = every fight. Part of the name is enough.", FIELD_X, -66, RW - FIELD_X - 14)

	-- När
	label(body, "When", -96)
	ed.trigger = UI.Dropdown(body, 266, function()
		for _, it in ipairs(TRIGGERS) do
			if selected and it.value == selected.trigger then return it.text end
		end
		return TRIGGERS[1].text
	end, function() return TRIGGERS end, set("trigger"))
	ed.trigger:SetPoint("TOPLEFT", body, "TOPLEFT", FIELD_X, -96)

	-- Tid
	local tb = CreateFrame("Frame", nil, body)
	tb:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -124)
	tb:SetSize(RW, 60)
	ed.timeBox = tb
	label(tb, "Time", -4)
	ed.at = textField(tb, 70, "at", FR.ParseTime)
	ed.at:SetPoint("TOPLEFT", tb, "TOPLEFT", FIELD_X, -4)
	hint(tb, "from the pull: 1:30 or 90", FIELD_X + 80, -8, 190)
	label(tb, "Repeat every", -32)
	ed.every = textField(tb, 70, "every", function(text)
		if ns.trim(text) == "" then return 0 end
		return FR.ParseTime(text)
	end)
	ed.every:SetPoint("TOPLEFT", tb, "TOPLEFT", FIELD_X, -32)
	hint(tb, "seconds (empty = once)", FIELD_X + 80, -36, 190)

	-- Cast
	local cb = CreateFrame("Frame", nil, body)
	cb:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -124)
	cb:SetSize(RW, 60)
	ed.castBox = cb
	label(cb, "Ability", -4)
	ed.cast = textField(cb, 150, "cast")
	ed.cast:SetPoint("TOPLEFT", cb, "TOPLEFT", FIELD_X, -4)
	hint(cb, "name or spell ID", FIELD_X + 158, -8, 116)
	label(cb, "Seconds before", -32)
	ed.lead = UI.Stepper(cb, nil, 0, 15, 1, function() return selected and selected.lead or 4 end, set("lead"))
	ed.lead:SetPoint("TOPLEFT", cb, "TOPLEFT", FIELD_X, -32)
	hint(cb, "the boss mod's timer runs out", FIELD_X + 110, -36, 170)

	-- Vad
	label(body, "Use", -192)
	ed.spell = UI.Dropdown(body, 266, function()
		if selected and selected.spell ~= "" then return selected.spell end
		return "No spell (text only)"
	end, spellItems, set("spell"))
	ed.spell:SetPoint("TOPLEFT", body, "TOPLEFT", FIELD_X, -192)
	hint(body, "Its icon and key are shown, and a totem's button glows.", FIELD_X, -218, RW - FIELD_X - 14)
	label(body, "Alert text", -244)
	ed.text = textField(body, 266, "text")
	ed.text:SetPoint("TOPLEFT", body, "TOPLEFT", FIELD_X, -244)
	hint(body, "Empty = the spell's name.", FIELD_X, -270, RW - FIELD_X - 14)

	ed.on = UI.Check(body, "This reminder is on", function() return selected ~= nil and selected.on ~= false end, set("on"))
	ed.on:SetPoint("TOPLEFT", body, "TOPLEFT", LABEL_X - 6, -294)

	ed.test = UI.PrimaryButton(body, "Test", 96, 24, act(function()
		if selected then FR:Test(selected) end
	end), "Shows this reminder now, as it will look in the fight.")
	ed.test:SetPoint("TOPLEFT", body, "TOPLEFT", LABEL_X, -326)
	ed.copy = UI.Button(body, "Copy", 84, 24, act(function()
		if selected then selected = FR:Copy(selected) or selected end
	end), "A second reminder with the same settings, to change the time or the boss on.")
	ed.copy:SetPoint("LEFT", ed.test, "RIGHT", 6, 0)
	ed.delete = UI.Button(body, "Delete", 84, 24, act(function()
		local r = selected
		if not r then return end
		UI.Confirm("Delete this reminder (" .. FR:When(r) .. ", " .. FR:What(r) .. ")?", function()
			FR:Remove(r)
			if selected == r then selected = nil end
			refresh()
		end)
	end))
	ed.delete:SetPoint("LEFT", ed.copy, "RIGHT", 6, 0)

	hint(card, "Time counts from the pull: the start of the encounter (as DBM and BigWigs count), otherwise when you "
		.. "enter combat.\n\nA boss cast is found through a DBM or BigWigs timer with the ability's name in it, or when the "
		.. "boss starts the cast and the game lets addons read its name. An instant ability without a timer can't be seen.",
		LABEL_X, -366, RW - 28)
end

---------------------------------------------------------------------------------------------------
local function statusText()
	local n = #FR:List()
	local s = n == 0 and "No reminders yet." or (n .. (n == 1 and " reminder" or " reminders") .. ", " .. FR:Counts().on .. " on.")
	local last = FR:Last()
	if FR:InFight() then
		s = s .. "  In a fight now: " .. (FR:Label() or "no name yet") .. " " .. FR.FormatTime(FR:Elapsed()) .. "."
	elseif last then
		s = s .. "  Last fight: " .. (last.label or "no name") .. ", " .. FR.FormatTime(last.seconds) .. " long."
	end
	return s
end

local function build(p)
	local card = UI.Card(p, "Your reminders", LW, CARD_H)
	card:SetPoint("TOPLEFT", 0, 0)
	card.note:SetText("account-wide")
	master = UI.Check(card, "Show my fight reminders", function() return ns.char.procs.fight ~= false end,
		function(v) ns.char.procs.fight = v end,
		"Off: none of the reminders below show on this character. The list is kept. Reminders use the warning box "
			.. "and follow \"Show alerts\" on the Alerts tab.")
	master:SetPoint("TOPLEFT", card, "TOPLEFT", 6, -32)
	local sf
	sf, content = UI.Scroll(card, LIST_W, LIST_H)
	sf:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -62)
	emptyNote = hint(card, "Nothing here yet. New reminder makes one for every fight; New for my target makes one "
		.. "for the boss you have targeted.", 16, -70, LIST_W - 12)
	local add = UI.PrimaryButton(card, "New reminder", 130, 24, function() newReminder() end,
		"A new reminder for the same boss as the one you have picked (or every fight).")
	add:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -(62 + LIST_H + 10))
	local forTarget = UI.Button(card, "New for my target", 150, 24, function()
		local name = FR:TargetName()
		if not name then ns.print("target the boss first.") return end
		newReminder(name)
	end, "A new reminder with your target as the boss.")
	forTarget:SetPoint("LEFT", add, "RIGHT", 6, 0)
	status = hint(card, "", 12, -(62 + LIST_H + 46), LW - 24)
	hint(card, "Also: /farseer remind 1:30 Tremor Totem", 12, -(62 + LIST_H + 82), LW - 24)

	local right = UI.Card(p, "Reminder", RW, CARD_H)
	right:SetPoint("TOPLEFT", p, "TOPLEFT", RX, 0)
	buildEditor(right)
end

function refresh()
	if not content then return end
	-- Listan kan ha bytts ut (laddad profil) eller ändrats från chatten
	if selected and not FR:Index(selected) then selected = nil end
	if not selected then selected = FR:Sorted()[1] end
	master:Refresh()
	refreshList()
	refreshEditor()
	status:SetText(statusText())
end

-- För testerna och för andra flikar som vill öppna en viss påminnelse
UI.Fight = {
	ed = ed, rows = rows,
	Select = function(r) flush(); selected = r; refresh() end,
	Selected = function() return selected end,
	New = newReminder,
	BossItems = bossItems,
	SpellItems = spellItems,
}

UI.AddTab("fight", "Fight reminders", build, function() refresh() end)
