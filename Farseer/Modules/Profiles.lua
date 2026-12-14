-- Profiler: spara/ladda hela Farseer-setupen (situationer, bars, varningar, HUD, makroinställningar, egna makron)
-- under ett namn, och exportera/importera den som text att dela med andra.
-- Exportformat: "FS1:" + base64 av en egen, enkel serialisering (bara tabeller, strängar, tal, true/false),
-- eller "FS2:" när klienten kan komprimera (C_EncodingUtil). Importen kör aldrig kod.

local _, ns = ...
local PR = ns.module("Profiles")

-- Det i karaktärsinställningarna som hör till en profil (inte t.ex. keybind-backup eller inlärda tider)
PR.CHAR_KEYS = { "mode", "autoMode", "situations", "callSet", "seqReset", "bars", "counterTotems", "advisor",
	"reminders", "hud", "totemAlerts", "gear", "leveling", "procs", "fade", "supplies", "nextSpell", "readySound",
	"charAlerts" }

-- Tal med gränser, som stegarna i fönstret har dem: en importerad profil kan innehålla vad som helst
-- { tabell (nil = karaktärens rot), nyckel, min, max, heltal }
local LIMITS = {
	{ nil, "callSet", 1, 3, true }, { nil, "seqReset", 3, 60, true },
	{ "fade", "alpha", 0, 0.9 },
	{ "advisor", "aoeMin", 2, 8, true },
	{ "reminders", "imbueMinutes", 1, 30, true },
	{ "leveling", "hitSpell", 1, 20, true }, { "leveling", "hitMelee", 1, 20, true },
	{ "totemAlerts", "expireSec", 5, 60, true },
	{ "procs", "manaPct", 5, 60 }, { "procs", "shieldLow", 1, 2, true }, { "procs", "bossLead", 1, 10, true },
	{ "procs", "mwOverlaySize", 100, 320 }, { "procs", "mwOverlayDist", 60, 300 }, { "procs", "mwOverlayY", -200, 200 },
	{ "charAlerts", "size", 28, 72 }, { "charAlerts", "dist", 100, 500 }, { "charAlerts", "y", -300, 300 },
	{ "charAlerts", "rx", -500, 500 }, { "charAlerts", "ry", -300, 350 },
}
local function limit(char)
	for _, l in ipairs(LIMITS) do
		local t = char
		if l[1] then t = char[l[1]] end
		local v = type(t) == "table" and t[l[2]]
		if type(v) == "number" then
			if v ~= v then
				t[l[2]] = nil   -- NaN: standardvärdet fylls i
			else
				v = math.max(l[3], math.min(l[4], v))
				if l[5] then v = math.floor(v + 0.5) end
				t[l[2]] = v
			end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Serialisering
