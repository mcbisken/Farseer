-- Rotationerna som Wowheads Forever-guider skriver dem (patch 1.60.1, lästa 2026-12-14):
--   Enhancement (uppdaterad 2026-12-06): "Maintain Magma Totem. Maintain Flame Shock. Use Stormstrike. Cast Lightning
--     Bolt, if you have 5 Maelstrom Weapon Stacks. Cast Earth Shock. Cast Fire Nova." Med flera fiender går Fire Nova
--     upp till andra plats och Flame Shock sprids. Enda cooldownen är Rage of the Farseer (med trinket/proc).
--   Elemental (2026-12-08): bufftotems, Searing Totem, Flame Shock, Lightning Mastery med övriga cooldowns,
--     Lightning Bolt; Chain Lightning är valfri utanför Lightning Mastery (under 1 %). Flera fiender: Magma Totem,
--     Lightning Mastery, Fire Nova på cooldown mot 5 eller fler, Chain Lightning, Flame Shock på upp till 3, Lightning Bolt.
--   Restoration (2026-11-01): bufftotems, Searing Totem, Riptide på den mest skadade, Healing Wave. Grupp: Riptide,
--     Chain Heal på skadade med Riptide, Magma Totem och Fire Nova om manan räcker.
-- Sidorna går inte att läsa maskinellt (bara sökmotorns utdrag), så ordningen ovan är deras men texterna är våra.
--
-- Ett steg: spell (eller totem = eld-totemet guiden vill ha; det andra används om du inte kan det), when = villkoret
-- som Modules/NextSpell.lua prövar, text = raden på fliken Rotation.
--   nofire    inget eld-totem står              flame   Flame Shock är nere på ditt target och shocken är redo
--   cooldown  stor cooldown, redo               strike  redo och inom räckvidd
--   maelstrom 5 Maelstrom Weapon                shock   shocken är redo
--   nova      eld-totem står och Fire Nova är redo (min = minst så här många fiender)
--   ready     redo enligt egen klocka           lava    redo och Flame Shock är uppe
--   filler    alltid                            manual  ditt eget val: föreslås aldrig, lyser när den är redo
-- note = bara på fliken (inget addonet kan avgöra), extra = står inte i Wowheads lista: visas bara om du kan spellen.
-- racial = din offensiva rasförmåga (ns.RACIAL_OFFENSIVE: Blood Fury, Berserking), direkt efter den stora cooldownen:
-- Wowhead parar Lightning Mastery med "racial abilities like Blood Fury". Steget finns bara för raser som har en.

local _, ns = ...

ns.ROTATION_SOURCE = "Wowhead's WoW: Forever guides, patch 1.60.1"

local TOTEMS = { note = true, name = "Buff totems", icon = "Call of the Elements",
	text = "Keep your set's totems up" }

ns.ROTATION = {
	enhancement = {
		single = {
			{ totem = "Magma Totem", when = "nofire", text = "Keep a fire totem up" },
			{ spell = "Flame Shock", when = "flame", text = "Keep it on your target" },
			{ spell = "Rage of the Farseer", when = "cooldown", text = "With a trinket or a proc" },
			{ racial = true, when = "cooldown", text = "With your big cooldown" },
			{ spell = "Stormstrike", when = "strike", text = "Whenever it is ready" },
			{ spell = "Lightning Bolt", when = "maelstrom", text = "At 5 Maelstrom Weapon" },
			{ spell = "Earth Shock", when = "shock", text = "With fewer than 5 Maelstrom" },
			{ spell = "Fire Nova", when = "nova", text = "Filler, if you have the mana" },
		},
		aoe = {
			{ totem = "Magma Totem", when = "nofire", text = "Keep it up" },
			{ spell = "Fire Nova", when = "nova", text = "Every time it is ready" },
			{ spell = "Flame Shock", when = "flame", text = "Spread it to every enemy" },
			{ spell = "Rage of the Farseer", when = "cooldown", text = "With a trinket or a proc" },
			{ racial = true, when = "cooldown", text = "With your big cooldown" },
			{ spell = "Stormstrike", when = "strike", text = "Whenever it is ready" },
			{ spell = "Lightning Bolt", when = "maelstrom", text = "At 5 Maelstrom Weapon" },
			{ spell = "Earth Shock", when = "shock", text = "With fewer than 5 Maelstrom" },
		},
	},
	elemental = {
		single = {
			TOTEMS,
			{ totem = "Searing Totem", when = "nofire", text = "Magma costs far more mana" },
			{ spell = "Flame Shock", when = "flame", text = "Keep it on your target" },
			{ spell = "Lightning Mastery", alt = "Elemental Mastery", when = "cooldown", text = "With trinkets and potions" },
			{ racial = true, when = "cooldown", text = "With your big cooldown" },
			{ spell = "Lava Burst", when = "lava", extra = true, text = "While Flame Shock is up" },
			{ spell = "Chain Lightning", note = true, text = "Optional: under 1 % gain" },
			{ spell = "Lightning Bolt", when = "filler", text = "Everything else" },
		},
		aoe = {
			TOTEMS,
			{ totem = "Magma Totem", when = "nofire", text = "Keep it up" },
			{ spell = "Lightning Mastery", alt = "Elemental Mastery", when = "cooldown", text = "With trinkets and potions" },
			{ racial = true, when = "cooldown", text = "With your big cooldown" },
			{ spell = "Fire Nova", when = "nova", min = 5, text = "On cooldown against 5 or more" },
			{ spell = "Chain Lightning", when = "ready", text = "Every time it is ready" },
			{ spell = "Flame Shock", when = "flame", text = "On up to 3 enemies" },
			{ spell = "Lightning Bolt", when = "filler", text = "If you can afford the mana" },
		},
	},
	restoration = {
		single = {
			TOTEMS,
			{ totem = "Searing Totem", when = "nofire", text = "Keep it up" },
			{ spell = "Riptide", when = "manual", text = "On the most damaged ally" },
			{ spell = "Healing Wave", when = "manual", text = "Lower ranks save mana" },
		},
		aoe = {
			TOTEMS,
			{ spell = "Riptide", when = "manual", text = "On the most damaged allies" },
			{ spell = "Chain Heal", when = "manual", text = "On injured allies with Riptide" },
			{ totem = "Magma Totem", when = "manual", text = "If mana allows" },
			{ spell = "Fire Nova", when = "manual", text = "On cooldown, if mana allows" },
		},
	},
}

-- Vad de två listorna heter per spec
ns.ROTATION_MODES = {
	enhancement = { single = "One enemy", aoe = "Several enemies" },
	elemental = { single = "One enemy", aoe = "Several enemies" },
	restoration = { single = "One target", aoe = "Group healing" },
}
