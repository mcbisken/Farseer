-- Ljud när en stor cooldown blir redo igen (Nature's Swiftness, Mana Tide, Lightning Mastery, Rage of the
-- Farseer, och rasförmågan: Blood Fury eller Berserking). Cooldowns går inte att läsa i strid, så tiden
-- räknas från din cast: spellens grundcooldown om klienten ger den, annars tabellen här. Går cooldownen att
-- läsa när tiden är ute (utanför strid) och spellen inte är redo än, väntar ljudet på den riktiga tiden.
--
-- Vilket ljud (v2.16, som andra cooldown-addons gör): WeakAuras låter dig välja bland inspelade ljud, spelets
-- egna (Sound Kit ID) och allt andra addons har anmält till LibSharedMedia; MochaAlerts och CDPulse har ett ljud
-- per spell; CDVA läser upp spellens namn. Här: ett standardljud och valfritt ett eget per spell, ur tre källor
-- (Farseers egna filer, spelets SOUNDKIT, LibSharedMedia om något addon har det), och uppläsning av namnet.

local _, ns = ...
local RS = ns.module("ReadySound")

local MEDIA = "Interface\\AddOns\\Farseer\\Media\\"
local DEFAULT = "chime"
-- Ljuden att välja på. file = Farseers egna (tools/make_sounds.py). kit = spelets egna: SOUNDKIT-namnet och ID:t
-- som reserv (Forevers SoundKitConstants.lua); om klienten saknar själva ljudet säger PlaySound nej och
-- standardljudet spelas i stället.
local SOUNDS = {
	{ id = "chime", name = "Chime", file = MEDIA .. "ReadyChime.ogg" },
	{ id = "bell", name = "Bell", file = MEDIA .. "ReadyBell.ogg" },
	{ id = "ping", name = "Sonar ping", file = MEDIA .. "ReadyPing.ogg" },
	{ id = "rise", name = "Rising run", file = MEDIA .. "ReadyRise.ogg" },
	{ id = "tones", name = "Two tones (the old one)", file = MEDIA .. "Ready.ogg" },
	{ id = "readycheck", name = "Ready check", kit = "READY_CHECK", kitID = 8960 },
	{ id = "raidwarning", name = "Raid warning", kit = "RAID_WARNING", kitID = 8959 },
	{ id = "mapping", name = "Map ping", kit = "MAP_PING", kitID = 3175 },
	{ id = "questdone", name = "Quest complete", kit = "IG_QUEST_LIST_COMPLETE", kitID = 878 },
	{ id = "alarm1", name = "Alarm clock 1", kit = "ALARM_CLOCK_WARNING_1", kitID = 18871 },
	{ id = "alarm2", name = "Alarm clock 2", kit = "ALARM_CLOCK_WARNING_2", kitID = 12867 },
	{ id = "alarm3", name = "Alarm clock 3", kit = "ALARM_CLOCK_WARNING_3", kitID = 12889 },
	{ id = "whisper", name = "Whisper received", kit = "TELL_MESSAGE", kitID = 3081 },
	{ id = "queue", name = "Battleground ready", kit = "PVP_THROUGH_QUEUE", kitID = 8459 },
	{ id = "auction", name = "Auction house opens", kit = "AUCTION_WINDOW_OPEN", kitID = 5274 },
	{ id = "invite", name = "Group invite", kit = "IG_PLAYER_INVITE", kitID = 880 },
	{ id = "rolecheck", name = "Role check", kit = "LFG_ROLE_CHECK", kitID = 17317 },
	{ id = "coins", name = "Coins", kit = "LOOT_WINDOW_COIN_SOUND", kitID = 120 },
	{ id = "toast", name = "Friend online", kit = "UI_BNET_TOAST", kitID = 18019 },
	{ id = "epic", name = "Epic loot", kit = "UI_EPICLOOT_TOAST", kitID = 31578 },
	{ id = "talent", name = "Talent ready", kit = "UI_ORDERHALL_TALENT_READY_TOAST", kitID = 73280 },
	{ id = "aura", name = "Power aura", kit = "UI_POWER_AURA_GENERIC", kitID = 23287 },
	{ id = "event", name = "Event chime", kit = "UI_EVENT_SCHEDULER_CHIME", kitID = 278769 },
}
RS.SOUNDS = SOUNDS
RS.DEFAULT = DEFAULT
local byId = {}
for _, s in ipairs(SOUNDS) do byId[s.id] = s end
local LSM_MAX = 60        -- så många ljud från andra addons får plats i menyn

-- { spell, cooldown i sekunder om klienten inte ger den }
local SPELLS = {
	{ "Nature's Swiftness", 180 },
	{ "Mana Tide Totem", 300 },
	{ "Lightning Mastery", 180 },
	{ "Elemental Mastery", 180 },
	{ "Rage of the Farseer", 120 },
	-- Rasförmågan står i rotationen sedan v2.15.1 (direkt efter den stora cooldownen)
	{ "Blood Fury", 120 },
	{ "Berserking", 180 },
}
RS.SPELLS = SPELLS
local byName = {}
for _, s in ipairs(SPELLS) do byName[s[1]] = s end

