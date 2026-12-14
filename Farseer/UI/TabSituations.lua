-- Situationer: redigera PvE- och PvP-seten som visas på situationsbaren.

local _, ns = ...
local UI = ns.UI
local BA

local editMode
local rows = {}
local p, modeButtons, autoCheck, callDrop, resetStep, info
local ROW_H = 40

local function list() return ns.char.situations[editMode] end

local function apply()
	ns.Bars:ApplySituations()
end

-- Meny med alla totems grupperade per element
local function totemItems()
	local items = { { text = "(none)", value = "" } }
	for _, el in ipairs(ns.ELEMENTS) do
		local c = ns.ELEMENT_COLOR[el]
		table.insert(items, { text = ns.ELEMENT_NAME[el], header = true })
		for _, name in ipairs(ns.Spellbook:AllTotems(el)) do
			local knows = ns.Spellbook:Knows(name)
			table.insert(items, { text = name .. (knows and "" or "  (not known)"), value = name, icon = ns.spellIcon(name),
				color = knows and { c[1], c[2], c[3] } or { 0.55, 0.55, 0.55 } })
		end
	end
	return items
end

local refresh

local function duplicateElements(s)
	local seen, dup = {}, {}
	for _, name in ipairs(s.totems or {}) do
		local el = name ~= "" and ns.Spellbook:TotemElement(name)
		if el then
			if seen[el] then dup[el] = true end
			seen[el] = true
		end
	end
	local out = {}
	for el in pairs(dup) do table.insert(out, ns.ELEMENT_NAME[el]) end
	return out
end

local function makeRow(i)
	local r = CreateFrame("Frame", nil, p, "BackdropTemplate")
	r:SetSize(UI.WIDTH - 4, ROW_H - 2)
	UI.Backdrop(r, 0.5, { 0.15, 0.18, 0.25 })
	r.num = UI.Label(r, i .. ".", "GameFontNormal")
	r.num:SetPoint("LEFT", 6, 0)
	r.up = UI.Button(r, "^", 20, 18, function()
		local l = list()
		if i > 1 then l[i], l[i - 1] = l[i - 1], l[i]; apply(); refresh() end
	end, "Move up")
	r.up:SetPoint("LEFT", 24, 8)
	r.down = UI.Button(r, "v", 20, 18, function()
		local l = list()
		if l[i + 1] then l[i], l[i + 1] = l[i + 1], l[i]; apply(); refresh() end
	end, "Move down")
	r.down:SetPoint("LEFT", 24, -9)
	-- Listan kan byta (PvE/PvP) eller ordnas om medan du skriver: texten hör till situationen du började i
	-- (r.editing), inte till den som råkar stå på raden när du lämnar rutan.
	local function target() return r.editing or list()[i] end
	r.name = UI.EditBox(r, 110, function(_, text)
		local s = target()
		text = ns.trim(text)
		if s and text ~= "" then s.name = text; apply(); refresh() end
	end)
	r.name:SetMaxLetters(14)
	r.name:SetHeight(18)
	r.name:SetPoint("LEFT", 54, 9)
	r.name:HookScript("OnEditFocusGained", function() r.editing = list()[i] end)
	r.name:HookScript("OnEditFocusLost", function(self)
		local s = target()
		r.editing = nil
		if s and ns.trim(self:GetText()) ~= "" and ns.trim(self:GetText()) ~= s.name then
			s.name = ns.trim(self:GetText()); apply()
		end
		refresh()
	end)
	-- Rutan visar en varning i beskrivningens ställe när setet har ett problem (r.warnText). Varningen får
	-- aldrig sparas som beskrivning: när du klickar i rutan byts den mot din egen text.
	local function saveDesc(text)
		local s = target()
		if s and text ~= r.warnText then s.desc = text end
	end
	r.desc = UI.EditBox(r, 110, function(_, text) saveDesc(text) end)
	r.desc:SetHeight(18)
	r.desc:SetPoint("LEFT", 54, -9)
	r.desc:HookScript("OnEditFocusGained", function(self)
		local s = list()[i]
		r.editing = s
		if s and r.warnText then self:SetText(s.desc or "") end
	end)
	r.desc:HookScript("OnEditFocusLost", function(self)
		saveDesc(self:GetText())
		local moved = r.editing ~= list()[i]
		r.editing = nil
		if r.warnText or moved then refresh() end   -- varningen tillbaka, eller radens egen text
	end)
	r.desc:SetFontObject(GameFontHighlightSmall)
	r.drops = {}
	for d = 1, 4 do
		local drop = UI.Dropdown(r, 140, function()
			local s = list()[i]
			local name = s and s.totems and s.totems[d]
			return (name and name ~= "") and (name:gsub(" Totem$", "")) or "(none)"
		end, totemItems, function(value)
			local s = list()[i]
			if not s then return end
			s.totems = s.totems or {}
			for k = #s.totems + 1, d - 1 do s.totems[k] = "" end
			s.totems[d] = value
			-- ta bort tomma på slutet
			while #s.totems > 0 and s.totems[#s.totems] == "" do table.remove(s.totems) end
			apply(); refresh()
		end)
		drop:SetPoint("LEFT", r, "LEFT", 176 + (d - 1) * 146, 0)
		r.drops[d] = drop
	end
	r.hide = UI.Check(r, "Hidden", function() local s = list()[i]; return s and s.hidden end, function(v)
		local s = list()[i]
		if s then s.hidden = v or nil; apply() end
	end, "Hide the situation from the bar without deleting it.")
	r.hide:SetPoint("LEFT", r, "LEFT", 176 + 4 * 146 + 2, 0)
	r.del = UI.Button(r, "X", 22, 20, function()
		local l = list()
		local s = l[i]
		if not s then return end
		UI.Confirm("Delete the situation \"" .. (s.name or "") .. "\"?", function()
			-- Just den situationen frågan gällde (läget eller ordningen kan ha ändrats medan rutan var uppe)
			for k, x in ipairs(l) do
				if x == s then table.remove(l, k) break end
			end
			apply(); refresh()
		end)
	end, "Delete")
	r.del:SetPoint("RIGHT", -6, 0)
	rows[i] = r
	return r