---------------------------------------------------------------------------------------------------
local function ser(v, out, depth)
	local t = type(v)
	if depth > 20 then error("nested too deeply") end
	if t == "string" then
		table.insert(out, "s" .. #v .. ":" .. v)
	elseif t == "number" then
		table.insert(out, "n" .. string.format("%.17g", v) .. ";")
	elseif t == "boolean" then
		table.insert(out, v and "T" or "F")
	elseif t == "table" then
		table.insert(out, "{")
		local keys = {}
		for k in pairs(v) do
			if type(k) == "string" or type(k) == "number" then table.insert(keys, k) end
		end
		table.sort(keys, function(a, b)
			if type(a) == type(b) then return a < b end
			return type(a) == "number"
		end)
		for _, k in ipairs(keys) do
			local x = v[k]
			local tx = type(x)
			if tx == "string" or tx == "number" or tx == "boolean" or tx == "table" then
				ser(k, out, depth + 1)
				ser(x, out, depth + 1)
			end
		end
		table.insert(out, "}")
	end
end

function PR.Serialize(v)
	local out = {}
	ser(v, out, 0)
	return table.concat(out)
end

function PR.Deserialize(s)
	local pos = 1
	local function read(depth)
		if depth > 20 then error("nested too deeply") end
		local c = s:sub(pos, pos)
		if c == "s" then
			local colon = s:find(":", pos, true)
			local len = colon and tonumber(s:sub(pos + 1, colon - 1))
			if not len then error("broken string at " .. pos) end
			local v = s:sub(colon + 1, colon + len)
			if #v ~= len then error("string too short at " .. pos) end
			pos = colon + len + 1
			return v
		elseif c == "n" then
			local semi = s:find(";", pos, true)
			local v = semi and tonumber(s:sub(pos + 1, semi - 1))
			if not v then error("broken number at " .. pos) end
			pos = semi + 1
			return v
		elseif c == "T" then pos = pos + 1 return true
		elseif c == "F" then pos = pos + 1 return false
		elseif c == "{" then
			pos = pos + 1
			local t = {}
			while s:sub(pos, pos) ~= "}" do
				if pos > #s then error("table never ends") end
				local k = read(depth + 1)
				if type(k) ~= "string" and type(k) ~= "number" then error("invalid key") end
				t[k] = read(depth + 1)
			end
			pos = pos + 1
			return t
		end
		error("unknown character '" .. c .. "' at " .. pos)
	end
	local ok, v = pcall(read, 0)
	if not ok then return nil, v end
	if pos <= #s then return nil, "junk after data" end
	return v
end

---------------------------------------------------------------------------------------------------
-- Base64 (egen, så att exporten fungerar även utan C_EncodingUtil)
---------------------------------------------------------------------------------------------------
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local DEC = {}
for i = 1, 64 do DEC[B64:byte(i)] = i - 1 end

function PR.ToBase64(s)
	local out = {}
	for i = 1, #s, 3 do
		local a, b, c = s:byte(i, i + 2)
		local n = a * 65536 + (b or 0) * 256 + (c or 0)
		local c1, c2 = math.floor(n / 262144) % 64, math.floor(n / 4096) % 64
		local c3, c4 = math.floor(n / 64) % 64, n % 64
		table.insert(out, B64:sub(c1 + 1, c1 + 1) .. B64:sub(c2 + 1, c2 + 1)
			.. (b and B64:sub(c3 + 1, c3 + 1) or "=") .. (c and B64:sub(c4 + 1, c4 + 1) or "="))
	end
	return table.concat(out)
end

function PR.FromBase64(s)
	s = s:gsub("[^%w%+/=]", "")
	if #s % 4 ~= 0 then return nil end
	local out = {}
	for i = 1, #s, 4 do
		local q = { s:byte(i, i + 3) }
		local v = {}
		for j = 1, 4 do
			if q[j] == 61 then v[j] = nil
			else
				v[j] = DEC[q[j]]
				if not v[j] then return nil end
			end
		end
		if not (v[1] and v[2]) then return nil end
		local n = v[1] * 262144 + v[2] * 4096 + (v[3] or 0) * 64 + (v[4] or 0)
		table.insert(out, string.char(math.floor(n / 65536) % 256))
		if v[3] then table.insert(out, string.char(math.floor(n / 256) % 256)) end
		if v[4] then table.insert(out, string.char(n % 256)) end
	end
	return table.concat(out)
end

local E = C_EncodingUtil
local function compress(raw)
	if not (E and E.CompressString and E.EncodeBase64) then return nil end
	local ok, z = pcall(E.CompressString, raw)
	if not ok or type(z) ~= "string" then return nil end
	local ok2, b = pcall(E.EncodeBase64, z)
	if ok2 and type(b) == "string" then return b end
end
local function decompress(b)
	if not (E and E.DecodeBase64 and E.DecompressString) then return nil, "the client can't decompress FS2 text" end
	local ok, z = pcall(E.DecodeBase64, b)
	if not ok or type(z) ~= "string" then return nil, "broken base64" end
	local ok2, raw = pcall(E.DecompressString, z)
	if not ok2 or type(raw) ~= "string" then return nil, "could not decompress" end
	return raw
end

---------------------------------------------------------------------------------------------------
-- Sanering: en profil kan komma från en text som någon annan har skrivit. Värden därifrån hamnar i
-- makrotexter, på säkra knappar och i sparad data, så bara det som ser ut som Farseers egen data släpps in:
-- strängar utan radbrytningar/styrtecken (utom egna makrons text), ändliga tal, fält med samma typ som
-- standardvärdet, och situationer/egna makron/fear-mobs/bossregler/fight-påminnelser med rätt form.
---------------------------------------------------------------------------------------------------
local MAX_TEXT, MAX_MACRO, MAX_REMINDERS = 400, 1023, 300
local POINTS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true,
	BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true }

local function cleanText(s, max)
	s = s:gsub("%c", " ")
	if #s > (max or MAX_TEXT) then s = s:sub(1, max or MAX_TEXT) end
	return s
