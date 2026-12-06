-- Flikarna "Procs" (procs-rutan och cooldown-timers), "Around you" (det som ritas runt karaktären),
-- "Supplies" (förråd) och "Alerts" (larm i strid, bossmods, andning och totems).

local _, ns = ...
local UI = ns.UI

local function changed() ns.fire("PROCS_CHANGED") end
local function totemsChanged()
	ns.fire("PROCS_CHANGED")
	ns.fire("TOTEMS_CHANGED")
end

-- En kolumn: rader läggs under varandra (y räknas uppifrån), checkboxar, stegare, rubriker och text
local function column(p, x, header, rows, track)
	-- Rutan bakom kolumnen får sin höjd när raderna är lagda
	local h = UI.Header(p, header, x < 400 and 458 or 410, 40)
	h:SetPoint("TOPLEFT", p, "TOPLEFT", x + 4, -7)
	local y = -30
	for _, r in ipairs(rows) do
		local w
		if r.dropdown then
			local l = UI.Label(p, r[1], "GameFontNormalSmall")
			l:SetPoint("TOPLEFT", p, "TOPLEFT", x + 4, y - 4)
			local items = r.items
			w = track(UI.Dropdown(p, r.width or 190, function()
				local v = r[2]()
				for _, it in ipairs(items) do if it.value == v then return it.text end end
				return items[1].text
			end, function() return items end, function(v) r[3](v) end))
			w:SetPoint("LEFT", l, "RIGHT", 6, 0)
			if r[4] then
				w:HookScript("OnEnter", function(self)
					GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
					GameTooltip:AddLine(r[1])
					GameTooltip:AddLine(r[4], 1, 1, 1, true)
					GameTooltip:Show()
				end)
				w:HookScript("OnLeave", function() GameTooltip:Hide() end)
			end
			y = y - 30
		elseif r.stepper then
			w = track(UI.Stepper(p, r[1], r.min, r.max, r.step, r[2], r[3], r.fmt, r[4]))
			w:SetPoint("TOPLEFT", p, "TOPLEFT", x + 28, y)
			y = y - 26
		elseif r.label then
			-- En funktion som text skrivs om varje gång fliken visas
			local text = r[1]
			w = UI.Label(p, type(text) == "function" and text() or text, "GameFontHighlightSmall")
			if type(text) == "function" then
				w.Refresh = function(self) self:SetText(text()) end
				track(w)
			end
			w:SetWidth(400)
			w:SetPoint("TOPLEFT", p, "TOPLEFT", x + 4, y - 2)
			y = y - (r.height or 46)
		elseif r.button then
			w = UI.Button(p, r[1], r.width or 170, 22, r[2], r[3])
			w:SetPoint("TOPLEFT", p, "TOPLEFT", x + 4, y - 2)
			y = y - 30
		elseif r.header then
			w = UI.Label(p, r[1], "GameFontNormal")
			w:SetPoint("TOPLEFT", p, "TOPLEFT", x, y - 8)
			y = y - 28
		else
			w = track(UI.Check(p, r[1], r[2], r[3], r[4]))
			w:SetPoint("TOPLEFT", p, "TOPLEFT", x, y)
			y = y - 24
		end
	end
	if h.panel then h.panel:SetHeight(-y + 8) end
end

-- Varje flik har sin egen lista med widgets som uppdateras när fliken visas
local function tab(id, title, build)
	local widgets = {}
	local function track(w) table.insert(widgets, w); return w end
	UI.AddTab(id, title, function(p) build(p, track) end, function()
		for _, w in ipairs(widgets) do if w.Refresh then w:Refresh() end end
	end)
end

