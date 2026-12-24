-- One item at a time against dummies that don't die (see scripts/item_test.py). League damage throughout.
RESULT = { n = 0, fails = {}, seen = {} }
local R, L, LI_, T, H, A = RESULT, X.L, X.LI, X.T, X.H, X.A
local unit = X.DMG_PER_LEAGUE * X.C.damageScale   -- Isaac HP per League HP
local melee = CHAMP_NAME == "garen"
local mage = CHAMP_NAME == "annie"
local FPS = X.FPS
local boss, small, far     -- a boss, an ordinary enemy next to it, one further off
local current
local arm, mr
local extra = {}

local function frame(n)
    for _ = 1, n or 1 do
        MOCK.frame = MOCK.frame + 1
        MOCK.fire(ModCallbacks.MC_POST_UPDATE)
        MOCK.fire(ModCallbacks.MC_POST_PEFFECT_UPDATE, PLAYER)
        local deaths = MOCK.deaths
        MOCK.deaths = {}
        for _, npc in ipairs(deaths) do MOCK.fire(ModCallbacks.MC_POST_NPC_DEATH, npc); npc.removed = true end
        MOCK.render = MOCK.render + 1
        MOCK.fire(ModCallbacks.MC_POST_RENDER)
    end
end
local function give(...)
    for _, e in ipairs({ boss, small, far }) do if e then e.removed, e.dead = true, true end end
    for _, e in ipairs(extra) do e.removed, e.dead = true, true end
    extra = {}
    arm, mr = 30 + 4.6 * (A.level - 1), 32 + 1.55 * (A.level - 1)   -- what an enemy is taken to wear
    X.kit().noAutoAcquire = function() return true end   -- only the attacks the checks make
    PLAYER.Position, PLAYER.Velocity = Vector(320, 280), Vector(0, 0)
    MOCK.fire(ModCallbacks.MC_POST_NEW_ROOM)
    L.inv = {}
    L.resetEffects()
    L.glory, L.slay, L.gold = 0, 0, 100000
    A.combat, H.shield, H.dead, X.S.attackTarget, X.S.swing = 0, 0, false, nil, nil
    LI_.changed = true
    for _, id in ipairs({ ... }) do L.buy(id, true); R.seen[id] = true end
    current = table.concat({ ... }, "+") .. " " .. X.ITEMS[(...)].name
    frame(2)
    H.hp = X.maxHp(PLAYER)
    MOCK.mousePos = Vector(350, 280)
    boss = MOCK.spawnEnemy(Vector(355, 280), 1e6, true)
    small = MOCK.spawnEnemy(Vector(365, 290), 1e5)
    far = MOCK.spawnEnemy(Vector(380, 280), 1e5)