end

local function clean(v, depth)
	local t = type(v)
	if t == "string" then return cleanText(v) end
	if t == "number" then
		if v ~= v or v == math.huge or v == -math.huge then return nil end
		return v
	end
	if t == "boolean" then return v end
	if t == "table" and depth < 20 then
		local out = {}
		for k, x in pairs(v) do
			local key = clean(k, depth + 1)
			if type(key) == "string" or type(key) == "number" then out[key] = clean(x, depth + 1) end
		end
		return out
	end
	return nil
end

-- Tar bort fält vars typ inte stämmer med standardvärdet (merge fyller sedan i standardvärdet). Listor
-- (counterTotems) behåller bara poster av samma typ som standardlistans.
local function conform(v, d)
	if d[1] ~= nil then
		local want = type(d[1])
		for i = #v, 1, -1 do
			if type(v[i]) ~= want then table.remove(v, i) end
		end
		return
	end
	for k, dv in pairs(d) do
		local x = v[k]
		if x ~= nil then
			if type(x) ~= type(dv) then
				v[k] = nil
			elseif type(dv) == "table" and next(dv) ~= nil then
				conform(x, dv)
			end
		end
	end
end

local function cleanSituations(v)
	if type(v) ~= "table" then return nil end
	local out = {}
	for mode, list in pairs(v) do
		if (mode == "PVE" or mode == "PVP") and type(list) == "table" then
			local good = {}
			for _, s in ipairs(list) do
				if type(s) == "table" and type(s.name) == "string" then
					local e = {}
					for k, x in pairs(s) do
						if type(x) ~= "table" then e[k] = x end
					end
					if e.desc ~= nil and type(e.desc) ~= "string" then e.desc = nil end
					e.totems = {}
					for _, totem in ipairs(type(s.totems) == "table" and s.totems or {}) do
						if type(totem) == "string" and totem ~= "" then table.insert(e.totems, totem) end
					end
					table.insert(good, e)
				end
			end
			out[mode] = good
		end
	end
	return out
end

local function cleanBars(v)
	if type(v) ~= "table" then return nil end
	for key, b in pairs(v) do
		if type(b) ~= "table" then
			v[key] = nil
		else
			if b.point ~= nil and not POINTS[b.point] then b.point = nil end
			if b.relPoint ~= nil and not POINTS[b.relPoint] then b.relPoint = nil end
			for _, f in ipairs({ "x", "y", "scale", "size", "perRow" }) do
				if b[f] ~= nil and type(b[f]) ~= "number" then b[f] = nil end
			end
			if b.scale then b.scale = math.max(0.3, math.min(3, b.scale)) end
			if b.size then b.size = math.max(10, math.min(100, b.size)) end
			if b.perRow then b.perRow = math.max(1, math.min(20, math.floor(b.perRow))) end
		end
	end
	return v
end

-- Makroinställningarna: bara de kända fälten (inte t.ex. owner, som är karaktärens GUID)
local function macroSettings(src)
	local out = {}
	if type(src) ~= "table" then return out end
	for k, d in pairs(ns.DEFAULTS.account.macros) do
		local v = src[k]
		if k == "ranks" then
			out.ranks = {}
			for spell, r in pairs(type(v) == "table" and v or {}) do
				if type(spell) == "string" and type(r) == "number" and r == r then
					out.ranks[cleanText(spell)] = math.max(1, math.min(20, math.floor(r)))
				end
			end
		elseif v ~= nil and type(v) == type(d) then
			out[k] = v
		end
	end
	return out
end

