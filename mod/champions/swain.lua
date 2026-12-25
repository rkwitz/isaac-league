-- Swain. Numbers from ../reference/league/swain (scripts/champ_info.py swain), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local SW = {}
SW.SOUL_LIFE, SW.SOUL_WAIT, SW.RAVEN_SPEED, SW.SOUL_HEAL = 16, 1, 1200, 0.06   -- wiki: fragments 16 s, collected after 1 s; SwainPassiveReturnBirdMissile
SW.Q_BOLTS, SW.Q_ANGLE, SW.Q_OVER, SW.Q_W = 5, 32, 0.264, 30   -- wiki: five bolts over 0.264 s in a 32 degree cone
SW.W_DELAY = 1.5                                         -- wiki: the eye bursts after 1.5 s
SW.E_OUT, SW.E_BACK, SW.E_BACK_W = 1520, 2400, 90        -- SwainE 1125 to 1800 and SwainEReturnMissile 2000 to 2800: the averages
SW.R_RADIUS, SW.FLARE_WAIT = 650, 2                      -- wiki: drain 650; Demonflare after 2 s
SW.FLARE_R, SW.FLARE_SPEED, SW.FLARE_W, SW.FLARE_N = 675, 3000, 60, 12   -- SwainRMegaNovaMissile, a ring of them

-- Ravenous Flock: Soul Fragments (a champion enemy dying leaves one for 16 s; Vision of Empire and Nevermove's
-- pull rip one out); within 1100 the ravens fetch it (1200): HealthIncrement max health and 6% max health back
function SW.drop(T, pos)
    local p = T.state().p
    p.souls[#p.souls + 1] = { pos = pos, left = T.frames(SW.SOUL_LIFE), wait = T.frames(SW.SOUL_WAIT),
                              fx = T.vfx("Swain_P_Thresh_soul_Enemy_V02", { pos = pos, track = SW.SOUL_LIFE }) }
end