---------------------------------------------------------------------------------------------------
-- Procs
---------------------------------------------------------------------------------------------------
tab("procs", "Procs", function(p, track)
	local c = ns.char.procs
	local bar = ns.char.bars.procs
	column(p, 4, "Procs box", {
		{ "Show procs box", function() return bar.show end, function(v) bar.show = v; changed() end,
			"The box above the HUD. Move it by unlocking (minimap icon, right-click)." },
		{ "Maelstrom Weapon stacks", function() return c.maelstrom end, function(v) c.maelstrom = v; changed() end,
			"Icon with stack count. Lights up at 5. Only shown if you have the talent/rune." },
		{ "Sound at 5 stacks", function() return c.maelstromSound end, function(v) c.maelstromSound = v end,
			"In combat the game hides the count, so Farseer works it out from Lightning Bolt's mana cost (each stack "
				.. "takes 20 % off). That starts once it has seen the cost follow your stacks out of combat, e.g. right after a fight." },
		{ "Flash procs", function() return c.flash end, function(v) c.flash = v; changed() end,
			"Maelstrom flashes at 5 stacks; Stormstrike, Clearcasting and Flurry flash while they are up; the shield flashes red when its charges run low. Off = steady." },
		{ "Elemental Focus (Clearcasting)", function() return c.clearcast end, function(v) c.clearcast = v; changed() end,
			"Icon while Clearcasting is up: your next spells cost less — always spend it." },
		{ "Stormstrike buff", function() return c.stormstrike end, function(v) c.stormstrike = v; changed() end,
			"Icon while Stormstrike's buff is up: the next Lightning Bolt, Chain Lightning or Earth Shock hits harder." },
		{ "Flurry", function() return c.flurry end, function(v) c.flurry = v; changed() end,
			"Icon with charges while Flurry (attack speed after a crit) is up." },
		{ "Windfury proc (\"WINDFURY!\")", function() return c.windfury end, function(v) c.windfury = v end,
			"Shown when Windfury Weapon or Windfury Totem procs. Read from the game's cooldown event." },
		{ "Sound on Windfury", function() return c.windfurySound end, function(v) c.windfurySound = v end },
		{ "Shield charges", function() return c.shield end, function(v) c.shield = v; changed() end,
			"Lightning/Water Shield: the number is shown on the shield icon and the reminder button." },
		{ "Charges left to warn", stepper = true, min = 1, max = 2, step = 1,
			function() return c.shieldLow or 1 end, function(v) c.shieldLow = v; changed() end,
			"The shield icon flashes red at this many charges or fewer (also in combat)." },
		{ "Blizzard's next spell suggestion", function() return c.assisted end, function(v) c.assisted = v; changed() end,
			"Assisted Combat: only shown if the Forever client has the feature." },
		{ "Icon size", stepper = true, min = 20, max = 64, step = 2,
			function() return bar.size or 36 end, function(v) bar.size = v; changed() end },
	}, track)
	column(p, 470, "Cooldowns", {
		{ "Mana Tide / Rage of the Farseer timer", function() return c.cdTimers end, function(v) c.cdTimers = v; changed() end,
			"Countdown in the procs box while Mana Tide Totem or Rage of the Farseer is running." },
		{ "...announce in party/raid chat", function() return c.announce end, function(v) c.announce = v end,
			"Sends one line (\"Mana Tide Totem up (12 s)\") when you use them. Chat may be blocked in some instances." },
		{ "Sounds the game plays (also in combat)", header = true },
		{ "Shield falls off", function() return c.soundShield ~= false end,
			function(v) c.soundShield = v; ns.AuraSounds:Changed(); if v then ns.AuraSounds:Play(ns.AuraSounds.SOUNDS[1]) end end,
			"A falling tone when Lightning Shield or Water Shield leaves you: used up, expired or removed. Also heard when you swap one shield for the other." },
		{ "Clearcasting procs", function() return c.soundClearcast == true end,
			function(v) c.soundClearcast = v; ns.AuraSounds:Changed(); if v then ns.AuraSounds:Play(ns.AuraSounds.SOUNDS[2]) end end,
			"A short bright ping when Clearcasting (Elemental Focus) appears." },
		{ "Every Maelstrom Weapon stack", function() return c.soundMaelstrom == true end,
			function(v) c.soundMaelstrom = v; ns.AuraSounds:Changed(); if v then ns.AuraSounds:Play(ns.AuraSounds.SOUNDS[3]) end end,
			"A soft tick for each new stack. The sound at 5 stacks is the separate setting on the left." },
		{ "The game plays these itself when the buff changes, so they also work in combat where addons can't see your buffs. "
			.. "Ticking a box plays the sound once.", label = true, height = 46 },
	}, track)
end)

