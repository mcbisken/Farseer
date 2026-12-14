-- Applicerar keybind-mallar och sparar det som låg på tangenterna innan, så att det kan återställas.

local _, ns = ...
local BE = ns.module("BindingEngine")

local byId = {}
function BE:OnLoad()
	for _, p in ipairs(ns.BINDING_PRESETS) do byId[p.id] = p end
	ns.char.bindBackup = ns.char.bindBackup or {}
	ns.char.bindSet = ns.char.bindSet or {}   -- [tangent] = det Farseer band den till (för Restore)
end
function BE:Preset(id) return byId[id] end

local function bindingSet()
	local set = ns.get(GetCurrentBindingSet)
	if set ~= 1 and set ~= 2 then set = 2 end
	return set
end

-- Beskrivning av vad en rad gör
function BE:Describe(b)
	if b.macro then
		local t = ns.MacroEngine:Template(b.macro)
		return "Macro: " .. (t and t.name or b.macro)
	elseif b.spell then
		return "Spell: " .. b.spell
	elseif b.click then
		local n = tonumber(b.click:match("FarseerSit(%d+)"))
		if n then
			local s = ns.Bars and ns.Bars:Situation(n)
			local label = s and s.name or ("situation " .. n)
			return (b.button == "RightButton" and "Full set: " or "Next totem: ") .. label
		end
		return "Click: " .. b.click
	elseif b.command then
		return "Command: " .. b.command
	end
	return "?"
end

-- Vad tangenten gör nu
function BE:Current(key)
	local a = ns.get(GetBindingAction, key)
	if not a or a == "" then return nil end
	return a
end

---------------------------------------------------------------------------------------------------
-- Lager och "behåll mina": mallen kan läggas på Shift/Ctrl/Alt (1 -> SHIFT-1) och bara binda tangenter
-- som är lediga, så att spelarens egna bindningar ligger kvar.
---------------------------------------------------------------------------------------------------
BE.LAYERS = { "", "SHIFT", "CTRL", "ALT" }
local MOD_ORDER = { "ALT", "CTRL", "SHIFT" }   -- WoW skriver modifierare i den här ordningen
local NEXT_MOD = { SHIFT = "CTRL", CTRL = "ALT", ALT = "SHIFT" }

local function splitKey(key)
	local mods, rest = {}, key
	while true do
		local m, r = rest:match("^(%u+)%-(.+)$")
		if m and (m == "ALT" or m == "CTRL" or m == "SHIFT") then mods[m] = true; rest = r else break end
	end
	return mods, rest
end

-- "1" + SHIFT -> "SHIFT-1". Har tangenten redan modifieraren tas nästa (SHIFT-T + SHIFT -> CTRL-SHIFT-T).
-- nil om alla tre redan används.
function BE:AddMod(key, mod)
	if not mod or mod == "" then return key end
	local mods, base = splitKey(key)
	local m, tries = mod, 0
	while mods[m] and tries < 3 do m = NEXT_MOD[m]; tries = tries + 1 end
	if mods[m] then return nil end
	mods[m] = true
	local out = ""
	for _, k in ipairs(MOD_ORDER) do if mods[k] then out = out .. k .. "-" end end
	return out .. base
end

function BE:Options()
	local o = ns.char.bindLayer
	if type(o) ~= "table" then o = { mod = "", keep = false }; ns.char.bindLayer = o end
	return o
end

-- Är det Farseer som har bundit tangenten? (sådant får skrivas över även i "behåll mina")
-- Spells (Earthbind Totem på Shift+3 ...) syns bara som "SPELL namn": de är våra om tangenten ligger i
-- backupen, alltså om Farseer har ändrat den
local function ours(action, key)
	if action:find("^CLICK Farseer") ~= nil or action:find("^MACRO FS ") ~= nil then return true end
	return action:find("^SPELL ") ~= nil and key ~= nil and ns.char.bindBackup[key] ~= nil
end

-- Krockar makrots modifier-grenar med tangentens modifierare? Returnerar t.ex. "shift" eller nil
function BE:ModConflict(macroId, key)
	local mods = splitKey(key)
	if not next(mods) then return nil end
	local t = ns.MacroEngine:Template(macroId)
	if not t then return nil end
	local body = t.body or ""
	if t.build then
		local ok, res = pcall(ns.MacroEngine.Render, ns.MacroEngine, t)
		if ok and type(res) == "string" then body = res end
	end
	body = body:lower()
	for m in pairs(mods) do
		if body:find("mod:" .. m:lower(), 1, true) then return m:lower() end
	end
	if body:find("nomod", 1, true) or body:find("[mod]", 1, true) or body:find("[mod,", 1, true) then return "nomod" end
	return nil
