-- v2.16: valbart ljud när en cooldown är redo: Farseers egna filer, spelets SOUNDKIT, LibSharedMedia,
-- ett eget ljud per spell, reserv när ett ljud inte finns i klienten, och uppläsning av namnet.

local ns = FARSEER_NS
local test, check = TEST, CHECK
local RS, OP, UI = ns.ReadySound, ns.Options, ns.UI

-- Fångar det som spelas: files = PlaySoundFile, kits = PlaySound. missing[kit eller fil] = klienten säger nej.
local function capture()
	local c = { files = {}, kits = {}, missing = {}, spoken = {}, shown = {} }
	local old = { file = rawget(_G, "PlaySoundFile"), kit = rawget(_G, "PlaySound"), err = rawget(_G, "UIErrorsFrame") }
	rawset(_G, "PlaySoundFile", function(file, channel)
		if c.missing[file] then return false end
		table.insert(c.files, file)
		c.channel = channel
		return true, 1
	end)
	rawset(_G, "PlaySound", function(kit, channel)
		if c.missing[kit] then return false end
		table.insert(c.kits, kit)
		c.kitChannel = channel
		return true, 1
	end)
	rawset(_G, "UIErrorsFrame", { AddMessage = function(_, text) table.insert(c.shown, text) end })
	local oldSpeak = ns.Alert.Speak
	ns.Alert.Speak = function(_, text) table.insert(c.spoken, text); return true end
	function c.restore()
		rawset(_G, "PlaySoundFile", old.file)
		rawset(_G, "PlaySound", old.kit)
		rawset(_G, "UIErrorsFrame", old.err)
		ns.Alert.Speak = oldSpeak
	end
	return c
end

