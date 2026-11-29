-- Utveckling: vad som väntar hos trainern, hit-cap, reagens och checklistan före raid/dungeon.

local _, ns = ...
local UI = ns.UI

local widgets = {}
local function track(w) table.insert(widgets, w); return w end
local trainerText, hitText, reagentText, checkText, trainerContent

local function build(p)
	local LV = ns.Leveling
	local c = ns.char.leveling

	-- Vänster: trainern
	local h = UI.Header(p, "Trainer")
	h:SetPoint("TOPLEFT", 4, -4)
	local sf
	sf, trainerContent = UI.Scroll(p, 410, UI.HEIGHT - 40)
	sf:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -8)
	trainerText = UI.Label(trainerContent, "", "GameFontHighlight")
	trainerText:SetPoint("TOPLEFT", 0, 0)
	trainerText:SetWidth(390)
	trainerText:SetJustifyV("TOP")

	-- Höger
	local x = 450
	local hh = UI.Header(p, "Hit")
	hh:SetPoint("TOPLEFT", p, "TOPLEFT", x, -4)
	hitText = UI.Label(p, "", "GameFontHighlight")
	hitText:SetPoint("TOPLEFT", hh, "BOTTOMLEFT", 0, -6)
	hitText:SetWidth(400)
	local s1 = track(UI.Stepper(p, "Spell hit-cap (%)", 1, 20, 1, function() return c.hitSpell end, function(v) c.hitSpell = v end))
	s1:SetPoint("TOPLEFT", hitText, "BOTTOMLEFT", 0, -6)
	local s2 = track(UI.Stepper(p, "Melee hit-cap (%)", 1, 20, 1, function() return c.hitMelee end, function(v) c.hitMelee = v end))
	s2:SetPoint("TOPLEFT", s1, "BOTTOMLEFT", 0, -2)

	local rh = UI.Header(p, "Reagents")
	rh:SetPoint("TOPLEFT", s2, "BOTTOMLEFT", 0, -14)
	reagentText = UI.Label(p, "", "GameFontHighlight")
	reagentText:SetPoint("TOPLEFT", rh, "BOTTOMLEFT", 0, -6)
	reagentText:SetWidth(400)

	local ch = UI.Header(p, "Pre-raid checklist")
	ch:SetPoint("TOPLEFT", reagentText, "BOTTOMLEFT", 0, -14)
	local show = UI.Button(p, "Show checklist", 150, 24, function() LV:ShowChecklist() end,
		"Shield, imbue, food, flask, Ankh, durability, Call set, hit cap and trainer. Also /farseer check.")
	show:SetPoint("TOPLEFT", ch, "BOTTOMLEFT", 0, -6)
	local opts = {
		{ "Show on ready check", "readyCheck" },
		{ "Show when I enter a raid", "checklist" },
		{ "Print new trainer ranks in chat", "announce" },
		{ "Warn when reagents run out", "reagents" },
	}
	local last = show
	for i, o in ipairs(opts) do
		local cb = track(UI.Check(p, o[1], function() return c[o[2]] end, function(v) c[o[2]] = v end))
		cb:SetPoint("TOPLEFT", last, "BOTTOMLEFT", i == 1 and -2 or 0, i == 1 and -6 or 2)
		last = cb
	end
	checkText = UI.Label(p, "", "GameFontHighlightSmall")
	checkText:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 4, -6)
	checkText:SetWidth(400)
end

local function refresh()
	local LV, SB = ns.Leveling, ns.Spellbook
	for _, w in ipairs(widgets) do if w.Refresh then w:Refresh() end end
	local level = ns.get(UnitLevel, "player") or 1
	local lines = {}
	local missing = SB:TrainerMissing(level)
	local train = SB:FromTrainer(missing)
	if #train == 0 then
		table.insert(lines, "|cff40ff40You have everything the trainer can teach you at level " .. level .. ".|r")
	else
		table.insert(lines, "|cffffd100Waiting at the trainer now:|r")
		for _, r in ipairs(train) do
			table.insert(lines, string.format("  %s  rank %d  |cffaaaaaa(level %d)|r", r.spell, r.rank, r.level))
		end
	end
	if #missing > #train then
		table.insert(lines, "|cffffd100Not from the trainer (tome or quest):|r")
		for _, r in ipairs(missing) do
			if r.source then
				table.insert(lines, string.format("  %s  rank %d  |cffaaaaaa(level %d, %s)|r", r.spell, r.rank, r.level, r.source))
			end
		end
	end
	local up = SB:TrainerUpcoming(level, math.min(60, level + 6))
	local levels = {}
	for l in pairs(up) do table.insert(levels, l) end
	table.sort(levels)
	if #levels > 0 then
		table.insert(lines, " ")
		table.insert(lines, "|cffffd100Upcoming levels:|r")
		for _, l in ipairs(levels) do
			local names = {}
			for _, r in ipairs(up[l]) do table.insert(names, r.spell .. " " .. r.rank) end
			table.insert(lines, string.format("  |cff40c0ff%d|r: %s", l, table.concat(names, ", ")))
		end
	end
	table.insert(lines, " ")
	table.insert(lines, "|cffaaaaaaSources: wclbox, method.gg, conquestcapped (checked " .. (ns.TRAINER and ns.TRAINER.checked or "?") .. ").|r")
	trainerText:SetText(table.concat(lines, "\n"))
	-- Rader som bryts blir högre än 14 px: använd textens verkliga höjd
	local th = trainerText.GetStringHeight and trainerText:GetStringHeight()
	trainerContent:SetHeight(math.max(#lines * 14, tonumber(th) or 0) + 20)

	-- Hit
	local sh, mh = LV:Hit()
	local cs, cm = LV:HitCaps()
	local function line(label, v, cap, active)
		if not v then return label .. ": |cff999999can't be read|r" end
		local col = v >= cap and "|cff40ff40" or "|cffff8040"
		return string.format("%s%s: %s%.1f %%|r of %d %%", active and "> " or "", label, col, v, cap)
	end
	local kind = LV:HitKind()
	hitText:SetText(line("Spell hit", sh, cs, kind == "spell") .. "\n" .. line("Melee hit", mh, cm, kind == "melee")
		.. "\n|cffaaaaaaSpec is chosen on the BiS tab. Resto needs no hit.|r")

	-- Reagens
	if LV:ReagentFree() then
		reagentText:SetText("|cff40ff40Reagent Economy: your spells need no reagents.|r")
	else
		local out = {}
		for _, r in ipairs(LV:Reagents()) do
			local col = r.low and "|cffff6060" or "|cff40ff40"
			table.insert(out, string.format("%s: %s%s|r  |cffaaaaaa(%s)|r", r.def.name, col, tostring(r.count or "?"), r.def.spell))
		end
		reagentText:SetText(#out > 0 and table.concat(out, "\n") or "|cffaaaaaaNo spells that require reagents yet.|r")
	end
	-- Checklistans status (kort)
	local list = LV:Checklist()
	local bad = 0
	for _, it in ipairs(list) do if it.ok == false then bad = bad + 1 end end
	checkText:SetText(bad == 0 and "|cff40ff40All set right now.|r" or ("|cffff8040" .. bad .. " items missing right now.|r"))
end

UI.AddTab("leveling", "Leveling", build, refresh)
