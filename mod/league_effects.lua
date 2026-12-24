-- What League's items do: on-hits, burns, stacks, shields, auras, actives. main.lua's LI block owns the item table, gold,
-- the shop and the item bar; it loads this file through the native layer (like mod/isaac_items.lua) and passes its
-- pieces in X. Numbers are the Global.wad.client items bin's data values (mDataValues / mItemCalculations).
--
-- How League's rules map onto Isaac:
--   * "Champions" in an item's text: every enemy sets the effect off. What League pays per champion takedown (Glory,
--     Endless Hunger, Axiom Arc...) and what stays for the run (Heartsteel) or grows per target (Blackfire's Ability
--     Power) needs a big one: a boss, a coloured champion enemy, or one with three times the floor's usual health
--     (LI.isTakedown's rule, L.big here).
--   * Isaac's enemies have no armor or magic resist, and the numbers are balanced without them. So penetration and
--     shred count as if they wore a League champion's armor and magic resist (RESIST, by your level): damage goes up by
--     what the penetration would have saved, and without any it is unchanged (L.pen).
--   * "Allies" you heal, shield or speed up: you. Knight's Vow: your familiars.
--   * Magic damage taken: lasers, fire, explosions, acid (L.MAGIC_FLAGS). A full-heart hit is a critical strike.
--   * Shield Reaver, tenacity, slow resist, Summoner Spell haste and ward sweeping have nothing to act on, and their
--     tooltips say so.
local X = ...
local L, LI, ITEMS, T, S, A, H, BASE, C = X.L, X.LI, X.ITEMS, X.T, X.S, X.A, X.H, X.BASE, X.C
local DPL, FPS, frames, lu, log = X.DMG_PER_LEAGUE, X.FPS, X.frames, X.lu, X.log
local kit, ad, maxHp, heal, validTarget, enemiesNear, isChampion, getPlayer = X.kit, X.ad, X.maxHp, X.heal, X.validTarget,
    X.enemiesNear, X.isChampion, X.getPlayer
local game, SFX = Game(), SFXManager()
local MAGIC, PHYS, TRUE = { 0.47, 0.62, 1.0 }, { 1.0, 0.55, 0.18 }, { 1, 1, 1 }
local COL = { magic = MAGIC, physical = PHYS, ["true"] = TRUE }
-- median of the 169 champions' base armor and magic resist, and growth per level
local RESIST = { physical = { 30, 4.6 }, magic = { 32, 1.55 } }
local KEYS4 = { "Q", "W", "E", "R" }

-- Item changes over the shop's table ---------------------------------------------------------------------------------
-- what the four mana items and World Atlas turn into; the shop never sells these, and they keep the old one's icon
local function becomes(id, from, name, stats)
    ITEMS[id] = { name = name, cost = ITEMS[from].cost, tier = ITEMS[from].tier, stats = stats, from = ITEMS[from].from, icon = from,
                  hidden = true, sell = ITEMS[from].sell }
end
becomes(3040, 3003, "Seraph's Embrace", { ah = 25, ap = 70, mana = 1000 })
becomes(3042, 3004, "Muramana", { ad = 35, ah = 15, mana = 1000 })
becomes(3121, 3119, "Fimbulwinter", { ah = 15, hp = 550, mana = 1000 })
becomes(2530, 2526, "Diadem of Songs", { heal = 0.08, hp = 200, mana = 1000, manaRegen = 1.0 })
becomes(3866, 3865, "Runic Compass", { hp = 60, regen = 0.75, manaRegen = 0.5 })
becomes(3867, 3865, "Bounty of Worlds", { hp = 200, regen = 0.75, manaRegen = 0.75 })
ITEMS[2421].alias = 2420   -- a broken armguard still counts toward Zhonya's
ITEMS[3008].stats = { omni = 0.04, ms = 45 }   -- PercentOmnivampMod, not life steal
for id, ten in pairs({ [3053] = 0.2, [3091] = 0.2, [3111] = 0.3 }) do ITEMS[id].stats.tenacity = ten end
table.insert(L.STAT_NAMES, { "omni", "% Omnivamp", 100 })

local ACTIVE = {
    [2065] = { "inspire", 75 }, [2420] = { "stasis", 0 }, [2522] = { "actualize", 60 }, [3107] = { "redemption", 90 },
    [3139] = { "mercurial", 90 }, [3140] = { "cleanse", 90 }, [3143] = { "humility", 90 }, [3146] = { "bolt", 60 },
    [3152] = { "rocket", 50 }, [3157] = { "stasis", 120 }, [3190] = { "devotion", 90 }, [3222] = { "purify", 120 },
    [3748] = { "titanic", 10 }, [6631] = { "shockwave", 15 }, [6698] = { "crescent", 10 },
}
for id, a in pairs(ACTIVE) do ITEMS[id].active, ITEMS[id].cd = a[1], a[2] end
ITEMS[6698].crescent = 0.80

local TEXT = {
    [1043] = "League's tooltip text (taken out of the history)",
    [1054] = "League's tooltip text (taken out of the history)",
    [1056] = "League's tooltip text (taken out of the history)",
    [1082] = "League's tooltip text (taken out of the history)",
    [1083] = "Reap: attacks restore 3 health on-hit.\nKills grant 1 extra gold, up to 100. The 100th pays another 350 gold.",
    [1120] = "League's tooltip text (taken out of the history)",
    [2065] = "League's tooltip text (taken out of the history)",
    [2420] = "Active - Time Stop (single use): stasis for 2.5 seconds. Nothing can hurt you, and you can't act. Leaves a Shattered Armguard, which still upgrades.",
    [2421] = "Shattered Time: the armguard is broken, but still builds into Zhonya's Hourglass.",
    [2501] = "League's tooltip text (taken out of the history)",
    [2502] = "League's tooltip text (taken out of the history)",
    [2503] = "League's tooltip text (taken out of the history)",
    [2504] = "Magebane: after 15 seconds without taking magic damage, gain a magic shield of 15% max health. Lasers, fire and explosions are magic damage.",
    [2508] = "League's tooltip text (taken out of the history)",
    [2510] = "League's tooltip text (taken out of the history)",
    [2512] = "League's tooltip text (taken out of the history)",
    [2517] = "League's tooltip text (taken out of the history)",
    [2522] = "Active - Mana Made Real (60 s): for 8 seconds your spells cost twice the mana, deal 15% (+0.5% per 100 bonus mana) more damage, and basic abilities cool down 30% faster.",
    [2523] = "League's tooltip text (taken out of the history)",
    [2524] = "Fanfare: slowing or stunning an enemy grants 20 move speed and 30% attack speed (ranged 20%) for 8 seconds (ranged 4).",
    [2525] = "Lifeline (90 s): damage that would leave you below 30% health grants 100-300 (by level) max health for 5 seconds, and you heal 100-400 (by level) + 175% bonus armor + 175% bonus move speed over that time. Meanwhile you are 15% bigger and 10% faster.",
    [2526] = "League's tooltip text (taken out of the history)",
    [2530] = "League's tooltip text (taken out of the history)",
    [3003] = "Awe: ability power equal to 1% of your bonus mana.\nManaflow (a charge every 8 s, up to 5): ability hits grant 5 max mana, doubled against bosses and champions, up to 360. It then becomes Seraph's Embrace.",
    [3040] = "Awe: ability power equal to 2% of your bonus mana.\nLifeline (90 s): damage that would leave you below 30% health grants a shield of 18% max mana for 3 seconds.",
    [3004] = "League's tooltip text (taken out of the history)",
    [3042] = "League's tooltip text (taken out of the history)",
    [3008] = "Slay: gain 0.6% omnivamp for each boss, champion or big enemy killed, up to 10 times.",
    [3009] = "Fleetfooted: 25% slow resist (League's champions aren't slowed in Isaac, so there is nothing to resist).",
    [3032] = "League's tooltip text (taken out of the history)",
    [3033] = "Grievous Wounds: physical damage cuts the target's healing by 40% for 3 seconds.",
    [3036] = "Giant Slayer: up to 15% bonus damage based on the enemy's bonus health (the most at 1500).",
    [3041] = "League's tooltip text (taken out of the history)",
    [3044] = "Rage: attacking grants 20 (ranged 10) move speed for 2 seconds.",
    [3046] = "Spectral Waltz: ghosted (enemies never block your path in Isaac).",
    [3047] = "Plating: reduces damage from attacks by 10%.",
    [3050] = "League's tooltip text (taken out of the history)",
    [3053] = "The Claws that Catch: gain 50% base AD as bonus AD.\nLifeline (90 s): damage that would leave you below 30% health grants a shield of 60% bonus health that decays over 4.5 seconds.",
    [3057] = "League's tooltip text (taken out of the history)",
    [3065] = "League's tooltip text (taken out of the history)",
    [3068] = "League's tooltip text (taken out of the history)",
    [3070] = "League's tooltip text (taken out of the history)",
    [3071] = "League's tooltip text (taken out of the history)",
    [3073] = "Hexcharged: 30 ultimate ability haste.\nOverdrive (30 s): after your ultimate, gain 50% attack speed and 20% move speed (ranged 25% and 10%) for 8 seconds.",
    [3075] = "Thorns: when an enemy hits you, it takes 20 + 10% bonus armor magic damage and heals 40% less for 3 seconds.",
    [3076] = "Thorns: when an enemy hits you, it takes 10 magic damage and heals 40% less for 3 seconds.",
    [3078] = "League's tooltip text (taken out of the history)",
    [3082] = "Rock Solid: attacks deal 15 less damage to you (at most 20% less).",
    [3084] = "League's tooltip text (taken out of the history)",
    [3085] = "League's tooltip text (taken out of the history)",
    [3087] = "Energized: moving and attacking build charge, attacks faster with this item. At 100, your next attack releases it.\nElectroshock: the energized attack's lightning deals 90 magic damage (60 to bosses and champions) to 4-7 enemies (by level).",
    [3089] = "Magical Opus: 30% more ability power.",
    [3091] = "Fray: attacks deal 45 bonus magic damage on-hit.",
    [3094] = "League's tooltip text (taken out of the history)",
    [3095] = "League's tooltip text (taken out of the history)",
    [3100] = "League's tooltip text (taken out of the history)",
    [3102] = "Annul (40 s): a spell shield blocks the next projectile, laser or blast. Taking damage restarts the wait.",
    [3107] = "League's tooltip text (taken out of the history)",
    [3109] = "League's tooltip text (taken out of the history)",
    [3110] = "Winter's Caress: enemies near you act 20% slower.",
    [3111] = "30% tenacity (nothing in Isaac stuns you).",
    [3115] = "Icathian Bite: attacks deal 15 + 15% AP bonus magic damage on-hit.",
    [3116] = "League's tooltip text (taken out of the history)",
    [3118] = "Scorn: 20 ultimate ability haste.\nHatefog: your ultimate's damage burns the ground under the enemy for 3 seconds, dealing 60 + 5% AP magic damage per second and cutting magic resist by 10.",
    [3119] = "League's tooltip text (taken out of the history)",
    [3121] = "Awe: gain 15% of your bonus mana as health.\nEverlasting (8 s): slowing or stunning an enemy grants a shield of 100 + 4.5% of your current mana for 3 seconds.",
    [3123] = "Grievous Wounds: physical damage cuts the target's healing by 40% for 3 seconds.",
    [3124] = "League's tooltip text (taken out of the history)",
    [3137] = "League's tooltip text (taken out of the history)",
    [3139] = "Active - Quicksilver (90 s): removes slows, fear, confusion and the like from you, and grants 50% move speed for 2 seconds.",
    [3140] = "Active - Quicksilver (90 s): removes slows, fear, confusion and the like from you.",
    [3142] = "Haunt: 20 (ranged 10) move speed out of combat.\nActive - Wraith Step (45 s): 20% move speed for 6 seconds (ranged 15% for 4).",
    [3143] = "League's tooltip text (taken out of the history)",
    [3144] = "Bullseye (40 s): damaging an enemy deals 40 bonus magic damage. Attacks cut the cooldown by 1 second.",
    [3145] = "Revved (40 s): damaging an enemy deals 65 bonus magic damage.",
    [3146] = "Active - Lightning Bolt (60 s): 175-253 (by level) + 30% AP magic damage to the enemy at the cursor, slowing it by 25% for 1.5 seconds.",
    [3147] = "League's tooltip text (taken out of the history)",
    [3152] = "Active - Supersonic (50 s): dash toward the cursor and fire missiles that deal 135 + 15% AP magic damage.",
    [3153] = "League's tooltip text (taken out of the history)",
    [3155] = "Lifeline (90 s): magic damage that would leave you below 30% health grants a 110-280 (by level; ranged 75%) magic shield for 2.5 seconds.",
    [3156] = "League's tooltip text (taken out of the history)",
    [3157] = "Active - Time Stop (120 s): stasis for 2.5 seconds. Nothing can hurt you, and you can't act.",
    [3158] = "Ionian Insight: 10 Summoner Spell haste (there are no Summoner Spells in Isaac).",
    [3161] = "League's tooltip text (taken out of the history)",
    [3165] = "Grievous Wounds: magic damage cuts the target's healing by 40% for 3 seconds.",
    [3179] = "Nightstalker: your first attack after a second out of combat deals 50 + 150% lethality bonus true damage.\nBlackout: reveals wards (Isaac has none).",
    [3181] = "Skipper: every fifth attack deals 120% base AD + 5% max health bonus physical damage (ranged 70%).\nBoarding Party: strengthens nearby minions (Isaac has none).",
    [3190] = "League's tooltip text (taken out of the history)",
    [3222] = "Active - Purify (120 s): removes slows, fear, confusion and the like from you and heals 100-250 (by level).",
    [3302] = "Shadow: attacks deal 30 + 10% bonus AD + 10% AP bonus magic damage on-hit.\nJuxtaposition: attacks alternate. Light ones grant 6-8 armor and magic resist, dark ones 10% armor and magic penetration, each up to 3 times for 5 seconds.",
    [3504] = "League's tooltip text (taken out of the history)",
    [3508] = "League's tooltip text (taken out of the history)",
    [3742] = "Shipwrecker: moving builds up to 20 move speed over 4 seconds; your next attack spends it for up to 100% base AD + 40 bonus physical damage.\nUnsinkable: 15% slow resist (nothing slows you in Isaac).",
    [3748] = "Cleave: attacks deal 1% max health physical damage on-hit and 3% to enemies behind the target (ranged half).\nActive - Titanic Crescent (10 s): your next Cleave deals 4% on-hit and 9% behind instead.",
    [3802] = "League's tooltip text (taken out of the history)",
    [3803] = "League's tooltip text (taken out of the history)",
    [3814] = "Annul (40 s): a spell shield blocks the next projectile, laser or blast. Taking damage restarts the wait.",
    [3865] = "Earns 3 gold every 10 seconds of fighting.\nShared Riches (a charge every 20 s, up to 3): hitting an enemy pays 18 gold. After 400 gold it becomes Runic Compass.",
    [3866] = "Earns 5 gold every 10 seconds of fighting.\nShared Riches (a charge every 20 s, up to 3): hitting an enemy pays 21 gold. After 800 gold it becomes Bounty of Worlds.",
    [3867] = "Earns 5 gold every 10 seconds of fighting.",
    [3916] = "Grievous Wounds: magic damage cuts the target's healing by 40% for 3 seconds.",
    [4005] = "Control: 20 ability haste for abilities that stun, root, charm or fear.\nCommand: enemies you stun take 7% more damage for 4 seconds.",
    [4401] = "League's tooltip text (taken out of the history)",
    [4628] = "Hypershot: ability damage from 600 range or more reveals the enemy for 6 seconds. Revealed enemies take 10% more damage.\nFocus (30 s): it also reveals the enemies within 1400 range of it for 3 seconds.",
    [4629] = "Spelldance: magic or true damage grants 20 move speed for 4 seconds.",
    [4632] = "Annul (60 s): a spell shield blocks the next projectile, laser or blast. Taking damage restarts the wait.",
    [4633] = "League's tooltip text (taken out of the history)",
    [4645] = "Cinderbloom: magic and true damage deals 20% more to enemies below 40% health.",
    [4646] = "Stormraider (30 s): dealing 25% of an enemy's max health within 2.5 seconds marks it with Squall.\nSquall: after 2 seconds it takes 125 + 10% AP magic damage. If it dies first, the enemies around it take that instead.",
    [6333] = "League's tooltip text (taken out of the history)",
    [6609] = "Hackshorn: physical damage cuts the target's healing by 40% for 3 seconds.",
    [6610] = "Lightshield Strike (10 s per target): your first attack on an enemy critically strikes for 80% of your critical damage and heals you for 90% base AD + 4% of your missing health (ranged half).",
    [6616] = "League's tooltip text (taken out of the history)",
    [6617] = "Starlit Grace: your heals restore 30% more and your shields are 35% stronger.",
    [6620] = "Soul Siphon: store 30% of the damage you deal, up to 80 (+10 per level). Healing or shielding yourself spends it to restore that much health.",
    [6621] = "League's tooltip text (taken out of the history)",
    [6631] = "League's tooltip text (taken out of the history)",
    [6653] = "League's tooltip text (taken out of the history)",
    [6655] = "Echo (12 s): abilities fire 6 echoes of 75 + 5% AP magic damage at the target and enemies near it. Spare ones hit the target again for 20%.",
    [6657] = "League's tooltip text (taken out of the history)",
    [6660] = "League's tooltip text (taken out of the history)",
    [6662] = "League's tooltip text (taken out of the history)",
    [6664] = "League's tooltip text (taken out of the history)",
    [6665] = "League's tooltip text (taken out of the history)",
    [6673] = "Lifeline (90 s): damage that would leave you below 30% health grants a 400 (+30 per level from 9; ranged 80%) shield for 3 seconds.",
    [6675] = "Transcendence: attacks cut 15% off your basic abilities' remaining cooldowns.",
    [6676] = "Death: enemies you damage die at 5% health.\nTaxes: bosses, champions and big enemies pay 25 more gold.",
    [6692] = "Ever Rising Moon (6 s): 2 separate attacks or abilities on an enemy within 2 seconds deal 8% (ranged 5%) of its max health as physical damage and grant a 150 + 40% bonus AD (ranged half) shield for 2 seconds.",
    [6694] = "League's tooltip text (taken out of the history)",
    [6695] = "Shield Reaver: cuts enemy shields (Isaac's enemies have none).",
    [6696] = "League's tooltip text (taken out of the history)",
    [6698] = "League's tooltip text (taken out of the history)",
    [6699] = "League's tooltip text (taken out of the history)",
    [8010] = "Vile Decay: magic damage shreds 7.5% of the enemy's magic resist for 6 seconds, up to 4 times.",
    [8020] = "Unmake: enemies near you take 12% more magic damage.",
}
for id, text in pairs(TEXT) do ITEMS[id].text = text end

-- Shared helpers -----------------------------------------------------------------------------------------------------
local has = L.has
local function hash(e) return GetPtrHash(e) end
local function now() return game:GetFrameCount() end
local function byLevel(a, b) return a + (b - a) * (math.min(18, A.level) - 1) / 17 end
local function from9(base, per) return base + per * math.max(0, A.level - 8) end
local function rng(melee, ranged) return L.melee() and melee or ranged end
local function hpUnit() return DPL * C.damageScale end   -- Isaac HP per League HP
local function baseHp() local b = BASE[T.champ()]; return b.hp + b.hpLvl * (A.level - 1) end
local function bonusHp(player) return math.max(0, maxHp(player or getPlayer()) - baseHp()) end
local function bonusAd() return L.bonusAdNow(getPlayer()) end
local function apNow() if kit().def then return T.ap(getPlayer()) end return LI.ap(bonusAd(), 0) end
local function on(t) return (t or 0) > 0 end
local function typicalHp() return 10 + 4 * (math.min(game:GetLevel():GetStage(), 11) - 1) end   -- LI.isTakedown's scale
function L.big(e) return isChampion(e) or e.MaxHitPoints >= 3 * typicalHp() end
local function near(pos, units, skip)   -- living enemies around pos, nearest first (no rocks or fires)
    local out = {}
    for _, e in ipairs(enemiesNear(pos, lu(units))) do
        if not e.isGrid and validTarget(e) and (e.ToNPC == nil or e:ToNPC()) and not (skip and hash(e) == hash(skip)) then out[#out + 1] = e end
    end
    table.sort(out, function(a, b) return a.Position:Distance(pos) < b.Position:Distance(pos) end)
    return out
end
-- passive cooldowns by item id (the item bar shows them)
local function ready(id) return not on(L.cd[id]) end
local function startCd(id, sec) L.cd[id], L.cdMax[id] = frames(sec), sec end
local function ring(o) o.total = o.left; L.rings[#L.rings + 1] = o end   -- { pos or follow, r, col, left }
local function tint(e, r, g, b, n) if e.SetColor then e:SetColor(Color(r, g, b, 1, 0, 0, 0), n or 15, 1, true, false) end end

-- Fresh state for a run
function L.resetEffects()
    L.cd, L.cdMax, L.rings, L.sh, L.zones, L.squalls = {}, {}, {}, {}, {}, {}
    L.P = { mana = 0, atlas = 0, cull = 0, heart = 0, roa = 0, roaT = 0, yuntal = 0 }   -- what stays for the run (saved)
    L.castN, L.last, L.combatT, L.energy, L.mf, L.atlasN = 0, {}, 0, 0, 0, 0
    L.bleed, L.potion, L.ichor, L.msBuff, L.wraith, L.momentum = nil, nil, 0, nil, nil, 0
    L.mshield, L.mshieldLeft, L.stasis, L.dash, L.soul, L.spellblade, L.sbCd = 0, 0, 0, nil, 0, 0, 0
    L.lifeCd = 0
    L.t = {}        -- timed buffs: name -> frames left
    L.kraken, L.skipper, L.rage, L.rageHits, L.light, L.dark, L.steadfast, L.shojin, L.prevCds = 0, 0, 0, 0, 0, 0, 0, 0, nil
    L.newRoomEffects()
end
function L.newRoomEffects()   -- everything tied to this room's enemies
    L.burns, L.hurt, L.carve, L.decay, L.wounds, L.vuln, L.reveal, L.seen, L.dps = {}, {}, {}, {}, {}, {}, {}, {}, {}
    L.nearT, L.heartCd, L.lightCd, L.claw, L.moon, L.fog = {}, {}, {}, {}, {}, {}
    L.zones, L.squalls, L.rings, L.dash = {}, {}, {}, nil
end

-- Mana ---------------------------------------------------------------------------------------------------------------
function L.usesMana()   -- energy, fury and resourceless champions gain nothing from mana, as in League
    local k = kit()
    if k.def then
        local m = k.def.mana
        return m ~= nil and (m[2] or 0) > 0 and not (k.def.hooks and k.def.hooks.resource)
    end
    return k.mana ~= nil
end
function LI.itemMana() return L.usesMana() and LI.stat("mana") or 0 end
local function maxMana() if not L.usesMana() then return 0 end local _, mx = kit().mana(); return mx or 0 end
local function curMana() if not L.usesMana() then return 0 end return (kit().mana()) or 0 end
local function restoreMana(n) local mx = maxMana(); if mx > 0 and kit().refill then kit().refill(n / mx) end end
function LI.manaRegenMult() return L.usesMana() and 1 + LI.stat("manaRegen") or 1 end
function LI.costMult() return on(L.t.actualize) and L.usesMana() and 2 or 1 end
local TEAR = { [3070] = { 3, 4 }, [3003] = { 5, 5, 3040 }, [3004] = { 3, 4, 3042, true }, [3119] = { 3, 4, 3121, true },
               [2526] = { 4, 5, 2530 } }   -- mana per charge, charges, what it becomes, attacks count too
local function tearSlot()
    for _, s in ipairs(L.inv) do if TEAR[s.id] then return s, TEAR[s.id] end end
end

-- Stats --------------------------------------------------------------------------------------------------------------
function L.raw(k)   -- the plain stats on the items
    local v = 0
    for _, s in ipairs(L.inv) do v = v + (ITEMS[s.id].stats[k] or 0) end
    return v
end
-- what stacks, buffs and conversions add to a stat (LI.stat adds it to the plain stats)
function L.stackStat(k)
    if #L.inv == 0 then return 0 end
    local v, t, p = 0, L.t, L.P
    if k == "ap" then
        if has(3041) then v = v + 5 * math.min(L.glory or 0, 25) elseif has(1082) then v = v + 4 * math.min(L.glory or 0, 10) end
        if has(6657) then v = v + 3 * p.roa end
        if has(3040) then v = v + 0.02 * LI.itemMana() elseif has(3003) then v = v + 0.01 * LI.itemMana() end
        if has(6621) then v = v + 15 * L.raw("manaRegen") end
        if on(t.rapids) then v = v + 40 end
        if has(4633) then v = v + 0.02 * bonusHp() end
    elseif k == "hp" then
        if has(3084) then v = v + p.heart end
        if has(6657) then v = v + 10 * p.roa end
        if has(3119) or has(3121) then v = v + 0.15 * LI.itemMana() end
        if on(t.harness) then v = v + byLevel(100, 300) end
    elseif k == "mana" then
        if tearSlot() then v = v + p.mana end
        if has(6657) then v = v + 30 * p.roa end
    elseif k == "heal" then
        if has(2526) or has(2530) then v = v + 0.00005 * LI.itemMana() end
        if has(6621) then v = v + 0.02 * L.raw("manaRegen") end
    elseif k == "as" then
        if on(t.rage) then v = v + 0.08 * L.rage end
        if on(t.flurry) then v = v + 0.30 end
        if on(t.barrage) then v = v + 0.5 end
        if has(3100) and on(L.spellblade) then v = v + 0.5 end
        if on(t.overdrive) then v = v + rng(0.5, 0.25) end
        if on(t.fanfare) then v = v + rng(0.3, 0.2) end
        if on(t.sanctify) then v = v + 0.25 end
    elseif k == "crit" then
        if has(3032) then v = v + p.yuntal / 100 end
    elseif k == "ah" then
        if has(2517) then v = v + 5 + rng(0.13, 0.10) * bonusAd() end
        if on(t.rapids) then v = v + 15 end
    elseif k == "leth" then
        if on(t.firmament) then v = v + rng(15, 12) end
    elseif k == "armor" or k == "mr" then
        if on(t.light) then v = v + L.light * (6 + (A.level >= 11 and 1 or 0) + (A.level >= 14 and 1 or 0)) end
        if k == "mr" and on(t.steadfast) and L.steadfast >= 8 then v = v + 70 end
        if has(6665) and L.combatT >= frames(5) then v = v + 0.3 * (L.raw(k) + v) end
    elseif k == "omni" then
        if has(3008) then v = v + 0.006 * (L.slay or 0) end
        if on(t.feast) then v = v + 0.15 end
        if t.maw then v = v + 0.10 end
        if has(4633) and L.combatT >= frames(4) then v = v + rng(0.10, 0.06) end
    end
    return v
end
function LI.ap(bonusAd_, extra)   -- item AP + Isaac's own damage ups + the kit's AP buffs, then the percent items
    local amp = (has(3089) and 0.3 or 0) + (has(2503) and 0.04 * (L.blazing or 0) or 0)
    return (LI.stat("ap") + math.max(0, bonusAd_ - LI.bonusAd()) + (extra or 0)) * (1 + amp)
end
function LI.bonusAd()   -- items' AD for the damage cache
    local v = LI.stat("ad")
    if has(3053) then v = v + 0.5 * L.baseAd() end
    if has(3004) or has(3042) then v = v + 0.02 * maxMana() end
    if has(2501) then v = v + 0.025 * bonusHp() end
    return v
end
function LI.adMult(player)   -- Retribution: the most at 70% missing health
    if not has(2501) then return 1 end
    return 1 + 0.10 * math.min(1, math.max(0, 1 - H.hp / maxHp(player)) / 0.7)
end
-- ability haste, with what only the ultimate, basic or stunning abilities get
function LI.haste(key)
    local ah = LI.stat("ah") + (S.II and S.II.haste() or 0)
    if key == "R" then
        ah = ah + (has(3118) and 20 or 0) + (has(3073) and 30 or 0) + (has(2512) and 30 or 0) + (has(3050) and 15 or 0)
    elseif key and has(3161) then ah = ah + 25 end
    if key and has(4005) then
        local sp = kit().def and kit().def[key]
        local cc = type(sp) == "table" and sp.cc
        if cc and (cc.stun or cc.root or cc.knockup or cc.charm or cc.fear) then ah = ah + 20 end
    end
    local m = math.max(0.7, 1 + ah / 100)
    if key and key ~= "R" and on(L.t.actualize) then m = m * 1.3 end
    return m
end
function LI.bonusRange(base)
    local r = on(L.t.aim) and 100 or 0
    if has(3094) and L.energy >= 100 then r = r + math.min(150, 0.35 * base) end
    return r
end
function LI.sizeMult(player)
    local m = 1
    if has(3084) then m = m + 0.03 * math.min(10, math.floor(maxHp(player) / 1000)) end
    if on(L.t.harness) then m = m + 0.15 end
    return m
end

-- Healing and shields ------------------------------------------------------------------------------------------------
function LI.healMult(raw) return (raw and 1 or 1 + LI.stat("heal")) * (has(3065) and 1.25 or 1) end
-- a heal or shield of the champion's own landed on him: the enchanter items ("an ally" is you)
local function enchant(player)
    if has(3504) then L.t.sanctify = frames(6) end
    if has(6616) then
        if not on(L.t.rapids) then LI.changed = true end
        L.t.rapids = frames(6)
    end
    if has(6620) and L.soul >= 10 then local n = L.soul; L.soul = 0; heal(player, n, true) end
end
function LI.onSelfHeal(player, amount)
    if #L.inv == 0 or amount <= 0 then return end
    if has(6617) then heal(player, 0.3 * amount, true) end
    enchant(player)
end
function LI.shieldMult() return LI.healMult() * (has(6617) and 1.35 or 1) end   -- T.shield: the kits' shields
function LI.onSelfShield() if #L.inv > 0 then enchant(getPlayer()) end end
-- an item's shield: gone after `sec`, or fading after `hold` seconds
local function shield(amount, sec, hold)
    amount = amount * LI.healMult(true)
    H.shield = H.shield + amount
    L.sh[#L.sh + 1] = { amount = amount, left = frames(sec), drop = hold and amount / math.max(1, frames(sec) - frames(hold)) or nil,
                        hold = hold and frames(hold) or 0 }
end
function LI.absorbed(n)   -- hits use these shields up before the lasting ones
    for _, s in ipairs(L.sh) do
        local d = math.min(n, s.amount)
        s.amount, n = s.amount - d, n - d
    end
end
function LI.magicShield() return L.mshield or 0 end

-- Damage dealt -------------------------------------------------------------------------------------------------------
-- penetration and shred against the armor / magic resist an enemy is taken to have
function L.pen(e, kind)
    local r = RESIST[kind]
    if not r then return 1 end
    local base = r[1] + r[2] * (math.min(18, A.level) - 1)
    local left, h = base, hash(e)
    local dark = on(L.t.dark) and 0.1 * L.dark or 0
    if kind == "physical" then
        local c = L.carve[h]
        if c then left = left * (1 - 0.06 * c.n) end
        left = left * (1 - math.min(1, LI.stat("armorPen"))) * (1 - dark) - LI.stat("leth")
    else
        if on(L.fog[h]) then left = left - 10 end
        local c = L.decay[h]
        if c then left = left * (1 - 0.075 * c.n) end
        left = left * (1 - math.min(1, LI.stat("magicPenPct"))) * (1 - dark) - LI.stat("magicPen")
    end
    return (100 + base) / (100 + math.max(0, left))
end
-- the multiplier League items put on one hit. src: "auto", "ability", "item" or "dot"
function LI.amp(player, e, kind, src)
    if #L.inv == 0 or not e or e.isGrid then return 1 end
    local m, h = L.pen(e, kind), hash(e)
    if has(3036) then
        local bonus = e.MaxHitPoints / hpUnit() - (610 + 105 * (A.level - 1))   -- past a League champion's base health
        m = m * (1 + 0.15 * math.min(1, math.max(0, bonus / 1500)))
    end
    local secs = L.combatT / FPS
    local ramp = (has(3147) and math.min(0.06, 0.02 * math.floor(secs)) or 0) + (has(6653) and math.min(0.06, 0.02 * math.floor(secs)) or 0)
        + (has(4633) and math.min(0.08, 0.02 * math.floor(secs)) or 0)
    m = m * (1 + ramp)
    if src == "auto" and has(2523) then
        m = m * (1 + 0.10 * math.min(1, player.Position:Distance(e.Position) / lu(500)))
    end
    if on(L.reveal[h]) then m = m * 1.10 end
    if on(L.vuln[h]) then m = m * 1.07 end
    if kind == "magic" and has(8020) and player.Position:Distance(e.Position) <= lu(700) then m = m * 1.12 end
    if kind ~= "physical" and has(4645) and e.HitPoints < 0.4 * e.MaxHitPoints then m = m * 1.2 end
    if src == "ability" then
        if on(L.t.shojin) then m = m * (1 + rng(0.03, 0.015) * L.shojin) end
        if on(L.t.actualize) then m = m * (1.15 + 0.00005 * LI.itemMana()) end
    end
    return m
end

local function wound(e) L.wounds[hash(e)] = { e = e, left = frames(3), hp = e.HitPoints } end
local function stack(tab, e, max, sec)
    local h = hash(e)
    tab[h] = tab[h] or { n = 0 }
    tab[h].n, tab[h].left = math.min(max, tab[h].n + 1), frames(sec)
end
-- what any damage of yours does, the items' own included
local function afterDamage(player, e, dealt, kind)
    local h = hash(e)
    L.hurt[h] = now()
    local omni = LI.stat("omni")
    if omni > 0 then heal(player, dealt * omni, true) end
    if has(6620) then L.soul = math.min(80 + 10 * (A.level - 1), L.soul + 0.3 * dealt) end
    if kind == "physical" then
        if has(3071) then stack(L.carve, e, 5, 6); L.moveBuff(rng(20, 10), 2) end
        if has(3123) or has(3033) or has(6609) then wound(e) end
    elseif kind == "magic" and (has(3916) or has(3165)) then wound(e) end
    if kind ~= "physical" and has(4629) then L.t.spelldance = frames(4) end
    if has(4646) and ready(4646) then
        local d = L.dps[h] or {}
        L.dps[h] = d
        d[#d + 1] = { now(), dealt }
        local sum = 0
        for i = #d, 1, -1 do if now() - d[i][1] > frames(2.5) then table.remove(d, i) else sum = sum + d[i][2] end end
        if sum * hpUnit() >= 0.25 * e.MaxHitPoints then
            startCd(4646, 30)
            L.dps = {}
            L.squalls[#L.squalls + 1] = { e = e, pos = e.Position, left = frames(2) }
        end
    end
    if has(6676) and validTarget(e) and e.HitPoints <= 0.05 * e.MaxHitPoints then   -- The Collector
        e:TakeDamage(e.HitPoints + 10, 0, EntityRef(player), 0)
    end
end
-- damage from an item (League damage); returns what it dealt
local function proc(player, e, amount, kind, src)
    if not e or amount <= 0 or not validTarget(e) then return 0 end
    if e.isGrid then e:TakeDamage(amount * hpUnit()); return amount end
    amount = amount * LI.amp(player, e, kind, src or "item")
    e:TakeDamage(amount * hpUnit(), 0, EntityRef(player), 0)
    local n = #DMGTXT
    X.damageNumber(e, amount, true)
    if #DMGTXT > n then DMGTXT[#DMGTXT].col = COL[kind] end
    afterDamage(player, e, amount, kind)
    return amount
end
L.proc = proc

local function lifeSteal(player, dealt)
    local ls = LI.stat("ls")
    if ls <= 0 or dealt <= 0 then return end
    local amount, room = dealt * ls * LI.healMult(true), maxHp(player) - H.hp
    heal(player, dealt * ls, true)
    if has(3072) and amount > room then   -- Ichorshield
        local add = math.min(amount - math.max(0, room), from9(165, 15) - (L.ichor or 0))
        if add > 0 then L.ichor = (L.ichor or 0) + add; H.shield = H.shield + add end
    end
end
function L.moveBuff(flat, sec) L.msBuff = { flat = flat, left = frames(sec) } end

-- true once per ability cast (and again if one cast lasts longer than League's 6.5 s lockout)
local function freshCast(tag)
    local l = L.last[tag]
    if l and l[1] == L.castN and now() - l[2] < frames(6.5) then return false end
    L.last[tag] = { L.castN, now() }
    return true
end
local function manaflow(e, attack)
    local s, t = tearSlot()
    if not s or L.mf < 1 or not L.usesMana() or (attack and not t[4]) then return end
    if not attack and not freshCast("mana") then return end
    L.mf = L.mf - 1
    L.P.mana = math.min(360, L.P.mana + t[1] * (isChampion(e) and 2 or 1))
    if L.P.mana >= 360 and t[3] then
        log(ITEMS[s.id].name, "becomes", ITEMS[t[3]].name)
        s.id, L.P.mana = t[3], 0
        LI.changed = true
    end
end
local function atlas(player)   -- World Atlas and Runic Compass: gold for hitting enemies, then the upgrade
    for _, s in ipairs(L.inv) do
        local pay = s.id == 3865 and 18 or (s.id == 3866 and 21 or nil)
        if pay and L.atlasN >= 1 and (L.atlasWait or 0) <= now() then
            L.atlasN, L.atlasWait = L.atlasN - 1, now() + frames(1)
            L.addGold(pay, player.Position)
            L.atlasEarned(pay)
        end
    end
end
function L.atlasEarned(n)
    for _, s in ipairs(L.inv) do
        local need = s.id == 3865 and 400 or (s.id == 3866 and 800 or nil)
        if need then
            L.P.atlas = L.P.atlas + n
            if L.P.atlas >= need then
                local before = LI.itemHp()
                s.id, L.P.atlas = s.id + 1, 0
                L.gainedHp(before)
                log("World Atlas quest: now", ITEMS[s.id].name)
            end
        end
    end
end
function L.gainedHp(before)   -- more max health from an item comes with the same current health
    LI.changed = true
    if not kit().hpToAd then H.hp = H.hp + math.max(0, LI.itemHp() - before) end
end
local function moonHit(player, e, tag)   -- Eclipse: 2 separate attacks or abilities within 2 s
    if not has(6692) or not ready(6692) then return end
    local m = L.moon[hash(e)]
    if m and m.tag ~= tag and now() - m.at <= frames(2) then
        L.moon[hash(e)] = nil
        startCd(6692, 6)
        proc(player, e, rng(0.08, 0.05) * S.pctHp(e, e.MaxHitPoints) / hpUnit(), "physical")
        shield((150 + 0.4 * bonusAd()) * rng(1, 0.5), 2)
    elseif not m or now() - m.at > frames(2) then L.moon[hash(e)] = { tag = tag, at = now() } end
end
local function firmament(player, e)   -- Voltaic Cyclosword's energized strike
    local amt = rng(0.08, 0.06) * S.pctHp(e, e.HitPoints) / hpUnit()
    if not isChampion(e) then amt = math.min(200, amt) end
    L.t.firmament = frames(4)
    return proc(player, e, amt, "physical")
end
local function burn(e, name, secs) local h = hash(e); L.burns[h] = L.burns[h] or { e = e, t = 0 }; L.burns[h][name] = frames(secs) end
local function isUlt()
    if LI.key then return LI.key == "R" end
    if S.sndKey then return S.sndKey == "R" end
    return on(L.t.ult)
end

-- the shared hit (main.lua's bladeHit) landed: every attack and ability of the champion's
function LI.onHit(player, e, dealt, kind, ability)
    if #L.inv == 0 or not e or e.isGrid then return end
    afterDamage(player, e, dealt, kind)
    L.immolate = frames(3)
    L.t.drain = frames(5)
    local h = hash(e)
    atlas(player)
    for _, r in ipairs({ { 3145, 65 }, { 3144, 40 } }) do
        if has(r[1]) and ready(r[1]) then startCd(r[1], 40); proc(player, e, r[2], "magic") end
    end
    if not ability then return end
    -- abilities
    local ult = isUlt()
    moonHit(player, e, "cast" .. L.castN)
    if has(2503) then burn(e, "blaze", 3) end
    if has(2508) then burn(e, "inflame", 3) end
    if has(6653) then burn(e, "torment", 3) end
    if has(3118) and ult and (L.last.fog or -1e9) + frames(0.5) <= now() then   -- Hatefog: burning ground
        L.last.fog = now()
        L.zones[#L.zones + 1] = { kind = "fog", pos = e.Position, r = 250, left = frames(3), t = 0 }
        while #L.zones > 6 do table.remove(L.zones, 1) end
        ring({ pos = e.Position, r = 250, col = { 0.75, 0.3, 1.0 }, left = frames(3) })
    end
    if has(8010) and kind == "magic" and (L.last["vile" .. h] or -1e9) + frames(0.3) <= now() then
        L.last["vile" .. h] = now()
        stack(L.decay, e, 4, 6)
    end
    if has(6655) and ready(6655) then   -- Luden's Echo
        startCd(6655, 12)
        local dmg, n = 75 + 0.05 * apNow(), 5
        for _, o in ipairs(near(e.Position, 650, e)) do
            if n == 0 then break end
            n = n - 1
            proc(player, o, dmg, "magic")
        end
        proc(player, e, dmg * (1 + 0.2 * n), "magic")
    end
    if has(6699) and L.energy >= 100 then L.energy = 0; firmament(player, e) end
    if has(3042) and (L.seen[h] or -1) ~= L.castN then   -- Muramana's Shock: once per enemy a cast
        L.seen[h] = L.castN
        proc(player, e, rng(0.04, 0.03) * maxMana(), "physical")
    end
    manaflow(e, false)
    if has(3161) and freshCast("shojin") then L.shojin, L.t.shojin = math.min(4, on(L.t.shojin) and L.shojin + 1 or 1), frames(6) end
    if has(4628) and player.Position:Distance(e.Position) >= lu(600) then
        L.reveal[h] = frames(6)
        if ready(4628) then
            startCd(4628, 30)
            for _, o in ipairs(near(e.Position, 1400, e)) do L.reveal[hash(o)] = math.max(L.reveal[hash(o)] or 0, frames(3)) end
        end
    end
    if validTarget(e) then
        if has(3116) or (has(6694) and e.HitPoints < 0.5 * e.MaxHitPoints) then T.slow(e, 0.3, 1) end
    end
end
-- a crowd control effect of yours landed ("slow" or "stun": stun, root, charm, fear, knock-up)
function LI.onCc(e, kind)
    if #L.inv == 0 or not e or e.isGrid or L.quiet then return end
    if has(2524) then L.t.fanfare = frames(rng(8, 4)) end
    if kind == "stun" and has(4005) then L.vuln[hash(e)] = frames(4) end
    if has(3121) and ready(3121) then startCd(3121, 8); shield(100 + 0.045 * curMana(), 3) end
end
local function slow(e, amount, sec) L.quiet = true; T.slow(e, amount, sec); L.quiet = false end   -- an aura: not a cast of yours

-- Basic attacks ------------------------------------------------------------------------------------------------------
-- the attack's own damage (Isaac units) after a crit roll: League crits deal 175% (+ Infinity Edge)
function LI.autoDamage(player, t, dmg)
    local k = kit()
    local critMult = 1.75 + LI.stat("critDmg")
    local crit = math.min(1, LI.stat("crit") + (k.critBonus and k.critBonus(player) or 0))
    L.lastCrit, L.barrageTrue, L.lightHit = crit > 0 and math.random() < crit, false, false
    local forced = false
    if on(L.t.barrage) then
        L.barrage = L.barrage - 1
        if L.barrage <= 0 then L.t.barrage = 0 end
        if L.lastCrit then L.barrageTrue = true else forced = true end
    end
    if has(6610) and t and not t.isGrid and not on(L.lightCd[hash(t)]) then   -- Sundered Sky
        L.lightCd[hash(t)] = frames(10)
        L.lightHit, forced = true, not L.lastCrit
    end
    if L.lastCrit then return dmg * critMult end
    if forced then L.lastCrit = true; return dmg * math.max(1, critMult * 0.8) end
    return dmg
end
-- on-hit effects: what Guinsoo's and Dusk and Dawn apply again and Runaan's bolts carry
local function onHits(player, t)
    local n, isCh = 0, isChampion(t)
    if has(1043) then n = n + proc(player, t, 15, "physical") end
    if has(3091) then n = n + proc(player, t, 45, "magic") end
    if has(3115) then n = n + proc(player, t, 15 + 0.15 * apNow(), "magic") end
    if has(3124) then n = n + proc(player, t, 30, "magic") end
    if has(3302) then n = n + proc(player, t, 30 + 0.1 * bonusAd() + 0.1 * apNow(), "magic") end
    if on(L.t.sanctify) then n = n + proc(player, t, 20, "magic") end
    if has(3042) then n = n + proc(player, t, 0.012 * maxMana(), "physical") end
    if has(3748) then n = n + proc(player, t, (on(L.t.titanic) and 0.04 or 0.01) * rng(1, 0.5) * maxHp(player), "physical") end
    if not isCh and (has(1054) or has(1056) or has(1120) or has(3070)) then n = n + proc(player, t, 5, "physical") end
    if has(1083) then heal(player, 3, true) end
    if has(3153) and validTarget(t) then   -- Blade of the Ruined King
        local amt = rng(0.09, 0.06) * S.pctHp(t, t.HitPoints) / hpUnit()
        n = n + proc(player, t, isCh and amt or math.min(amt, 100), "physical")
    end
    return n
end
-- Spellblade: one item's at a time, the hardest-hitting one owned
local function spellblade()
    local base, best = L.baseAd(), nil
    local function try(id, amount, kind) if has(id) and (not best or amount > best.amount) then best = { id = id, amount = amount, kind = kind } end end
    try(3057, base, "physical")
    try(3078, 2 * base, "physical")
    try(6662, 1.5 * base, "physical")
    try(3508, 1.25 * base + 50 * math.min(1, LI.stat("crit")), "physical")
    try(3100, 0.75 * base + 0.45 * apNow(), "magic")
    try(2510, 0.75 * base + 0.10 * apNow(), "magic")
    return best
end
local function cleave(player, t, dealt)
    if has(3748) then   -- Titanic Hydra: a cone behind the target
        local share = (on(L.t.titanic) and 0.09 or 0.03) * rng(1, 0.5) * maxHp(player)
        L.t.titanic = 0
        local d = t.Position - player.Position
        local dir = d:Length() > 0.1 and d:Normalized() or Vector(0, 1)
        for _, e in ipairs(near(t.Position, 400, t)) do
            local rel = e.Position - t.Position
            if rel:Length() < 1 or rel:Dot(dir) / rel:Length() > 0.5 then proc(player, e, share, "physical") end
        end
    end
    if has(3077) or has(3074) or has(6698) or has(6631) then
        local share = rng(0.4, 0.2) * ad(player) / DPL
        for i, e in ipairs(near(t.Position, 350, t)) do
            if i > 10 then break end
            lifeSteal(player, proc(player, e, share, "physical"))
        end
    end
end
-- after an auto attack landed on t (it dealt `dealt` League damage itself)
function LI.onAutoHit(player, t, dealt)
    A.lastHitFrame = now()
    if t.isGrid or #L.inv == 0 then return end
    local total, h = dealt or 0, hash(t)
    L.attackN = (L.attackN or 0) + 1
    total = total + onHits(player, t)
    if L.barrageTrue then total = total + proc(player, t, 0.15 * (dealt or 0), "true") end
    if L.lightHit then heal(player, (0.9 * L.baseAd() + 0.04 * (maxHp(player) - H.hp)) * rng(1, 0.5), true) end
    if has(6672) then   -- Kraken Slayer
        L.kraken, L.t.kraken = (on(L.t.kraken) and L.kraken or 0) + 1, frames(4)
        if L.kraken >= 3 then
            L.kraken = 0
            local dmg = from9(150, 5) * rng(1, 0.8)
            if t.MaxHitPoints > 0 then dmg = dmg * (1 + 0.75 * math.max(0, 1 - t.HitPoints / t.MaxHitPoints)) end
            total = total + proc(player, t, dmg, "physical")
        end
    end
    if on(L.spellblade) then
        local sb = spellblade()
        if sb then
            L.spellblade, L.sbCd = 0, frames(1.5)
            total = total + proc(player, t, sb.amount, sb.kind)
            if sb.id == 3508 then restoreMana(0.5 * sb.amount) end
            if sb.id == 2510 then
                heal(player, 0.10 * apNow() + 0.03 * bonusHp(player), true)
                total = total + onHits(player, t)
            end
            if sb.id == 6662 then
                L.zones[#L.zones + 1] = { kind = "frost", pos = t.Position, r = 300, left = frames(2), t = 0 }
                ring({ pos = t.Position, r = 300, col = { 0.6, 0.85, 1.0 }, left = frames(2) })
            end
        end
    end
    if has(3742) and (L.momentum or 0) > 0 then   -- Dead Man's Plate
        total = total + proc(player, t, (L.momentum / 100) * (L.baseAd() + 40), "physical")
        L.momentum = 0
    end
    if has(3084) and L.big(t) and (L.nearT[h] or 0) >= frames(3) and not on(L.heartCd[h]) then   -- Heartsteel
        L.heartCd[h] = frames(30)
        local amt, before = 70 + 0.06 * maxHp(player), LI.itemHp()
        total = total + proc(player, t, amt, "physical")
        L.P.heart = L.P.heart + 0.1 * amt
        L.gainedHp(before)
        log("Heartsteel: +" .. math.floor(0.1 * amt), "max health,", math.floor(L.P.heart), "so far")
    end
    if has(3181) then   -- Hullbreaker
        L.skipper, L.t.skipper = (on(L.t.skipper) and L.skipper or 0) + 1, frames(10)
        if L.skipper >= 5 then
            L.skipper = 0
            total = total + proc(player, t, (1.2 * L.baseAd() + 0.05 * maxHp(player)) * rng(1, 0.7), "physical")
        end
    end
    if has(3179) and on(L.t.umbral) then L.t.umbral = 0; total = total + proc(player, t, 50 + 1.5 * LI.stat("leth"), "true") end
    if has(3087) or has(3094) or has(3095) or has(6699) then   -- Energized
        if L.energy >= 100 then
            L.energy = 0
            if has(3094) then total = total + proc(player, t, 40, "magic") end
            if has(3095) then total = total + proc(player, t, 100, "magic"); L.t.bolt = frames(1.5) end
            if has(6699) then total = total + firmament(player, t) end
            if has(3087) then
                local n = 4 + (A.level >= 6 and 1 or 0) + (A.level >= 10 and 1 or 0) + (A.level >= 14 and 1 or 0)
                proc(player, t, isChampion(t) and 60 or 90, "magic")
                for i, e in ipairs(near(t.Position, 500, t)) do
                    if i >= n then break end
                    proc(player, e, isChampion(e) and 60 or 90, "magic")
                end
            end
        else L.energy = math.min(100, L.energy + (has(3087) and 15 or 6)) end
    end
    if has(3124) then   -- Guinsoo's Rageblade
        local full = on(L.t.rage) and L.rage >= 4
        L.rage, L.t.rage = math.min(4, (on(L.t.rage) and L.rage or 0) + 1), frames(4)
        L.rageHits = full and L.rageHits + 1 or 0
        if L.rageHits >= 3 then L.rageHits = 0; total = total + onHits(player, t) end
    end
    if has(3302) then   -- Terminus: light, dark, light...
        if L.attackN % 2 == 1 then L.light, L.t.light = math.min(3, (on(L.t.light) and L.light or 0) + 1), frames(5)
        else L.dark, L.t.dark = math.min(3, (on(L.t.dark) and L.dark or 0) + 1), frames(5) end
    end
    if has(3032) then   -- Yun Tal Wildarrows
        L.P.yuntal = math.min(25, L.P.yuntal + rng(0.4, 0.2))
        if ready(3032) then startCd(3032, 30); L.t.flurry = frames(6)
        else L.cd[3032] = math.max(0, L.cd[3032] - frames(L.lastCrit and 2 or 1)) end
    end
    if has(3144) and on(L.cd[3144]) then L.cd[3144] = math.max(0, L.cd[3144] - frames(1)) end
    if has(6675) then L.eachCd(function(key, cd) return key ~= "R" and cd * 0.85 or cd end) end   -- Navori Flickerblade
    if has(3153) and ready(3153) then   -- Clawing Shadows
        local c = L.claw[h]
        c = (c and now() - c.at <= frames(6)) and c or { n = 0 }
        c.n, c.at = c.n + 1, now()
        L.claw[h] = c
        if c.n >= 3 then L.claw[h] = nil; startCd(3153, 15); if validTarget(t) then T.slow(t, rng(0.3, 0.15), 1) end end
    end
    if has(3085) and not L.melee() then   -- Runaan's Hurricane
        local n = 0
        for _, e in ipairs(near(t.Position, 400, t)) do
            if n >= 2 then break end
            n = n + 1
            local d = proc(player, e, 0.6 * ad(player) / DPL, "physical")
            lifeSteal(player, d + onHits(player, e))
        end
    end
    cleave(player, t)
    if has(3044) or has(3078) then L.moveBuff(rng(20, has(3078) and 20 or 10), 2) end
    moonHit(player, t, "attack" .. L.attackN)
    manaflow(t, true)
    lifeSteal(player, total)
end

-- Cooldowns ----------------------------------------------------------------------------------------------------------
function L.eachCd(f)   -- f(key, frames left) -> frames left, over the champion's four abilities
    local k, c = kit(), T.champ()
    local src = k.def and A.K and A.K.s or ({ pyke = A.PK, kogmaw = A.KG, xerath = A.XR })[c] or (c == "aatrox" and A) or nil
    if not src then return end
    for _, key in ipairs(KEYS4) do
        local st = src[key]
        if st and (st.cd or 0) > 0 then st.cd = math.max(0, f(key, st.cd)) end
    end
    L.prevCds = nil
end
-- a cast: any of the champion's cooldowns starting (i: 1-4 = Q W E R)
local function onCast(player, i)
    L.castN = L.castN + 1
    if not on(L.sbCd) then L.spellblade = frames(10) end
    if has(3803) or has(6657) then heal(player, math.min(20, 0.25 * (L.usesMana() and S.abilityCost(KEYS4[i]) or 0)), true) end
    if i == 4 then
        L.t.ult = frames(4)
        if has(3073) and ready(3073) then startCd(3073, 30); L.t.overdrive = frames(8) end
        if has(2512) and ready(2512) then startCd(2512, 45); L.barrage, L.t.barrage = 3, frames(8) end
        if has(3050) and ready(3050) then startCd(3050, 45); L.t.tempestReady = frames(5) end
    end
end

-- Damage taken -------------------------------------------------------------------------------------------------------
L.MAGIC_FLAGS = (DamageFlag.DAMAGE_LASER or 0) | (DamageFlag.DAMAGE_EXPLOSION or 0) | (DamageFlag.DAMAGE_FIRE or 0)
    | (DamageFlag.DAMAGE_POISON_BURN or 0) | (DamageFlag.DAMAGE_ACID or 0)
local function isMagic(flags) return (flags or 0) & L.MAGIC_FLAGS ~= 0 end
local SPELL_SHIELD = { 3102, 3814, 4632 }
-- true: the hit doesn't happen (stasis, or a spell shield took it)
function LI.blockHit(player, flags, source)
    if on(L.stasis) then return true end
    if (L.annulGrace or -1) >= now() then return true end
    local ranged = isMagic(flags) or (source and source.Type == EntityType.ENTITY_PROJECTILE)
    if not ranged then return false end
    for _, id in ipairs(SPELL_SHIELD) do
        if has(id) and ready(id) then
            startCd(id, id == 4632 and 60 or 40)
            L.annulGrace = now() + frames(0.5)   -- the rest of the same laser or blast
            ring({ follow = player, r = 120, col = { 0.6, 0.5, 1.0 }, left = frames(0.5) })
            log("spell shield blocked a hit")
            return true
        end
    end
    return false
end
local function attacker(source)   -- who hit you: the enemy, or whoever shot the projectile
    local e = source and source.Entity
    if not e then return nil end
    if not e:ToNPC() then e = e.SpawnerEntity end
    if e and e.ToNPC and e:ToNPC() and validTarget(e) then return e end
end
-- League damage in, after armor / magic resist and the items that cut it
function LI.mitigate(player, dmg, flags, source, halfHearts)
    L.lastHurt = now()
    if #L.inv == 0 then return dmg end
    local r = kit().res or L.RES[T.champ()] or L.RES.aatrox
    local magic, blast = isMagic(flags), (flags or 0) & (DamageFlag.DAMAGE_EXPLOSION or 0) ~= 0
    local base = magic and (r[3] + r[4] * (A.level - 1)) or (r[1] + r[2] * (A.level - 1))
    dmg = dmg * (100 + base) / (100 + base + LI.stat(magic and "mr" or "armor"))   -- relative to the champion's own
    if has(3047) and not blast then dmg = dmg * 0.9 end
    if has(3143) and (halfHearts or 1) >= 2 then dmg = dmg * 0.7 end
    if has(3082) and not magic then dmg = dmg - math.min(15, 0.2 * dmg) end
    if has(6333) then   -- Death's Dance
        local part = dmg * rng(0.3, 0.1)
        dmg = dmg - part
        L.bleed = L.bleed or {}
        L.bleed[#L.bleed + 1] = { left = frames(3), per = part / frames(3) }
    end
    for _, id in ipairs(SPELL_SHIELD) do if has(id) and on(L.cd[id]) then startCd(id, id == 4632 and 60 or 40) end end
    if magic then
        if has(4401) then
            L.steadfast, L.t.steadfast = (on(L.t.steadfast) and L.steadfast or 0) + 1, frames(7)
        end
        L.lastMagic = now()
    end
    L.immolate = frames(3)
    local foe = (has(3075) or has(3076)) and attacker(source)
    if foe then
        proc(player, foe, has(3075) and 20 + 0.1 * LI.stat("armor") or 10, "magic")
        if validTarget(foe) then wound(foe) end
    end
    return dmg
end
-- Lifeline: one item's at a time, and they share the cooldown, as in League (where you can only own one)
local LIFELINE = {
    [3053] = function(player) shield(0.6 * bonusHp(player), 4.5, 0.75) end,
    [6673] = function() shield(from9(400, 30) * rng(1, 0.8), 3) end,
    [3040] = function() shield(0.18 * maxMana(), 3) end,
    [3155] = function() L.mshield, L.mshieldLeft = L.mshield + byLevel(110, 280) * rng(1, 0.75), frames(2.5) end,
    [3156] = function() L.mshield, L.mshieldLeft, L.t.maw = L.mshield + (200 + 1.5 * bonusAd()) * rng(1, 0.75), frames(3), frames(5) end,
    [2525] = function(player)
        local before = LI.itemHp()
        local base = BASE[T.champ()].ms
        L.harness = { left = frames(5), per = (byLevel(100, 400) + 1.75 * LI.stat("armor") + 1.75 * base * (LI.msMult(base) - 1)) / frames(5) }
        L.t.harness = frames(5)
        L.gainedHp(before)
    end,
}
local MAGIC_ONLY = { [3155] = true, [3156] = true }
function LI.beforeDamage(player, dmg, flags)
    if #L.inv == 0 then return dmg end
    local magic = isMagic(flags)
    local through = math.max(0, dmg - H.shield - (magic and L.mshield or 0))
    if not on(L.lifeCd) and H.hp - through < 0.3 * maxHp(player) then
        for _, s in ipairs(L.inv) do
            if LIFELINE[s.id] and (magic or not MAGIC_ONLY[s.id]) then
                LIFELINE[s.id](player)
                L.lifeCd = frames(90)
                startCd(s.id, 90)
                log("Lifeline:", ITEMS[s.id].name)
                break
            end
        end
    end
    if magic and L.mshield > 0 then
        local n = math.min(L.mshield, dmg)
        L.mshield, dmg = L.mshield - n, dmg - n
    end
    return dmg
end
function LI.afterDamage(player, dmg)
    if #L.inv == 0 then return end
    if has(3803) or has(6657) then restoreMana(0.1 * dmg) end
    if has(1054) then   -- Doran's Shield: more the lower your health, all of it at 25%
        local missing = math.min(1, math.max(0, 1 - H.hp / maxHp(player)) / 0.75)
        L.focus = { left = frames(8), per = rng(40, 30) * missing / frames(8) }
    end
end

-- Kills --------------------------------------------------------------------------------------------------------------
function LI.onPlayerDeath()   -- League: dying costs Glory (5 with Dark Seal, 10 with Mejai's)
    if (L.glory or 0) > 0 then L.glory = math.max(0, L.glory - (has(3041) and 10 or 5)); LI.changed = true end
end
local function takedown(player, npc)
    local glory = has(3041) and { 25, 4 } or (has(1082) and { 10, 2 }) or nil
    if glory then L.glory = math.min(glory[1], (L.glory or 0) + glory[2]) end
    if has(3008) then L.slay = math.min(10, (L.slay or 0) + 1) end
    if has(6676) then L.addGold(25, npc.Position) end
    LI.changed = true
    log("takedown:", npc.Type .. "." .. npc.Variant, "| glory", L.glory or 0, "| greaves stacks", L.slay or 0)
    if now() - (L.hurt[hash(npc)] or -1e9) > frames(3) then return end   -- the rest: enemies you damaged in the last 3 s
    if has(2517) then L.t.feast = frames(8) end
    if has(2523) then L.t.aim = frames(8) end
    if has(3137) and ready(3137) then startCd(3137, 60); heal(player, 100 + 0.2 * apNow(), true) end
    if has(6696) and L.ultTotal then
        local back = L.ultTotal * (0.10 + 0.0025 * LI.stat("leth"))
        L.eachCd(function(key, cd) return key == "R" and cd - back or cd end)
    end
    if has(6333) then
        L.bleed = nil
        L.ddHeal = { left = frames(2), per = 0.75 * bonusAd() / frames(2) }
    end
end
function L.kill(npc)   -- every enemy that died, once each; main.lua pays the gold
    local player = getPlayer()
    if #L.inv == 0 then return end
    local big = LI.isTakedown(npc)
    if has(1083) and L.P.cull < 100 then
        L.P.cull = L.P.cull + 1
        L.addGold(L.P.cull == 100 and 351 or 1, npc.Position)
    end
    if has(6664) then L.zones[#L.zones + 1] = { kind = "desolate", pos = npc.Position, r = big and 500 or 350, mult = big and 4 or 2, left = 1, t = 0 } end
    if big then takedown(player, npc) end
end

-- Knight's Vow: your familiars are the ones sworn to you
if ModCallbacks.MC_ENTITY_TAKE_DMG and X.addCallback then
    X.addCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, function(_, ent, amount, _, source)
        if not has(3109) or not source or ent:ToPlayer() or not ent:IsVulnerableEnemy() then return nil end
        local fam = EntityType.ENTITY_FAMILIAR
        if source.Type == fam or (source.Entity and source.Entity.SpawnerType == fam) then
            heal(getPlayer(), 0.12 * math.min(amount, ent.HitPoints) / hpUnit(), true)
        end
        return nil
    end, "knightsVow")
end

-- Actives (keys 1-6, or a click on the item) --------------------------------------------------------------------------
local function cleanse(player)
    for _, n in ipairs({ "FLAG_SLOW", "FLAG_FREEZE", "FLAG_CONFUSION", "FLAG_FEAR", "FLAG_CHARM", "FLAG_SHRINK", "FLAG_MIDAS_FREEZE",
                         "FLAG_POISON", "FLAG_BURN" }) do
        if EntityFlag[n] then player:ClearEntityFlags(EntityFlag[n]) end
    end
end
local function swing() SFX:Play(SoundEffect.SOUND_SWORD_SPIN or SoundEffect.SOUND_SHELLGAME, 0.8, 0, false, 1.0) end
local function chime() SFX:Play(SoundEffect.SOUND_POWERUP1 or SoundEffect.SOUND_SHELLGAME, 0.5, 0, false, 1.3) end
local USE = {}   -- name -> f(player, slot, item, i); false: not used (no cooldown)
function USE.potion(player, s, it, i)
    if H.hp >= maxHp(player) then   -- League: not at full health
        log("Health Potion: full health, not drunk")
        return false
    end
    L.potion = (L.potion or 0) + frames(15)
    s.stacks = s.stacks - 1
    if s.stacks <= 0 then table.remove(L.inv, i) end
    local gulp = SoundEffect.SOUND_VAMP_GULP or SoundEffect.SOUND_POWERUP1
    if gulp then SFX:Play(gulp, 0.7, 0, false, 1.1) end
    log("Health Potion: drank one,", s.stacks, "left |", math.floor(L.potion / FPS), "s of healing queued")
end
function USE.crescent(player, s, it)
    for _, e in ipairs(enemiesNear(player.Position, lu(450))) do
        local d = proc(player, e, it.crescent * ad(player) / DPL, "physical")
        if it.vamp then lifeSteal(player, d) end
    end
    swing()
    ring({ follow = player, r = 450, col = { 1.0, 0.75, 0.3 }, left = frames(0.3) })
end
function USE.wraith() L.wraith = frames(rng(6, 4)) end
function USE.inspire() L.t.inspire = frames(4); chime() end
function USE.actualize() L.t.actualize = frames(8); chime() end
function USE.titanic() L.t.titanic = frames(10); swing(); if T.resetAttack then T.resetAttack() end end
function USE.cleanse(player) cleanse(player); chime() end
function USE.mercurial(player) cleanse(player); L.t.quicksilver = frames(2); chime() end
function USE.purify(player) cleanse(player); heal(player, byLevel(100, 250)); chime() end
function USE.devotion() shield(from9(290, 7), 2.5, 0); chime() end
function USE.stasis(player, s)
    L.stasis = frames(2.5)
    S.moveTarget, S.attackTarget, S.path, S.swing, S.attackMove = nil, nil, nil, nil, nil
    ring({ follow = player, r = 110, col = { 1.0, 0.82, 0.25 }, left = frames(2.5) })
    chime()
    if s.id == 2420 then s.id = 2421 end
end
function USE.humility(player)
    for _, e in ipairs(near(player.Position, 500)) do T.slow(e, 0.7, 2) end
    ring({ follow = player, r = 500, col = { 0.9, 0.85, 0.5 }, left = frames(0.4) })
    swing()
end
function USE.shockwave(player)
    local n = 0
    for _, e in ipairs(near(player.Position, 450)) do
        if L.big(e) then n = n + 1 end
        proc(player, e, 0.8 * ad(player) / DPL, "physical")
        if validTarget(e) then T.slow(e, 0.35, 3) end
    end
    if n > 0 then L.stride = 0.35 * n; L.t.stride = frames(3) end
    ring({ follow = player, r = 450, col = { 0.7, 0.85, 1.0 }, left = frames(0.3) })
    swing()
end
function USE.bolt(player)
    local e = T.targetAt(player, T.mouse(), 700)
    if not e then return false end
    proc(player, e, byLevel(175, 253) + 0.3 * apNow(), "magic")
    if validTarget(e) then T.slow(e, 0.25, 1.5); tint(e, 0.6, 0.8, 1.6, 12) end
    SFX:Play(SoundEffect.SOUND_REDLIGHTNING_ZAP or SoundEffect.SOUND_LASERRING_WEAK or SoundEffect.SOUND_SHELLGAME, 0.7, 0, false, 1.0)
end
function USE.rocket(player)
    local d = T.mouse() - player.Position
    local dir = d:Length() > 1 and d:Normalized() or Vector(0, 1)
    L.dash = { v = dir * (lu(275) / 6), left = 6 }
    S.moveTarget, S.path, S.swing = nil, nil, nil
    for _, e in ipairs(near(player.Position, 1000)) do
        local rel = e.Position - player.Position
        if rel:Length() < 30 or rel:Dot(dir) / rel:Length() > 0.85 then proc(player, e, 135 + 0.15 * apNow(), "magic") end
    end
    SFX:Play(SoundEffect.SOUND_ROCKET_LAUNCH or SoundEffect.SOUND_SHELLGAME, 0.6, 0, false, 1.2)
end
function USE.redemption()
    local pos = T.mouse()
    L.zones[#L.zones + 1] = { kind = "redemption", pos = pos, r = 550, wait = frames(2.5), left = 1, t = 0 }
    ring({ pos = pos, r = 550, col = { 1.0, 0.9, 0.5 }, left = frames(2.5) })
    chime()
end
function L.useActive(player, i)
    local s = L.inv[i]
    if not s or on(L.stasis) then return end
    local it = ITEMS[s.id]
    if not it.active or on(s.cd) then return end
    if USE[it.active](player, s, it, i) == false then return end
    if it.cd then s.cd = frames(it.cd) end
    log("used", it.name)
    LI.changed = true
end

-- Per frame ----------------------------------------------------------------------------------------------------------
local function tickTargets(tab)   -- per-enemy countdowns: hash -> frames, or { left = frames }
    for h, v in pairs(tab) do
        if type(v) == "table" then v.left = v.left - 1; if v.left <= 0 then tab[h] = nil end
        elseif v <= 1 then tab[h] = nil else tab[h] = v - 1 end
    end
end
local function tickBurns(player)
    local blazing = 0
    local ap = next(L.burns) and apNow() or 0
    for h, b in pairs(L.burns) do
        local e = b.e
        if not e:Exists() or not validTarget(e) then L.burns[h] = nil
        else
            local ch = isChampion(e)
            b.t = b.t + 1
            local tick, any = b.t % frames(0.5) == 0, false
            for _, name in ipairs({ "blaze", "inflame", "torment" }) do
                if on(b[name]) then
                    any = true
                    if tick and validTarget(e) then
                        local dps
                        if name == "blaze" then dps = (ch and 20 or 40) + 0.02 * ap
                        elseif name == "inflame" then dps = ch and 5 or 20
                        else
                            dps = 0.02 * S.pctHp(e, e.MaxHitPoints) / hpUnit()
                            if not ch then dps = math.min(40, dps) end
                        end
                        proc(player, e, dps * 0.5, "magic", "dot")
                        if name == "blaze" then tint(e, 0.75, 0.55, 1.5) else tint(e, 1.6, 0.75, 0.4) end
                    end
                    b[name] = b[name] - 1
                    if name == "blaze" and L.big(e) then blazing = blazing + 1 end
                end
            end
            if not any then L.burns[h] = nil end
        end
    end
    L.blazing = blazing
end
local function tickZones(player)
    for i = #L.zones, 1, -1 do
        local z = L.zones[i]
        if on(z.wait) then z.wait = z.wait - 1
        else
            z.t = z.t + 1
            if z.kind == "fog" then
                local tick = z.t % frames(0.25) == 0
                for _, e in ipairs(near(z.pos, z.r)) do
                    L.fog[hash(e)] = 3
                    -- one enemy standing in several clouds burns once
                    if tick and (L.last["fog" .. hash(e)] or -1e9) + frames(0.25) <= now() then
                        L.last["fog" .. hash(e)] = now()
                        proc(player, e, 0.25 * (60 + 0.05 * apNow()), "magic", "dot")
                    end
                end
            elseif z.kind == "frost" then
                for _, e in ipairs(near(z.pos, z.r)) do slow(e, rng(0.25, 0.125), 0.2) end
            elseif z.kind == "desolate" then
                for _, e in ipairs(near(z.pos, z.r)) do proc(player, e, z.mult * (15 + 0.01 * bonusHp(player)), "magic") end
            elseif z.kind == "redemption" then
                if player.Position:Distance(z.pos) <= lu(z.r) then heal(player, byLevel(150, 350)) end
                for _, e in ipairs(near(z.pos, z.r)) do proc(player, e, 0.1 * S.pctHp(e, e.MaxHitPoints) / hpUnit(), "true") end
            end
            z.left = z.left - 1
            if z.left <= 0 then table.remove(L.zones, i) end
        end
    end
    for i = #L.squalls, 1, -1 do   -- Stormsurge
        local q = L.squalls[i]
        local alive = q.e:Exists() and validTarget(q.e)
        if alive then q.pos = q.e.Position end
        q.left = q.left - 1
        if q.left <= 0 or not alive then
            table.remove(L.squalls, i)
            local dmg = 125 + 0.1 * apNow()
            if alive then proc(player, q.e, dmg, "magic")
            else for _, e in ipairs(near(q.pos, 450)) do proc(player, e, dmg, "magic") end end
        end
    end
end
local function tickAuras(player)
    local fighting = A.combat > 0
    if fighting then L.combatT = L.combatT + 1 else L.combatT, L.t.maw = 0, nil end
    if on(L.immolate) then   -- Bami's Cinder, Sunfire Aegis, Hollow Radiance
        L.immolate = L.immolate - 1
        local dps = has(3068) and 20 + 0.015 * bonusHp(player) or (has(6664) and 15 + 0.01 * bonusHp(player)) or (has(6660) and 15) or nil
        if dps and now() % FPS == 0 then
            local list = near(player.Position, 300)
            for _, e in ipairs(list) do proc(player, e, dps, "magic", "dot"); tint(e, 1.6, 0.8, 0.4, 10) end
            if #list > 0 then ring({ follow = player, r = 300, col = { 1.0, 0.5, 0.15 }, left = frames(0.5) }) end
        end
    end
    if has(2502) and fighting and ready(2502) then   -- Unending Despair
        local list, dealt = near(player.Position, 650), 0
        if #list > 0 then
            startCd(2502, 4)
            for _, e in ipairs(list) do dealt = dealt + proc(player, e, 0.03 * bonusHp(player), "magic") end
            heal(player, 2.5 * dealt, true)
            ring({ follow = player, r = 650, col = { 0.4, 0.9, 0.5 }, left = frames(0.4) })
        end
    end
    if has(3110) and now() % 6 == 0 then for _, e in ipairs(near(player.Position, 700)) do slow(e, 0.2, 0.4) end end
    if on(L.t.tempestReady) and #near(player.Position, 350) > 0 then L.t.tempestReady, L.t.tempest = 0, frames(5) end
    if on(L.t.tempest) and now() % 15 == 0 then
        for _, e in ipairs(near(player.Position, 350)) do proc(player, e, 15, "magic", "dot"); if validTarget(e) then slow(e, 0.3, 0.7) end end
        ring({ follow = player, r = 350, col = { 0.6, 0.85, 1.0 }, left = 15 })
    end
    if has(3084) then
        local close = {}
        for _, e in ipairs(near(player.Position, 700)) do if L.big(e) then local h = hash(e); close[h] = (L.nearT[h] or 0) + 1 end end
        L.nearT = close
    end
end
local function tickHealing(player)
    -- Health Potion: 4 health every 0.5 s for 15 s; a second potion's 15 s start when the first's end
    if on(L.potion) then
        L.potion = L.potion - 1
        if L.potion % frames(0.5) == 0 then heal(player, 4, true) end
    end
    if L.bleed then   -- Death's Dance (never the killing blow: Isaac's death runs from a real hit)
        for i = #L.bleed, 1, -1 do
            local b = L.bleed[i]
            H.hp = math.max(math.min(1, H.hp), H.hp - b.per)
            b.left = b.left - 1
            if b.left <= 0 then table.remove(L.bleed, i) end
        end
    end
    for _, name in ipairs({ "ddHeal", "harness", "focus" }) do
        local h = L[name]
        if h then
            h.left = h.left - 1
            heal(player, h.per, true)
            if h.left <= 0 then L[name] = nil end
        end
    end
    local flat = LI.stat("hpRegenFlat")   -- Doran's Shield, health per second
    if flat > 0 then heal(player, flat / FPS, true) end
    if has(1056) then
        local n = on(L.t.drain) and 2 or 1
        if L.usesMana() then restoreMana(n / FPS) else heal(player, 0.45 * n / FPS, true) end
    end
    if has(2530) and A.combat > 0 then heal(player, 0.008 * maxMana() / FPS, true) end
    if has(3083) and bonusHp(player) >= 2000 and now() - (L.lastHurt or -9999) > frames(8) then   -- Warmog's Heart
        heal(player, maxHp(player) * 0.03 / FPS, true)
    end
    if has(3802) or has(3803) or has(6657) then   -- levelling up with Lost Chapter
        if L.lvl and A.level > L.lvl and has(3802) then L.t.enlighten = frames(3) end
    end
    L.lvl = A.level
    if on(L.t.enlighten) then restoreMana(0.2 * maxMana() / frames(3)) end
    -- shields running out
    for i = #L.sh, 1, -1 do
        local s = L.sh[i]
        s.left = s.left - 1
        local gone = 0
        if s.hold > 0 then s.hold = s.hold - 1 elseif s.drop then gone = math.min(s.amount, s.drop) end
        if s.left <= 0 then gone = s.amount end
        s.amount = s.amount - gone
        H.shield = math.max(0, H.shield - gone)
        if s.left <= 0 or s.amount <= 0 then table.remove(L.sh, i) end
    end
    L.ichor = math.min(L.ichor or 0, H.shield)
    if on(L.mshieldLeft) then
        L.mshieldLeft = L.mshieldLeft - 1
        if L.mshieldLeft == 0 then L.mshield = 0 end
    elseif has(2504) then   -- Kaenic Rookern
        if now() - (L.lastMagic or -1e9) > frames(15) then L.mshield = 0.15 * maxHp(player) end
    else L.mshield = 0 end
end
local function tickGrowth(player)
    if has(6657) and L.P.roa < 10 then   -- Rod of Ages
        L.P.roaT = L.P.roaT + 1
        if L.P.roaT >= frames(60) then
            local before = LI.itemHp()
            L.P.roaT, L.P.roa = 0, L.P.roa + 1
            L.gainedHp(before)
            log("Rod of Ages:", L.P.roa, "of 10")
            if L.P.roa == 10 and A.level < 18 then X.gainXp(player, X.xpToNext(A.level) - A.xp) end
        end
    end
    local _, t = tearSlot()
    if t then L.mf = math.min(t[2], L.mf + 1 / frames(8)) else L.mf = 0 end
    if has(3865) or has(3866) then L.atlasN = math.min(3, L.atlasN + 1 / frames(20)) end
    if not game:GetRoom():IsClear() then
        local gp10 = has(3865) and 3 or ((has(3866) or has(3867)) and 5) or 0
        if gp10 > 0 then L.fightGold = L.fightGold + gp10 / 10 / FPS; L.atlasEarned(gp10 / 10 / FPS) end
    end
    -- Energized: a charge per 24 units moved
    if has(3087) or has(3094) or has(3095) or has(6699) then
        local d = L.lastPos and player.Position:Distance(L.lastPos) or 0
        if d < 40 then L.energy = math.min(100, L.energy + d / lu(24)) end   -- more is a teleport or a new room
    end
    L.lastPos = player.Position
end
-- the effects' part of LI.update; returns the flat and percent move speed they add
function L.tick(player)
    for _, s in ipairs(L.inv) do if on(s.cd) then s.cd = s.cd - 1 end end
    for id, v in pairs(L.cd) do if v > 0 then L.cd[id] = v - 1 end end
    for name, v in pairs(L.t) do if v > 0 then L.t[name] = v - 1 end end
    if on(L.lifeCd) then L.lifeCd = L.lifeCd - 1 end
    if on(L.sbCd) then L.sbCd = L.sbCd - 1 end
    if on(L.spellblade) then L.spellblade = L.spellblade - 1 end
    local cds = { L.abilityCds() }
    L.prevCds = L.prevCds or cds
    for i = 1, 4 do
        if (cds[i] or 0) > (L.prevCds[i] or 0) + 1 then
            if i == 4 then L.ultTotal = cds[4] end
            onCast(player, i)
        end
    end
    L.prevCds = cds
    if on(L.stasis) then
        L.stasis = L.stasis - 1
        S.moveTarget, S.attackTarget, S.path, S.attackMove = nil, nil, nil, nil
        player.Velocity = Vector(0, 0)
    elseif L.dash then
        player.Velocity = L.dash.v
        L.dash.left = L.dash.left - 1
        if L.dash.left <= 0 then L.dash = nil end
    end
    if #L.inv > 0 or on(L.potion) then
        for _, tab in ipairs({ L.carve, L.decay, L.vuln, L.reveal, L.heartCd, L.lightCd, L.fog }) do tickTargets(tab) end
        for h, w in pairs(L.wounds) do   -- Grievous Wounds: healing since last frame counts 60%
            w.left = w.left - 1
            if w.left <= 0 or not w.e:Exists() then L.wounds[h] = nil
            else
                if w.e.HitPoints > w.hp then w.e.HitPoints = w.hp + 0.6 * (w.e.HitPoints - w.hp) end
                w.hp = w.e.HitPoints
            end
        end
        tickBurns(player)
        tickZones(player)
        tickAuras(player)
        tickHealing(player)
        tickGrowth(player)
    end
    if has(3179) and A.combat <= frames(4) then L.t.umbral = frames(4) end
    -- move speed
    local flat, pct, t = 0, 0, L.t
    if L.msBuff then flat = L.msBuff.flat; L.msBuff.left = L.msBuff.left - 1; if L.msBuff.left <= 0 then L.msBuff = nil end end
    if has(3142) and A.combat <= frames(2) then flat = flat + rng(20, 10) end   -- Haunt: 3 s after the last fight
    if on(L.wraith) then L.wraith = L.wraith - 1; pct = pct + rng(0.20, 0.15) end
    if has(3742) then   -- Shipwrecker: 100 stacks over 4 s of moving = 20 move speed
        local step = 100 / frames(4)
        L.momentum = math.max(0, math.min(100, (L.momentum or 0) + (player.Velocity:Length() > 0.5 and step or -step)))
        flat = flat + 20 * L.momentum / 100
    end
    if on(t.spelldance) then flat = flat + 20 end
    if on(t.fanfare) then flat = flat + 20 end
    if on(t.overdrive) then pct = pct + rng(0.2, 0.1) end
    if on(t.inspire) then pct = pct + 0.3 end
    if on(t.quicksilver) then pct = pct + 0.5 end
    if on(t.bolt) then pct = pct + 0.45 end
    if on(t.harness) then pct = pct + 0.1 end
    if on(t.stride) then pct = pct + math.floor(20 * L.stride * t.stride / frames(3) + 0.5) / 20 end
    if on(t.steadfast) and L.steadfast >= 8 then pct = pct + 0.06 end
    if has(3041) and (L.glory or 0) >= 10 then pct = pct + 0.1 end
    -- attack damage that follows health and mana
    local sig = math.floor(LI.bonusAd() + 0.5) + math.floor(100 * LI.adMult(player) + 0.5) / 1000
    if sig ~= L.adSig then L.adSig = sig; LI.changed = true end
    return flat, pct
end
function LI.frozen() return on(L.stasis) end
function LI.dashing() return L.dash ~= nil end

-- The item bar: what an item counts, and its cooldown
function L.counter(s)
    local id, p = s.id, L.P
    if ITEMS[id].stack then return s.stacks or 0 end
    if id == 3041 or id == 1082 then return math.min(L.glory or 0, id == 3041 and 25 or 10) end
    if id == 3008 then return L.slay or 0 end
    if TEAR[id] then return math.floor(p.mana) end
    if id == 3084 then return math.floor(p.heart) end
    if id == 6657 then return p.roa end
    if id == 1083 then return p.cull end
    if id == 3865 or id == 3866 then return math.floor(p.atlas) end
    if id == 3032 then return math.floor(p.yuntal) end
    if id == 6620 then return math.floor(L.soul) end
    if id == 2503 then return L.blazing or 0 end
    if id == 3087 or id == 3094 or id == 3095 or id == 6699 then return math.floor(L.energy) end
    if id == 3124 then return on(L.t.rage) and L.rage or 0 end
    if id == 3161 then return on(L.t.shojin) and L.shojin or 0 end
    return 0
end
function L.slotCd(s)   -- seconds left, of how many
    if on(s.cd) then return s.cd / FPS, ITEMS[s.id].cd or 1 end
    if on(L.cd[s.id]) then return L.cd[s.id] / FPS, L.cdMax[s.id] or 1 end
    return 0, 1
end
function L.drawRings(native, player, scale)
    for i = #L.rings, 1, -1 do
        local r = L.rings[i]
        r.left = r.left - 0.5   -- drawn 60 times a second
        if r.left <= 0 then table.remove(L.rings, i)
        else
            local pos = r.follow and r.follow.Position or r.pos
            local p = Isaac.WorldToScreen(pos)
            native.ground("circle", p.X, p.Y, 0, 1, lu(r.r) * scale(pos), 3, r.col[1], r.col[2], r.col[3], 0.8 * math.min(1, 0.3 + r.left / r.total))
        end
    end
end

-- Fresh buys and saves -----------------------------------------------------------------------------------------------
-- a new copy starts from nothing (League: selling loses the stacks). Tear upgrades keep their mana.
function L.freshStacks(id, hadTear)
    local p = L.P
    if TEAR[id] and not hadTear then p.mana = 0 end
    if id == 3084 then p.heart = 0 elseif id == 6657 then p.roa, p.roaT = 0, 0 elseif id == 1083 then p.cull = 0
    elseif id == 3865 then p.atlas = 0 elseif id == 3032 then p.yuntal = 0 end
end
function L.hasTear() return tearSlot() ~= nil end
L.resetEffects()
log("league_effects.lua loaded")