end

-- Totems som inte fungerar ihop (Windfury + Flametongue): första konfliktens text, eller nil
local function conflictIn(s)
	local has = {}
	for _, t in ipairs(s.totems or {}) do has[t] = true end
	for _, c in ipairs(ns.TOTEM_CONFLICTS or {}) do
		if has[c[1]] and has[c[2]] then return c[3] end
	end
end
ns.SituationConflict = conflictIn

-- Ett totem med cooldown före ett utan: vänsterklick fastnar på det tills cooldownen är slut
local function orderWarning(s)
	local seenCd
	for _, t in ipairs(s.totems or {}) do
		if t ~= "" then
			local cd = ns.COOLDOWN_TOTEMS and ns.COOLDOWN_TOTEMS[t]
			if cd then
				seenCd = seenCd or { t, cd }
			elseif seenCd then
				return string.format("Left-click waits while %s is on cooldown (%d s): put it last, or use its own key.",
					(seenCd[1]:gsub(" Totem$", "")), seenCd[2])
			end
		end
	end
end
ns.SituationOrderWarning = orderWarning

function refresh()
	if not p then return end
	for _, b in ipairs(modeButtons) do
		if b.mode == editMode then b:LockHighlight() else b:UnlockHighlight() end
	end
	autoCheck:Refresh()
	callDrop:Refresh()
	resetStep:Refresh()
	local l = list()
	for i = 1, ns.MAX_SITUATIONS do
		local r = rows[i] or makeRow(i)
		local s = l[i]
		if s then
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -102 - (i - 1) * ROW_H)
			-- En ruta du skriver i skrivs inte över (texten sparas när du lämnar den)
			local typingName = r.name.HasFocus and r.name:HasFocus()
			local typingDesc = r.desc.HasFocus and r.desc:HasFocus()
			if not typingName then r.name:SetText(s.name or "") end
			if not typingDesc then r.desc:SetText(s.desc or "") end
			r.warnText = nil
			for d = 1, 4 do r.drops[d]:Refresh() end
			r.hide:Refresh()
			local dup = duplicateElements(s)
			local clash = conflictIn(s) or orderWarning(s)
			-- Röd ram = två totems av samma element (bara det första används), orange = totems som krockar
			-- Varningen står i beskrivningens ställe (ramen ensam säger inte vad som är fel)
			if #dup > 0 then
				r:SetBackdropBorderColor(1, 0.25, 0.25, 1)
				r.num:SetText("|cffff4040" .. i .. "!|r")
				r.warnText = "|cffff6060Two " .. table.concat(dup, "/") .. " totems: only the first one is used.|r"
			elseif clash then
				r:SetBackdropBorderColor(1, 0.6, 0.1, 1)
				r.num:SetText("|cffffa020" .. i .. "!|r")
				r.warnText = "|cffffa020" .. clash .. "|r"
			else
				r:SetBackdropBorderColor(0.15, 0.18, 0.25, 1)
				r.num:SetText(i .. ".")
			end
			if r.warnText and not typingDesc then r.desc:SetText(r.warnText) end
			r:Show()
		else
			r:Hide()
		end
	end
	local active = BA:Mode() == editMode
	info:SetText((active and "|cff40ff40This mode is shown on the bar now.|r" or "|cffaaaaaaThis mode is not shown right now.|r")
		.. "  The order is the drop order (left-click). Right-click drops all with Call."
		.. "  Red border = two totems of the same element (only the first is used)."
		.. "  Orange = totems that clash, or a cooldown totem before the others. The line under the name says which;"
		.. " click it to edit your own description."
		.. (InCombatLockdown() and "  |cffff4040Changes take effect after combat.|r" or ""))
