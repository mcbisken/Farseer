# Farseer — shaman-addon för WoW: Forever

Allt-i-ett-addon för shaman i **World of Warcraft: Forever** (klient 1.60.1, `## Interface: 16001`).
Öppnas med `/farseer` (eller `/fsr`) eller via minimap-ikonen.

## Installation
```
powershell -ExecutionPolicy Bypass -File tools\install.ps1
```
Kopierar `Farseer\` till `C:\SPEL\World of Warcraft\_forever_\Interface\AddOns\Farseer`. Skriv `/reload` i spelet.

## Funktioner
| Del | Vad den gör |
|---|---|
| **Makron** | ~45 mallar i 6 kategorier (Elemental, Enhancement, Restoration, Totems, PvP, Verktyg). Byggs efter dina spells och inställningar: mouseover, focus, självheal, rank 1 Earth Shock. Skapa/uppdatera i spelet, plocka upp till actionbar, redigera, spara egna. Uppdateras automatiskt när du lär dig nya spells. |
| **Keybinds** | 6 färdiga layouter (Elemental, Enhancement, Resto mouseover, PvP, bara situationsknappar, musknappar). Skapar makron som behövs. Det som låg på tangenterna sparas och kan återställas (`/farseer restore`). |
| **Situationsknappar** | PvE-set (Melee, Caster, Tank, AoE, Fear, Gift, Sjukdom, Eld/Frost/Natur-resist) och PvP-set (vs Melee, Rogue, Mage, Fear, Hunter, Flagga, Burst, Healer). **Vänsterklick** = nästa totem i ordningen, **högerklick** = hela setet med Call of the Elements. Auto-byte PvE/PvP efter zon. Redigerbara. |
| **Totemvarningar** | Stor varning + ljud + glödande knapp: fear/charm på dig → Tremor; fear-mobs (Magmadar, Onyxia…) → Tremor; fiendens klass i PvP → Grounding/Tremor/Poison Cleansing/Earthbind; gift/sjukdom i gruppen → Cleansing; boss/zon → resist-totem; inga totems i strid. Gruppens sammansättning ger grön markerad situation. Egna fear-mobs och bossregler. |
| **Kontratotems** | Egen bar med Tremor, Grounding, Poison/Disease Cleansing, Earthbind, resist-totems… (väljbara). |
| **Totem-timers** | En knapp per element med tid kvar; högerklick tar bort totemet. |
| **Påminnelser** | Sköld (Lightning/Water) och vapen-imbue saknas/går ut — klicka för att casta. |
| **BiS** | Pre-raid BiS för Elemental, Enhancement och Restoration (17 slots var) med källa (dungeon/boss, quest, crafting, rykte, Pix Xizzix), alternativ, tooltips, shift-klick-länk och bock för items du redan har. |
| **Strids-HUD** (v1.1) | Cooldowns för shocks, Stormstrike, Chain Lightning, Riptide, Fire Nova, Nature's Swiftness, Lightning Mastery, Rage of the Farseer, Mana Tide, Reincarnation, rasförmågor och trinkets med use-effekt. Räckvidd mot target (Shock/Bolt/Melee, röda ikoner utom räckhåll). Flame Shock-timer på ditt target, Riptide per mål med "Chain Heal +25 %"-tips, swing timer (Forevers `PLAYER_SWING`). |
| **Totems, nästa nivå** (v1.1) | Varning när ett totem dör i förtid ("GROUNDING ÅT EN SPELL!") — inte när det går ut, byts, recallas eller tas bort av dig. Nedräkning till Tremor Totems nästa puls (var 4:e s). Cooldown-svep på kontratotem-baren. 20 nya fear-mobs, 17 resist-bossar och 12 gift/sjukdoms-mobs från Forevers nya dungeons (Blackmaw Hold, Shaper's Terrace, Drowned City, Alcaz Island …) och klassiska 55–60. |
| **Utrustningsset** (v1.1) | Knappar för spelets Equipment Manager-set, automatiskt byte vid PvE/PvP-byte, `/farseer gear <set>`. |
| **Utveckling** (v1.1) | Vad som väntar hos trainern (173 ranker, level 1–60) och vad som kommer de närmaste levels; meddelande vid level up. Hit mot cap (17 % spell / 8 % melee). Reagens (Ankh, Fish Oil, Shiny Fish Scale; Reagent Economy-perken räknas). |
| **Checklista** (v1.1) | Före raid: sköld, imbue, mat, flaska/elixir, Ankh, hållbarhet, Call-set, hit-cap, trainer. Visas vid ready check, när du går in i en raid och med `/farseer check`. |
| **T0.5** (v1.1) | The Five Thunders-kedjan, 29 steg med quest-ID, NPC, uppgift och belöning; status (klar/pågår/kvar) från questloggen. |
| **BiS-jämförelse** (v1.1) | Per slot: "BiS på" / "Alt på" / "Uppgradera", och en lista med nästa uppgraderingar. |
| **Profiler** (v1.1) | Spara/ladda hela setupen under ett namn, exportera/importera som text (`FS1:`/`FS2:`) för att dela. |
| **Språk** (v1.1) | Spellnamn slås upp via spell-ID: makron, knappar och keybinds fungerar även på icke-engelska klienter (mob-namnen i varningarna är fortfarande engelska). |
| **Procs och larm** (v1.2) | Egen ruta (Larm-fliken): Maelstrom Weapon-stackar som lyser vid 5, laddningar på Lightning/Water Shield (även på påminnelseknappen), "WINDFURY!" vid proc (spelets cooldown-händelse), låg mana med förslag (Mana Tide → Water Shield → Mana Spring), purge-ikon när target har magiska buffar, castbar för target/focus med "Earth Shock!" (stor KICK-varning i PvP), diminishing returns på target, Blizzards Assisted Combat-förslag om klienten har det. |
| **Totemräckvidd** (v1.2) | Buff-totems som inte når dig får röd ruta och UTOM på totembaren, plus en varning. Ny Totemic Call-knapp på totembaren (högerklick Totemic Recall) som lyser när något är utom räckhåll. |
| **Spec** (v1.2) | Specen läses från talangpoängen (eller Stormstrike/Mana Tide/Lightning Mastery). Vid byte: BiS-listan byter spec och profilen du kopplat till specen laddas (Profiler-fliken). |
| **Healing** (v1.2) | Click-cast-mallar till Blizzards Click Casting (raidramar) med backup och återställning. Downranking: välj rank för Healing Wave, Lesser Healing Wave och Chain Heal, se mana per rank, makrona FS HW/LHW/CH Low. |
| **Raid** (v1.2) | Totemfördelning mellan shamans efter varje grupps sammansättning; skicka i chatten, kopiera, eller lägg ditt set i Call. |
| **Vapen** (v1.6) | Påminnelse + knapp för off-hand-imbue (dual wield; Flametongue Weapon som standard, `/cast` + `/use 17`). Checklistan visar off-hand-imbue och vapenolja/slipsten (rätt sort för din spec, antal i väskorna). |
| **Totems** (v1.6) | Varning innan totems går ut (standard 20 s, bara totems ≥ 1 min). Vilka i gruppen saknar dina totembuffar (utanför strid, rad under totembaren, Totemic Call lyser). Situations- och kontratotemknappar blir blå när du inte har mana. Orange ram för Windfury + Flametongue i samma set. |
| **Procs** (v1.6) | Egen flik. Ikoner för Clearcasting (Elemental Focus), Stormstrike (buff på dig eller din debuff på target) och Flurry. Nedräkning för Mana Tide Totem och Rage of the Farseer, valfritt meddelande i gruppen. Lava Burst på HUD:en. |
| **Bossmods** (v1.6) | DBM/BigWigs: "TREMOR IN 4s" innan bossens fear/charm, Poison/Disease Cleansing innan gift/sjukdom. Pull-timer: lista över det som saknas (sköld, imbue, totems). |
| **Under vatten** (v1.6) | Varning när luften tar slut (förslag: Water Breathing och antal Shiny Fish Scale) och när Water Breathing har under en minut kvar. |
| **Varningar** (v1.7) | Prioritet: kritiskt (fear på dig, bossens fear, kick, andning) > råd (totemförslag, låg mana) > info (totem dog/går ut/utom räckhåll, purge). En info-varning kan inte dölja "TREMOR!" längre. Var varningar visas (överallt / grupp+instans / instanser / av), inget ljud för info, tyst solo (inget "DROP TOTEMS!", räckvidds- eller utgångsvarningar när du levlar). |
| **Maelstrom** (v1.7) | Ritas av spelets egen aura-container (som ShamanForever): ikon, tid kvar, antal, stackbar och markering vid 5 fungerar även i strid när stackarna är secret. Antalet är en siffer-bricka nere till höger (1–5, femman i guld, bilderna i `Farseer/Media`, ritas med `tools/make_digits.py`) som spelet fyller via stack-barer; spelets eget tal är reserv. `/farseer debug` visar läget och vilket tal som används. |
| **Blinkning** (v1.7.1–1.7.4) | Maelstrom blinkar vid 5 (guldram + blixt), Stormstrike, Clearcasting och Flurry blinkar medan de är uppe. Skölden ritas av en egen aura-container: rött blinkar under en täckbild när laddningarna är nere på gränsen (även i strid). "Flash procs" stänger av blinkningen. `/farseer debug` visar "shield display". |
| **Från andra addons** (v1.8) | Efter en genomgång av ShamanForever, ForeverTotems, TotemWatch, ShamUI m.fl.: högerklick på ett situationsset kastar Call of the Elements med just det setet även i strid (dolda `multispell`-knappar + makro), återuppliva-knapp när någon i gruppen är död (Ancestral Spirit), totemtiderna vita/gula/röda och blinkar de sista 5 s, ingen imbue-påminnelse med fiskespö, "Water Shield i grupp" (Lightning solo), uppläsning av varningar (text-till-tal), tona ned totembarerna utanför strid. |
| **HUD och keybinds** (v1.9) | Off-hand-swing (dual wield), Flurry-laddningar på swing-baren, Earth Shock/Stormstrike/Lava Burst glöder när de är redo i strid, keybind-läge (`/farseer kb` eller Bindings-fliken): håll musen över en Farseer-knapp och tryck en tangent. |
| **Nytt utseende** (v2.0) | Eget tema (`UI\Theme.lua`): mörk skiffer med shamanblå accent, Arial Narrow/Friz-typsnitt, platta knappar, kryssrutor, stegare och menyer, titelrad och sidomeny med grupperade flikar och ikoner, skugga och intoning. I spelet: svarta pixelramar och toning på alla ikonknappar, jämna statusbarer, ny varningsruta med färgad kant. |
| **Inför testning** (v2.1) | `/farseer report`: testrapport att kopiera (klientfunktioner, testlistan, last per timer, senaste felen). Fliken *Test plan*: 19 punkter (v2.4), det osäkraste först, markera Works/Broken. Klassiskt utseende (Settings eller `/farseer classic`, kräver /reload; `UI/WidgetsClassic.lua` = kontrollerna från v1.9). Första-gången-fönstret (`/farseer setup`): spec, keybinds (vanliga/Shift/bara lediga/inga), varningar, utseende — visas en gång för nya karaktärer. Alla timers via `ns.every` (en ticker per intervall, pcall + tidmätning). Granskningsfixar: nedtoningen släpper vid stridsstart, kryssrutornas bock syns, OOR röd igen, uppläsning max var 8:e s, Call-självtestet ger inga falska "works", keybind-läget tar bort alla gamla tangenter, texter ovanför cooldown-svepet. |
| **Genomgång av hela addonet** (v2.2) | Water Shield visades som Lightning Shield (delat aura-ID), oläsbar cooldown i strid räknades som redo (Mana Tide/KICK!/Grounding: egen klocka), fiendens castbar försvann vid pushback, info-flash flimrade över rådgivaren, purge-ikonen följde med till nytt target, totem med secret namn räknades som borta, nytt totem i slotten gav "DIED!", dolda situations- och rez-knappar var fortfarande bundna, drag i strid flyttade låsta bars, keybind-backupen tappade misslyckade tangenter, varning för kontogemensamma keybinds, profiler raderade bar-tabeller och kontots listor vid spec-byte, click-cast-restore kontrolleras, jägare räknas inte som melee, Storm Gauntlets = Blacksmithing. UI: överlappande knappar (Keybinds), Settings och sidomenyn får plats, Escape på en meny stänger bara menyn, makroändringar finns kvar vid flikbyte, m.m. |
| **Andra genomgången** (v2.3) | Secret-säkra nil-test i Procs (Maelstrom-ikonen kunde stoppa hela proc-panelen i strid), profiler fyller inte längre ut listor med borttagna counter-totems, Escape på första menyn stänger inte fönstret, oläsbart totemnamn ger ingen "DIED!", ingen "DIED!" efter laddningsskärm/taxi, /farseer test visas även med begränsade varningar, restore visar tangenter som inte gick att återställa. Spel: raidplanen lägger raid-vida totems (Windfury, SoE, Grace of Air, resist) en gång och aldrig Flametongue, Hakkar/Grobbulus-debuffar renas inte, Viscidus = Nature Resistance, ingen Fire Resistance för hela BWL, Burst-makrot för casters utan Blood Fury, Shift+sidoknapp 5 = Earthbind, rätta makrotexter (Stormstrike 20 s, RTChain), Purge-varning i PvP bara för viktiga buffar, GROUND IT bara när casten siktar på din grupp, KICK bara inom räckhåll. Livscykel: utrustningsbaren bara på shamans, boss-varningar överlever död under en encounter, raid-checklistan bara när du kommer in, PvE/PvP-byte i strid väntar till efter striden, spec-profil byts inte mitt i en omspec, installationen skriver inte om en annan karaktärs kontomakron, klassiskt utseende har stepper-tips. |
| **Resten av genomgången** (v2.3.1) | Tremor föreslås inte mot mind control (Dominate Mind, Shadow Command, Chains of Kel'Thuzad, Cause Insanity), Burst-makrot och HUD:en klarar både Lightning Mastery och Elemental Mastery, automatisk imbue påminner inte Elemental/Restoration, standardsetens totems med cooldown (Earthbind, Grounding) ligger sist så vänsterklick inte fastnar och Situationer-fliken skriver ut varningar (cooldown-ordning, dubbla element, Windfury+Flametongue), Tremor-rutan medan du är fearad säger att du ska lägga den när fearen släpper, spelets aura-knappar placeras efter striden om de är skyddade. |
| **Som Forever och andra addons gör** (v2.4) | Kontrollerat mot Blizzards API-dokumentation för Forever (grenen `forever` i wow-ui-source), forever-addon-kit och ShamanForever. Talangpoängen läses från talangträdet (`C_Traits`; Forever har ingen `GetTalentTabInfo`), gruppens räckvidd mäts med Healing Wave (`UnitInRange` är alltid secret), Call-setets actionslot = sidan + totemslotten (Blizzards `MultiCastActionBarFrame`), totemets duration-objekt (läsbart i strid) avgör om det står kvar och ritar totem lagda med Call i strid, slottens spell-ID före namnet, cooldown-svep utan GCD, Water Shield 408511, Windfury/Flametongue Totems buff-ID:n, kontomakronas ägare per GUID, imbuen läses inte tom runt laddningsskärmar. I strid kastar varje auraläsning ett fel: okänt räknas inte längre som "saknas" (skölden och manarådet följer senast kända + dina casts), Clearcasting och Flurry visas i strid via spelets aura-container, containrarna byggs när en encounter-låsning släpper. Tremor varnar inte för possess/Death Coil. |
| **Tredje genomgången** (v2.5) | Makron du har ändrat själv (på Makron-fliken eller i spelets makrofönster) skrivs inte längre över av den automatiska uppdateringen (märks "edited"; "Update macros" och mallens Create skriver över), och ändrade makroinställningar/downrank når makron som redan finns. Importerade profiler saneras (inga radbrytningar i text som hamnar i makron, rätt typer, bars inom gränser), exporten innehåller inte karaktärens GUID och en import skriver aldrig över en profil. Rådgivaren byter inte fram och tillbaka mellan två totems av samma element, gift/sjukdoms-mobs som bara syns ger glöd men ingen ruta, "Disease on X" namnger rätt spelare, ett råd som kommer tillbaka efter en info-flash låter inte igen, "DROP TOTEMS!" kommer inte när totems står utan läsbart namn. Sköldpåminnelsen följer dina casts i strid, återuppliva-knappen göms när striden börjar, raidplanen ger inte två shamans i samma grupp samma grupptotem, ett köat PvE/PvP-byte går att ångra, "Auto mode" verkar direkt. Flame Shock-timern följer målet du castade på (mouseover), Flurry-texten läser inte auror tio gånger i sekunden i strid, TOTEMS_CHANGED skickas bara vid casts som rör totems, DR följer inte med till nytt target. `/farseer bind totems` hamnar på Shift (mallens lager), "Keep my keybinds" känner igen Farseers egna spell-tangenter, keybind-läget lämnar tillbaka tangentens gamla funktion och stängs vid stridsstart på alla klasser. Trainerlistan: tome/quest-ranker döljer inte ranken trainern säljer och ger inget meddelande vid inloggning. FS DropAll tar bara totems du kan. Ikoner slås upp via spell-ID (icke-engelska klienter, spells du inte kan). Fear-listan utan mobs som bara mind-controllar. Situationer-fliken sparar inte varningstexten som beskrivning och tappar inte det du skriver; bekräftelserutor gäller det de frågade om; klassiskt utseende har texterna ovanför cooldown-svepet. |
| **Maelstrom runt karaktären** (v2.6) | Vid 5 stackar Maelstrom Weapon visas en blixtbåge på var sida om karaktären (som ShamanAlerts gör). Spelet ritar den själv via en aura-container över hela skärmen: stackarna skrivs i en osynlig stapel och ett urklipp visar bilden först när stapeln är full, så det fungerar även i strid när stackarna är secret. Storlek, avstånd från mitten och höjdled ställs in på fliken Around you (v2.8; förut Procs-fliken), med förhandsvisning direkt och knappen "Show for 3 seconds"; ändrade mått bygger om containern efter striden. Pulserar när "Flash procs" är på. Utan container (äldre klient) tänds bågarna när stackarna går att läsa. Bilden (`Media/MWOverlay.tga`) ritas av `tools/make_overlay.py`. `/farseer debug` → "maelstrom around character". |
| **I strid, som andra addons gör** (v2.7) | Efter en genomgång av ShamanAlerts, ProcDoc, TotemWatch, Forever Totems m.fl. fungerar fyra saker nu även i strid, där buffar och mana är dolda för addons. **Låg mana:** spelet jämför själv den dolda manan mot tröskeln (stegkurva via `UnitPowerPercent`) och visar en liten LOW MANA-ruta under varningsrutan, utan procent och ljud; läsbar mana ger den vanliga varningen. **Maelstrom-antal:** räknas i strid ur Lightning Bolts manakostnad (20 % per stack, gratis och omedelbar = 5), så ljudet vid 5 stackar spelas även där; vägen används först när kostnaden har setts följa stackarna utanför strid. **Purge:** ikonen ritas av spelets container på target (filtret `HELPFUL|RAID_PLAYER_DISPELLABLE`). **Utom räckhåll för totems:** rött OOR på totembaren via aura-grindar (`Modules/AuraGate.lua`: spelets container ändrar storlek när buffen finns och flyttar ett urklipp), för bufftotems vars buff har setts på dig förut. `/farseer debug` visar läget för alla fyra. |
| **Varningar bredvid karaktären** (v2.7) | Stora ikoner med text i två kolumner: till vänster NO FLAME SHOCK (din debuff saknas på target) och STORMSTRIKE (redo), till höger NO SHIELD (i strid) och CLEARCASTING. Flame Shock, sköld och Clearcasting avgörs av spelet via aura-grindar och fungerar i strid; Stormstrike följer HUD:ens klocka. Var och en kan stängas av; ikonstorlek, avstånd från mitten och höjdled ställs in på fliken Around you med förhandsvisning ("Show for 3 seconds"). Sköldvarningen börjar när sköldens buff har setts en gång utanför strid. |
| **Buffar från andra** (v2.8) | Innervate, Power Infusion, Blessing of Protection och Blessing of Freedom visas i en rad ovanför karaktären medan de sitter på dig, med ikon, svep och tid kvar. Spelets container ritar dem (en fast plats per buff), så det fungerar i strid. Ljudet när en buff kommer spelar spelet självt (`C_UnitAuras.AddAuraSound`, filen `Media/Received.ogg` från `tools/make_sounds.py`). Av/på, ljud och radens plats ställs in på fliken Around you, dit också blixtbågarna och varningarna bredvid karaktären har flyttat. |
| **Förråd** (v2.8) | Varnar utanför strid när vatten, Ankh, manapotions, vapenstenar/olja eller hållbarhet går under sin gräns (LOW SUPPLIES + en rad i chatten), en gång per brist, och påminner när du kommer till en stad eller öppnar en handlare medan det fortfarande är lågt. Vatten och potions känns igen på use-effekten ("Drink", "Restore Mana"), så även Forevers egna räknas, och bara de som passar din level. Standard: vatten under 10, Ankh under 2, hållbarhet under 30 %; potions och stenar är av. Tyst i instanser (valbart) och under level 10. Fliken Supplies visar vad du har; `/farseer supplies`. Den gamla Ankh-raden i chatten gäller bara när förrådsvarningen är av. |
| **Mindre idéer från andra addons** (v2.9) | **Call när totems är nere:** i strid, när två eller fler av totemen i setet som ligger i Call of the Elements är borta, föreslår rådgivaren ett högerklick på setet ("CALL: 2 TOTEMS DOWN"); ett annat totem i samma element räknas inte som en lucka, och inga totems alls ger som förut "DROP TOTEMS!". Av/på på Warnings-fliken. **Totemic Call eller lägga om:** räckviddsvarningen och Totemic Call-knappens tooltip jämför manakostnaden och säger vilket som är billigast. **Tangenter:** totemtiderna, Totemic Call, sköld/imbue och återuppliva visar sin tangent (situations- och kontratotemknapparna gjorde det redan), och varningarna bredvid karaktären visar tangenten som castar spellen. Den hittas via direkt spell-bindning, aktionsfälten (även makron där) eller ett direkt bundet makro (`BindingEngine:SpellKey`). |
| **Inställningar** | Visa/dölj, skala och storlek för alla bars, lås upp/flytta, minimap-ikon, påminnelser, återställ. |

Minimap-ikon: vänsterklick = inställningar, högerklick = lås upp/lås bars, mittenklick = PvE/PvP, dra = flytta ikonen.

## WoW: Forever-begränsningar som addonet tar hänsyn till
Forever kör retail-klienten med Midnights addon-regler:
- I strid kan värden vara **secret**: all läsning går via `ns.get`/`ns.getAll`/`ns.field` som ger `nil` i stället för att krascha.
- Totems spåras från dina egna casts (alltid läsbara), inte bara från totemslottarna.
- Säkra knappar, makron och keybinds ändras bara utanför strid (köas till striden är slut).
- Combat-loggen är stängd för addons, så inget i Farseer använder den.

## Tester
```
pip install lupa
python tests/run_tests.py
```
Laddar addonet i riktig Lua 5.1 mot en mock av WoW-API:t (`tests/wowmock.lua`) och kör scenarion: alla makromallar ≤ 255 tecken
med alla inställningskombinationer, keybind-mallar + återställning, Call of the Elements-slottar, strid/köande, varningsregler,
secret values, påminnelser, alla UI-flikar, slashkommandon och kontroll av oavsiktliga globaler.
`tests/tests_v11.lua` täcker v1.1 (tysk klient, HUD, totemdöd, profiler, utrustning, trainer, checklista, T0.5, BiS-jämförelse).
`tests/tests_v12.lua` täcker v1.2 (procs, mana, purge, casts, DR, totemräckvidd, spec, click-cast, raid-totems, downranking).
`tests/tests_v24.lua` täcker tredje genomgången, `tests/tests_v25.lua` Maelstrom runt karaktären, `tests/tests_v26.lua` det som nu går i strid och varningarna bredvid karaktären, `tests/tests_v27.lua` buffar från andra och förråd, `tests/tests_v28.lua` de mindre idéerna. 3779 kontroller, 0 fel (2026-12-05). Addonet visar all text på engelska (kommentarer i koden är på svenska).

## Inte verifierat i riktiga klienten än
Testerna kör mot en mock, inte mot spelet. Saker att kolla första gången i spelet:
1. Att ett klick på en situationsknapp bara lägger **ett** totem (knapparna registrerar både ned- och upptryck, som ShamanForever gör).
2. Att högerklick skriver in setet i Call of the Elements (`SetMultiCastSpell`). Om klienten blockerar det säger Farseer till i chatten. Kontrollera också att varje totem hamnar i rätt element: Farseer utgår från att Call-baren har ordningen Earth, Fire, Water, Air (som i Wrath), eller klientens `TOTEM_PRIORITIES` om den finns. Hamnar de fel, kör `/dump GetActionInfo(133)` till `(136)` och säg till.
3. Rank-syntax (`Earth Shock(Rank 1)`) i de makron som är märkta experimentella.
4. `/farseer debug` visar totemslottar, secret-läge och fel.
5. v1.1: att HUD-cooldowns syns i strid (duration-objekt), att `PLAYER_SWING` och `UNIT_SPELLCAST_SENT` levererar
   (swing timer och Riptide-mål), att "totemet dog"-varningen inte ger falsklarm i strid, och att hit-procenten stämmer
   med karaktärsfönstret (`GetSpellHitModifier` + `GetCombatRatingBonus`).
6. v1.2, mest osäkert först:
   - Click-cast: om addons får skriva till `C_ClickBindings` (Farseer läser tillbaka och säger till om det inte gick).
   - Windfury-proc: att `SPELL_UPDATE_COOLDOWN` skickar proc-spellens ID i Forever (ShamanForever bygger på det).
   - Maelstrom-buffens ID 408505 och om stackarna går att läsa i strid (annars ritas siffran av spelet utan ljud).
   - DR (`UNIT_SPELL_DIMINISH_CATEGORY_STATE_UPDATED`) och Assisted Combat finns kanske inte i Forever — då syns inget.
   - Fiendens casts: namnet är troligen secret i strid; då visas bara att target castar.
   - Totemräckvidd och purge fungerar bara när spelet visar buffar (oftast utanför strid). Buff-ID:n är Classics.
   - Spec: formatet på `GetTalentTabInfo` i Forever.
   - Chattmeddelanden från knappen Skicka i chatten kan vara blockerade i instanser.
7. v1.7: att Maelstrom-containern (`CreateFrame("AuraContainer", …, "CustomAuraContainerTemplate")`) byggs
   (`/farseer debug` → "maelstrom display: active, number: digit badge" när buffen har synts en gång). Om den säger "unavailable"
   används den gamla vägen.
   v2.6: "maelstrom around character: active (drawn by the game)" och att bågarna syns vid 5 stackar i strid,
   inte vid 1–4, och försvinner när stackarna används.
   v2.7 (allt bygger på andra addons kod, inget är provat i klienten): LOW MANA-rutan i strid; "maelstrom count from
   Lightning Bolt's cost: confirmed" efter en strid som slutar med 1–4 stackar och sedan ljud vid 5 i strid;
   "purge display: active"; "totem range in combat: N totem buff(s) watched by the game" och OOR i strid;
   "alerts next to character: N alert(s), M decided by the game" och att NO FLAME SHOCK/NO SHIELD försvinner när
   debuffen/skölden finns.
   v2.8: "buffs from others: active (drawn by the game), sound: 6 sound(s) played by the game" och att ikonen med tid
   och ljudet kommer när du får Innervate/Power Infusion/en Blessing; att förrådsvarningen räknar ditt vatten rätt
   (`/farseer supplies`) och att buff-ID:na 29166, 10060, 1022/5599/10278 och 1044 gäller i Forever.
8. v1.8:
   - Call i strid: att säkra knappar med `type = "multispell"` finns i Forever och att `/click` i makrot når dem
     (med ActionButtonUseKeyDown på skickas `LeftButton 1`). `/farseer debug` → "Call with any set in combat:
     works" efter att du högerklickat ett set i strid. "failed" = Call castar det set som redan låg i slottarna.
   - Uppläsning: `TextToSpeech_Speak` / `C_VoiceChat.SpeakText` i Forever.
   - Återuppliva: `UnitIsDead`/`UnitIsGhost`/`UnitHasIncomingResurrection` för gruppmedlemmar.
9. v1.6:
   - Off-hand-imbue: att `/cast Flametongue Weapon` följt av `/use 17` lägger imbuen på off-hand, och att
     `C_PaperDollInfo.OffhandHasWeapon` finns.
   - Vapenolja: att tooltipraderna (`C_TooltipInfo`) visar "Brilliant Wizard Oil (30 min)" / "Sharpened (+8 Damage)".
   - Gruppens totembuffar: `UnitInRange` är ~40 m, totems når 20–30 m, så någon på 30–40 m kan visas som "saknar".
   - Manaknappar: `C_Spell.IsSpellUsable` (annars manakostnad mot `UnitPower`). Nästa totem i `/castsequence`
     spåras av Farseer själv.
   - Stormstrike: om det är en buff på dig eller en debuff på target i Forever (båda kollas).
   - DBM/BigWigs: att callbackarna har samma argument som i retail.
   - Andning: att `MIRROR_TIMER_START` ger luften i millisekunder.

Data för v1.1: trainer-ranker från wowforever.wclbox.com, method.gg och conquestcapped; T0.5 från conquestcapped och
wowhead.com/forever (bara 7 av 29 quest-ID:n bekräftade för Forever, resten är Classic-ID:n); bossmekanik från
Warcraft Tavern och method.gg (Hyjal och Barrow Deeps saknar publicerad förmågedata).

BiS-källor: conquestcapped.com, wowtbc.gg, timesaver.gg, wowhead.com/forever (kontrollerade 2026-11-23). Fas 1-raidlistor saknas tills raiderna öppnar 9 december.