-- Gör en säker kopia av en profil (se ovan). Förändrar inte p.
function PR.Sanitize(p)
	local out = { v = tonumber(p.v) or 1 }
	if type(p.addon) == "string" then out.addon = cleanText(p.addon, 40) end
	if type(p.saved) == "string" then out.saved = cleanText(p.saved, 40) end
	local char = clean(p.char, 0) or {}
	char.situations = cleanSituations(char.situations)
	char.bars = cleanBars(char.bars)
	for _, k in ipairs(PR.CHAR_KEYS) do
		local d = ns.DEFAULTS.char[k]
		if type(d) == "table" and type(char[k]) == "table" then conform(char[k], d) end
	end
	limit(char)
	-- Inlärt på karaktären (sköldens buff har setts), ingen inställning
	if type(char.charAlerts) == "table" then char.charAlerts.shieldSeen = nil end
	out.char = char
	out.macros = macroSettings(p.macros)
	if type(p.custom) == "table" then
		out.custom = {}
		for _, c in ipairs(p.custom) do
			if type(c) == "table" and type(c.name) == "string" and type(c.body) == "string" then
				table.insert(out.custom, { name = cleanText(c.name, 16), body = c.body:sub(1, MAX_MACRO),
					perChar = c.perChar == true })
			end
		end
	end
	if type(p.fearMobs) == "table" then
		out.fearMobs = {}
		for k, name in pairs(p.fearMobs) do
			if type(k) == "string" and type(name) == "string" then out.fearMobs[cleanText(k):lower()] = cleanText(name) end
		end
	end
	if type(p.bossRules) == "table" then
		out.bossRules = {}
		for k, r in pairs(p.bossRules) do
			if type(k) == "string" and type(r) == "table" and type(r.name) == "string" and type(r.totem) == "string" then
				out.bossRules[cleanText(k):lower()] = { name = cleanText(r.name), totem = cleanText(r.totem) }
			end
		end
	end
	-- Egna påminnelser under en fight: varje post görs om med rätt fält, typer och gränser
	if type(p.fightReminders) == "table" then
		out.fightReminders = {}
		for _, r in ipairs(p.fightReminders) do
			if type(r) == "table" and #out.fightReminders < MAX_REMINDERS then
				table.insert(out.fightReminders, ns.FightReminders.Normalize(r))
			end
		end
	end
	return out
end

---------------------------------------------------------------------------------------------------
-- Profiler
---------------------------------------------------------------------------------------------------
function PR:Snapshot()
	local char = {}
	for _, k in ipairs(self.CHAR_KEYS) do char[k] = ns.copy(ns.char[k]) end
	if type(char.charAlerts) == "table" then char.charAlerts.shieldSeen = nil end   -- inlärt, ingen inställning
	return {
		v = 1,
		addon = ns.VERSION,
		char = char,
		macros = macroSettings(ns.db.macros),
		custom = ns.copy(ns.db.custom),
		fearMobs = ns.copy(ns.db.fearMobs),
		bossRules = ns.copy(ns.db.bossRules),
		fightReminders = ns.copy(ns.db.fightReminders),
	}
end

-- Tar bara kända nycklar med rätt typ (en importerad profil får inte förstöra sparad data)
local function applyInto(dst, src, defaults)
	if type(src) ~= "table" then return end
	for k, d in pairs(defaults) do
		local v = src[k]
		if v ~= nil and (type(v) == type(d) or d == nil) then
			if type(v) == "table" and type(dst[k]) == "table" then ns.assign(dst[k], v) else dst[k] = ns.copy(v) end
		end
	end
end

-- opts.charOnly: bara karaktärens inställningar (automatiskt vid spec-byte). Kontots listor (egna makron,
-- fear-mobs, bossregler, fight-påminnelser) byts då inte ut, så det man lagt till efter att profilen
-- sparades finns kvar.
function PR:Apply(p, opts)
	if type(p) ~= "table" or type(p.char) ~= "table" then return false, "not a Farseer profile" end
	if InCombatLockdown() then return false, "can't switch profiles in combat" end
	-- Även sparade profiler: de kan ha importerats av en äldre version
	p = PR.Sanitize(p)
	local shieldSeen = type(ns.char.charAlerts) == "table" and ns.char.charAlerts.shieldSeen or nil
	for _, k in ipairs(self.CHAR_KEYS) do
		local v, d = p.char[k], ns.DEFAULTS.char[k]
		if v ~= nil and (d == nil or type(v) == type(d)) then
			-- In i befintliga tabeller: flikar och ramar har referenser till dem. Det profilen saknar (t.ex. en
			-- bar som kom i en senare version) fylls i från standardvärdena först, så att assign inte tar bort
			-- tabeller som ramarna håller referenser till.
			if type(v) == "table" and type(ns.char[k]) == "table" then
				local incoming = ns.copy(v)
				-- Bara tabeller med namngivna fält: en lista (t.ex. counterTotems) ska inte fyllas ut med
				-- standardlistans poster, då kommer borttagna tillbaka
				if type(d) == "table" and d[1] == nil then ns.merge(incoming, d) end
				ns.assign(ns.char[k], incoming)
			else
				ns.char[k] = ns.copy(v)
			end
		end
	end
	ns.merge(ns.char, ns.DEFAULTS.char)
	ns.char.charAlerts.shieldSeen = shieldSeen
	applyInto(ns.db.macros, p.macros, ns.DEFAULTS.account.macros)
	if not (opts and opts.charOnly) then
		for _, k in ipairs({ "custom", "fearMobs", "bossRules", "fightReminders" }) do
			if type(p[k]) == "table" then
				if type(ns.db[k]) == "table" then ns.assign(ns.db[k], p[k]) else ns.db[k] = ns.copy(p[k]) end
			end
		end
	end
	ns.Bars:OnLoad()
	if ns.Advisor.RebuildLists then ns.Advisor:RebuildLists() end
	ns.fire("BARS_LAYOUT")
	ns.fire("PROFILE_LOADED")
	if ns.Bars.Refresh and ns.isShaman then ns.Bars:Refresh() end
	if ns.Reminders.Refresh and ns.isShaman then ns.Reminders:Refresh() end
	-- Makroinställningarna (mouseover, focus, rangs) till de makron som redan finns
	if ns.MacroEngine.RefreshExisting then pcall(ns.MacroEngine.RefreshExisting, ns.MacroEngine, true) end
	return true