end

-- Vad mallen gör med valda inställningar: { key, b, cur, skip = orsak|nil, modWarn = bool }
function BE:Plan(id, opts)
	local p = byId[id]
	if not p then return {} end
	opts = opts or self:Options()
	local out, used = {}, {}
	for _, b in ipairs(p.binds) do
		-- Krockar två rader på samma tangent (CTRL-F1 + Shift = CTRL-SHIFT-F1 = SHIFT-F1 + Shift) prövas nästa modifierare
		local key = self:AddMod(b[1], opts.mod)
		if key and used[key] and opts.mod ~= "" then
			local m = NEXT_MOD[opts.mod]
			for _ = 1, 2 do
				local k = self:AddMod(b[1], m)
				if k and not used[k] then key = k break end
				m = NEXT_MOD[m]
			end
		end
		local e = { key = key or b[1], b = b }
		if not key then
			e.skip = "no free modifier"
		else
			e.cur = self:Current(key)
			if used[key] then
				e.skip = "key used twice"
			elseif opts.keep and e.cur and not ours(e.cur, key) then
				e.skip = "kept"
			end
			used[key] = true
		end
		-- Makron med modifier-grenar beter sig annorlunda på en tangent med samma modifierare:
		-- [mod:shift] på Shift+tangent tar alltid Shift-delen, [nomod] körs aldrig på en modifierad tangent
		if b.macro and key then
			e.modWarn = BE:ModConflict(b.macro, key)
		end
		table.insert(out, e)
	end
	return out
end

-- Binder en rad. Returnerar true eller false + fel
local function bindOne(key, b, errors)
	local ok, res
	if b.macro then
		local t = ns.MacroEngine:Template(b.macro)
		local made, msg = true, nil
		if t and not ns.MacroEngine:Exists(t.name) then
			-- Ett saknat makro skapas, men kontomakron som en annan karaktär äger tas inte över för det:
			-- annars skriver den här karaktärens nästa automatiska uppdatering om dem med sina spells
			local ME = ns.MacroEngine
			local foreign = not ns.db.macros.perCharacter and not ME:OwnsAccountMacros()
			made, msg = ME:CreateFromTemplate(b.macro, true, foreign)
			if not made then
				table.insert(errors, t.name .. ": " .. tostring(msg))
				return false
			end
		end
		-- Ingen bindning till ett makro som inte finns (tangenten skulle bli död)
		if t and made then ok, res = pcall(SetBindingMacro, key, t.name) end
	elseif b.spell then
		ok, res = pcall(SetBindingSpell, key, ns.L(b.spell))
	elseif b.click then
		ok, res = pcall(SetBindingClick, key, b.click, b.button or "LeftButton")
	elseif b.command then
		ok, res = pcall(SetBinding, key, b.command)
	end
	if ok and res ~= false then return true end
	table.insert(errors, key .. ": " .. tostring(res))
	return false
end

-- Applicerar mallen. Returnerar antal bindningar, lista med fel, antal tangenter som lämnades orörda
-- Kontogemensamma keybinds (set 1): ändringen gäller alla karaktärer, men backupen finns bara på den här
function BE:AccountWide() return ns.get(GetCurrentBindingSet) == 1 end
local warnedAccount = false
function BE:WarnAccountWide()
	if warnedAccount or not self:AccountWide() then return end
	warnedAccount = true
	ns.print("|cffffb040note:|r your keybinds are account-wide, so this changes them on all your characters. "
		.. "Tip: Esc > Options > Keybindings > \"Character Specific Keybindings\" first. Restore works from this character.")
end

function BE:Apply(id, opts)
	local p = byId[id]
	if not p then return 0, { "unknown template" }, 0 end
	if InCombatLockdown() then return 0, { "can't change keybinds in combat" }, 0 end
	self:WarnAccountWide()
	local backup = ns.char.bindBackup
	local count, errors, kept = 0, {}, 0
	for _, e in ipairs(self:Plan(id, opts)) do
		if e.skip then
			kept = kept + 1
		else
			if backup[e.key] == nil then backup[e.key] = self:Current(e.key) or "" end
			if bindOne(e.key, e.b, errors) then
				count = count + 1
				ns.char.bindSet[e.key] = self:Current(e.key)
			end
		end
	end
	pcall(SaveBindings, bindingSet())
	ns.char.lastPreset = id
	ns.fire("BINDINGS_CHANGED")
	return count, errors, kept