local function last(t) return t[#t] end

test("v37: listan med ljud", function()
	local seen, files, kits = {}, 0, 0
	for _, s in ipairs(RS.SOUNDS) do
		check(type(s.id) == "string" and not seen[s.id], "unikt id: " .. tostring(s.id))
		seen[s.id] = true
		check(type(s.name) == "string" and #s.name > 0 and #s.name <= 26, "namn som får plats: " .. tostring(s.name))
		if s.file then
			files = files + 1
			check(s.file:find("^Interface\\AddOns\\Farseer\\Media\\Ready%a*%.ogg$") ~= nil, "egen fil: " .. s.file)
		else
			kits = kits + 1
			check(type(s.kit) == "string" and type(s.kitID) == "number", "spelljud med namn och ID: " .. s.id)
		end
	end
	check(files == 5 and kits >= 15, "fem egna och minst femton från spelet: " .. files .. "/" .. kits)
	check(seen[RS.DEFAULT] and RS.DEFAULT == "chime", "standardljudet finns i listan")
	local d = ns.DEFAULTS.char.readySound
	check(d.sound == "chime" and type(d.sounds) == "table" and d.speak == false, "standardvärden")
	check(ns.char.readySound.sound ~= nil and type(ns.char.readySound.sounds) == "table", "fylls i för en befintlig karaktär")
	check(RS:Name("chime") == "Farseer: Chime" and RS:Name("readycheck") == "Game: Ready check", "namn med källa")
	check(RS:Name("lsm:Air Horn") == "Air Horn" and RS:Name("no such") == "Farseer: Chime", "andra addons ljud, och okänt id")
	-- Menyn: rubriker och ljud, och "Same as above" först för ljud per spell
	local menu = RS:Menu()
	check(menu[1].header and menu[1].text == "Farseer" and menu[2].value == "chime", "egna ljud först")
	local headers = 0
	for _, it in ipairs(menu) do if it.header then headers = headers + 1 end end
	check(headers == 2 and #menu == #RS.SOUNDS + 2, "två rubriker utan andra addons: " .. #menu)
	check(RS:Menu(true)[1].value == "default" and #RS:Menu(true) == #menu + 1, "ljud per spell har 'Same as above'")
end)

test("v37: val av ljud, per spell och reserv", function()
	local rs = ns.char.readySound
	local old = ns.copy(rs)
	rs.on, rs.spells, rs.sound, rs.sounds, rs.speak, rs.text = true, {}, "chime", {}, false, true
	local c = capture()
	check(RS:Choice() == "chime" and RS:Choice("Mana Tide Totem") == "chime", "standardljudet gäller alla")
	RS:Play("Mana Tide Totem")
	check(last(c.files):find("ReadyChime.ogg", 1, true) ~= nil and c.channel == "Master", "klockspelet på Master: " .. tostring(last(c.files)))
	check(last(c.shown) == "Mana Tide Totem ready" and #c.spoken == 0, "namnet skrivs, läses inte upp")
	-- Ett annat standardljud ur Farseers egna
	rs.sound = "bell"
	RS:Play("Mana Tide Totem")
	check(last(c.files):find("ReadyBell.ogg", 1, true) ~= nil, "klockslaget")
	-- Ett spelljud: SOUNDKIT-namnet om klienten har det, annars ID:t
	rs.sound = "readycheck"
	local had = rawget(_G, "SOUNDKIT")
	rawset(_G, "SOUNDKIT", nil)
	RS:Play("Mana Tide Totem")
	check(last(c.kits) == 8960 and c.kitChannel == "Master", "utan SOUNDKIT: ID:t 8960")
	rawset(_G, "SOUNDKIT", { READY_CHECK = 4242 })
	RS:Play("Mana Tide Totem")
	check(last(c.kits) == 4242, "med SOUNDKIT: klientens värde")
	rawset(_G, "SOUNDKIT", had)
	-- Eget ljud per spell: de andra behåller standardljudet
	rs.sound = "chime"
	rs.sounds["Nature's Swiftness"] = "ping"
	check(RS:Choice("Nature's Swiftness") == "ping" and RS:Choice("Mana Tide Totem") == "chime", "valet per spell")
	RS:Play("Nature's Swiftness")
	check(last(c.files):find("ReadyPing.ogg", 1, true) ~= nil, "Nature's Swiftness: ekolodet")
	RS:Play("Mana Tide Totem")
	check(last(c.files):find("ReadyChime.ogg", 1, true) ~= nil, "Mana Tide: standardljudet")
	rs.sounds["Nature's Swiftness"] = nil
	-- Ett spelljud som klienten inte har: standardljudet spelas i stället, och provlyssningen säger till
	rs.sound = "event"
	c.missing[278769] = true
	local nFiles, nKits = #c.files, #c.kits
	RS:Play("Mana Tide Totem")
	check(#c.kits == nKits and #c.files == nFiles + 1 and last(c.files):find("ReadyChime.ogg", 1, true) ~= nil, "saknat spelljud: klockspelet")
	MOCK.printed = {}
	check(RS:Preview("event") == false and table.concat(MOCK.printed, "\n"):find("doesn't play in this client", 1, true) ~= nil,
		"provlyssningen säger att ljudet saknas")
	MOCK.printed = {}
	check(RS:Preview("bell") == true and #MOCK.printed == 0, "ett ljud som finns: inget meddelande")
	-- Ett okänt val (gammal profil, borttaget addon) faller också tillbaka
	rs.sound = "lsm:Gone Pack Sound"
	nFiles = #c.files
	RS:Play("Mana Tide Totem")
	check(#c.files == nFiles + 1 and last(c.files):find("ReadyChime.ogg", 1, true) ~= nil, "okänt ljud: klockspelet")
	rs.sound = "chime"
	-- Uppläsning och utan text
	rs.speak, rs.text = true, false
	local nShown = #c.shown
	RS:Play("Rage of the Farseer")
	check(last(c.spoken) == "Rage of the Farseer ready" and #c.shown == nShown, "namnet läses upp, skrivs inte")
	check(RS:State():find("sound: Farseer: Chime", 1, true) ~= nil, "debug-raden säger vilket ljud: " .. RS:State())
	c.restore()
	ns.assign(rs, old)
end)

test("v37: ljud från andra addons (LibSharedMedia)", function()
	local rs = ns.char.readySound
	local old = ns.copy(rs)
	rs.on, rs.spells, rs.sound, rs.sounds, rs.speak = true, {}, "chime", {}, false
	local c = capture()
	check(#RS:SharedSounds() == 0, "utan LibStub: inga")
	local lib = {
		sounds = { ["Air Horn"] = "Interface\\AddOns\\Pack\\AirHorn.ogg", ["Temple Bell"] = 554003, None = "none" },
		List = function(self) return { "Air Horn", "None", "Temple Bell" } end,
		Fetch = function(self, kind, name) return kind == "sound" and self.sounds[name] or nil end,
	}
	local hadStub = rawget(_G, "LibStub")
	rawset(_G, "LibStub", setmetatable({}, { __call = function(_, name) return name == "LibSharedMedia-3.0" and lib or nil end }))
	local shared = RS:SharedSounds()
	check(#shared == 2 and shared[1] == "Air Horn" and shared[2] == "Temple Bell", "listan utan None: " .. table.concat(shared, ","))
	local menu = RS:Menu()
	check(menu[#menu].value == "lsm:Temple Bell" and menu[#menu - 2].header and menu[#menu - 2].text == "From other addons", "egen rubrik i menyn")
	rs.sound = "lsm:Air Horn"
	RS:Play("Mana Tide Totem")
	check(last(c.files) == "Interface\\AddOns\\Pack\\AirHorn.ogg", "filen från det andra addonet")
	rs.sounds["Mana Tide Totem"] = "lsm:Temple Bell"
	RS:Play("Mana Tide Totem")
	check(last(c.files) == 554003, "ett spelljud som fil-ID")
	-- Ett bibliotek som kastar fel stör inte
	lib.List = function() error("broken") end
	check(#RS:SharedSounds() == 0, "trasigt bibliotek: inga ljud, inget fel")
	rawset(_G, "LibStub", hadStub)
	RS:Play("Mana Tide Totem")
	check(last(c.files):find("ReadyChime.ogg", 1, true) ~= nil, "addonet borta: klockspelet")
	c.restore()
	ns.assign(rs, old)
end)

test("v37: fliken, testlistan och filerna", function()
	local rs = ns.char.readySound
	local old = ns.copy(rs)
	local c = capture()
	local errorsBefore = #ns.errors
	OP:Open("rotation")
	UI.SelectTab("rotation")
	check(#ns.errors == errorsBefore, "fliken byggs utan fel: " .. tostring(ns.errors[#ns.errors]))
	c.restore()
	OP:Hide()
	ns.assign(rs, old)
	local ids = {}
	for _, it in ipairs(ns.TEST_PLAN) do ids[it.id] = true end
	check(ids.readypick, "ny punkt i testlistan")
	MOCK.printed = {}
	ns.Slash("debug")
	check(table.concat(MOCK.printed, "\n"):find("cooldown sounds: on, sound:", 1, true) ~= nil, "debug-raden säger vilket ljud")
end)
