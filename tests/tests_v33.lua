-- v2.14: egna påminnelser under en fight (Modules/FightReminders.lua): vid en tid i striden eller när
-- bossen castar (bossmod-timer eller castens början), per boss eller i varje fight, fliken Fight
-- reminders, profiler och /farseer remind.

local ns = FARSEER_NS
local test, check = TEST, CHECK
local FR, BM, AD, PR, OP, UI = ns.FightReminders, ns.BossMods, ns.Advisor, ns.Profiles, ns.Options, ns.UI

local function cast(name) MOCK.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", MOCK.known[name]) end

local function learn(names)
	local did = {}
	for _, name in ipairs(names) do
		if not MOCK.known[name] then MOCK.learn(name); table.insert(did, name) end
	end
	ns.Spellbook:Scan()
	MOCK.runTimers()
	return function()
		for _, name in ipairs(did) do MOCK.unlearn(name) end
		ns.Spellbook:Scan()
		MOCK.runTimers()
	end
end

local function clearTotems()
	cast("Totemic Recall")
	for s = 1, 4 do MOCK.totems[s] = nil end
	MOCK.fire("PLAYER_TOTEM_UPDATE")
	MOCK.runTimers()
end

-- Tom lista och ingen fight; ger en funktion som lägger tillbaka det som fanns
local function isolate()
	local db, c = ns.db, ns.char.procs
	local old, oldSeen, oldOn = ns.copy(db.fightReminders), ns.copy(db.fightSeen), c.fight
	wipe(db.fightReminders)
	wipe(db.fightSeen)
	c.fight = true
	FR:End()
	FR:Changed()
	return function()
		FR:End()
		wipe(db.fightReminders)
		for i, r in ipairs(old) do db.fightReminders[i] = r end
		wipe(db.fightSeen)
		for i, n in ipairs(oldSeen) do db.fightSeen[i] = n end
		c.fight = oldOn
		FR:Changed()
	end
end

local function recordFlashes()
	local real = ns.Alert.Flash
	local list = {}
	ns.Alert.Flash = function(_, key, spell, title, text, _, seconds, prio)
		table.insert(list, { key = key, spell = spell, title = title, text = text, seconds = seconds, prio = prio })
		return true
	end
	return list, function() ns.Alert.Flash = real end
end

local function pull()
	MOCK.combat = true
	MOCK.fire("PLAYER_REGEN_DISABLED")
end
local function leave()
	MOCK.combat = false
	MOCK.fire("PLAYER_REGEN_ENABLED")
	MOCK.runTimers()
end
local function advance(seconds)
	MOCK.time = MOCK.time + seconds
	FR:Update()
end