end

-- Ligger Farseers bindning kvar på tangenten? En tangent du har bundit om till något eget efteråt är din.
-- set = det Farseer band (sparas sedan 2.13); äldre backuper saknar det och bedöms på kommandot.
function BE:StillOurs(key)
	local cur = self:Current(key)
	if cur == nil then return true end   -- tom tangent: inget att skriva över
	local set = ns.char.bindSet[key]
	if set ~= nil then return cur == set end
	return cur:find("^CLICK Farseer") ~= nil or cur:find("^MACRO FS ") ~= nil or cur:find("^SPELL ") ~= nil
end

-- Återställer tangenterna som Farseer har ändrat. Tangenter du har bundit om själv efteråt lämnas ifred.
-- Returnerar antal återställda, lista med fel, antal som lämnades.
function BE:Restore()
	if InCombatLockdown() then return 0, { "can't change keybinds in combat" }, 0 end
	local n, errors, failed, kept = 0, {}, {}, 0
	for key, old in pairs(ns.char.bindBackup) do
		if not self:StillOurs(key) then
			kept = kept + 1
		else
			local ok, res
			if old == "" then ok, res = pcall(SetBinding, key) else ok, res = pcall(SetBinding, key, old) end
			if ok and res ~= false then
				n = n + 1
			else
				failed[key] = old   -- behålls i backupen så att det går att försöka igen
				table.insert(errors, key .. ": " .. tostring(res))
			end
		end
	end
	wipe(ns.char.bindBackup)
	wipe(ns.char.bindSet)
	for k, v in pairs(failed) do ns.char.bindBackup[k] = v end
	if not next(failed) then ns.char.lastPreset = nil end
	pcall(SaveBindings, bindingSet())
	ns.fire("BINDINGS_CHANGED")
	return n, errors, kept
end

-- Texten efter en återställning (fliken och /farseer restore)
function BE:RestoreText(n, errors, kept)
	local s = string.format("%d keys restored.", n or 0)
	if kept and kept > 0 then s = s .. string.format(" %d left alone (you have rebound them since).", kept) end
	if errors and #errors > 0 then s = s .. " Not restored (kept for next try): " .. table.concat(errors, "; ") end
	return s
end

function BE:HasBackup() return next(ns.char.bindBackup) ~= nil end

-- Tangent som en kommando-sträng är bunden till ("CLICK FarseerSit1:LeftButton")
function BE:KeyFor(command)
	local key = ns.get(GetBindingKey, command)
	if type(key) ~= "string" then return nil end
	return key
end

-- Kort tangenttext för knappar: "SHIFT-T" -> "sT"
function BE:ShortKey(key)
	if not key then return "" end
	key = key:gsub("SHIFT%-", "s"):gsub("CTRL%-", "c"):gsub("ALT%-", "a")
	key = key:gsub("BUTTON", "M"):gsub("MOUSEWHEELUP", "MwU"):gsub("MOUSEWHEELDOWN", "MwD")
	key = key:gsub("NUMPAD", "N")
	return key
end

---------------------------------------------------------------------------------------------------
-- Tangenten för en spell (som ShamanAlerts gör): var trycker du den? Letar i tur och ordning efter en
-- direkt spell-bindning, spellen eller ett makro med den på ett aktionsfält som har en tangent, och ett
-- makro som är bundet direkt (Farseers keybind-mallar binder "MACRO FS ..."). I ett makro räknas den
-- första spellen före de övriga, så Earth Shock hittar sitt eget makro och inte ett där den står sist.
---------------------------------------------------------------------------------------------------
-- Fält med egen bindning: kommandot och platsen före fältets första knapp. Huvudfältet följer sin sida.
local ACTION_BARS = {
	{ "ACTIONBUTTON", 0, main = true },
	{ "MULTIACTIONBAR1BUTTON", 60 }, { "MULTIACTIONBAR2BUTTON", 48 },
	{ "MULTIACTIONBAR3BUTTON", 24 }, { "MULTIACTIONBAR4BUTTON", 36 },
	{ "MULTIACTIONBAR5BUTTON", 144 }, { "MULTIACTIONBAR6BUTTON", 156 }, { "MULTIACTIONBAR7BUTTON", 168 },
}
local MACRO_COMMANDS = { ["#showtooltip"] = true, ["#show"] = true, ["/cast"] = true, ["/use"] = true, ["/castsequence"] = true }
local spellKeys           -- { first = { [spell] = tangent }, other = { ... } }; nil = räkna om

