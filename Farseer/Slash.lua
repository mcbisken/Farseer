-- /farseer och /fsr

local _, ns = ...

local HELP = {
	"|cffffd100/farseer|r — open settings",
	"|cffffd100/farseer lock|r / |cffffd100unlock|r — lock or unlock bars to move them",
	"|cffffd100/farseer pve|r / |cffffd100pvp|r — switch situation mode",
	"|cffffd100/farseer test|r — test a warning",
	"|cffffd100/farseer macros <category>|r — create all macros in a category (" .. table.concat(ns.MACRO_CATEGORIES or {}, ", ") .. ")",
	"|cffffd100/farseer bind <template> [shift|ctrl|alt] [keep]|r — apply a keybind template (" .. (function()
		local ids = {}
		for _, p in ipairs(ns.BINDING_PRESETS or {}) do table.insert(ids, p.id) end
		return table.concat(ids, ", ")
	end)() .. "). shift = put it on Shift+key, keep = only use free keys",
	"|cffffd100/farseer restore|r — restore keys Farseer has changed",
	"|cffffd100/farseer kb|r — key binding mode: hover a Farseer button and press a key",
	"|cffffd100/farseer bis|r — open the BiS list",
	"|cffffd100/farseer check|r — pre-raid checklist (shield, imbue, food, flask, Ankh ...)",
	"|cffffd100/farseer supplies|r — what you carry of water, Ankh, potions, stones and durability",
	"|cffffd100/farseer remind|r — your fight reminders; |cffffd100remind 1:30 Tremor Totem|r adds one for your target (no target: every fight)",
	"|cffffd100/farseer rotation|r — your priority list in the chat; |cffffd100rotation enhancement|r (elemental, restoration) shows another spec's",
	"|cffffd100/farseer trainer|r — what's waiting at the trainer",
	"|cffffd100/farseer gear <set>|r — switch equipment set",
	"|cffffd100/farseer profile save|load <name>|r — save or load a profile",
	"|cffffd100/farseer t05|r — the Five Thunders chain",
	"|cffffd100/farseer spec|r — show detected spec (and switch profile if the spec changed)",
	"|cffffd100/farseer click <template>|r / |cffffd100click restore|r — click-cast template (heal_mods, heal_direct, offheal)",
	"|cffffd100/farseer raid|r / |cffffd100raid send|r — totem assignments between shamans",
	"|cffffd100/farseer debug|r — show errors and totem slots",
	"|cffffd100/farseer report|r — test report to copy (client features, test list, errors)",
	"|cffffd100/farseer setup|r — first-time setup (spec, keybinds, alerts, look)",
	"|cffffd100/farseer classic|r — switch between the Farseer and classic look (then /reload)",
}