---------------------------------------------------------------------------------------------------
-- Around you: det som ritas runt karaktären
---------------------------------------------------------------------------------------------------
tab("character", "Around you", function(p, track)
	local c = ns.char.procs
	local ca = ns.char.charAlerts
	local function overlayChanged() ns.Procs:MaelstromOverlayChanged() end
	local function alertsChanged() ns.CharAlerts:Changed() end
	local function alert(key, label, tip)
		return { label, function() return ca[key] ~= false end, function(v) ca[key] = v; alertsChanged() end, tip }
	end
	column(p, 4, "Maelstrom around your character", {
		{ "Lightning arcs at 5 stacks", function() return c.mwOverlay ~= false end,
			function(v) c.mwOverlay = v; overlayChanged() end,
			"A lightning arc on each side of your character while Maelstrom Weapon is at 5 stacks. Drawn by the game "
				.. "itself, so it also shows in combat. Pulses when \"Flash procs\" is on." },
		{ "Size", stepper = true, min = 100, max = 320, step = 20,
			function() return c.mwOverlaySize or 200 end, function(v) c.mwOverlaySize = v; overlayChanged() end },
		{ "Distance from the middle", stepper = true, min = 60, max = 300, step = 10,
			function() return c.mwOverlayDist or 130 end, function(v) c.mwOverlayDist = v; overlayChanged() end },
		{ "Up / down", stepper = true, min = -200, max = 200, step = 10,
			function() return c.mwOverlayY or 0 end, function(v) c.mwOverlayY = v; overlayChanged() end },
		{ "Show for 3 seconds", button = true, function() ns.Procs:PreviewMaelstromOverlay(3) end,
			"Shows the arcs where they will appear." },
		{ "Buffs from others", header = true },
		{ "Innervate, Power Infusion, Blessings", function() return ca.received ~= false end,
			function(v) ca.received = v; alertsChanged() end,
			"Above your character while Innervate, Power Infusion, Blessing of Protection or Blessing of Freedom is on you, "
				.. "with the time left. Drawn by the game itself, so it also shows in combat. Uses the alerts' icon size." },
		{ "Sound when one arrives", function() return ca.receivedSound ~= false end,
			function(v) ca.receivedSound = v; alertsChanged() end,
			"The game plays the sound itself, so it also works in combat." },
		{ "Left / right", stepper = true, min = -500, max = 500, step = 10,
			function() return ca.rx or 0 end, function(v) ca.rx = v; alertsChanged() end },
		{ "Up / down", stepper = true, min = -300, max = 350, step = 10,
			function() return ca.ry or 260 end, function(v) ca.ry = v; alertsChanged() end },
		{ "Everything on this page is placed from the middle of the screen, where your character stands. A changed "
			.. "size or place shows right away; the real ones follow once you are out of combat.", label = true, height = 46 },
	}, track)
	column(p, 470, "Alerts next to your character", {
		alert("flame", "Flame Shock missing on target",
			"Left of your character, in combat with an enemy targeted, while your Flame Shock is not on it. The game decides, so it works in combat."),
		alert("frost", "Frost Shock missing on a player",
			"PvP: when your target is an enemy player, the same spot shows Frost Shock missing instead of Flame Shock."),
		alert("stormstrike", "Stormstrike ready",
			"Left of your character, in combat with an enemy targeted, while Stormstrike is off cooldown."),
		alert("firenova", "Fire Nova ready with enemies close",
			"Left of your character, in combat, while Fire Nova is off cooldown, a fire totem is down and enough enemies stand within 10 yd."),
		{ "Enemies close for AoE", stepper = true, min = 2, max = 8, step = 1,
			function() return ns.char.advisor.aoeMin or 3 end, function(v) ns.char.advisor.aoeMin = v end,
			"How many enemies within 10 yd count as a pack. Also used by the Magma Totem / AoE set hint on the Warnings tab. "
				.. "Counted from enemy nameplates, which must be on." },
		alert("shield", "Shield missing",
			"Right of your character, in combat, while neither Lightning Shield nor Water Shield is on you. Starts once Farseer has seen your shield out of combat."),
		alert("clearcast", "Clearcasting", "Right of your character while Clearcasting (Elemental Focus) is up."),
		alert("riptide", "Riptide missing on your focus",
			"Right of your character, in combat, while your Riptide is not on your focus (set your focus on the tank)."),
		alert("poison", "Poison on you or your party",
			"Outer right, while you or someone in your party is poisoned: drop Poison Cleansing Totem or cure it. The game filters by type, so it works in combat."),
		alert("disease", "Disease on you or your party",
			"Outer right, while you or someone in your party is diseased: drop Disease Cleansing Totem or cure it."),
		{ "Show the key on the alerts", function() return ca.keys ~= false end,
			function(v) ca.keys = v; ns.CharAlerts:Dirty(); alertsChanged() end,
			"The key that casts the spell, found on your action bars, in bound macros or as a direct spell binding." },
		{ "Icon size", stepper = true, min = 28, max = 72, step = 4,
			function() return ca.size or 40 end, function(v) ca.size = v; alertsChanged() end },
		{ "Distance from the middle", stepper = true, min = 100, max = 500, step = 10,
			function() return ca.dist or 220 end, function(v) ca.dist = v; alertsChanged() end },
		{ "Up / down", stepper = true, min = -300, max = 300, step = 10,
			function() return ca.y or 0 end, function(v) ca.y = v; alertsChanged() end },
		{ "Show for 3 seconds", button = true, function() ns.CharAlerts:Preview(3) end,
			"Shows the alerts and the buff row where they will appear." },
	}, track)
end)