function SW.fetch(T, player, pos)
    local p = T.state().p
    local fly = math.max(1, pos:Distance(player.Position) / T.lu(SW.RAVEN_SPEED))
    T.play("sfx_Swain_SwainPSoulCollect_missilelaunch", 0.6)
    T.vfx("{59b0848a}", { pos = pos, target = player, track = fly / T.FPS })
    p.ravens[#p.ravens + 1] = { left = math.ceil(fly) }
end

function SW.collect(T, player)
    local p = T.state().p
    p.fragments = p.fragments + 1
    T.buff("Souls", { hp = p.fragments * D.passive.dv.HealthIncrement, seconds = 1e6 })
    T.heal(player, T.maxHp() * SW.SOUL_HEAL)
    T.vfx("Swain_P_SoulCollect_Arrive_Explode", { model = true })
    T.vfx("Swain_P_ChargeGain_Self_Child", { model = true })
    T.play("sfx_Swain_SwainPSoulCollect_hit", 0.7)
end

function SW.tickSouls(T, player)
    local p = T.state().p
    for i = #p.souls, 1, -1 do
        local s = p.souls[i]
        s.left, s.wait = s.left - 1, s.wait - 1
        if s.wait <= 0 and s.pos:Distance(player.Position) <= T.lu(D.passive.dv.SoulCollectionRange) then
            T.vfxStop(s.fx)
            SW.fetch(T, player, s.pos)
            table.remove(p.souls, i)
        elseif s.left <= 0 then T.vfxStop(s.fx); table.remove(p.souls, i) end
    end
    for i = #p.ravens, 1, -1 do
        local r = p.ravens[i]
        r.left = r.left - 1
        if r.left <= 0 then table.remove(p.ravens, i); SW.collect(T, player) end
    end
end

-- Death's Hand: one bolt of the five; the first enemy on its line takes InitialDamage, later bolts on the same
-- enemy ExtraBoltDamage
function SW.bolt(T, ctx, dir)
    local player, sp = ctx.player, D.Q
    local len = T.lu(sp.dv.BoundaryCheckRange)
    local e = T.firstInLine(player.Position, dir, len, T.lu(SW.Q_W))
    if e and T.validTarget(e) then
        local h = GetPtrHash(e)
        local n = (ctx.bolts[h] or 0) + 1
        ctx.bolts[h] = n
        local dmg = n == 1 and T.calc(sp, "InitialDamage", ctx.rank) or T.calc(sp, "ExtraBoltDamage", ctx.rank)
        T.vfx("Swain_Q_Chain_Lightning", { pos = player.Position, target = e, height = 60, targetHeight = T.midHeight(e), track = 0.3 })
        T.vfx(n >= 3 and "Swain_Q_hit_tar_large" or n == 2 and "Swain_Q_hit_tar_med" or "Swain_Q_hit_tar", { follow = e, height = T.midHeight(e) })
        T.play(n >= 3 and "sfx_Swain_SwainQMissile_hit_target_large" or "sfx_Swain_SwainQMissile_hit_target", 0.7)
        ctx.hits = {}
        T.hit(ctx, e, dmg / T.calc(sp, "InitialDamage", ctx.rank))
    else
        local to = player.Position + dir * len
        T.vfx("Swain_Q_Chain_Lightning_Miss", { pos = player.Position, targetPos = to, height = 60, track = 0.3 })
        T.vfx("Swain_Q_hit_ground", { pos = to })
        T.play("sfx_Swain_SwainQMissile_hit_miss", 0.5)
    end
end

-- Demonic Ascension: demonic energy 50, losing DemonPowerDegen a second (DegenAmpAmount after AmpTime), gaining
-- DemonPowerRegen while draining a champion enemy, full again on a champion kill; at 0 it ends
function SW.endR(T, player)
    local p = T.state().p
    local r = p.r
    if not r then return end
    if r.flareCd <= 0 and r.flareWait <= 0 then SW.flare(T, player) end   -- Demonflare goes off as it ends
    p.r = nil
    T.vfxStop(r.aura); T.vfxStop(r.ring)
    T.state().s.R.recast = nil
    T.vfx("Swain_R_Ending", { model = true })
    T.play("sfx_Swain_SwainR_buffdeactivate", 0.8)
    T.vo("vo_Swain_Spell3DREnd", 0.6)
    T.startCd("R")
end

function SW.flare(T, player, r)
    local sp = D.R
    r = r or T.state().p.r
    r.flareCd = T.frames(sp.dv.DemonflareCooldownTooltip)
    T.vfx("Swain_R_Nova_Explode", { model = true })
    T.play("sfx_Swain_SwainRSoulBurn_buffcast", 0.9)
    local ctx = { key = "R", sp = {}, rank = r.rank, player = player, dir = Vector(1, 0), hits = {} }
    for i = 1, SW.FLARE_N do
        local a = 2 * math.pi * i / SW.FLARE_N
        T.launch(ctx, { dir = Vector(math.cos(a), math.sin(a)), range = SW.FLARE_R, speed = SW.FLARE_SPEED, width = SW.FLARE_W,
                        vfx = "Swain_R_Nova_Mis", height = 60, pierce = true, spec = { onHit = function(T, c, e)
            if e.isGrid or not T.validTarget(e) then return end
            T.damage(player, e, T.calc(sp, "DemonflareDamageTotal", r.rank), "magic")
            T.slow(e, sp.dv.DemonflareSlowAmount, sp.dv.DemonflareSlowDuration)
            T.vfx("Swain_R_hit_fx", { follow = e, height = T.midHeight(e) })
            T.play("sfx_Swain_SwainRSoulFlare_hit", 0.7)
        end } })
    end
end

function SW.tickR(T, player)
    local p = T.state().p
    local r = p.r
    if not r then return end
    local sp = D.R
    r.t = r.t + 1
    if r.flareWait > 0 then
        r.flareWait = r.flareWait - 1
        if r.flareWait == 0 then T.play("sfx_Swain_SwainRSoulFlare_fullcharge_self", 0.7) end
    elseif r.flareCd > 0 then
        r.flareCd = r.flareCd - 1
        if r.flareCd == 0 then T.play("sfx_Swain_SwainRSoulFlare_fullcharge", 0.6) end
    end
    r.tick = r.tick - 1
    if r.tick > 0 then return end
    local every = sp.dv.TimeBetweenTicks
    r.tick = T.frames(every)
    local champ = false
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(SW.R_RADIUS))) do
        if not e.isGrid and T.validTarget(e) then
            T.damage(player, e, T.calc(sp, "DamageCalc", r.rank) * every, "magic")
            local heal = T.calc(sp, "HealingCalc", r.rank) * every
            if T.isChampion(e) then champ = true else heal = heal * sp.dv.MinionMonsterHealReduction end
            T.heal(player, heal)
            T.vfx("Swain_R_Chain_Lightning", { follow = player, height = 80, target = e, targetHeight = T.midHeight(e), track = every })
        end
    end
    if champ then T.play("sfx_Swain_SwainR_lightning", 0.5) end
    local degen = r.t >= T.frames(sp.dv.AmpTime) and sp.dv.DegenAmpAmount or sp.dv.DemonPowerDegen
    r.power = math.min(sp.dv.DemonPowerMax, r.power - degen * every + (champ and sp.dv.DemonPowerRegen * every or 0))
    if r.power <= 0 then SW.endR(T, player) end
