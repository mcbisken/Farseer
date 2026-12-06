-- Ljud när en stor cooldown blir redo igen (Nature's Swiftness, Mana Tide, Lightning Mastery, Rage of the
-- Farseer). Cooldowns går inte att läsa i strid, så tiden räknas från din cast: spellens grundcooldown om
-- klienten ger den, annars tabellen här. Går cooldownen att läsa när tiden är ute (utanför strid) och
-- spellen inte är redo än, väntar ljudet på den riktiga tiden.

local _, ns = ...
local RS = ns.module("ReadySound")

local SOUND = "Interface\\AddOns\\Farseer\\Media\\Ready.ogg"
-- { spell, cooldown i sekunder om klienten inte ger den }
local SPELLS = {
	{ "Nature's Swiftness", 180 },
	{ "Mana Tide Totem", 300 },
	{ "Lightning Mastery", 180 },
	{ "Elemental Mastery", 180 },
	{ "Rage of the Farseer", 120 },
}
RS.SPELLS = SPELLS
local byName = {}
for _, s in ipairs(SPELLS) do byName[s[1]] = s end

local pending = {}        -- [spell] = { token, at = när ljudet väntas }
local token = 0

local function cfg() return ns.char.readySound end

function RS:Enabled(spell)
	local c = cfg()
	return c.on ~= false and byName[spell] ~= nil and c.spells[spell] ~= false
end

function RS:Cooldown(spell)
	local id = ns.Spellbook:ID(spell)
	local ms = id and GetSpellBaseCooldown and ns.get(GetSpellBaseCooldown, id)
	if type(ms) == "number" and ms > 0 then return ms / 1000 end
	return byName[spell] and byName[spell][2]
end

-- Sekunder kvar enligt spelet, nil när det inte går att läsa (i strid)
local function realLeft(spell)
	local id = ns.Spellbook:ID(spell)
	local info = id and C_Spell and C_Spell.GetSpellCooldown and ns.get(C_Spell.GetSpellCooldown, id)
	local start, dur = ns.field(info, "startTime"), ns.field(info, "duration")
	if type(start) ~= "number" or type(dur) ~= "number" then return nil end
	if dur <= 1.5 then return 0 end   -- bara den globala cooldownen
	return math.max(0, start + dur - GetTime())
end

function RS:Play(spell)
	if PlaySoundFile then pcall(PlaySoundFile, SOUND, "Master") end
	local f = rawget(_G, "UIErrorsFrame")
	if cfg().text ~= false and f and f.AddMessage then
		pcall(f.AddMessage, f, spell .. " ready", 0.35, 0.75, 1)
	end
	ns.fire("COOLDOWN_READY", spell)
end

local function schedule(spell, seconds, again)
	token = token + 1
	local mine = token
	pending[spell] = { token = mine, at = GetTime() + seconds }
	C_Timer.After(seconds, function()
		local p = pending[spell]
		if not p or p.token ~= mine then return end
		pending[spell] = nil
		if not RS:Enabled(spell) or ns.get(UnitIsDeadOrGhost, "player") == true then return end
		-- En talang eller en ny cast kan ha ändrat tiden: fråga spelet när det går
		local left = realLeft(spell)
		if left and left > 1 and not again then
			schedule(spell, left, true)
			return
		end
		RS:Play(spell)
	end)
end

function RS:OnCast(name)
	if not self:Enabled(name) then return end
	local cd = self:Cooldown(name)
	if cd and cd > 0 then schedule(name, cd) end
end

function RS:Pending(spell) return pending[spell] and pending[spell].at or nil end

function RS:State()
	if cfg().on == false then return "off" end
	local n, parts = 0, {}
	for spell, p in pairs(pending) do
		n = n + 1
		table.insert(parts, string.format("%s in %ds", spell, math.max(0, p.at - GetTime())))
	end
	table.sort(parts)
	return n == 0 and "on, nothing counting" or ("counting: " .. table.concat(parts, ", "))
end

function RS:OnShamanLogin()
	ns.listen("PLAYER_CAST", function(name) RS:OnCast(name) end)
end