---------------------------------------------------------------------------------------------------
-- Supplies: förråd som börjar ta slut
---------------------------------------------------------------------------------------------------
tab("supplies", "Supplies", function(p, track)
	local s = ns.char.supplies
	local SU = ns.Supplies
	local function changed()
		SU:Forget()
		SU:Soon()
	end
	local rows = {
		{ "Warn when supplies run low", function() return s.on ~= false end, function(v) s.on = v; changed() end,
			"Out of combat: one warning when something drops below its limit, and again when you reach a town or open a "
				.. "vendor while it is still low." },
	}
	for _, def in ipairs(SU.SUPPLIES) do
		local name = type(def.name) == "function" and def.name() or def.name
		table.insert(rows, { name, function() return SU:Enabled(def) end, function(v) s[def.key] = v; changed() end, def.tip })
		-- Det som bara finns eller saknas (totemföremål, Hearthstone) har ingen gräns
		if not def.flag then
			table.insert(rows, { def.percent and "Warn below (%)" or "Warn below", stepper = true,
				min = def.percent and 10 or 1, max = def.percent and 90 or 40, step = def.percent and 5 or 1,
				function() return SU:Limit(def) end, function(v) s[def.key .. "Min"] = v; changed() end })
		end
	end
	table.insert(rows, { "Not inside dungeons and raids", function() return s.noInstances ~= false end,
		function(v) s.noInstances = v; changed() end, "Wait with the warning until you are outside again." })
	column(p, 4, "Supplies", rows, track)
	column(p, 470, "Right now", {
		{ function() return SU:Summary() end, label = true, height = 40 },
		{ "Water and mana potions only count the kinds that suit your level. Weapon stones or oil follow your spec. "
			.. "Ankh is watched once you know Reincarnation. Totem items are the Earth, Fire, Water and Air Totem you need "
			.. "to drop totems of that element. Nothing is warned about below level 10.", label = true, height = 74 },
		{ "Also: /farseer supplies", label = true, height = 20 },
	}, track)
end)