end

local kit = T.define("swain", {
    base = { hp = 595, hpLvl = 99, regen = 3, regenLvl = 0.5, ad = 58, adLvl = 2.7, armor = 23, armorLvl = 4.7, mr = 34, mrLvl = 1.55, ms = 330, range = 525, as = 0.625, asLvl = 0.0211, windupOffset = -0.16 },
    mana = { 400, 29, 2, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "swain_idle", run = "swain_runfast", death = "swain_death", runSpeed = 325.5,   -- the run clip's own speed (feet) x skin scale
        spawn = "swain_respawn",   -- played in the recall arrival beam
        len = {
            swain_attack1 = 2.37, swain_attack2 = 2.37, swain_attack3 = 2.37, swain_channel = 1.37,
            swain_channel_loop = 1.03, swain_dance_into = 6.3, swain_dance_loop = 2.2, swain_death = 3.33,
            swain_demonland = 0.7, swain_demonland_to_idle = 1.03, swain_demonland_to_run = 1.47, swain_demonwindup = 1.03,
            swain_idle = 5.37, swain_idleout_to_idlein = 7.07, swain_jokein = 2.6, swain_jokeloop = 5.43,
            swain_knockup = 1.13, swain_laugh = 4.43, swain_passive = 1.87, swain_passive_run = 1.67,
            swain_recall = 9.03, swain_respawn = 2.73, swain_run = 1.63, swain_run_to_idle = 2.23,
            swain_runfast = 1.63, swain_runhomeguard = 0.7, swain_runslow = 1.03, swain_spell1 = 0.37,
            swain_spell1_to_idle = 1.37, swain_spell1_to_run = 1.37, swain_spell2 = 0.37, swain_spell2_to_idle = 2.03,
            swain_spell2_to_run = 2.03, swain_spell3 = 0.37, swain_spell3_to_idle = 1.7, swain_spell3_to_run = 1.3,
            swain_stun = 2.03, swain_taunt = 6.03, ["swain_turn_-90"] = 1.03, swain_turn_0 = 1.03,
            swain_turn_90 = 1.03,
        },
        impact = { swain_attack1 = 8, swain_attack2 = 8 },   -- castFrame
    },
    attack = {
        anims = { "swain_attack1" }, crit = "swain_attack2",
        snd = { "sfx_Swain_SwainBasicAttack" },
        missile = { vfx = "Swain_BA_mis", speed = 1800 },
        hit = "Swain_BA_Tar", critHit = "Swain_BA_Tar",
    },
    greet = "vo_Swain_Move2DFirst",
    killVo = "vo_Swain_Kill3DGeneral",
    -- Ravenous Flock: a champion enemy (a boss or Isaac champion) dying leaves a Soul Fragment for 16 s; Vision of
    -- Empire and Nevermove's pull rip one out of champions. Within 1100 his ravens fetch it: HealthIncrement max
    -- health for good and PassiveHealPercent of his max health back
    passive = {
        name = "Ravenous Flock",
        dv = { SoulCollectionRange = 1100, HealthIncrement = 15 },
        calc = {
            PassiveHealPercent = function(T, v, c) return 0.06 end,
            PassiveHealCalculated = function(T, v, c) return (c("PassiveHealPercent")) * (1 * T.maxHp()) end,
            MaxHealthGained = function(T, v, c) return T.state().p.fragments * v("HealthIncrement") end,
            f1 = function(T, v, c) return T.state().p.fragments end,
        },
        pct = { PassiveHealPercent = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Death's Hand: five bolts over 0.264 s across a 32 degree cone, 725 long; each strikes the first enemy on its line:
    -- InitialDamage, then ExtraBoltDamage for each later bolt on the same enemy
    Q = {
        name = "Death's Hand", spell = "SwainQ",
        kind = "cone",
        cd = { 7, 7, 6, 5, 4, 3, 3 }, cost = { 40, 45, 50, 55, 60, 60 }, cast = 0.25, anim = "swain_spell1", range = 725, angle = SW.Q_ANGLE,
        vfx = { cast = "Swain_Q_Hand_glow" },
        dv = { BaseDamage = { 30, 60, 90, 120, 150, 180, 210 }, FirstBoltAPRatio = 0.45, ExtraBoltRatio = 0.25, BoundaryCheckRange = 725, MaxDamageMultiTOOLTIP = 2 },
        calc = {
            InitialDamage = function(T, v, c) return v("BaseDamage") + v("FirstBoltAPRatio") * T.ap() end,
            ExtraBoltDamage = function(T, v, c) return (c("InitialDamage")) * (v("ExtraBoltRatio")) end,
            MaxDamage = function(T, v, c) return (c("InitialDamage")) * (v("MaxDamageMultiTOOLTIP")) end,
        },
        dmg = { calc = "InitialDamage", type = "magic" },
        snd = { cast = "sfx_Swain_SwainQ_OnCast", mis = false, hit = false },
        vo = "vo_Swain_SwainQ_cast3D",
        fire = function(T, ctx)
            ctx.bolts = {}
            local base = math.atan(ctx.dir.Y, ctx.dir.X)
            local p = T.state().p
            for i = 1, SW.Q_BOLTS do
                local a = base + math.rad(SW.Q_ANGLE * ((i - 1) / (SW.Q_BOLTS - 1) - 0.5))
                p.bolts[#p.bolts + 1] = { ctx = ctx, dir = Vector(math.cos(a), math.sin(a)),
                                          left = math.floor(T.frames(SW.Q_OVER) * (i - 1) / (SW.Q_BOLTS - 1)) }
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Vision of Empire: an eye anywhere within range; after 1.5 s it bursts (325): TotalDamage, slowed 50% for 1.5 s;
    -- a Soul Fragment ripped out of each champion enemy hit
    W = {
        name = "Vision of Empire", spell = "SwainW",
        kind = "circle",
        cd = { 22, 22, 21, 20, 19, 18, 18 }, cost = { 60, 65, 70, 75, 80, 80 }, cast = 0.25, anim = "swain_spell2", range = 5500, radius = 325,   -- 5500 to 7500 by rank: past any room
        dv = { BaseDamage = { 25, 70, 115, 160, 205, 250, 295 }, APRatio = 0.6, MinionMod = 0.5, Slow = -0.5, SlowDuration = 1.5, RevealDuration = 6, EffectRadius = 325, VisionRadius = 420 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            MinionDamage = function(T, v, c) return (c("TotalDamage")) * (v("MinionMod")) end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        vfx = { hit = "Swain_W_Xerath_Explosion" },
        snd = { cast = false, mis = false, hit = "sfx_Swain_SwainW_hit" },
        vo = "vo_SwainW_2D_demon",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            T.vfx("Swain_W_Eye_Above", { pos = ctx.point, track = SW.W_DELAY + 0.5 })
            T.zone(ctx, ctx.point, { radius = sp.dv.EffectRadius, delay = SW.W_DELAY, vfx = "Swain_W_AOE_Initial",
                onLand = function(T, c, z) T.play("sfx_Swain_SwainW_hitlocation", 0.8) end,
                spec = { dmg = sp.dmg, vfx = sp.vfx, snd = sp.snd, onHit = function(T, c, e)
                    if e.isGrid or not T.validTarget(e) then return end
                    T.slow(e, -sp.dv.Slow, sp.dv.SlowDuration)
                    if T.isChampion(e) then SW.fetch(T, player, e.Position) end
                end } })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Nevermove: a wave out 850 that turns back for him; coming back it bursts on the first enemy (205):
    -- SecondaryDamage and a 1.5 s root. Recast while champion enemies are rooted: pulls them 290 toward him,
    -- ripping a Soul Fragment out of each
    E = {
        name = "Nevermove", spell = "SwainE",
        kind = "line",
        cd = { 12, 12, 11.5, 11, 10.5, 10, 10 }, cost = { 50, 55, 60, 65, 70, 70 }, cast = 0.25, anim = "swain_spell3", range = 850, width = 85,
        vfx = { cast = "Swain_E_Hand_glow" },
        dv = { E2Damage = { 50, 90, 130, 170, 210, 250, 290 }, E2Ratio = 0.7, RootDuration = 1.5, PullDistance = 290, CooldownRefund = 0.2, ExplosionRadius = 205 },
        calc = {
            SecondaryDamage = function(T, v, c) return v("E2Damage") + v("E2Ratio") * T.ap() end,
        },
        dmg = { calc = "SecondaryDamage", type = "magic" },
        snd = { cast = "sfx_Swain_SwainE_OnCast", mis = false, hit = false },
        vo = "vo_Swain_SwainE_cast3D",
        fire = function(T, ctx)
            local sp, player = ctx.sp, ctx.player
            T.play("sfx_Swain_SwainE_OnMissileLaunch", 0.8)
            local m = T.launch(ctx, { range = sp.range, speed = SW.E_OUT, width = sp.width, vfx = "{438aad81}", height = 60, pierce = true, spec = {} })
            m.onEnd = function(T, c, pos)
                T.play("sfx_Swain_SwainEReturnMissile_OnMissileLaunch", 0.8)
                local back = math.max(1, pos:Distance(player.Position) / T.lu(1))
                T.launch(c, { from = pos, dir = T.dirTo(pos, player.Position), range = back, speed = SW.E_BACK, width = SW.E_BACK_W,
                              vfx = "{682fe7a4}", height = 60, onArrive = function(T, c2, e)
                    if e.isGrid then return end
                    local at, rooted = e.Position, {}
                    T.vfx("Swain_E_aoe", { pos = at })
                    T.play("sfx_Swain_SwainE_hit", 0.9)
                    c2.hits = {}
                    for _, x in ipairs(T.enemiesNear(at, T.lu(sp.dv.ExplosionRadius))) do
                        if not x.isGrid then
                            T.hit(c2, x)
                            if T.validTarget(x) then
                                T.root(x, sp.dv.RootDuration)
                                T.vfx("Swain_E_hit_tar", { follow = x, height = T.midHeight(x), track = sp.dv.RootDuration })
                                if T.isChampion(x) then rooted[#rooted + 1] = x; T.play("sfx_Swain_SwainERoot_hit_champ", 0.7)
                                else T.play("sfx_Swain_SwainERoot_hit_minion", 0.5) end
                            end
                        end
                    end
                    if #rooted > 0 then T.state().s.E.recast = { left = T.frames(sp.dv.RootDuration), text = "E", list = rooted } end
                end })
            end
        end,
        recast = function(T, rc, player, aim)
            T.state().s.E.recast = nil
            local any = false
            T.vo("vo_Swain_Spell3DE2Cast", 0.6)
            T.playAction("swain_channel", 1, nil, true)
            for _, e in ipairs(rc.list) do
                if T.validTarget(e) then
                    any = true
                    T.pull(e, player.Position, D.E.dv.PullDistance)
                    T.vfx("Swain_P_Drag_Range_Indicator_enemy", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Swain_SwainPDisplacementCheck_buffactivate_target", 0.7)
                    SW.fetch(T, player, e.Position)
                end
            end
            return any
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Demonic Ascension: the demon freed while his demonic energy lasts: every 0.5 s each enemy within 650 takes
    -- DamageCalc a second and he drains HealingCalc a second from it (a tenth from non-champions). Recast after 2 s,
    -- then every 8: Demonflare, a nova (675): DemonflareDamageTotal, slowed 50% decaying over 1.5 s
    R = {
        name = "Demonic Ascension", spell = "SwainR",
        kind = "self",
        cd = 120, cost = 100, cast = 0, anim = "swain_demonwindup", range = SW.R_RADIUS, cdAfter = true,
        vfx = { cast = "Swain_R_Cas_Crack" },
        dv = { DamagePerSecond = { 5, 15, 25, 35, 45, 55, 65 }, DamageAPRatio = 0.04, HealPerSecond = { 0, 15, 30, 45, 60, 75, 90 }, HealAPRatio = 0.05, HealHPRatio = 0.015, MinionMonsterHealReduction = 0.1, DemonPowerMax = 50, DemonPowerDegen = 10, DemonPowerRegen = 20, DemonflareDamageBase = { 50, 150, 250, 350, 450, 550, 650 }, DemonflareDamageRatio = 0.4, DemonflareSlowAmount = 0.5, DemonflareSlowDuration = 1.5, AmpTime = 5, DegenAmpAmount = 15, DemonflareCastDelay = 2, MaxDemonflareCast = 100, TimeBetweenTicks = 0.5, DemonflareCooldownTooltip = 8 },
        calc = {
            DamageCalc = function(T, v, c) return v("DamagePerSecond") + v("DamageAPRatio") * T.ap() end,
            HealingCalc = function(T, v, c) return v("HealPerSecond") + v("HealAPRatio") * T.ap() + v("HealHPRatio") * T.bonusHp() end,
            DemonflareDamageTotal = function(T, v, c) return v("DemonflareDamageBase") + v("DemonflareDamageRatio") * T.ap() end,
            MinionMonsterHeal = function(T, v, c) return (c("HealingCalc")) * (v("MinionMonsterHealReduction")) end,
        },
        snd = { cast = "sfx_Swain_SwainR_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, player, p = ctx.sp, ctx.player, T.state().p
            SW.endR(T, player)
            T.play("sfx_Swain_SwainR_buffactivate", 0.8)
            T.vfx("Swain_R_Shockwave_Child", { model = true })
            p.r = { rank = ctx.rank, power = sp.dv.DemonPowerMax, t = 0, tick = T.frames(sp.dv.TimeBetweenTicks),
                    flareWait = T.frames(SW.FLARE_WAIT), flareCd = 0,
                    aura = T.vfx("Swain_R_demonform_aura", { model = true, track = 600 }),
                    ring = T.vfx("Swain_R_AOE_Indicator_Swain_Only", { follow = player, track = 600 }) }
            T.state().s.R.recast = { left = T.frames(600), text = "R" }
        end,
        recast = function(T, rc, player, aim)
            local r = T.state().p.r
            if not r or r.flareWait > 0 or r.flareCd > 0 or T.locked() then return false end
            T.playAction("swain_demonland", 1, nil, true)
            r.flareCd = T.frames(D.R.dv.DemonflareCooldownTooltip)
            -- SwainRSoulFlare's spellCastTime; he walks through it
            T.windup({ key = "R", seconds = 0.25, move = 0, fn = function(T) SW.flare(T, player, r) end })
            return true
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        keep = { "fragments" },   -- saved with the run (main.lua S.packKit)
        kept = function(T, p) T.buff("Souls", { hp = p.fragments * D.passive.dv.HealthIncrement, seconds = 1e6 }) end,
        reset = function(T, K) K.p = { souls = {}, ravens = {}, fragments = 0, bolts = {} } end,
        onKill = function(T, player, npc)
            if not T.isChampion(npc) then return end
            SW.drop(T, npc.Position)
            local r = T.state().p.r
            if r then r.power = D.R.dv.DemonPowerMax; T.vfx("Swain_R_ChargeGain_Buf", { model = true }) end
        end,
        slotText = function(T, k)
            local r = T.state().p.r
            if k == "R" and r then return tostring(math.max(0, math.floor(r.power + 0.5))) end
        end,
        tick = function(T, player)
            local p = T.state().p
            for i = #p.bolts, 1, -1 do
                local b = p.bolts[i]
                b.left = b.left - 1
                if b.left < 0 then table.remove(p.bolts, i); SW.bolt(T, b.ctx, b.dir) end
            end
            SW.tickSouls(T, player)
            SW.tickR(T, player)
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, s in ipairs(p.souls) do T.vfxStop(s.fx) end
            p.souls, p.bolts = {}, {}
        end,
    },
}) D = kit.def