end
local function check(what, got, want, tol)
    R.n = R.n + 1
    local ok
    if type(want) == "number" then ok = type(got) == "number" and math.abs(got - want) <= (tol or math.max(0.02, math.abs(want) * 0.002))
    else ok = got == want end
    if not ok then R.fails[#R.fails + 1] = string.format("%s: %s is %s, League says %s", current, what, tostring(got), tostring(want)) end
end
local function lost(e, f)   -- League damage e takes while f runs
    local before = e.HitPoints
    f()
    return (before - e.HitPoints) / unit
end
local function spell(e, dmg, kind) L.castN = L.castN + 1; T.damage(PLAYER, e, dmg or 100, kind or "magic") end
local function attack(e, dmg)   -- an attack that lands for dmg, after its on-hit effects
    local d = LI_.autoDamage(PLAYER, e, (dmg or 0.001) * X.DMG_PER_LEAGUE)
    A.K.autoCrit = false   -- Ashe's own crit rule stays out of it
    LI_.onAutoHit(PLAYER, e, T.damage(PLAYER, e, d / X.DMG_PER_LEAGUE, "physical", false))
end
local function hurt(half, flags, src) return PLAYER:TakeDamage(half or 1, flags or 0, EntityRef(src or boss), 30) end
local function rng(a, b) return melee and a or b end
local function wait(sec) for _ = 1, math.floor(sec * FPS + 0.5) do X.S.attackTarget = nil; frame(1) end end
local function use(id) for i, s in ipairs(L.inv) do if s.id == id then L.useActive(PLAYER, i) end end end
local function cast(i)   -- what LI.update sees when a key's cooldown starts
    local cds = { L.abilityCds() }
    cds[i] = 0
    L.prevCds = cds
    A.K.s[({ "Q", "W", "E", "R" })[i]].cd = 300
    L.tick(PLAYER)
end
local AP = function() return T.ap(PLAYER) end
local AD = function() return X.ad(PLAYER) / X.DMG_PER_LEAGUE end
local baseAd = function() return L.baseAd() end
local bonusAd = function() return L.bonusAdNow(PLAYER) end
local maxHp = function() return X.maxHp(PLAYER) end
local bonusHp = function() local b = X.BASE[CHAMP_NAME]; return maxHp() - b.hp - b.hpLvl * (A.level - 1) end
local ownCrit = function() return CHAMP_NAME == "ashe" and 1 + (1 + LI_.stat("critDmg")) * LI_.stat("crit") or 1 end   -- her attacks' own crit bonus
local maxMana = function() return T.maxMana() end

MOCK.fire(ModCallbacks.MC_POST_NEW_ROOM)
MOCK.fire(ModCallbacks.MC_POST_GAME_STARTED, false)
MOCK.roomClear = false
frame(60)
math.randomseed(7)

-- Ability power reaches the kits
give(1052); check("ability power", AP(), 20)
give(3089); check("ability power", AP(), 169)
give(1038); check("ability power from AD items", AP(), 0); check("bonus attack damage", bonusAd(), 40)

-- Burns
give(2503)
check("burn on a boss", lost(boss, function() spell(boss); wait(3.2) end) - 100, 3 * (20 + 0.02 * 80), 1)
give(2503)
check("burn on an ordinary enemy", lost(small, function() spell(small); wait(3.2) end) - 100, 3 * (40 + 0.02 * 80), 1)
give(2503); spell(boss); wait(0.3); check("Blackfire's ability power", AP(), 80 * 1.04)
spell(small); wait(0.2); check("Blackfire counts big enemies", AP() > 80 * 1.04, small.MaxHitPoints > 0)
wait(3.5); check("ability power after the burn", AP(), 80)
give(2503)   -- a second cast refreshes the burn, it doesn't stack
check("refreshed burn", lost(boss, function() spell(boss); wait(1.5); spell(boss); wait(3.2) end) - 200, 4.5 * 21.6 , 11)
give(2508); check("burn", lost(boss, function() spell(boss); wait(3.2) end) - 100, 15, 0.1)
give(2508); check("burn on an ordinary enemy", lost(small, function() spell(small); wait(3.2) end) - 100, 60, 0.1)
give(2508); check("attacks don't burn", lost(boss, function() attack(boss); wait(3.2) end), 0, 0.1)
give(6653)
check("burn on a boss (3500 health cap)", lost(boss, function() spell(boss, 1); wait(3.2) end) - 1, 3 * 70, 12)
give(6653); check("burn cap", lost(small, function() spell(small, 1); wait(3.2) end) - 1, 120, 7)
L.combatT = 3 * FPS; check("Suffering", LI_.amp(PLAYER, boss, "magic", "ability"), 1.06)
give(2503, 2508); check("two burns together", lost(boss, function() spell(boss); wait(3.2) end) - 100, 3 * (20 + 0.02 * 110) + 15, 1.5)

-- On-hit effects
local function onhit(id, want, tol) give(id); check("on-hit damage", lost(boss, function() attack(boss) end), want(), tol) end
onhit(1043, function() return 15 end)
onhit(3091, function() return 45 end)
onhit(3115, function() return 15 + 0.15 * AP() end)
onhit(3302, function() return 30 + 0.1 * bonusAd() + 0.1 * AP() end)
onhit(3124, function() return 30 end)
onhit(3748, function() return 0.01 * maxHp() * rng(1, 0.5) end)
onhit(3153, function() return rng(0.09, 0.06) * 3500 end, 1)
give(3153); check("cap on ordinary enemies", lost(small, function() attack(small) end), 100)
attack(small); attack(small); check("Clawing Shadows slows", (small.status or {}).AddSlowing or 0, 1)
for _, id in ipairs({ 1054, 1056, 1120, 3070 }) do
    give(id); check("Helping Hand", lost(small, function() attack(small) end), 5); check("not on bosses", lost(boss, function() attack(boss) end), 0, 0.1)
end
give(1083); H.hp = 100; attack(boss); check("healed on-hit", H.hp, 103, 0.2)
local g0 = L.gold; L.P.cull = 98; L.kill(small); check("gold per kill", L.gold - g0, 1); L.kill(small); check("the 100th kill", L.gold - g0, 352)

-- Stacks
give(3124); for _ = 1, 4 do attack(boss) end
check("Rageblade attack speed", LI_.stat("as"), 0.25 + 0.32)
check("every third attack twice", lost(boss, function() attack(boss); attack(boss); attack(boss) end), 120)
wait(4.2); check("Rageblade runs out", LI_.stat("as"), 0.25)
give(6672); attack(boss); attack(boss)
check("Kraken's third attack", lost(boss, function() attack(boss) end), (150 + 5 * math.max(0, A.level - 8)) * rng(1, 0.8), 0.5)
give(3181); for _ = 1, 4 do attack(boss) end
check("Hullbreaker's fifth attack", lost(boss, function() attack(boss) end), (1.2 * baseAd() + 0.05 * maxHp()) * rng(1, 0.7))
give(3032); for _ = 1, 10 do attack(boss) end; check("Yun Tal crit", LI_.stat("crit"), 0.10 * rng(0.4, 0.2)); check("Flurry", LI_.stat("as"), 0.75)
give(3071); for _ = 1, 7 do attack(boss) end
check("Carve, 5 stacks", LI_.amp(PLAYER, boss, "physical", "auto"), (100 + arm) / (100 + arm * 0.7))
check("Fervor", L.msBuff.flat, rng(20, 10)); wait(6.2); check("Carve runs out", LI_.amp(PLAYER, boss, "physical", "auto"), 1)
give(8010); for _ = 1, 6 do spell(boss); wait(0.4) end
check("Vile Decay, 4 stacks", LI_.amp(PLAYER, boss, "magic", "ability"), (100 + mr) / (100 + mr * 0.7))
give(3161); for _ = 1, 6 do spell(boss, 1) end; check("Focused Will", LI_.amp(PLAYER, boss, "magic", "ability"), 1 + 4 * rng(0.03, 0.015))
check("basic ability haste", LI_.haste("Q") - LI_.haste("R"), 0.25)
give(3302); for _ = 1, 8 do attack(boss) end
check("Terminus armor", LI_.stat("armor"), 3 * (6 + (A.level >= 11 and 1 or 0) + (A.level >= 14 and 1 or 0)))
check("Terminus penetration", LI_.amp(PLAYER, boss, "magic", "ability"), (100 + mr) / (100 + mr * 0.7))
give(1082); L.kill(boss); check("Glory", AP(), 15 + 8); LI_.onPlayerDeath(); check("Glory after dying", AP(), 15)
give(3041); for _ = 1, 9 do L.bossTakedown = nil; L.kill(boss) end; check("Glory", AP(), 20 + 125)
give(3008); L.bossTakedown = nil; L.kill(boss); check("omnivamp", LI_.stat("omni"), 0.046)
H.hp = 100; T.damage(PLAYER, boss, 1000, "magic"); check("omnivamp heals", H.hp, 146, 0.5)
give(3084); wait(3.1); local hp0 = maxHp()
check("Heartsteel's hit", lost(boss, function() attack(boss) end), 70 + 0.06 * hp0, 0.5); check("health gained", maxHp() - hp0, 0.1 * (70 + 0.06 * hp0), 0.2)
check("once per 30 s", lost(boss, function() attack(boss) end), 0, 0.1)
give(6657); wait(61); check("Rod of Ages after a minute", LI_.stat("ap"), 48); check("its health", LI_.stat("hp"), 360)
local lv = A.level; wait(560); check("Rod of Ages is full", LI_.stat("ap"), 75); check("and gives a level", A.level, math.min(18, lv + 1))

-- Spellblade
for id, want in pairs({ [3057] = function() return baseAd() end, [3078] = function() return 2 * baseAd() end, [6662] = function() return 1.5 * baseAd() end,
        [3508] = function() return 1.25 * baseAd() + 12.5 end, [3100] = function() return 0.75 * baseAd() + 0.45 * AP() end,
        [2510] = function() return 0.75 * baseAd() + 0.1 * AP() end }) do
    give(id); cast(1); A.K.s.Q.cd = 0
    local real = math.random; math.random = function(...) if select("#", ...) == 0 then return 0.999 end return real(...) end
    check("Spellblade", lost(boss, function() attack(boss) end), want())
    check("Spellblade only once", lost(boss, function() attack(boss) end), 0, 0.1)
    math.random = real
end
give(3742); PLAYER.Velocity = Vector(3, 0); L.momentum = 100; check("Shipwrecker", lost(boss, function() attack(boss) end), baseAd() + 40)

-- Energized
local function zap(id) give(id); L.energy = 100; return lost(boss, function() attack(boss) end) end
check("Rapid Firecannon", zap(3094), 40); check("Stormrazor", zap(3095) >= 100, true); check("Statikk Shiv", zap(3087), 60)
give(3087); L.energy = 100; check("Statikk bounces", lost(small, function() attack(boss) end), 90)
check("charge spent", L.energy, 0); attack(boss); check("charge per attack", L.energy, 15)
give(6699); L.energy = 100
local leth = (100 + arm) / (100 + math.max(0, arm - 10 - rng(15, 12)))
check("Voltaic Cyclosword", lost(boss, function() attack(boss) end), rng(0.08, 0.06) * 3500 * leth, 2); check("lethality", LI_.stat("leth"), 10 + rng(15, 12))
give(3094); L.energy = 100; check("range", LI_.bonusRange(550), 150)

-- Cleaves and bolts
for _, id in ipairs({ 3077, 3074, 6698, 6631 }) do give(id); local pen = LI_.amp(PLAYER, small, "physical", "item"); check("Cleave", lost(small, function() attack(boss) end), rng(0.4, 0.2) * AD() * pen) end
give(3748); check("Titanic's cone", lost(far, function() attack(boss) end), 0.03 * maxHp() * rng(1, 0.5))
use(3748); check("Titanic Crescent", lost(boss, function() attack(boss) end), 0.04 * maxHp() * rng(1, 0.5))
give(3085, 1043); local realr = math.random; math.random = function(...) if select("#", ...) == 0 then return 0.999 end return realr(...) end
check("Runaan's bolt with on-hits", lost(small, function() attack(boss) end), melee and 0 or 0.6 * AD() + 15); math.random = realr

-- Ability procs
give(6655); check("Luden's Echo", lost(boss, function() spell(boss) end) - 100, (75 + 5) * 1.6); check("cooldown", lost(boss, function() spell(boss) end), 100)
give(3145); check("Revved", lost(boss, function() spell(boss) end), 165); give(3144); check("Bullseye", lost(boss, function() spell(boss) end), 140)
give(3118); LI_.key = nil; L.t.ult = 60; local pen10 = (100 + mr) / (100 + mr - 10)
check("Hatefog", lost(boss, function() spell(boss); L.t.ult = 0; wait(3.2) end) - 100, 3 * (60 + 0.05 * 90) * pen10, 22)
check("ultimate haste", LI_.haste("R") - LI_.haste("Q"), 0.2)
give(4646); small.HitPoints, small.MaxHitPoints = 400 * unit, 400 * unit; check("Squall", lost(small, function() spell(small, 110); wait(2.2) end) - 110 * (LI_.amp(PLAYER, small, "magic", "ability")), (125 + 9) * LI_.amp(PLAYER, small, "magic", "item"), 1)
give(6692); spell(boss, 1); check("Eclipse", lost(boss, function() attack(boss) end), rng(0.08, 0.05) * 3500, 1); check("Eclipse's shield", H.shield, (150 + 0.4 * bonusAd()) * rng(1, 0.5), 1); wait(2.2); check("shield gone", H.shield, 0)
give(3116); spell(boss); check("Rylai's slow", (boss.status or {}).AddSlowing, 1)
give(6694); spell(small, 1); check("no slow at full health", (small.status or {}).AddSlowing, nil); small.HitPoints = 1000; spell(small, 1); check("Serylda's slow", (small.status or {}).AddSlowing, 1)
give(4628); PLAYER.Position = Vector(80, 280); boss.Position = Vector(600, 280); spell(boss); check("Hypershot", LI_.amp(PLAYER, boss, "magic", "ability"), 1.1)
give(4645); boss.HitPoints = 3e5; check("Shadowflame", LI_.amp(PLAYER, boss, "magic", "dot"), 1.2 * (100 + mr) / (100 + mr - 15)); check("not on physical", LI_.amp(PLAYER, boss, "physical", "auto"), 1)
give(4629); spell(boss); local flat = L.tick(PLAYER); check("Spelldance", flat, 20)
give(8020); check("Unmake", LI_.amp(PLAYER, boss, "magic", "ability"), 1.12)
give(3036); check("Giant Slayer", LI_.amp(PLAYER, boss, "true", "auto"), 1.15)
give(3147); L.combatT = 10 * FPS; check("Madness", LI_.amp(PLAYER, boss, "magic", "ability"), 1.06)
give(4633); L.combatT = 10 * FPS; check("Void Corruption", LI_.amp(PLAYER, boss, "magic", "ability"), 1.08); check("Riftmaker omnivamp", LI_.stat("omni"), rng(0.1, 0.06)); check("Void Infusion", AP(), 70 + 0.02 * bonusHp())
give(2523); PLAYER.Position = boss.Position + Vector(-X.lu(500), 0); check("Magnification", LI_.amp(PLAYER, boss, "physical", "auto"), 1.1)
for id, kind in pairs({ [3033] = "physical", [3123] = "physical", [6609] = "physical", [3916] = "magic", [3165] = "magic" }) do
    give(id); boss.HitPoints = 5e5; spell(boss, 1, kind); wait(0.1); local h1 = boss.HitPoints; boss.HitPoints = h1 + 100; frame(1); check("Grievous Wounds", boss.HitPoints - h1, 60)
end
give(6676); small.HitPoints = 0.05 * small.MaxHitPoints; spell(small, 1); check("The Collector executes", small.dead, true)
give(6610); local crit = 1.75 * 0.8; H.hp = 1; local miss = maxHp() - 1
check("Sundered Sky", lost(boss, function() attack(boss, 100) end), 100 * crit); check("its heal", H.hp - 1, (0.9 * baseAd() + 0.04 * miss) * rng(1, 0.5), 0.5); check("once per target", lost(boss, function() attack(boss, 100) end), 100)
give(3179); wait(0.2); check("Nightstalker", lost(boss, function() attack(boss) end), 50 + 27, 0.1); check("only the first", lost(boss, function() attack(boss) end), 0, 0.1)
for id, v in pairs({ [3134] = 10, [3035] = false, [3135] = false, [3020] = 12 }) do
    give(id); local st = X.ITEMS[id].stats
    if st.leth then check("lethality", LI_.amp(PLAYER, boss, "physical", "auto"), (100 + arm) / (100 + math.max(0, arm - v)))
    elseif st.armorPen then check("armor penetration", LI_.amp(PLAYER, boss, "physical", "auto"), (100 + arm) / (100 + arm * (1 - st.armorPen)))
    elseif st.magicPenPct then check("magic penetration", LI_.amp(PLAYER, boss, "magic", "ability"), (100 + mr) / (100 + mr * (1 - st.magicPenPct)))
    else check("magic penetration", LI_.amp(PLAYER, boss, "magic", "ability"), (100 + mr) / (100 + mr - v)) end
end

-- Auras
give(6660); check("Immolate", lost(boss, function() spell(boss); wait(3) end) - 100, 45, 0.5)
give(3068); check("Immolate", lost(small, function() spell(boss); wait(3) end), 3 * (20 + 0.015 * bonusHp()), 0.5)
give(6664); check("Immolate", lost(small, function() spell(boss); wait(3) end), 3 * (15 + 0.01 * bonusHp()), 0.5)
L.bossTakedown = nil; check("Desolate", lost(small, function() L.immolate = 0; far.HitPoints = 1; extra[1] = MOCK.spawnEnemy(Vector(365, 285), 5); L.kill(extra[1]); frame(1) end), 2 * (15 + 0.01 * bonusHp()), 0.5)
give(2502); H.hp = 100; spell(boss, 1); local bh = bonusHp(); check("Anguish", lost(boss, function() frame(1) end), 0.03 * bh, 0.2); check("Anguish heals", H.hp - 100, 2.5 * 3 * 0.03 * bh, 1.5)
give(3050); L.t.tempestReady = 30; check("Frostfire Tempest", lost(boss, function() wait(5.2) end), 150, 16); check("slows", (boss.status or {}).AddSlowing >= 5, true)
give(3110); wait(0.5); check("Winter's Caress", (boss.status or {}).AddSlowing > 0, true)

-- Taking damage
local function took(...) local b = H.hp + H.shield + (L.mshield or 0); hurt(...); return b - H.hp - H.shield - (L.mshield or 0) end
give(2022); local plain, laser = took(1), took(1, DamageFlag.DAMAGE_LASER); local full = took(2)
give(3082); check("Rock Solid", took(1), nil == 1 and 0 or (function() local r = X.kit().res; local a = r[1] + r[2] * (A.level - 1); local d = plain * (100 + a) / (100 + a + 40); return d - math.min(15, 0.2 * d) end)(), 0.1)
give(3143); local r = X.kit().res; local a = r[1] + r[2] * (A.level - 1); check("critical hits", took(2), full * (100 + a) / (175 + a) * 0.7, 0.1)
give(3047); check("Plating", took(1), plain * (100 + a) / (125 + a) * 0.9, 0.1)
give(3075); check("Thorns", lost(boss, function() hurt(1) end), 20 + 7.5); give(3076); check("Thorns", lost(boss, function() hurt(1) end), 10)
for _, id in ipairs({ 3102, 3814, 4632 }) do
    give(id); check("spell shield", took(1, DamageFlag.DAMAGE_LASER), 0); wait(1); check("then on cooldown", took(1, DamageFlag.DAMAGE_LASER) > 0, true)
    wait(id == 4632 and 61 or 41); check("ready again", took(1, DamageFlag.DAMAGE_LASER), 0); wait(1); check("contact goes through", took(1) > 0, true)
end
give(2504); wait(15.2); check("Magebane", L.mshield, 0.15 * maxHp(), 0.5); local hp1 = H.hp; hurt(1, DamageFlag.DAMAGE_LASER); check("absorbs magic", H.hp, hp1)
give(3065); H.hp = 100; T.heal(PLAYER, 100); check("Boundless Vitality", H.hp, 225)
give(4401); for _ = 1, 8 do hurt(1, DamageFlag.DAMAGE_LASER); H.hp = maxHp() end; check("Steadfast", LI_.stat("mr"), 125)
give(6665); L.combatT = 5 * FPS; check("Voidborn Resilience", LI_.stat("armor"), 45 * 1.3)
give(6333); H.hp = maxHp(); local h2 = H.hp; hurt(1); local now_ = h2 - H.hp; A.combat = 0; check("Ignore Pain holds back a part", now_, plain * (100 + a) / (150 + a) * rng(0.7, 0.9), 0.2)
check("Ignore Pain's bleed", L.bleed[1].per * L.bleed[1].left, plain * (100 + a) / (150 + a) * rng(0.3, 0.1), 0.2)
spell(small, 1); small.champion = true; L.kill(small); check("Defy cleanses", L.bleed, nil); H.hp = 100; local ba = bonusAd(); wait(2.1); check("Defy heals", H.hp - 100, 0.75 * ba, 4)
give(1054); H.hp = 0.25 * maxHp(); hurt(1); local h3 = H.hp; wait(8); check("Doran's Shield", H.hp - h3 > rng(40, 30), true)
give(3803); A.combat = 0; if mage then A.K.mana = 0; hurt(1); check("Eternity's mana", A.K.mana, 0.1 * plain, 0.5) end

-- Lifelines
local function low(id) give(id); H.hp = 0.31 * maxHp(); H.shield = 0 end
low(3053); local bh2 = bonusHp(); hurt(1); check("Sterak's shield", H.shield > 0, true); check("cooldown", L.cd[3053], 90 * FPS); wait(4.7); check("it decays", H.shield, 0, 0.01)
check("Sterak's attack damage", bonusAd(), 0.5 * baseAd())
low(6673); H.hp = 5; hurt(1); check("Shieldbow saves a lethal hit", H.dead, false); check("and leaves the health", H.hp, 5, 0.01)
low(3155); hurt(1); check("Hexdrinker ignores physical", L.mshield, 0); hurt(1, DamageFlag.DAMAGE_LASER); check("Hexdrinker", L.cd[3155], 90 * FPS)
low(3156); hurt(1, DamageFlag.DAMAGE_LASER); check("Maw's omnivamp", LI_.stat("omni"), 0.1)
low(2525); local m1 = maxHp(); hurt(1); check("Protoplasm's max health", maxHp() - m1, 100 + 200 * (A.level - 1) / 17, 0.5); check("bigger", LI_.sizeMult(PLAYER), 1.15); wait(5.1); check("then back", maxHp(), m1, 0.01)
low(3053); L.buy(6673, true); hurt(1); H.hp = 5; H.shield = 0; check("Lifelines share the cooldown", L.cd[6673], nil)

-- Takedowns
local function down(id) give(id); small.champion = true; spell(small, 1); L.kill(small) end
down(2517); check("Feast", LI_.stat("omni"), 0.15); check("Famine", LI_.stat("ah"), 5 + rng(0.13, 0.1) * bonusAd())
down(2523); check("Arcane Aim", LI_.bonusRange(500), 100)
give(3137); H.hp = 100; small.champion = true; spell(small, 1); H.hp = 100; L.kill(small); check("Life from Death", H.hp - 100, 100 + 0.2 * AP(), 0.2)
give(6696); L.ultTotal = 3000; A.K.s.R.cd = 2000; small.champion = true; spell(small, 1); L.kill(small); check("Flux", A.K.s.R.cd, 2000 - 3000 * (0.1 + 0.0025 * 18), 0.5)
give(6676); small.champion = true; g0 = L.gold; L.kill(small); check("Taxes", L.gold - g0, 25)

-- Cooldowns and attack speed
give(6675); A.K.s.Q.cd, A.K.s.R.cd = 100, 100; attack(boss); check("Transcendence", A.K.s.Q.cd, 85); check("not the ultimate", A.K.s.R.cd, 100)
give(2512); cast(4); check("Opening Barrage", LI_.stat("as"), 0.95); check("ultimate haste", LI_.haste("R") - LI_.haste("Q"), 0.3)
math.random = function(...) if select("#", ...) == 0 then return 0.999 end return realr(...) end
check("forced crit", lost(boss, function() attack(boss, 100) end), 140 * ownCrit()); attack(boss); attack(boss); check("three attacks", LI_.stat("as"), 0.45); math.random = realr
give(3073); cast(4); check("Overdrive", LI_.stat("as"), 0.2 + rng(0.5, 0.25)); wait(8.2); check("runs out", LI_.stat("as"), 0.2)
give(2524); T.slow(boss, 0.3, 1); check("Fanfare", LI_.stat("as"), rng(0.3, 0.2))
give(4005); T.stun(boss, 1); check("Command", LI_.amp(PLAYER, boss, "magic", "ability"), 1.07)
give(3031); math.random = function(...) if select("#", ...) == 0 then return 0 end return realr(...) end; check("Infinity Edge crit", lost(boss, function() attack(boss, 100) end), 205 * ownCrit()); math.random = realr
give(3072); H.hp = maxHp(); attack(boss, 1000); check("Ichorshield", H.shield, math.min(165 + 15 * math.max(0, A.level - 8), 150), 20)
give(3083); check("Warmog's Vitality", LI_.itemHp(), 1120)
give(3044); attack(boss); check("Rage", L.msBuff.flat, rng(20, 10))
give(3142); wait(6); flat = L.tick(PLAYER); check("Haunt", flat, rng(20, 10)); use(3142); local _, pct = L.tick(PLAYER); check("Wraith Step", pct, rng(0.2, 0.15))
give(2501); H.hp = 0.2 * maxHp(); check("Retribution", LI_.adMult(PLAYER), 1.1); check("Tyranny", LI_.bonusAd(), 40 + 0.025 * bonusHp())

-- Mana
if mage then
    local base = T.baseMaxMana()
    give(3003); check("mana", maxMana(), base + 600); check("Awe", AP(), 76)
    L.mf = 5; spell(boss); check("Manaflow", L.P.mana, 10); spell(small); check("Manaflow", L.P.mana, 15); T.damage(PLAYER, small, 10, "magic"); check("once per cast", L.P.mana, 15)
    L.P.mana = 355; spell(boss); check("becomes Seraph's", L.inv[1].id, 3040); check("mana", maxMana(), base + 1000); check("Awe", AP(), 90); R.seen[3040] = true
    H.hp = 0.31 * maxHp(); hurt(1); check("Seraph's Lifeline", L.cd[3003] or L.cd[3040], 90 * FPS)
    give(3004); check("Awe", LI_.bonusAd(), 35 + 0.02 * maxMana()); L.mf, L.P.mana = 4, 359; attack(boss); check("becomes Muramana", L.inv[1].id, 3042); R.seen[3042] = true
    check("Shock on-hit", lost(boss, function() attack(boss) end), 0.012 * maxMana()); check("Shock on abilities", lost(boss, function() spell(boss) end) - 100, 0.03 * maxMana())
    give(3119); check("Awe", LI_.stat("hp"), 550 + 75); L.mf, L.P.mana = 4, 359; attack(boss); check("becomes Fimbulwinter", L.inv[1].id, 3121); R.seen[3121] = true
    H.shield = 0; T.slow(boss, 0.3, 1); check("Everlasting", H.shield, 100 + 0.045 * T.mana(), 0.5)
    give(2526); check("Harmony", LI_.stat("heal"), 0.095); L.mf, L.P.mana = 5, 359; spell(boss); check("becomes Diadem", L.inv[1].id, 2530); H.hp = 100; wait(1); check("Diadem heals", H.hp > 100 + 0.007 * maxMana(), true); R.seen[2530] = true
    give(3070, 3802); L.P.mana = 100; check("a Tear keeps its mana", (function() L.buy(3003); return L.P.mana end)(), 100)
    give(2522); local q = T.costOf(X.kit().def.Q, 1); use(2522); check("Actualizer's cost", T.costOf(X.kit().def.Q, 1), 2 * q); check("damage", LI_.amp(PLAYER, boss, "magic", "ability"), 1.15 + 0.015); check("faster cooldowns", LI_.haste("Q") / LI_.haste("R"), 1.3)
    give(1056); A.K.mana = 0; MOCK.roomClear = false; local m0 = A.K.mana; wait(1); check("Drain", A.K.mana > m0 + 1, true)
    give(3802); A.K.mana = 0; L.lvl = A.level - 1; wait(3.1); check("Enlighten", A.K.mana >= 0.2 * maxMana(), true)
    give(6657); H.hp = 100; cast(1); check("Eternity's heal", H.hp > 100, true)
else
    give(1056); H.hp = 100; if not X.kit().def.mana then wait(1); check("Drain heals without mana", H.hp > 100.4, true) end
end

-- Enchanter items: you are your own ally
give(3504); T.heal(PLAYER, 10); check("Sanctify", LI_.stat("as"), 0.25); check("on-hit", lost(boss, function() attack(boss) end), 20)
give(6616); T.heal(PLAYER, 10); check("Rapids", AP(), 75); check("haste", LI_.stat("ah"), 25)
give(6617); H.hp = 100; T.heal(PLAYER, 100); check("Starlit Grace", H.hp, 230)
give(6620); spell(boss, 100); check("Soul Siphon", L.soul, 30); H.hp = 100; T.heal(PLAYER, 10); check("spent on a heal", H.hp, 140)
give(6621); check("First Light", LI_.stat("heal"), 0.18); check("ability power", AP(), 60)
give(3109); H.hp = 100; for _, cb in ipairs(MOCK.callbacks[ModCallbacks.MC_ENTITY_TAKE_DMG]) do if cb.extra == nil then cb.fn(cb.mod, boss, 100 * unit, 0, { Type = EntityType.ENTITY_FAMILIAR }, 0) end end
check("Knight's Vow", H.hp, 112)

-- Actives
give(3157); use(3157); check("stasis blocks hits", took(1), 0); check("no acting", LI_.frozen(), true); wait(2.6); check("over", LI_.frozen(), false); check("cooldown", L.inv[1].cd > 115 * FPS, true)
give(2420); use(2420); check("the armguard breaks", L.inv[1].id, 2421); R.seen[2421] = true; check("and still upgrades", (L.plan(3157)), 3250 - 1600)
give(3190); use(3190); check("Devotion", H.shield, 290 + 7 * math.max(0, A.level - 8), 6)
give(3222); H.hp = 100; use(3222); check("Purify", H.hp - 100, (100 + 150 * (A.level - 1) / 17) * 1.12, 0.5)
give(3107); H.hp = 100; MOCK.mousePos = PLAYER.Position; local d = lost(boss, function() use(3107); wait(2.6) end); check("Intervention's damage", d, 350, 1); check("Intervention's heal", H.hp - 100 > 150, true)
give(3146); MOCK.mousePos = boss.Position; check("Lightning Bolt", lost(boss, function() use(3146) end), 175 + 78 * (A.level - 1) / 17 + 0.3 * AP())
give(3152); local x0 = L.dash; check("Supersonic", lost(boss, function() use(3152) end), 135 + 0.15 * AP()); check("dashing", LI_.dashing(), true); wait(0.4); check("dash over", LI_.dashing(), false)
give(6631); check("Breaking Shockwave", lost(boss, function() use(6631) end), 0.8 * AD()); for _, id in ipairs({ 3077, 3074, 6698 }) do give(id); local pen = LI_.amp(PLAYER, boss, "physical", "item"); check("Crescent", lost(boss, function() use(id) end), X.ITEMS[id].crescent * AD() * pen) end
give(3143); use(3143); check("Humility", (boss.status or {}).AddSlowing, 1)
give(2065); use(2065); _, pct = L.tick(PLAYER); check("Inspiring Speech", pct, 0.3)
give(3139); PLAYER:AddEntityFlags(EntityFlag.FLAG_SLOW); use(3139); check("Quicksilver", PLAYER:HasEntityFlags(EntityFlag.FLAG_SLOW), false); _, pct = L.tick(PLAYER); check("speed", pct, 0.5)
give(3140); PLAYER:AddEntityFlags(EntityFlag.FLAG_CONFUSION); use(3140); check("Quicksilver", PLAYER:HasEntityFlags(EntityFlag.FLAG_CONFUSION), false)
give(2003); H.hp = 100; use(2003); check("potion used up", #L.inv, 0); wait(15.1); check("potion", H.hp >= 220, true)

-- World Atlas
give(3865); L.atlasN = 3; g0 = L.gold; spell(boss, 1); check("Shared Riches", L.gold - g0, 18); L.P.atlas = 399.99; L.atlasN, L.atlasWait = 3, 0; spell(boss, 1); check("quest", L.inv[1].id, 3866); R.seen[3866] = true
L.P.atlas = 799.99; L.atlasN, L.atlasWait = 3, 0; spell(boss, 1); check("quest", L.inv[1].id, 3867); R.seen[3867] = true

-- Saves
give(3084); L.P.heart = 123.4; local t = {}; LI_.save(t); L.P.heart = 0
for k, v in pairs(t) do t[k] = tonumber(v) end
LI_.start(true, t); check("saved stacks", L.P.heart, 123.4)

-- every tooltip draws
for id, it in pairs(X.ITEMS) do local ok, e = pcall(L.tipBody, id, ""); if not ok then R.fails[#R.fails + 1] = id .. " tooltip: " .. tostring(e) end end