end

local function build(panel)
	BA = ns.Bars
	p = panel
	editMode = BA:Mode()
	modeButtons = {}
	local h = UI.Header(p, "Mode:")
	h:SetPoint("TOPLEFT", 4, -6)
	local pve = UI.Button(p, "PvE", 70, 24, function() editMode = "PVE"; refresh() end)
	pve:SetPoint("LEFT", h, "RIGHT", 8, 0)
	pve.mode = "PVE"
	local pvp = UI.Button(p, "PvP", 70, 24, function() editMode = "PVP"; refresh() end)
	pvp:SetPoint("LEFT", pve, "RIGHT", 4, 0)
	pvp.mode = "PVP"
	modeButtons = { pve, pvp }
	local show = UI.Button(p, "Show this mode on bar", 180, 24, function() BA:SetMode(editMode); refresh() end)
	show:SetPoint("LEFT", pvp, "RIGHT", 12, 0)
	autoCheck = UI.Check(p, "Auto mode", function() return ns.char.autoMode end,
		function(v) ns.char.autoMode = v; if v and ns.isShaman then BA:AutoMode() end end,
		"Switches automatically to PvP in battlegrounds/arenas and to PvE in dungeons/raids.")
	autoCheck:SetPoint("LEFT", show, "RIGHT", 12, 0)

	local cl = UI.Label(p, "Call to use:", "GameFontNormalSmall")
	cl:SetPoint("LEFT", autoCheck.label, "RIGHT", 18, 0)
	callDrop = UI.Dropdown(p, 170, function()
		return ns.CALLS[ns.char.callSet or 1]
	end, function()
		local items = {}
		for i, c in ipairs(ns.CALLS) do
			local knows = ns.Spellbook:Knows(c)
			table.insert(items, { text = c .. (knows and "" or "  (lvl " .. ns.CALL_LEVEL[i] .. ")"), value = i,
				icon = ns.spellIcon(c), color = knows and nil or { 0.55, 0.55, 0.55 } })
		end
		return items
	end, function(v) ns.char.callSet = v; apply() end)
	callDrop:SetPoint("LEFT", cl, "RIGHT", 6, 0)

	resetStep = UI.Stepper(p, "Sequence reset (s)", 3, 60, 1, function() return ns.char.seqReset or 10 end,
		function(v) ns.char.seqReset = v; apply() end)
	resetStep:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -12)
	info = UI.Label(p, "", "GameFontHighlightSmall")
	info:SetPoint("TOPLEFT", resetStep, "BOTTOMLEFT", 0, -4)
	info:SetWidth(UI.WIDTH - 10)

	local add = UI.Button(p, "+ New situation", 140, 24, function()
		local l = list()
		if #l >= ns.MAX_SITUATIONS then ns.print("max %d situations per mode.", ns.MAX_SITUATIONS) return end
		table.insert(l, { name = "New", desc = "", totems = {} })
		apply(); refresh()
	end)
	add:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)
	local reset = UI.Button(p, "Reset to defaults", 150, 24, function()
		local mode = editMode
		UI.Confirm("Reset all " .. (mode == "PVP" and "PvP" or "PvE") .. " situations to Farseer's defaults?", function()
			ns.char.situations[mode] = ns.copy(ns.DEFAULT_SITUATIONS[mode])
			apply(); refresh()
		end)
	end)
	reset:SetPoint("LEFT", add, "RIGHT", 8, 0)
end

UI.AddTab("situations", "Situations", build, function() refresh() end)