function ns.Slash(msg)
	msg = ns.trim(msg)
	local cmd, rest = msg:match("^(%S+)%s*(.-)$")
	cmd = (cmd or ""):lower()
	if cmd == "" then
		ns.Options:Toggle()
	elseif cmd == "help" or cmd == "?" then
		for _, l in ipairs(HELP) do ns.print(l) end
	elseif cmd == "lock" then
		ns.setLocked(true)
	elseif cmd == "unlock" then
		ns.setLocked(false)
	elseif cmd == "pve" or cmd == "pvp" then
		ns.Bars:SetMode(cmd:upper())
	elseif cmd == "test" then
		ns.Alert:Test()
	elseif cmd == "macros" then
		local want = rest:lower()
		for _, c in ipairs(ns.MACRO_CATEGORIES) do
			if c:lower() == want then ns.MacroEngine:CreateCategory(c) return end
		end
		ns.print("categories: %s", table.concat(ns.MACRO_CATEGORIES, ", "))
	elseif cmd == "bind" then
		-- /farseer bind <mall> [shift|ctrl|alt] [keep]
		local words = {}
		for w in rest:lower():gmatch("%S+") do table.insert(words, w) end
		local p = ns.BindingEngine:Preset(words[1] or "")
		local opts
		if #words > 1 then
			opts = { mod = "", keep = false }
			for i = 2, #words do
				local w = words[i]
				if w == "shift" or w == "ctrl" or w == "alt" then opts.mod = w:upper()
				elseif w == "keep" then opts.keep = true end
			end
		end
		if not p then
			local ids = {}
			for _, x in ipairs(ns.BINDING_PRESETS) do table.insert(ids, x.id) end
			ns.print("templates: %s", table.concat(ids, ", "))
			return
		end
		-- Utan egna val: mallens eget lager (Totems & counters är gjord för Shift), inte det som senast
		-- valdes på Keybinds-fliken
		if not opts then opts = { mod = p.layer or "", keep = p.layer ~= nil } end
		local n, errors, kept = ns.BindingEngine:Apply(p.id, opts)
		ns.print("%s: %d keybinds set%s.%s", p.name, n, (kept or 0) > 0 and (", " .. kept .. " kept") or "",
			#errors > 0 and (" Errors: " .. table.concat(errors, "; ")) or "")
	elseif cmd == "report" then
		ns.Report:Show()
	elseif cmd == "setup" or cmd == "wizard" then
		ns.Setup:Show()
	elseif cmd == "classic" then
		ns.db.classicUI = not ns.db.classicUI
		ns.print("look: %s after /reload.", ns.db.classicUI and "classic" or "Farseer")
	elseif cmd == "kb" or cmd == "keys" then
		ns.KeyMode:Toggle()
	elseif cmd == "restore" then
		ns.print("%s", ns.BindingEngine:RestoreText(ns.BindingEngine:Restore()))
	elseif cmd == "bis" then
		ns.Options:Open("bis")
	elseif cmd == "check" then
		ns.Leveling:ShowChecklist()
	elseif cmd == "supplies" then
		ns.print("supplies: %s", ns.Supplies:Summary())
	elseif cmd == "remind" or cmd == "reminder" or cmd == "reminders" then
		-- /farseer remind 1:30 Tremor Totem: en tidspåminnelse för ditt target (annars varje fight)
		if rest == "" then
			ns.Options:Open("fight")
		else
			local FR = ns.FightReminders
			local r, err = FR:Quick(rest)
			if r then
				ns.print("reminder added: %s at %s — %s. Edit it on the Fight reminders tab.",
					r.boss ~= "" and r.boss or "every fight", FR:When(r), FR:What(r))
				if ns.UI.RefreshCurrent then ns.UI.RefreshCurrent() end
			else
				ns.print("%s", err)
			end
		end
	elseif cmd == "trainer" then
		local list = ns.Spellbook:TrainerMissing()
		if #list == 0 then ns.print("nothing new at the trainer.") else
			ns.print("at the trainer: %s", ns.Leveling:TrainerText(list))
		end
	elseif cmd == "gear" then
		if rest == "" then
			local names = {}
			for _, s in ipairs(ns.Gear:Sets()) do table.insert(names, s.name) end
			ns.print("your sets: %s", #names > 0 and table.concat(names, ", ") or "(none)")
		else
			ns.Gear:Equip(rest)
		end
	elseif cmd == "profile" then
		local sub, name = rest:match("^(%S+)%s*(.-)$")
		sub = (sub or ""):lower()
		if sub == "save" and name ~= "" then
			local ok, err = ns.Profiles:Save(name)
			ns.print(ok and ("profile saved: " .. name) or err)
		elseif sub == "load" and name ~= "" then
			local ok, err = ns.Profiles:Load(name)
			ns.print(ok and ("profile loaded: " .. name) or err)
		else
			ns.Options:Open("profiles")
		end
	elseif cmd == "t05" then
		ns.Options:Open("t05")
	elseif cmd == "spec" then
		local spec, how = ns.Spec:Detect()
		ns.print("spec: %s (%s)", spec and ns.SPEC_NAME[spec] or "unknown", tostring(how))
		ns.Spec:Check()
	elseif cmd == "click" then
		local want = rest:lower()
		if want == "restore" then
			local ok, err = ns.ClickCast:Restore()
			ns.print(ok and "click-cast restored." or ("click-cast: " .. tostring(err)))
		elseif ns.ClickCast:Template(want) then
			local ok, n, missing, note = ns.ClickCast:Apply(want)
			ns.print("click-cast %s: %s%s%s", want, ok and (n .. " bindings set") or "failed",
				#missing > 0 and (", missing: " .. table.concat(missing, ", ")) or "", note and (" (" .. note .. ")") or "")
		else
			ns.Options:Open("healing")
		end
	elseif cmd == "rotation" or cmd == "rot" then
		-- /farseer rotation [spec]: listan i chatten (din egen spec om ingen anges)
		local want = rest:lower()
		local spec
		-- Fast ordning: "e" ska ge samma lista varje gång
		for _, id in ipairs({ "enhancement", "elemental", "restoration" }) do
			if not spec and want ~= "" and id:find(want, 1, true) == 1 then spec = id end
		end
		ns.print(ns.NextSpell:ListText(spec))
		if not spec and want ~= "" then ns.print("specs: enhancement, elemental, restoration") end
	elseif cmd == "raid" then
		if rest:lower() == "send" then
			local ok, err = ns.RaidTotems:Send()
			if not ok or err then ns.print("totems: %s", tostring(err or "sent")) end
		else
			local lines = ns.RaidTotems:Lines()
			if #lines == 0 then ns.print("no shamans in the group.") end
			for _, l in ipairs(lines) do ns.print(l) end
		end
	elseif cmd == "debug" then
		ns.print("version %s, shaman: %s, mode: %s", ns.VERSION, tostring(ns.isShaman), ns.Bars:Mode())
		for slot = 1, 4 do
			local ok, have, name, start, dur = ns.getAll(GetTotemInfo, slot)
			ns.print("totem slot %d (%s): read=%s have=%s name=%s dur=%s | tracked: %s", slot, ns.SLOT_ELEMENT[slot],
				tostring(ok), tostring(have), tostring(name), tostring(dur), tostring(ns.Totems:SlotTotem(slot)))
		end
		local secret = C_Secrets and C_Secrets.ShouldAurasBeSecret and ns.get(C_Secrets.ShouldAurasBeSecret)
		ns.print("auras secret now: %s, in combat: %s", tostring(secret), tostring(InCombatLockdown()))
		ns.print("maelstrom display: %s", ns.Procs:MaelstromBoxState())
		ns.print("maelstrom around character: %s", ns.Procs:MaelstromOverlayState())
		ns.print("maelstrom count from Lightning Bolt's cost: %s", ns.Procs:MaelstromCostState())
		ns.print("low mana: %s", ns.Procs:LowManaState())
		ns.print("purge display: %s", ns.Procs:PurgeBoxState())
		ns.print("totem range in combat: %s", ns.Totems:RangeGateState())
		ns.print("alerts next to character: %s", ns.CharAlerts:State())
		ns.print("buffs from others: %s", ns.CharAlerts:ReceivedState())
		ns.print("flame shock timer: %s", ns.HUD:FlameBoxState())
		ns.print("enemies near you: %s", ns.Enemies:State())
		ns.print("aura sounds: %s", ns.AuraSounds:State())
		ns.print("next spell: %s", ns.NextSpell:State())
		ns.print("rotation list: %s", ns.RotationList:State())
		ns.print("cooldown sounds: %s", ns.ReadySound:State())
		ns.print("fight reminders: %s", ns.FightReminders:State())
		ns.print("shield display: %s", ns.Procs:ShieldBoxState())
		ns.print("Call with any set in combat: %s", ns.Bars.combatCallState or "?")
		local call, set = ns.Bars:CallSpell()
		if call then
			local c = ns.Totems:CallSetContents(set)
			ns.print("%s contains: %s, %s, %s, %s", call, tostring(c[2]), tostring(c[1]), tostring(c[3]), tostring(c[4]))
		end
		if #ns.errors == 0 then ns.print("no errors this session.") end
		for i, e in ipairs(ns.errors) do ns.print("error %d: %s", i, e) end
	else
		for _, l in ipairs(HELP) do ns.print(l) end
	end
end

SLASH_FARSEER1 = "/farseer"
SLASH_FARSEER2 = "/fsr"
SlashCmdList.FARSEER = function(msg)
	local ok, err = pcall(ns.Slash, msg or "")
	if not ok then ns.report(err) end
end