---------------------------------------------------------------------------------------------------
-- Alerts
---------------------------------------------------------------------------------------------------
tab("alerts", "Alerts", function(p, track)
	local c = ns.char.procs
	local ta = ns.char.totemAlerts
	local al = ns.db.alert
	local adv = ns.char.advisor
	column(p, 4, "Combat alerts", {
		{ "Show alerts:", dropdown = true, width = 200, items = {
			{ text = "Everywhere", value = "always" },
			{ text = "In groups and instances", value = "group" },
			{ text = "Only in instances", value = "instance" },
			{ text = "Off (glows only)", value = "off" },
		}, function() return al.mode or "always" end, function(v) al.mode = v; if v == "off" then ns.Alert:Hide(true) end end,
			"Where the big warning box may appear. Button glows and bar marks still work when it's off. Account-wide." },
		{ "No sound for info alerts", function() return al.quietInfo ~= false end, function(v) al.quietInfo = v end,
			"Totem died/expiring/out of range, purge and pull reminders show silently. Important warnings (fear, boss "
				.. "fear, kick, low mana) still play the sound." },
		{ "Read alerts aloud:", dropdown = true, width = 200, items = {
			{ text = "Off", value = "off" },
			{ text = "Critical only (fear, kick ...)", value = "critical" },
			{ text = "Critical and advice", value = "advice" },
		}, function() return al.speak or "off" end, function(v) al.speak = v; if v ~= "off" then ns.Alert:Speak("Farseer") end end,
			"Text-to-speech reads the alert's title (\"TREMOR!\"). Uses the game's voice (Options > Accessibility > Text to Speech)." },
		{ "Quiet when solo", function() return adv.soloQuiet end, function(v) adv.soloQuiet = v end,
			"Solo outside instances: no \"DROP TOTEMS!\", no out-of-range or expiry warnings (nice while leveling)." },
		{ "Low mana: suggestion", function() return c.mana end, function(v) c.mana = v end,
			"In combat: warning with suggestions in the order Mana Tide Totem, Water Shield, Mana Spring Totem. When the game "
				.. "hides your mana in combat, it shows a small LOW MANA box itself instead (no percentage, no sound)." },
		{ "Threshold (% mana)", stepper = true, min = 5, max = 60, step = 5,
			function() return c.manaPct or 25 end, function(v) c.manaPct = v end },
		{ "Purge: target has magic buffs", function() return c.purge end, function(v) c.purge = v; changed() end,
			"Icon of a buff on your target that Purge removes. In combat the game draws it itself." },
		{ "...warn in PvP mode", function() return c.purgeAlertPvp end, function(v) c.purgeAlertPvp = v end },
		{ "Enemy casts (castbar + \"Earth Shock!\")", function() return c.enemyCasts end, function(v) c.enemyCasts = v end,
			"Target and focus. Name and time are shown when the game provides them; otherwise just that the enemy is casting." },
		{ "...big KICK warning in PvP mode", function() return c.enemyCastAlertPvp end, function(v) c.enemyCastAlertPvp = v end },
		{ "Diminishing returns on target", function() return c.dr end, function(v) c.dr = v end,
			"50 % / 25 % / immune per CC category, from the game's DR event (if the client sends it)." },
		{ "Boss mods (DBM / BigWigs)", header = true },
		{ "Counter totem before boss fear/poison", function() return c.bossmods end, function(v) c.bossmods = v end,
			"When DBM or BigWigs shows a timer for a fear, charm, poison or disease ability, Farseer warns a few seconds "
				.. "before it with the right totem (Tremor, Poison/Disease Cleansing)." },
		{ "Seconds before", stepper = true, min = 1, max = 10, step = 1,
			function() return c.bossLead or 4 end, function(v) c.bossLead = v end },
		{ "Pull timer: check shield, imbue, totems", function() return c.pullCheck end, function(v) c.pullCheck = v end,
			"When a pull timer starts: one reminder listing what's missing." },
		{ "Breath running out (Water Breathing)", function() return c.breath end, function(v) c.breath = v end,
			"Under water: warns when your breath starts running out, or Water Breathing has less than a minute left." },
	}, track)
	column(p, 470, "Totems", {
		{ "Warn before totems expire", function() return ta.expire end, function(v) ta.expire = v; totemsChanged() end,
			"One warning per totem a few seconds before it runs out (buff totems last 5 minutes in Forever)." },
		{ "Seconds before", stepper = true, min = 5, max = 60, step = 5,
			function() return ta.expireSec or 20 end, function(v) ta.expireSec = v end },
		{ "...only totems that last a minute or more", function() return ta.expireLongOnly end,
			function(v) ta.expireLongOnly = v end, "Skips short totems like Searing, Magma and Earthbind." },
		{ "Party members missing your totem buffs", function() return ta.party end, function(v) ta.party = v; totemsChanged() end,
			"Out of combat: a line under the totem bar (\"2 missing buffs\", hover for names). Totemic Call lights up "
				.. "when someone in range is missing a buff. The game's range check is ~40 yd, totems reach 20-30 yd." },
		{ "Dim totem buttons you can't afford", function() return ta.manaDim end, function(v) ta.manaDim = v; totemsChanged() end,
			"Situation and counter-totem buttons turn blue when you don't have the mana for the totem." },
		{ "Mark totems that don't reach you", function() return ta.range end, function(v) ta.range = v end,
			"Buff totems (Strength of Earth, Mana Spring, Grace of Air ...): red box and OOR on the totem bar when the buff "
				.. "isn't on you. In combat the game draws the mark itself, for totem buffs it has seen on you before." },
		{ "...and warn once per totem", function() return ta.rangeAlert end, function(v) ta.rangeAlert = v end },
		{ "Totemic Call button on totem bar", function() return ta.callButton end,
			function(v) ta.callButton = v; ns.Totems:ApplyCallButton() end,
			"Click: Totemic Call (moves your totems to you). Right-click: Totemic Recall. Lights up when something is "
				.. "out of range or a party member is missing a buff." },
		{ "Totemic Call moves totems:", dropdown = true, width = 150, items = {
			{ text = "To you", value = "player" },
			{ text = "To the mouse cursor", value = "cursor" },
			{ text = "Where I click (aim)", value = "aim" },
		}, function() return ta.callAt or "player" end,
			function(v)
				ta.callAt = v
				ns.Totems:ApplyCallButton()
				ns.MacroEngine:RefreshSoon(1.5)
			end,
			"Totemic Call is aimed at a spot within 30 yd. \"To you\" and \"To the mouse cursor\" skip the targeting click, "
				.. "on the totem bar button and in the FS TotemCall macro (Alt there gives the other one)." },
		{ "A totem is only marked once its buff has been seen on you, so an unknown buff ID in Forever gives no "
			.. "false alarms.", label = true, height = 34 },
	}, track)
end)