-- Spellnamnen i en makrotext, i ordning: #showtooltip, /cast, /use och /castsequence utan villkor,
-- reset=, rank och "!"
function BE:MacroSpells(body)
	local names = {}
	if type(body) ~= "string" then return names end
	for line in body:gmatch("[^\r\n]+") do
		local command, rest = line:match("^%s*([#/]%a+)%s+(.+)$")
		command = command and command:lower()
		if command and MACRO_COMMANDS[command] then
			for piece in rest:gmatch("[^;]+") do
				piece = piece:gsub("%b[]", "")
				if command == "/castsequence" then piece = piece:gsub("reset=%S+", "") end
				for name in piece:gmatch("[^,]+") do
					name = name:gsub("%(.-%)%s*$", ""):gsub("^[%s!]+", ""):gsub("%s+$", "")
					if name ~= "" then table.insert(names, name) end
				end
			end
		end
	end
	return names
end

local function mainOffset()
	local page = tonumber(ns.get(GetActionBarPage)) or 1
	local bonus = tonumber(ns.get(GetBonusBarOffset)) or 0
	if page == 1 and bonus > 0 then return (5 + bonus) * 12 end
	return (math.max(1, page) - 1) * 12
end

local function canon(name)
	if type(name) ~= "string" or name == "" then return nil end
	return ns.canon and ns.canon(name) or name
end

local function noteMacro(map, body, key)
	for i, name in ipairs(BE:MacroSpells(body)) do
		local n = canon(name)
		local into = i == 1 and map.first or map.other
		if n and into[n] == nil then into[n] = key end
	end
end

local function scanSpellKeys()
	local map = { first = {}, other = {} }
	-- Aktionsfälten
	if GetActionInfo then
		for _, bar in ipairs(ACTION_BARS) do
			local offset = bar.main and mainOffset() or bar[2]
			for i = 1, 12 do
				local key = BE:KeyFor(bar[1] .. i)
				if key then
					local ok, kind, id, sub = ns.getAll(GetActionInfo, offset + i)
					if ok and kind == "spell" and type(id) == "number" then
						local n = canon(ns.get(C_Spell.GetSpellName, id))
						if n and map.first[n] == nil then map.first[n] = key end
					elseif ok and kind == "macro" and type(id) == "number" then
						-- Nyare klienter ger makrots spell direkt (sub == "spell"); annars makrotexten
						if sub == "spell" then
							local n = canon(ns.get(C_Spell.GetSpellName, id))
							if n and map.first[n] == nil then map.first[n] = key end
						elseif GetMacroBody then
							noteMacro(map, ns.get(GetMacroBody, id), key)
						end
					end
				end
			end
		end
	end
	-- Makron som är bundna direkt
	if GetMacroInfo and GetMacroBody then
		-- Konstanterna finns bara när Blizzards makrofönster har laddats; nya klienter har 120 + 30
		for i = 1, (tonumber(MAX_ACCOUNT_MACROS) or 120) + (tonumber(MAX_CHARACTER_MACROS) or 30) do
			local name = ns.get(GetMacroInfo, i)
			local key = type(name) == "string" and BE:KeyFor("MACRO " .. name)
			if key then noteMacro(map, ns.get(GetMacroBody, i), key) end
		end
	end
	return map
end

-- Tangenten som castar spellen, eller nil
function BE:SpellKey(name)
	if type(name) ~= "string" or name == "" then return nil end
	local direct = self:KeyFor("SPELL " .. ns.L(name)) or self:KeyFor("SPELL " .. name)
	if direct then return direct end
	spellKeys = spellKeys or scanSpellKeys()
	return spellKeys.first[name] or spellKeys.other[name]
end
function BE:ForgetSpellKeys() spellKeys = nil end

function BE:OnLogin()
	-- Flera händelser i rad (ett sidbyte på actionbaren ger en per knapp) blir ett meddelande: lyssnarna
	-- ritar om rotationslistan och läser då om alla aktionsfält och makron
	local pending = false
	local function forget()
		spellKeys = nil
		if pending then return end
		pending = true
		C_Timer.After(0.2, function()
			pending = false
			ns.fire("SPELL_KEYS_CHANGED")
		end)
	end
	for _, e in ipairs({ "UPDATE_BINDINGS", "ACTIONBAR_SLOT_CHANGED", "UPDATE_MACROS", "ACTIONBAR_PAGE_CHANGED",
		"UPDATE_BONUS_ACTIONBAR" }) do
		ns.on(e, forget)
	end
	ns.listen("BINDINGS_CHANGED", forget)
	ns.listen("MACROS_CHANGED", forget)
end