local pending = {}        -- [spell] = { token, at = när ljudet väntas }
local token = 0

local function cfg() return ns.char.readySound end

---------------------------------------------------------------------------------------------------
-- Ljuden
---------------------------------------------------------------------------------------------------
-- LibSharedMedia, om något annat addon har laddat det (BigWigs, Details, SharedMedia-paket ...)
local function sharedMedia()
	local stub = rawget(_G, "LibStub")
	if not stub then return nil end
	local ok, lib = pcall(stub, "LibSharedMedia-3.0", true)
	if ok and type(lib) == "table" and lib.List and lib.Fetch then return lib end
	return nil
end

-- Ljud från andra addons: namnen, sorterade (högst LSM_MAX)
function RS:SharedSounds()
	local out = {}
	local lib = sharedMedia()
	local ok, list = pcall(function() return lib and lib:List("sound") end)
	if not ok or type(list) ~= "table" then return out end
	for _, name in ipairs(list) do
		if type(name) == "string" and name ~= "None" and #out < LSM_MAX then table.insert(out, name) end
	end
	return out
end

-- Valet för en spell: dess eget ljud, annars standardljudet
function RS:Choice(spell)
	local c = cfg()
	local own = spell and type(c.sounds) == "table" and c.sounds[spell]
	return own or c.sound or DEFAULT
end

function RS:Name(id)
	if type(id) == "string" and id:sub(1, 4) == "lsm:" then return id:sub(5) end
	local s = byId[id] or byId[DEFAULT]
	return (s.kit and "Game: " or "Farseer: ") .. s.name
end

-- Menyn: Farseers egna, spelets, andra addons. withDefault = raden "Same as above" först (ljud per spell).
function RS:Menu(withDefault)
	local items = {}
	if withDefault then table.insert(items, { text = "Same as above", value = "default" }) end
	table.insert(items, { text = "Farseer", header = true })
	for _, s in ipairs(SOUNDS) do
		if s.file then table.insert(items, { text = s.name, value = s.id }) end
	end
	table.insert(items, { text = "From the game", header = true })
	for _, s in ipairs(SOUNDS) do
		if s.kit then table.insert(items, { text = s.name, value = s.id }) end
	end
	local shared = self:SharedSounds()
	if #shared > 0 then
		table.insert(items, { text = "From other addons", header = true })
		for _, name in ipairs(shared) do table.insert(items, { text = name, value = "lsm:" .. name }) end
	end
	return items
end

-- Spelar ett ljud. Ger false när klienten säger att det inte finns (PlaySound ger willPlay = false).
local function playFile(file)
	if not PlaySoundFile or file == nil then return false end
	local ok, will = pcall(PlaySoundFile, file, "Master")
	return ok and will ~= false
end

function RS:PlayID(id)
	if type(id) == "string" and id:sub(1, 4) == "lsm:" then
		local lib = sharedMedia()
		local ok, path = pcall(function() return lib and lib:Fetch("sound", id:sub(5), true) end)
		return ok and path ~= nil and playFile(path)
	end
	local s = byId[id]
	if not s then return false end
	if s.file then return playFile(s.file) end
	if not PlaySound then return false end
	local kit = (SOUNDKIT and SOUNDKIT[s.kit]) or s.kitID
	local ok, will = pcall(PlaySound, kit, "Master")
	return ok and will ~= false
end

-- Provlyssning från fliken: säger till om ljudet inte finns i klienten
function RS:Preview(id)
	if self:PlayID(id) then return true end
	ns.print("\"%s\" doesn't play in this client. Pick another one: Farseer's own always work.", self:Name(id))
	return false
end

function RS:Play(spell)
	-- Ljudet som valts, annars standardljudet (ett spelljud som saknas i klienten, ett addon som tagits bort)
	if not self:PlayID(self:Choice(spell)) then self:PlayID(DEFAULT) end
	local c = cfg()
	if c.speak and ns.Alert and ns.Alert.Speak then pcall(ns.Alert.Speak, ns.Alert, spell .. " ready") end
	local f = rawget(_G, "UIErrorsFrame")
	if c.text ~= false and f and f.AddMessage then
		pcall(f.AddMessage, f, spell .. " ready", 0.35, 0.75, 1)
	end
	ns.fire("COOLDOWN_READY", spell)
end

---------------------------------------------------------------------------------------------------
-- Klockorna
---------------------------------------------------------------------------------------------------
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
	return string.format("on, sound: %s, %s", self:Name(self:Choice()),
		n == 0 and "nothing counting" or ("counting: " .. table.concat(parts, ", ")))
end

function RS:OnShamanLogin()
	ns.listen("PLAYER_CAST", function(name) RS:OnCast(name) end)
end