end

function PR:List()
	local out = {}
	for name, p in pairs(ns.db.profiles) do table.insert(out, { name = name, saved = p.saved }) end
	table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
	return out
end

function PR:Save(name)
	name = ns.trim(name)
	if name == "" then return false, "the profile has no name" end
	local p = self:Snapshot()
	p.saved = date and date("%Y-%m-%d %H:%M") or ""
	ns.db.profiles[name] = p
	ns.char.profile = name
	return true
end

function PR:Load(name, opts)
	local p = ns.db.profiles[name]
	if not p then return false, "no profile named " .. tostring(name) end
	local ok, err = self:Apply(p, opts)
	if ok then ns.char.profile = name end
	return ok, err
end

function PR:Delete(name)
	ns.db.profiles[name] = nil
	if ns.char.profile == name then ns.char.profile = nil end
end

-- name = en sparad profil (nil om den inte finns), utan namn = det som gäller nu
function PR:Export(name)
	local p
	if name ~= nil then p = ns.db.profiles[name] else p = self:Snapshot() end
	if type(p) ~= "table" then return nil end
	-- En profil sparad av en äldre version kan innehålla kontomakronas ägare (karaktärens GUID): inte med
	if type(p.macros) == "table" and p.macros.owner ~= nil then
		p = ns.copy(p)
		p.macros.owner = nil
	end
	local raw = PR.Serialize(p)
	local z = compress(raw)
	if z and #z < #raw then return "FS2:" .. z end
	return "FS1:" .. PR.ToBase64(raw)
end

-- Text -> profiltabell (sparas inte). Returnerar p eller nil, fel
function PR:Decode(text)
	text = ns.trim(text)
	local kind, body = text:match("^(FS%d):(.+)$")
	if not kind then return nil, "the text doesn't start with FS1: or FS2:" end
	local raw, err
	if kind == "FS1" then
		raw = PR.FromBase64(body)
		if not raw then return nil, "broken text (base64)" end
	elseif kind == "FS2" then
		raw, err = decompress(body)
		if not raw then return nil, err end
	else
		return nil, "unknown version " .. kind
	end
	local p, perr = PR.Deserialize(raw)
	if not p then return nil, perr end
	if type(p) ~= "table" or type(p.char) ~= "table" then return nil, "not a Farseer profile" end
	return PR.Sanitize(p)
end

-- Sparar texten som en profil. Finns namnet redan får den nya ett eget ("Import 2"): en import skriver
-- aldrig över en profil du har (den kan vara kopplad till en spec och laddas då automatiskt).
function PR:Import(text, name)
	local p, err = self:Decode(text)
	if not p then return false, err end
	name = cleanText(ns.trim(name or ""), 40)
	if name == "" then name = "Import" end
	local base, n = name, 1
	while ns.db.profiles[name] ~= nil do
		n = n + 1
		name = base .. " " .. n
	end
	p.saved = date and date("%Y-%m-%d %H:%M") or ""
	ns.db.profiles[name] = p
	return true, name
end