---------------------------------------------------------------------------------------------------
test("v33: tider och fält", function()
	local P, F = FR.ParseTime, FR.FormatTime
	check(P("1:30") == 90 and P("0:05") == 5 and P("12:00") == 720, "min:sek")
	check(P("90") == 90 and P(" 45 ") == 45 and P("90s") == 90 and P("90 sec") == 90, "bara sekunder")
	check(P("1m30s") == 90 and P("2 min") == 120 and P("1m 5") == 65, "minuter med bokstäver")
	check(P("12,5") == 12.5 and P(20) == 20, "decimaler och tal")
	check(P("abc") == nil and P("") == nil and P("1:") == nil and P(-3) == nil and P(nil) == nil, "skräp ger nil")
	check(P("99999") == 3600, "högst en timme")
	check(F(90) == "1:30" and F(5) == "0:05" and F(0) == "0:00" and F(719.6) == "12:00", "tid som text")
	local n = FR.Normalize({ boss = "  Magmadar\n", trigger = "cast", at = "x", every = 2, cast = "|cffff0000Panic|r",
		lead = 99, spell = 5, text = string.rep("a", 80) })
	check(n.boss == "Magmadar" and n.trigger == "cast" and n.at == 0, "text städad, okänd tid = 0")
	check(n.every == 5 and n.lead == 15, "gränser: upprepning minst 5 s, ledtid högst 15 s")
	check(n.cast == "cffff0000Panicr" and n.spell == "5" and #n.text == 40, "inga | i text, längd kapad")
	local d = FR.Normalize({})
	check(d.on == true and d.boss == "" and d.trigger == "time" and d.at == 0 and d.every == 0 and d.lead == 4
		and d.cast == "" and d.spell == "" and d.text == "", "tom post får standardvärden")
	check(FR.Normalize({ trigger = "nonsense", on = false, every = -4, at = 1 / 0 }).trigger == "time", "okänd typ = tid")
	check(FR.Normalize({ at = 0 / 0 }).at == 0 and FR.Normalize({ at = 1 / 0 }).at == 0, "NaN och oändligt = 0")
	-- Kapning mitt i ett tecken på flera byte: ingen halv bokstav kvar
	local cut = FR.Normalize({ boss = string.rep("a", 59) .. "ö" }).boss
	check(cut == string.rep("a", 59), "kapad på en teckengräns: " .. #cut)
	check(FR:Title(FR.Normalize({ spell = "Tremor Totem" })) == "TREMOR TOTEM!", "rubrik: spellens namn")
	check(FR:Title(FR.Normalize({ spell = "Tremor Totem", text = "Fear soon" })) == "Fear soon", "rubrik: din text går före")
	check(FR:Title(FR.Normalize({})) == "REMINDER", "rubrik utan något valt")
	check(FR:When(FR.Normalize({ at = 45, every = 30 })) == "0:45, then every 30 s", "när: tid med upprepning")
	check(FR:When(FR.Normalize({ trigger = "cast", cast = "Fear", lead = 4 })) == "cast: Fear (4 s before)", "när: cast")
end)

---------------------------------------------------------------------------------------------------
test("v33: påminnelse vid en tid i varje fight", function()
	local forget = learn({ "Tremor Totem", "Totemic Recall" })
	local restore = isolate()
	local flashes, unstub = recordFlashes()
	local oldAdv = ns.char.advisor.enabled
	ns.char.advisor.enabled = true
	clearTotems()
	local r = FR:Add({ trigger = "time", at = 10, spell = "Tremor Totem" })
	check(FR:Counts().on == 1 and FR:Counts().time == 1 and FR:Index(r) == 1, "en påminnelse i listan")
	check(not FR:InFight(), "ingen fight före striden")
	FR:Update()
	pull()
	check(FR:InFight() and FR:Elapsed() == 0, "fighten börjar när striden börjar")
	advance(9)
	check(#flashes == 0, "9 s in: inget än")
	advance(1)
	check(#flashes == 1, "10 s in: varningen visas")
	local f = flashes[1]
	check(f.title == "TREMOR TOTEM!" and f.spell == "Tremor Totem" and f.prio == "critical", "rubrik, ikon och prioritet")
	check(f.key == "fight-1" and f.text:find("0:10", 1, true) and f.text:find("Tremor Totem", 1, true), "texten: " .. f.text)
	advance(0.25)
	advance(5)
	check(#flashes == 1, "bara en gång")
	-- Totemets knapp glöder (tyst förslag i rådgivaren) tills totemet står eller tiden gått
	check(FR:Wanted()["Tremor Totem"] ~= nil, "Tremor önskas")
	local recs = AD:Evaluate()
	check(recs["Tremor Totem"] and recs["Tremor Totem"].kind == "quiet", "rådgivaren tänder knappen utan egen ruta")
	MOCK.time = MOCK.time + 10
	check(next(FR:Wanted()) == nil, "glöden släpper efter en stund")
	leave()
	check(not FR:InFight(), "striden slut: fighten slut")
	check(FR:Last() and FR:Last().seconds > 20, "förra fightens längd sparas")
	-- Nästa fight: klockan börjar om
	pull()
	advance(10)
	check(#flashes == 2, "ny fight: varningen kommer igen")
	check(next(FR:Wanted()) ~= nil, "önskad igen")
	leave()
	check(next(FR:Wanted()) == nil, "fightens slut rensar")
	-- Avstängd påminnelse, avstängt helt, och död
	FR:Set(r, "on", false)
	pull()
	advance(10)
	check(#flashes == 2, "avstängd påminnelse visas inte")
	leave()
	FR:Set(r, "on", true)
	ns.char.procs.fight = false
	pull()
	advance(10)
	check(#flashes == 2 and FR:State() == "off", "avstängt helt")
	leave()
	ns.char.procs.fight = true
	MOCK.units.player.dead = true
	pull()
	advance(10)
	check(#flashes == 2, "död: ingen varning")
	MOCK.units.player.dead = nil
	advance(1)
	check(#flashes == 2, "och den kommer inte i efterhand")
	leave()
	-- Varningen går genom den riktiga varningsrutan
	unstub()
	ns.Alert:Hide(true)
	pull()
	advance(10)
	check(ns.Alert:Current() == "fight-1", "varningsrutan visar påminnelsen: " .. tostring(ns.Alert:Current()))
	leave()
	ns.Alert:Hide(true)
	MOCK.runTimers()
	ns.char.advisor.enabled = oldAdv
	restore()
	AD:Evaluate()
	ns.Alert:Hide(true)
	forget()
end)

test("v33: upprepning, flera samtidigt och ändringar under en fight", function()
	local restore = isolate()
	local flashes, unstub = recordFlashes()
	local r = FR:Add({ trigger = "time", at = 5, every = 30, text = "Heal" })
	pull()
	advance(5)
	check(#flashes == 1 and flashes[1].title == "Heal", "första gången vid 0:05")
	check(flashes[1].spell:find("PocketWatch", 1, true), "utan spell: klockikonen")
	advance(30)
	check(#flashes == 2 and flashes[2].text:find("0:35", 1, true), "sedan var 30:e sekund: " .. flashes[2].text)
	-- Ett långt hopp (laddningsskärm, lagg): inget ras av gamla varningar
	advance(165)
	check(#flashes == 2, "missade tillfällen visas inte i efterhand")
	advance(15)
	check(#flashes == 3 and flashes[3].text:find("3:35", 1, true), "nästa tillfälle i tid: " .. flashes[3].text)
	leave()
	-- Två vid samma tid: en ruta som nämner båda
	FR:Remove(r)
	local a = FR:Add({ trigger = "time", at = 20, spell = "Tremor Totem" })
	local b = FR:Add({ trigger = "time", at = 20, text = "Stack up" })
	pull()
	advance(20)
	check(#flashes == 4 and flashes[4].title == "TREMOR TOTEM!" and flashes[4].text:find("also: Stack up", 1, true),
		"en ruta för båda: " .. tostring(flashes[4] and flashes[4].text))
	-- Ändrad under fighten: en tid som redan har passerat visas inte, en kommande gör det
	FR:Set(a, "at", 10)
	FR:Set(b, "at", 30)
	advance(1)
	check(#flashes == 4, "flyttad bakåt i tiden: inget")
	advance(9)
	check(#flashes == 5 and flashes[5].title == "Stack up", "flyttad framåt: visas då")
	-- Borttagen under fighten
	FR:Remove(b)
	local c = FR:Add({ trigger = "time", at = 40, text = "Late" })
	FR:Remove(c)
	advance(10)
	check(#flashes == 5 and #FR:List() == 1, "borttagen påminnelse visas inte")
	leave()
	unstub()
	restore()
end)

---------------------------------------------------------------------------------------------------
test("v33: påminnelse för en viss boss", function()
	local restore = isolate()
	local flashes, unstub = recordFlashes()
	local oldTarget, oldBoss1 = MOCK.units.target, MOCK.units.boss1
	local r = FR:Add({ boss = "Magmadar", trigger = "time", at = 20, spell = "Tremor Totem" })
	check(FR:Counts().boss == 1, "en påminnelse med boss")
	-- Trash före bossen: ditt target är i strid med dig men är inte bossen
	MOCK.units.target = { name = "Core Hound", hostile = true, target = "player" }
	pull()
	advance(20)
	check(#flashes == 0 and FR:Label() == "Core Hound", "annan mob: ingen varning (" .. tostring(FR:Label()) .. ")")
	check(#ns.db.fightSeen == 0, "target sparas inte bland bossarna")
	-- Bossen pullas: klockan börjar om vid ENCOUNTER_START, som bossmods räknar
	advance(40)
	MOCK.fire("ENCOUNTER_START", 663, "Magmadar", 9, 40)
	check(FR:Elapsed() == 0 and FR:Label() == "Magmadar", "encounter: ny klocka och bossens namn")
	check(ns.db.fightSeen[1] == "Magmadar", "bossen sparas för menyn")
	advance(19)
	check(#flashes == 0, "19 s in: inget")
	advance(1)
	check(#flashes == 1 and flashes[1].text:find("Magmadar 0:20", 1, true), "20 s in på bossen: " .. tostring(flashes[1] and flashes[1].text))
	-- Död och uppe igen: under en encounter tar fighten inte slut när striden gör det
	leave()
	check(FR:InFight(), "kvar i encountern utan strid")
	MOCK.fire("ENCOUNTER_END", 663, "Magmadar", 9, 40, 0)
	check(not FR:InFight(), "ENCOUNTER_END avslutar")
	-- En del av namnet räcker, skiftläget spelar ingen roll
	FR:Set(r, "boss", "magma")
	MOCK.fire("ENCOUNTER_START", 663, "Magmadar", 9, 40)
	advance(20)
	check(#flashes == 2, "del av namnet matchar")
	MOCK.fire("ENCOUNTER_END", 663)
	-- Annan boss: inget
	MOCK.fire("ENCOUNTER_START", 664, "Gehennas", 9, 40)
	advance(20)
	check(#flashes == 2, "annan boss: ingen varning")
	MOCK.fire("ENCOUNTER_END", 664)
	-- Namnet blir känt sent (bossram utan encounter): det som har passerat hoppas över, resten kommer
	MOCK.units.target = nil
	FR:Set(r, "boss", "Ragnaros")
	local later = FR:Add({ boss = "Ragnaros", trigger = "time", at = 40, text = "Sons" })
	pull()
	advance(30)
	MOCK.units.boss1 = { name = "Ragnaros", hostile = true }
	advance(0.25)
	check(#flashes == 2 and FR:Label() == "Ragnaros", "namnet kom vid 0:30: 0:20 visas inte i efterhand")
	check(ns.db.fightSeen[1] == "Ragnaros", "bossramens namn sparas")
	advance(9.75)
	check(#flashes == 3 and flashes[3].title == "Sons", "men 0:40 visas")
	leave()
	MOCK.units.boss1 = nil
	FR:Remove(later)
	-- Dolt namn (identiteten är secret): inget namn, inga fel
	MOCK.identitySecret = true
	MOCK.units.boss1 = { name = "Ragnaros", hostile = true }
	pull()
	advance(20)
	check(#flashes == 3 and FR:Label() == nil, "dolt namn: ingen träff")
	leave()
	MOCK.identitySecret = nil
	MOCK.units.boss1 = oldBoss1
	MOCK.fire("ENCOUNTER_START", SECRET, SECRET)
	check(FR:InFight() and FR:Label() == nil, "secret encounternamn: fight utan namn")
	advance(20)
	MOCK.fire("ENCOUNTER_END", SECRET)
	check(#flashes == 3, "och ingen varning")
	-- Bossmoddens namn räcker också (DBM_Pull, BigWigs_OnBossEngage)
	check(BM.ModName({ combatInfo = { name = "Ragnaros" } }) == "Ragnaros", "DBM: combatInfo.name")
	check(BM.ModName({ localization = { general = { name = "Onyxia" } } }) == "Onyxia", "DBM: localization.general.name")
	check(BM.ModName({ displayName = "Golemagg" }) == "Golemagg" and BM.ModName({ moduleName = "Garr" }) == "Garr", "BigWigs")
	check(BM.ModName(nil) == nil and BM.ModName(SECRET) == nil and BM.ModName({}) == nil, "skräp ger nil")
	pull()
	BM.DBM_HANDLERS.DBM_Pull("DBM_Pull", { combatInfo = { name = "Ragnaros" } }, 0)
	check(FR:Elapsed() == 0 and FR:Label() == "Ragnaros", "DBM_Pull ger namnet utan att nollställa klockan")
	advance(20)
	check(#flashes == 4, "påminnelsen gäller")
	leave()
	BM.DBM_HANDLERS.DBM_Pull("DBM_Pull", SECRET)
	check(not FR:InFight(), "secret modul: ingenting")
	MOCK.units.target = oldTarget
	unstub()
	restore()
end)

---------------------------------------------------------------------------------------------------
test("v33: bossens cast via en bossmod-timer", function()
	local forget = learn({ "Tremor Totem", "Totemic Recall" })
	local restore = isolate()
	local flashes, unstub = recordFlashes()
	local c = ns.char.procs
	local oldBoss, oldLead = c.bossmods, c.bossLead
	c.bossmods, c.bossLead = true, 4
	clearTotems()
	BM:ClearAll()
	local start, stop = BM.DBM_HANDLERS.DBM_TimerStart, BM.DBM_HANDLERS.DBM_TimerStop
	local r = FR:Add({ boss = "Magmadar", trigger = "cast", cast = "Panic", lead = 6, spell = "Tremor Totem" })
	check(FR:Counts().cast == 1, "en cast-påminnelse")
	check(FR:MatchCast(nil, "|cffff0000Panic|r CD")[1] == r, "barens text matchar, färgkoder bort")
	check(FR:MatchCast(nil, "Panicked Flight") == nil and FR:MatchCast(nil, "Cleave") == nil, "hela ord")
	check(FR:MatchCast(nil, SECRET, nil) == nil, "secret text: ingen träff")
	MOCK.combat = true
	MOCK.fire("ENCOUNTER_START", 663, "Magmadar")
	-- Baren matchar både den inbyggda regeln (Panic = Tremor) och din egen: din går före
	start("DBM_TimerStart", "p1", "Panic", 30, 136, "cd", 19408)
	local p = BM:Pending("dbm:p1")
	check(p and p.totem == "Tremor Totem" and p.delay == 26, "den inbyggda är schemalagd som förut")
	MOCK.runTimers()
	check(#flashes == 1, "en varning per bar: " .. #flashes)
	check(flashes[1].title == "TREMOR TOTEM! IN 6s" and flashes[1].key == "fight-1", "din påminnelse med din ledtid: "
		.. tostring(flashes[1] and flashes[1].title))
	check(flashes[1].text:find("Panic (boss timer)", 1, true), "texten säger vilken timer: " .. flashes[1].text)
	check(flashes[1].seconds == 10, "rutan står kvar tills förmågan kommit")
	check(BM:Pending("dbm:p1") == nil, "baren är klar")
	check(FR:Wanted()["Tremor Totem"] ~= nil, "totemets knapp önskas")
	-- DBM och BigWigs samtidigt: samma förmåga varnar en gång
	MOCK.time = MOCK.time + 5
	start("DBM_TimerStart", "p2", "Panic", 30, 136, "cd", 19408)
	BM:StartBar("bw:mod:Panic", "Panic", 30, 19408)
	MOCK.runTimers()
	check(#flashes == 2, "två barer för samma förmåga: en varning")
	MOCK.time = MOCK.time + 5
	-- Stoppad bar: inget
	start("DBM_TimerStart", "p3", "Panic", 30, 136, "cd", 19408)
	stop("DBM_TimerStop", "p3")
	MOCK.runTimers()
	check(#flashes == 2, "stoppad bar: ingen varning")
	-- Pausad och återupptagen
	start("DBM_TimerStart", "p4", "Panic", 30, 136, "cd", 19408)
	BM:PauseBar("dbm:p4")
	MOCK.runTimers()
	check(#flashes == 2, "pausad bar: ingen varning")
	BM:ResumeBar("dbm:p4")
	MOCK.runTimers()
	check(#flashes == 3, "återupptagen: varningen kommer")
	MOCK.fire("ENCOUNTER_END", 663)
	MOCK.time = MOCK.time + 5
	-- En annan boss med samma förmåga: din påminnelse gäller inte, den inbyggda varnar som vanligt
	MOCK.fire("ENCOUNTER_START", 1084, "Onyxia")
	start("DBM_TimerStart", "p5", "Panic", 30, 136, "cd", 19408)
	MOCK.runTimers()
	check(#flashes == 4 and flashes[4].title == "TREMOR IN 4s" and flashes[4].key == "boss-Tremor Totem",
		"annan boss: den inbyggda varningen: " .. tostring(flashes[4] and flashes[4].title))
	MOCK.fire("ENCOUNTER_END", 1084)
	MOCK.time = MOCK.time + 5
	-- En egen påminnelse utan inbyggd regel, för varje fight, med egen text
	local own = FR:Add({ trigger = "cast", cast = "shadow flame", lead = 3, text = "Hide!" })
	MOCK.fire("PLAYER_REGEN_DISABLED")
	start("DBM_TimerStart", "s1", "Shadow Flame CD", 20, 136, "cd", 22539)
	p = BM:Pending("dbm:s1")
	check(p and p.totem == nil and p.delay == 17, "bara din: schemalagd med din ledtid")
	MOCK.runTimers()
	check(#flashes == 5 and flashes[5].title == "Hide! IN 3s" and flashes[5].spell:find("PocketWatch", 1, true),
		"egen text och klockikon: " .. tostring(flashes[5] and flashes[5].title))
	-- Kort bar: tiden som faktiskt är kvar
	MOCK.time = MOCK.time + 5
	start("DBM_TimerStart", "s2", "Shadow Flame", 2, 136, "cast", 22539)
	MOCK.runTimers()
	check(#flashes == 6 and flashes[6].title == "Hide! IN 2s", "kort bar: " .. tostring(flashes[6] and flashes[6].title))
	-- Ledtid 0: när baren tar slut, utan "IN"
	MOCK.time = MOCK.time + 5
	FR:Set(own, "lead", 0)
	start("DBM_TimerStart", "s3", "Shadow Flame", 20, 136, "cd")
	check(BM:Pending("dbm:s3").delay == 20, "ledtid 0: vid barens slut")
	MOCK.runTimers()
	check(#flashes == 7 and flashes[7].title == "Hide!", "utan nedräkning i rubriken")
	FR:Set(own, "lead", 3)
	-- Spell-ID i stället för namn
	MOCK.time = MOCK.time + 5
	FR:Set(own, "cast", "22539")
	start("DBM_TimerStart", "s4", "Next ability", 20, 136, "cd", 22539)
	MOCK.runTimers()
	check(#flashes == 8, "spell-ID matchar")
	start("DBM_TimerStart", "s5", "Next ability", 20, 136, "cd", 22540)
	check(BM:Pending("dbm:s5") == nil, "annat ID: ingen bar")
	-- Farseers inbyggda bossmod-varningar avstängda: dina egna gäller ändå
	MOCK.time = MOCK.time + 5
	FR:Set(own, "cast", "shadow flame")
	c.bossmods = false
	start("DBM_TimerStart", "s6", "Shadow Flame", 20, 136, "cd")
	MOCK.runTimers()
	check(#flashes == 9, "bossmods av: din påminnelse visas")
	c.bossmods = true
	-- Timertyper som inte är en kommande cast, och utanför strid
	MOCK.time = MOCK.time + 5
	start("DBM_TimerStart", "s7", "Shadow Flame", 20, 136, "fades")
	check(BM:Pending("dbm:s7") == nil, "fades-typ: ingen bar")
	start("DBM_TimerStart", "s8", "Shadow Flame", 20, 136, "cd")
	MOCK.combat = false
	MOCK.runTimers()
	check(#flashes == 9, "utanför strid: ingen varning")
	MOCK.combat = true
	-- Avstängt helt: ingen bar alls
	c.fight = false
	start("DBM_TimerStart", "s9", "Shadow Flame", 20, 136, "cd")
	check(BM:Pending("dbm:s9") == nil, "fight-påminnelser av: ingen bar")
	c.fight = true
	-- Avstängt efter schemaläggningen
	start("DBM_TimerStart", "s10", "Shadow Flame", 20, 136, "cd")
	FR:Set(own, "on", false)
	MOCK.runTimers()
	check(#flashes == 9, "avstängd innan den gick: ingen varning")
	start("DBM_TimerStart", SECRET, SECRET, SECRET)
	leave()
	BM:ClearAll()
	c.bossmods, c.bossLead = oldBoss, oldLead
	unstub()
	restore()
	clearTotems()
	forget()
end)

test("v33: bossens cast när den börjar", function()
	local restore = isolate()
	local flashes, unstub = recordFlashes()
	local oldTarget, oldBoss1, oldFocus = MOCK.units.target, MOCK.units.boss1, MOCK.units.focus
	local r = FR:Add({ trigger = "cast", cast = "Bellowing Roar", lead = 4, spell = "Tremor Totem" })
	MOCK.units.target = { name = "Onyxia", hostile = true }
	pull()
	MOCK.casting.target = { name = "Bellowing Roar", start = MOCK.time, ends = MOCK.time + 2, id = 18431 }
	MOCK.fire("UNIT_SPELLCAST_START", "target", "g", 18431)
	check(#flashes == 1, "castens början ger en varning: " .. #flashes)
	check(flashes[1].title == "TREMOR TOTEM!" and flashes[1].text:find("Onyxia casts Bellowing Roar", 1, true),
		"vem och vad: " .. tostring(flashes[1] and flashes[1].text))
	-- Samma cast syns också på boss1: en varning
	MOCK.units.boss1 = MOCK.units.target
	MOCK.casting.boss1 = MOCK.casting.target
	MOCK.fire("UNIT_SPELLCAST_START", "boss1", "g", 18431)
	check(#flashes == 1, "samma cast på två enheter: en varning")
	-- Nästa cast en stund senare
	MOCK.time = MOCK.time + 20
	MOCK.fire("UNIT_SPELLCAST_START", "boss1", "g", 18431)
	check(#flashes == 2, "nästa cast varnar igen")
	-- En annan cast
	MOCK.time = MOCK.time + 20
	MOCK.casting.target = { name = "Flame Breath", start = MOCK.time, ends = MOCK.time + 2, id = 18435 }
	MOCK.fire("UNIT_SPELLCAST_START", "target", "g", 18435)
	check(#flashes == 2, "annan cast: inget")
	-- En kanaliserad cast, på focus
	MOCK.units.focus = { name = "Onyxia", hostile = true }
	MOCK.casting.focus = { name = "Bellowing Roar", start = MOCK.time, ends = MOCK.time + 3, channel = true, id = 18431 }
	MOCK.fire("UNIT_SPELLCAST_CHANNEL_START", "focus", "g", 18431)
	check(#flashes == 3, "kanaliserad cast på focus")
	-- Namnet går inte att läsa men ID:t gör det
	MOCK.time = MOCK.time + 20
	MOCK.casting.target = nil
	MOCK.spellNames[18431] = "Bellowing Roar"
	MOCK.fire("UNIT_SPELLCAST_START", "target", "g", 18431)
	check(#flashes == 4, "namnet via spell-ID")
	MOCK.spellNames[18431] = nil
	-- Allt secret: ingen varning och inga fel
	MOCK.time = MOCK.time + 20
	MOCK.casting.target = { name = "Bellowing Roar", start = MOCK.time, ends = MOCK.time + 2, id = 18431 }
	MOCK.secretMode = true
	MOCK.fire("UNIT_SPELLCAST_START", "target", "g", SECRET)
	MOCK.fire("UNIT_SPELLCAST_START", SECRET, "g", SECRET)
	MOCK.secretMode = false
	check(#flashes == 4, "secret namn och ID: ingen varning")
	-- En vän som castar
	MOCK.units.target = { name = "Priest", hostile = false, player = true }
	MOCK.fire("UNIT_SPELLCAST_START", "target", "g", 18431)
	check(#flashes == 4, "en vän: inget")
	MOCK.units.target = { name = "Onyxia", hostile = true }
	-- Varningen kom redan från bossmoddens timer: castens början ger ingen till
	BM:StartBar("dbm:roar", "Bellowing Roar", 30, 18431)
	MOCK.runTimers()
	local n = #flashes
	check(n == 5 and flashes[5].key == "fight-1", "timern varnade (din påminnelse): " .. tostring(flashes[5] and flashes[5].title))
	MOCK.time = MOCK.time + 4
	MOCK.fire("UNIT_SPELLCAST_START", "target", "g", 18431)
	check(#flashes == n, "castens början strax efter timern: ingen dubbel varning")
	-- Med en boss: bara på den bossen
	MOCK.time = MOCK.time + 20
	FR:Set(r, "boss", "Nefarian")
	MOCK.fire("UNIT_SPELLCAST_START", "target", "g", 18431)
	check(#flashes == n, "annan boss: inget")
	FR:Set(r, "boss", "onyxia")
	MOCK.units.target.target = "player"
	advance(0.25)
	MOCK.fire("UNIT_SPELLCAST_START", "target", "g", 18431)
	check(#flashes == n + 1, "rätt boss (namnet från ditt target): varning")
	leave()
	BM:ClearAll()
	MOCK.casting.target, MOCK.casting.boss1, MOCK.casting.focus = nil, nil, nil
	MOCK.units.target, MOCK.units.boss1, MOCK.units.focus = oldTarget, oldBoss1, oldFocus
	unstub()
	restore()
end)

---------------------------------------------------------------------------------------------------
test("v33: profiler tar med fight-påminnelserna", function()
	local restore = isolate()
	MOCK.combat = false
	local a = FR:Add({ boss = "Magmadar", trigger = "time", at = 45, spell = "Tremor Totem" })
	FR:Add({ trigger = "cast", cast = "Fear", lead = 5, text = "Tremor now" })
	local snap = PR:Snapshot()
	check(#snap.fightReminders == 2 and snap.fightReminders[1] ~= a, "ögonblicksbilden har en egen kopia")
	-- Export och import: samma innehåll
	local text = PR:Export()
	local back = PR:Decode(text)
	check(back and #back.fightReminders == 2, "exporten innehåller dem")
	check(back.fightReminders[1].boss == "Magmadar" and back.fightReminders[1].at == 45
		and back.fightReminders[2].cast == "Fear" and back.fightReminders[2].lead == 5, "fälten överlever")
	-- En text från någon annan saneras
	local dirty = PR.Sanitize({ char = {}, fightReminders = {
		{ boss = "Bad\nBoss", trigger = "explode", at = "soon", every = 1e9, lead = -5, spell = { 1 }, text = "|TInterface\\x:0|t" },
		"junk", 7, { on = "yes" },
	} })
	check(#dirty.fightReminders == 2, "bara tabeller släpps in: " .. #dirty.fightReminders)
	local d = dirty.fightReminders[1]
	check(d.boss == "Bad Boss" and d.trigger == "time" and d.at == 0 and d.every == 3600 and d.lead == 0 and d.spell == ""
		and not d.text:find("|", 1, true), "fälten rättas till")
	-- Ladda: listan byts ut (samma tabell, moduler håller referenser till den)
	local listBefore = ns.db.fightReminders
	FR:Add({ trigger = "time", at = 99 })
	check(#FR:List() == 3, "en till efter att profilen togs")
	local ok = PR:Apply(snap)
	check(ok == true and ns.db.fightReminders == listBefore and #FR:List() == 2, "profilen lägger tillbaka sina två")
	check(FR:Counts().on == 2 and FR:Counts().cast == 1, "räknat om efter laddningen")
	-- Spec-byte (bara karaktären): listan lämnas i fred
	FR:Add({ trigger = "time", at = 99 })
	PR:Apply(snap, { charOnly = true })
	check(#FR:List() == 3, "charOnly rör inte listan")
	-- En profil från en äldre version (utan fältet): listan lämnas i fred
	snap.fightReminders = nil
	PR:Apply(snap)
	check(#FR:List() == 3, "profil utan påminnelser: inget tas bort")
	MOCK.runTimers()
	restore()
end)

test("v33: sparad data rättas till vid laddning", function()
	local restore = isolate()
	local db = ns.db
	local kept = db.fightReminders
	table.insert(kept, { boss = "Onyxia", at = 30 })
	table.insert(kept, "junk")
	table.insert(kept, { trigger = "cast", cast = "Fear", lead = "x" })
	FR:OnLoad()
	check(db.fightReminders == kept and #kept == 2, "skräp bort, samma tabell: " .. #kept)
	check(kept[1].trigger == "time" and kept[1].on == true and kept[2].lead == 4, "saknade fält fylls i")
	check(FR:Counts().on == 2, "räknat")
	db.fightReminders, db.fightSeen = nil, "x"
	FR:OnLoad()
	check(type(db.fightReminders) == "table" and type(db.fightSeen) == "table", "saknade listor skapas")
	db.fightReminders = kept
	restore()
end)

---------------------------------------------------------------------------------------------------
test("v33: fliken Fight reminders", function()
	local forget = learn({ "Tremor Totem", "Nature's Swiftness" })
	local restore = isolate()
	local flashes, unstub = recordFlashes()
	local oldTarget = MOCK.units.target
	MOCK.combat = false
	local errorsBefore = #ns.errors
	OP:Open("fight")
	local main = OP:Frame()
	check(main.crumb:GetText() == "Fight reminders" and main.desc:GetText() == UI.TAB_DESC.fight, "fliken öppnas")
	check(UI.TAB_ICONS.fight ~= nil, "fliken har en ikon")
	local F, ed = UI.Fight, UI.Fight.ed
	check(F.Selected() == nil and not ed.body:IsShown() and ed.none:IsShown(), "tom lista: inget att redigera")
	-- Ny påminnelse: vald direkt, standardvärden i fälten
	local r = F.New()
	check(#FR:List() == 1 and F.Selected() == r and ed.body:IsShown(), "ny påminnelse är vald")
	check(ed.at:GetText() == "0:30" and ed.boss:GetText() == "" and ed.every:GetText() == "", "fälten visar den")
	check(ed.timeBox:IsShown() and not ed.castBox:IsShown(), "tidsfälten visas")
	check(F.rows[1].head:GetText() == "Every fight" and F.rows[2].item == r, "listan: rubrik och rad")
	-- Skriv en tid och tryck Enter
	local function type_(box, text)
		box:SetText(text)
		box:GetScript("OnEnterPressed")(box)
	end
	type_(ed.at, "1:30")
	check(r.at == 90 and ed.at:GetText() == "1:30", "tiden sparas")
	type_(ed.at, "75")
	check(r.at == 75 and ed.at:GetText() == "1:15", "sekunder skrivs om till min:sek")
	type_(ed.at, "nonsense")
	check(r.at == 75 and ed.at:GetText() == "1:15", "otolkbar tid: fältet går tillbaka")
	type_(ed.every, "30")
	check(r.every == 30, "upprepning sparas")
	type_(ed.every, "")
	check(r.every == 0 and ed.every:GetText() == "", "tom upprepning = en gång")
	-- Fältet sparar också när det lämnas utan Enter (bara om du har skrivit något)
	local function write(box, text)
		box:SetText(text)
		box:GetScript("OnTextChanged")(box, true)
	end
	write(ed.text, "Fear soon")
	ed.text:GetScript("OnEditFocusLost")(ed.text)
	check(r.text == "Fear soon", "sparas när fältet lämnas")
	ed.text:SetText("Not typed by you")
	ed.text:GetScript("OnEditFocusLost")(ed.text)
	check(r.text == "Fear soon", "en text som fältet fick av addonet sparas inte")
	F.Select(r)
	type_(ed.boss, "Magmadar")
	check(r.boss == "Magmadar" and F.rows[1].head:GetText() == "Magmadar", "bossen sparas och listan grupperas om")
	check(F.rows[2].when:GetText() == "1:15" and F.rows[2].what:GetText():find("Fear soon", 1, true), "raden beskriver påminnelsen")
	-- Byt till cast
	FR:Set(r, "trigger", "cast")
	F.Select(r)
	check(ed.castBox:IsShown() and not ed.timeBox:IsShown(), "castfälten visas")
	type_(ed.cast, "Panic")
	check(r.cast == "Panic" and F.rows[2].when:GetText() == "cast: Panic (4 s before)", "förmågan sparas")
	ed.lead.plus:Click()
	check(r.lead == 5, "ledtiden stegas")
	-- Menyerna
	MOCK.units.target = { name = "Garr", hostile = true }
	table.insert(ns.db.fightSeen, "Onyxia")
	local bosses = {}
	for _, it in ipairs(F.BossItems()) do if not it.header then bosses[it.text] = it.value end end
	check(bosses["Every fight"] == "" and bosses["My target: Garr"] == "Garr" and bosses.Onyxia == "Onyxia"
		and bosses.Magmadar == "Magmadar", "bossmenyn: varje fight, target, sedda och listans egna")
	local spells = F.SpellItems()
	local names = {}
	for _, it in ipairs(spells) do names[it.value] = true end
	check(spells[1].value == "" and names["Tremor Totem"] and names["Nature's Swiftness"], "spellmenyn: inget, totems och spells")
	FR:Set(r, "spell", "Some Other Spell")
	names = {}
	for _, it in ipairs(F.SpellItems()) do names[it.value] = true end
	check(names["Some Other Spell"], "en vald spell du inte kan står kvar i menyn")
	FR:Set(r, "spell", "Tremor Totem")
	-- Raden: klick väljer, kryssrutan slår av och på
	local second = FR:Add({ trigger = "time", at = 5, text = "Start" })
	F.Select(r)
	local rowOf
	for _, row in ipairs(F.rows) do if row.item == second and row:IsShown() then rowOf = row end end
	check(rowOf ~= nil, "den nya har en rad")
	-- Skrivet men inte bekräftat med Enter: sparas på den påminnelse du höll på med innan nästa väljs
	write(ed.text, "Typed, no Enter")
	rowOf:Click()
	check(F.Selected() == second and ed.at:GetText() == "0:05", "klick på raden väljer den")
	check(r.text == "Typed, no Enter" and second.text == "Start" and ed.text:GetText() == "Start",
		"det du skrev sparades på rätt påminnelse: " .. r.text)
	write(ed.at, "0:07")
	ed.copy:Click()
	check(second.at == 7 and F.Selected().at == 7, "även före Copy")
	FR:Remove(F.Selected())
	F.Select(second)
	write(ed.at, "not a time")
	ed.test:Click()
	check(second.at == 7 and ed.at:GetText() == "0:07", "otolkbar text som inte bekräftats: fältet går tillbaka")
	FR:Set(second, "at", 5)
	F.Select(second)
	local shown = #flashes
	rowOf.check:SetChecked(false)
	rowOf.check:GetScript("OnClick")(rowOf.check)
	check(second.on == false and FR:Counts().on == 1, "radens kryssruta stänger av")
	ed.on:SetChecked(true)
	ed.on:GetScript("OnClick")(ed.on)
	check(second.on == true, "och redigerarens slår på")
	-- Test, kopiera och ta bort
	ed.test:Click()
	local f = flashes[#flashes]
	check(#flashes == shown + 1 and f.title == "Start" and f.text:find("Test:", 1, true), "Test visar påminnelsen")
	ed.copy:Click()
	check(#FR:List() == 3 and F.Selected() ~= second and F.Selected().text == "Start", "kopian är vald")
	MOCK.autoAccept = true
	ed.delete:Click()
	MOCK.autoAccept = nil
	check(#FR:List() == 2 and F.Selected() ~= nil, "borttagen, en annan vald")
	-- Ny för ditt target
	local before = #FR:List()
	local made = F.New(FR:TargetName())
	check(#FR:List() == before + 1 and made.boss == "Garr", "ny för ditt target")
	-- Huvudbrytaren
	local c = ns.char.procs
	c.fight = false
	OP:Open("fight")
	check(#ns.errors == errorsBefore, "fliken byggs och används utan fel: " .. tostring(ns.errors[#ns.errors]))
	c.fight = true
	-- Listan byts ut under fliken (laddad profil): valet följer med
	wipe(ns.db.fightReminders)
	FR:Changed()
	OP:Open("fight")
	check(F.Selected() == nil and not ed.body:IsShown(), "tömd lista: inget valt")
	OP:Hide()
	MOCK.units.target = oldTarget
	unstub()
	restore()
	forget()
end)

test("v33: Test visas även när varningar är avstängda", function()
	local restore = isolate()
	local al = ns.db.alert
	local oldMode = al.mode
	local r = FR:Add({ trigger = "time", at = 10, text = "Hello" })
	al.mode = "off"
	MOCK.printed = {}
	ns.Alert:Hide(true)
	FR:Test(r)
	check(ns.Alert:Current() == "fight-1", "visas ändå: " .. tostring(ns.Alert:Current()))
	check(table.concat(MOCK.printed, "\n"):find("shown anyway", 1, true) ~= nil, "och chatten säger varför")
	ns.Alert:Hide(true)
	-- I en riktig fight följer påminnelsen inställningen
	pull()
	advance(10)
	check(ns.Alert:Current() == nil, "avstängda varningar: ingen ruta i fighten")
	leave()
	al.mode = oldMode
	-- /farseer test fungerar som förut
	ns.Alert:Test()
	check(ns.Alert:Current() == "test", "/farseer test visar sin varning")
	ns.Alert:Hide(true)
	MOCK.runTimers()
	restore()
end)

---------------------------------------------------------------------------------------------------
test("v33: /farseer remind, debug, rapport och testlista", function()
	local forget = learn({ "Tremor Totem" })
	local restore = isolate()
	local oldTarget = MOCK.units.target
	MOCK.combat = false
	MOCK.units.target = { name = "Magmadar", hostile = true }
	MOCK.printed = {}
	ns.Slash("remind 1:30 tremor totem")
	local r = FR:List()[1]
	check(r and r.boss == "Magmadar" and r.at == 90 and r.spell == "Tremor Totem" and r.text == "", "tid + spell för ditt target")
	check(table.concat(MOCK.printed, "\n"):find("reminder added: Magmadar at 1:30", 1, true) ~= nil, "bekräftelse i chatten")
	ns.Slash("remind 45 tremor")
	check(FR:List()[2].spell == "Tremor Totem" and FR:List()[2].at == 45, "\"tremor\" räcker för Tremor Totem")
	MOCK.units.target = nil
	ns.Slash("remind 0:20 Stack up")
	r = FR:List()[3]
	check(r and r.boss == "" and r.at == 20 and r.spell == "" and r.text == "Stack up", "utan target: varje fight, egen text")
	MOCK.units.target = { name = "Thrall", player = true }
	ns.Slash("remind 10 Go")
	check(FR:List()[4].boss == "", "en spelare som target räknas inte som boss")
	MOCK.printed = {}
	ns.Slash("remind later Tremor")
	check(#FR:List() == 4 and table.concat(MOCK.printed, "\n"):find("say when", 1, true) ~= nil, "utan tid: en förklaring")
	ns.Slash("remind")
	check(OP:Frame():IsShown() and OP:Frame().crumb:GetText() == "Fight reminders", "utan ord: fliken öppnas")
	OP:Hide()
	check(FR:SpellNamed("grounding") == "Grounding Totem" and FR:SpellNamed("Purge") == "Purge" and FR:SpellNamed("xyz") == nil,
		"spellnamn ur text")
	-- Debug, rapport, hjälp
	MOCK.printed = {}
	ns.Slash("debug")
	local text = table.concat(MOCK.printed, "\n")
	check(text:find("fight reminders: 4 on (4 timed, 0 on a cast), no fight yet", 1, true) ~= nil
		or text:find("fight reminders: 4 on (4 timed, 0 on a cast), last fight", 1, true) ~= nil, "debug-raden: " .. FR:State())
	check(table.concat(ns.Report:Lines(), "\n"):find("Fight reminders: 4 on", 1, true) ~= nil, "rapportraden")
	pull()
	MOCK.fire("ENCOUNTER_START", 663, "Magmadar")
	MOCK.time = MOCK.time + 12
	check(FR:State():find("fight: Magmadar 0:12 (encounter)", 1, true) ~= nil, "under en fight: " .. FR:State())
	MOCK.fire("ENCOUNTER_END", 663)
	leave()
	check(FR:State():find("last fight: Magmadar 0:12", 1, true) ~= nil, "efteråt: " .. FR:State())
	MOCK.printed = {}
	ns.Slash("help")
	check(table.concat(MOCK.printed, "\n"):find("/farseer remind", 1, true) ~= nil, "hjälpen nämner kommandot")
	local ids = {}
	for _, it in ipairs(ns.TEST_PLAN) do ids[it.id] = true end
	check(ids.fighttime and ids.fightboss and ids.fightcast, "tre nya punkter i testlistan")
	check(ns.DEFAULTS.char.procs.fight == true and type(ns.DEFAULTS.account.fightReminders) == "table", "standardvärden")
	MOCK.units.target = oldTarget
	restore()
	forget()
end)

test("v33: en fight utan slut stängs", function()
	local restore = isolate()
	-- Bossmodden säger pull men striden börjar aldrig för dig: fighten stängs efter en stund
	FR:BossPull("Ragnaros")
	check(FR:InFight(), "bossmoddens pull startar en fight")
	advance(5)
	check(FR:InFight(), "kvar en stund")
	advance(11)
	check(not FR:InFight(), "utan strid och utan encounter: stängd")
	-- En laddningsskärm avslutar också
	pull()
	MOCK.fire("PLAYER_ENTERING_WORLD")
	check(not FR:InFight(), "laddningsskärm avslutar fighten")
	leave()
	restore()
end)
