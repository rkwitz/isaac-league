-- Ekko. Numbers from ../reference/league/ekko (scripts/champ_info.py ekko), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; sizes the bins lack are from the wiki.
local T = ...


local D

local EK = {}
EK.Q_EXPAND, EK.Q_SPEED, EK.Q_W = 700, 1650, 60        -- wiki: expands at 700 or on a champion; EkkoQMis 1650 / 60
EK.Q_DRIFT = 190                                        -- wiki: the field travels another 190 units as it opens
EK.Q_FIELD = 210                                        -- EkkoQ castRadius (wiki 160-210)
EK.Q_RET_SPEED, EK.Q_RET_W = 2300, 100                  -- EkkoQReturn missile
EK.W_FLIGHT = 1.25                                      -- wiki: the afterimage bats it after 2 s, it flies 1.25 s
EK.W_SHIELD_SECS = 2                                    -- wiki
EK.E_SPEED = 1150                                       -- Phase Dive's dash speed (neither the bin nor the wiki give it)
EK.E_BLINK_GAP = 125                                    -- wiki: blinks within 125 of the target
EK.R_STASIS = 0.5                                       -- wiki: stasis from the cast until he arrives 0.5 s later
EK.R_HISTORY, EK.P_STACK = 4, 4                                      -- where he was 4 s ago; wiki: Resonance stacks last 4 s

-- Z-Drive Resonance: each attack or damaging ability hit stacks on the target (4 s, refreshing); the third deals
-- ThreeHitDamage, and on a champion gives BonusMS (fading) for SpeedDuration s. LockoutTime s per enemy after a proc
function EK.resonate(T, player, e)
    if e.isGrid or not T.validTarget(e) then return end
    local p, pv = T.state().p, D.passive
    local h = GetPtrHash(e)
    if (p.lock[h] or 0) > T.frame() then return end
    local r = p.res[h]
    if not r then r = { e = e, n = 0 }; p.res[h] = r end
    if r.fx then T.vfxStop(r.fx); r.fx = nil end
    r.n = r.n + 1
    r.left = T.frames(EK.P_STACK)
    if r.n >= 3 then
        p.res[h] = nil
        p.lock[h] = T.frame() + T.frames(pv.dv.LockoutTime)
        T.damage(player, e, T.calc(pv, "ThreeHitDamage", 1), "magic")
        T.vfx("Ekko_P_Proc", { follow = e, height = T.midHeight(e) })
        T.play("sfx_Ekko_EkkoPassive_hit", 0.9)
        if T.isChampion(e) then
            T.buff("StolenTime", { ms = T.calc(pv, "BonusMS", 1), seconds = T.calc(pv, "SpeedDuration", 1), decay = true })
            T.vfx("Ekko_P_Speed_line", { model = true, track = T.calc(pv, "SpeedDuration", 1) })
            T.play("sfx_Ekko_EkkoPassiveSpeed_OnBuffActivate", 0.7)
        end
        return
    end
    local champ = T.isChampion(e)
    local key = r.n == 1 and (champ and "Ekko_P_Stack1" or "Ekko_P_Stack1_Minion") or (champ and "Ekko_P_Stack2" or "Ekko_P_Stack2_Minion")
    r.fx = T.vfx(key, { follow = e, height = T.midHeight(e) * 2, track = EK.P_STACK })
end

-- ability damage that also counts for the passive
function EK.hit(T, player, e, amt)
    if e.isGrid or not T.validTarget(e) then return false end
    T.damage(player, e, amt, "magic", true)
    EK.resonate(T, player, e)
    return true
end

-- Timewinder's return: from the field back to Ekko at 2300, RecallDamage to everything it passes
function EK.qReturn(T, player, q)
    local p = T.state().p
    T.vfxStop(q.field)
    T.vfx("Ekko_Q_Aoe_Resolve", { pos = q.pos })
    T.play("sfx_Ekko_EkkoQReturn_OnMissileLaunch", 0.8)
    q.back = true
    q.hits = {}
    q.mis = T.vfx("Ekko_Q_Mis_Return", { pos = q.pos, dir = T.dirTo(q.pos, player.Position), height = 60, track = 5 })
end
function EK.qTick(T, player, q)
    local p = T.state().p
    if not q.back then
        q.left = q.left - 1
        if q.drift > 0 then
            local step = math.min(q.drift, T.perFrame(EK.Q_DRIFT / D.Q.dv.ExpandDuration))
            q.pos = q.pos + q.dir * step
            q.drift = q.drift - step
            T.moveVfx(q.field, q.pos, q.dir)
        end
        for _, e in ipairs(T.enemiesNear(q.pos, T.lu(EK.Q_FIELD))) do
            if not e.isGrid and T.validTarget(e) then
                T.slow(e, -T.val(D.Q.dv.SlowPercent, q.rank), 0.1)
                local h = GetPtrHash(e)
                if not q.slowed[h] then
                    q.slowed[h] = true
                    T.vfx("Ekko_Q_Slow_Avatar", { follow = e, track = q.left / T.FPS })
                end
            end
        end
        if q.left <= 0 then EK.qReturn(T, player, q) end
        return false
    end
    local d = player.Position - q.pos
    local len = d:Length()
    local step = T.perFrame(EK.Q_RET_SPEED)
    local dir = len > 0.01 and d * (1 / len) or q.dir
    for _, e in ipairs(T.inLine(q.pos, dir, math.min(step, len), T.lu(EK.Q_RET_W))) do
        local h = not e.isGrid and GetPtrHash(e)
        if h and not q.hits[h] and T.validTarget(e) then
            q.hits[h] = true
            if EK.hit(T, player, e, T.calc(D.Q, "RecallDamage", q.rank)) then
                T.vfx("Ekko_Q_Mis_Return_Tar", { follow = e, height = T.midHeight(e) })
                T.play("sfx_Ekko_EkkoQReturn_hit", 0.8)
            end
        end
    end
    if len <= step + player.Size then
        T.vfxStop(q.mis)
        T.vfx("Ekko_Q_Return_Catch", { model = true })
        T.play("sfx_Ekko_EkkoQReturn_catch", 0.8)
        T.play("sfx_Ekko_EkkoQReturn_buffdeactivate", 0.5)
        return true
    end
    q.pos = q.pos + dir * step
    T.moveVfx(q.mis, q.pos, dir)
    return false
end

-- Parallel Convergence: the device lands after DelayBeforeDetonation s; its sphere lasts SlowZoneDuration s,
-- slows SlowPercent and, if Ekko walks in, detonates: StunDuration s stun in AoERadius and TotalShield for 2 s
function EK.wTick(T, player, w)
    local sp = D.W
    local rad = T.lu(sp.dv.AoERadius)
    if w.wait > 0 then
        w.wait = w.wait - 1
        if w.wait == 0 then
            T.vfxStop(w.ind)
            T.play("sfx_Ekko_EkkoWMis_OnHitLocation", 0.8)
            T.play("sfx_Ekko_EkkoWMis_buffactivate", 0.8)
            w.sphere = T.vfx("Ekko_W_Detonate_Slow", { pos = w.at, track = sp.dv.SlowZoneDuration })
            w.left = T.frames(sp.dv.SlowZoneDuration)
        end
        return false
    end
    w.left = w.left - 1
    for _, e in ipairs(T.enemiesNear(w.at, rad)) do
        if not e.isGrid and T.validTarget(e) then T.slow(e, sp.dv.SlowPercent / 100, 0.1) end
    end
    if player.Position:Distance(w.at) <= rad then
        T.vfxStop(w.sphere)
        T.vfx("Ekko_W_Detonate", { pos = w.at })
        T.play("sfx_Ekko_EkkoW_buffactivate", 0.9)
        for _, e in ipairs(T.enemiesNear(w.at, rad)) do
            if not e.isGrid and T.validTarget(e) then
                T.stun(e, sp.dv.StunDuration)
                T.vfx("Ekko_W_Stun_Tar", { follow = e, height = T.midHeight(e) * 2, track = sp.dv.StunDuration })
            end
        end
        local p = T.state().p
        p.wSh = { sh = T.shield(T.calc(sp, "TotalShield", w.rank), EK.W_SHIELD_SECS),
                  fx = T.vfx("Ekko_W_Shield", { model = true, track = EK.W_SHIELD_SECS }) }
        T.play("sfx_Ekko_EkkoWShield_OnBuffActivate", 0.9)
        T.vo("vo_Ekko_EkkoWShield_OnBuffCast", 0.6)
        return true
    end
    if w.left <= 0 then T.vfxStop(w.sphere); return true end
    return false
end

-- Chronobreak: the afterimage marks where he was R_HISTORY s ago
function EK.ghostAt(T)
    local p = T.state().p
    local h = p.hist
    if #h == 0 then return nil end
    return h[1]
end

local kit = T.define("ekko", {
    base = { hp = 655, hpLvl = 99, regen = 9, regenLvl = 0.9, ad = 58, adLvl = 3, armor = 32, armorLvl = 4.2, mr = 32, mrLvl = 2.05, ms = 340, range = 125, as = 0.688, asLvl = 0.033, windupOffset = 0 },
    mana = { 280, 70, 1.4, 0.16 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "punkgenius_idle01", run = "punkgenius_run1", death = "punkgenius_death", runSpeed = 324.5,   -- the run clip's own speed (feet) x skin scale
        spawn = "punkgenius_deathrespawn",   -- played in the recall arrival beam
        len = {
            punkgenius_attack1 = 2.33, punkgenius_attack2 = 2.5, punkgenius_attack3 = 2.37, punkgenius_attack_p_1 = 2.17,
            punkgenius_attack_p_2 = 2.17, punkgenius_attack_p_3 = 2.17, punkgenius_attack_tower = 2.53, punkgenius_channel = 1.03,
            punkgenius_channelwndup = 1.37, punkgenius_crit = 2.43, punkgenius_dance = 5.43, punkgenius_dance_loop = 1.37,
            punkgenius_death = 6.93, punkgenius_deathrespawn = 14.5, punkgenius_idle01 = 5.53, punkgenius_idle01_to_idle2 = 3.3,
            punkgenius_idle02 = 8.6, punkgenius_idle03 = 11.5, punkgenius_idle_in = 0.87, punkgenius_joke = 9.4,
            punkgenius_joke_loop = 0.73, punkgenius_laugh = 3.77, punkgenius_recall = 8.7, punkgenius_run1 = 1.1,
            punkgenius_run_alt_b = 2.17, punkgenius_run_haste = 1.03, punkgenius_run_in2 = 2.33, punkgenius_spell1 = 0.67,
            punkgenius_spell1_catch = 1.77, punkgenius_spell1_catch_standing = 1.03, punkgenius_spell1_to_idle = 0.7, punkgenius_spell1_to_run = 1.1,
            ["punkgenius_spell1_to_run_-90"] = 1.1, punkgenius_spell2 = 3.03, punkgenius_spell2_cast = 1.53, punkgenius_spell3 = 0.27,
            punkgenius_spell3_attack = 1.97, punkgenius_spell3_dash_to_idle = 1.33, punkgenius_spell3_dash_to_run = 1.57, punkgenius_spell3_run = 1.1,
            punkgenius_spell4 = 0.83, punkgenius_spell4_end = 1.13, punkgenius_spell4_end_to_idle = 0.63, punkgenius_spell4_end_to_run = 1.53,
            punkgenius_taunt = 4.77, punkgenius_taunt_loop = 1.03,
        },
        impact = { punkgenius_attack1 = 8, punkgenius_attack2 = 8, punkgenius_attack3 = 8, punkgenius_attack_p_3 = 8, punkgenius_crit = 11,
                   punkgenius_spell3_attack = 21 },   -- castFrame
    },
    attack = {
        anims = { "punkgenius_attack1", "punkgenius_attack2", "punkgenius_attack3" }, crit = "punkgenius_crit",   -- attackAnim picks (P_3 on a third Resonance hit)
        snd = { "sfx_Ekko_EkkoBasicAttack", "sfx_Ekko_EkkoBasicAttack2", "sfx_Ekko_EkkoBasicAttack3" },
        hit = "Ekko_BA_Hit_Tar", critHit = "Ekko_Crit_Attack",
    },
    greet = "vo_Ekko_Move2DFirst",
    killVo = "vo_Ekko_Laugh3DGeneral",
    -- Z-Drive Resonance: EK.resonate on every attack and damaging ability hit
    passive = {
        name = "Z-Drive Resonance",
        dv = { ModesMultiplier = 1, MonsterMod = 2.7, LockoutTime = 4 },
        calc = {
            BonusMS = function(T, v, c) return T.breakpoints(0.5, 0, { { 6, 0, 0.1 }, { 11, 0, 0.1 }, { 16, 0, 0.1 } }) end,
            ThreeHitDamage = function(T, v, c) return (T.breakpoints(30, 10, { { 7, 5, 0 } }) + 0.8 * T.ap()) * (v("ModesMultiplier")) end,
            SpeedDuration = function(T, v, c) return T.breakpoints(2, 0, { { 6, 0, 0.5 }, { 11, 0, 0.5 } }) end,
        },
        pct = { BonusMS = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Timewinder: a device through everything (700 at 1650) that opens on a champion or at the end into a slowing
    -- field (EK.qTick), then flies back to him at 2300 hitting everything again
    Q = {
        name = "Timewinder", spell = "EkkoQ",
        kind = "custom",
        cd = { 9.5, 9, 8.5, 8, 7.5, 7, 7 }, cost = { 50, 60, 70, 80, 90, 100 }, cast = 0.25, anim = "punkgenius_spell1", range = EK.Q_EXPAND, width = EK.Q_W, speed = EK.Q_SPEED,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Ekko_EkkoQ_cast3D",
        dv = { OutgoingDamage = { 65, 80, 95, 110, 125, 140, 155 }, ReturnDamage = { 15, 40, 65, 90, 115, 140, 165 }, SlowPercent = { -0.25, -0.4, -0.45, -0.5, -0.55, -0.6, -0.67 }, SlowZoneRadius = 165, ExpandDuration = 1.75, Effect1Amount = { 55, 70, 85, 100, 115, 130, 145 }, Effect2Amount = { -0.25, -0.4, -0.45, -0.5, -0.55, -0.6, -0.67 }, Effect3Amount = { 15, 40, 65, 90, 115, 140, 165 }, Effect4Amount = 100, Effect6Amount = 165, Effect7Amount = 1.75 },
        calc = {
            InitialDamage = function(T, v, c) return v("OutgoingDamage") + 0.3 * T.ap() end,
            RecallDamage = function(T, v, c) return v("ReturnDamage") + 0.7 * T.ap() end,
        },
        fire = function(T, ctx)
            local player, sp, r, p = ctx.player, ctx.sp, ctx.rank, T.state().p
            T.play("sfx_Ekko_EkkoQ_OnCast", 0.9)
            T.play("sfx_Ekko_EkkoQMis_OnMissileLaunch", 0.8)
            ctx.hits = {}
            local m
            m = T.launch(ctx, { dir = ctx.dir, range = EK.Q_EXPAND, speed = EK.Q_SPEED, width = EK.Q_W, pierce = true, height = 60, vfx = "Ekko_Q_Mis_Throw",
                spec = { onHit = function(T, c, e)
                    if not EK.hit(T, player, e, T.calc(sp, "InitialDamage", r)) then return end
                    T.vfx("Ekko_Q_Mis_Tar", { follow = e, height = T.midHeight(e) })
                    T.play("sfx_Ekko_EkkoQMis_hit", 0.8)
                    if T.isChampion(e) then m.left = 0 end   -- it opens on the first champion
                end } })
            m.onEnd = function(T)
                T.play("sfx_Ekko_EkkoQMis_buffactivate", 0.8)
                p.q[#p.q + 1] = { pos = m.pos, dir = ctx.dir, rank = r, left = T.frames(sp.dv.ExpandDuration), drift = T.lu(EK.Q_DRIFT), slowed = {},
                    field = T.vfx("Ekko_Q_Aoe_Dilation", { pos = m.pos, dir = ctx.dir, track = sp.dv.ExpandDuration + 0.2 }) }
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Parallel Convergence: passive missing-health damage on low targets (onAutoHit); the device lands 3 s later at
    -- the cursor (within 1600) as a 375 sphere for 1.5 s; walking into it detonates it (EK.wTick)
    W = {
        name = "Parallel Convergence", spell = "EkkoW",
        kind = "custom",
        cd = { 24, 22, 20, 18, 16, 14, 14 }, cost = { 30, 35, 40, 45, 50, 50 }, cast = 0.25, anim = "punkgenius_spell2_cast", range = 1600, radius = 375,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Ekko_EkkoW_cast3D",
        dv = { BaseOnHitDamage = 3, BelowHealthThreshold = 0.3, OnHitMinMinionDamage = 15, OnHitMaxMinionDamage = 150, AoERadius = 375, StunDuration = 2.25, ShieldBase = { 80, 100, 120, 140, 160, 180, 200 }, SlowZoneDuration = 1.5, DelayBeforeDetonation = 3, DelayBeforeEnemyCanSee = 2, SlowPercent = 40, Effect1Amount = 375, Effect2Amount = 2.25, Effect3Amount = 3, Effect4Amount = { 80, 100, 120, 140, 160, 180, 200 }, Effect5Amount = 150, Effect6Amount = 15, Effect7Amount = 1.5, Effect8Amount = 3, Effect9Amount = 2, Effect10Amount = 40 },
        calc = {
            MissingHealthPercent = function(T, v, c) return (v("BaseOnHitDamage") + 0.03 * T.ap()) * (0.01) end,
            TotalShield = function(T, v, c) return v("ShieldBase") + 1.5 * T.ap() end,
        },
        pct = { MissingHealthPercent = true },
        fire = function(T, ctx)
            local player, sp, p = ctx.player, ctx.sp, T.state().p
            local to = ctx.point or ctx.aim
            local wait = sp.dv.DelayBeforeDetonation
            T.play("sfx_Ekko_EkkoW_OnCast", 0.9)
            T.vfx("Ekko_W_Cas", { model = true })
            T.vfx("Ekko_W_Branch_Timeline", { pos = player.Position, dir = ctx.dir, track = wait - EK.W_FLIGHT })
            p.w[#p.w + 1] = { at = to, rank = ctx.rank, wait = T.frames(wait), ind = T.vfx("Ekko_W_Indicator", { pos = to, track = wait }), launched = false,
                from = player.Position, flight = T.frames(wait - EK.W_FLIGHT) }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Phase Dive: a 350 dash to the cursor; for BuffDuration s his next attack has +300 range, blinks him beside
    -- the target and deals TotalDamage more (attackAnim / onAutoHit)
    E = {
        name = "Phase Dive", spell = "EkkoE",
        kind = "custom",
        cd = { 9.5, 9, 8.5, 8, 7.5, 7, 7 }, cost = { 40, 45, 50, 55, 60, 60 }, cast = 0, anim = "punkgenius_spell3", range = 350,
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Ekko_EkkoE_cast3D",
        dv = { BaseDamage = { 25, 50, 75, 100, 125, 150, 175 }, DashDistance = 350, BuffDuration = 3, AttackRangeIncrease = 300, Effect1Amount = { 25, 50, 75, 100, 125, 150, 175 }, Effect2Amount = 350, Effect3Amount = 3, Effect4Amount = 300 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.4 * T.ap() end,
        },
        fire = function(T, ctx)
            local player, sp, p = ctx.player, ctx.sp, T.state().p
            local to = T.clamp(player.Position, ctx.aim, sp.dv.DashDistance)
            T.play("sfx_Ekko_EkkoE_OnCast", 0.9)
            T.vfx("Ekko_E_Vanish", { pos = player.Position })
            local blur = T.vfx("Ekko_E_Roll_Blur", { model = true, track = 1 })
            T.dash(ctx, to, EK.E_SPEED, { onEnd = function(T)
                T.vfxStop(blur)
                T.vfx("Ekko_E_Appear", { model = true })
                T.playAction("punkgenius_spell3_dash_to_idle", 1, ctx.dir, true)
                T.play("sfx_Ekko_EkkoEAttackBuff_OnBuffActivate", 0.8)
                if p.eFx then T.vfxStop(p.eFx) end
                p.eBuff = T.frames(sp.dv.BuffDuration)
                p.eRank = ctx.rank
                p.eFx = T.vfx("Ekko_E_Weapon_Glow", { model = true, track = sp.dv.BuffDuration })
                T.resetAttack()
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Chronobreak: stasis for 0.5 s, then he is back where he was 4 s ago (the afterimage), TotalDamage in AoERadius
    -- and TotalBaseHeal, +3% for each 1% of max Health lost in those 4 s
    R = {
        name = "Chronobreak", spell = "EkkoR",
        kind = "self",
        cd = { 110, 110, 80, 50, 50, 50, 50 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0, anim = "punkgenius_spell4",
        snd = { cast = false, mis = false, hit = false },
        vo = "vo_Ekko_EkkoR_cast3D", voChance = 1,
        dv = { Damage = { 50, 200, 350, 500, 650, 800, 950 }, FlatHeal = { 50, 100, 150, 200, 250, 300, 350 }, AoERadius = 375, PercentHealAmpPerPercentMissingHealth = 3 },
        calc = {
            TotalDamage = function(T, v, c) return v("Damage") + 1.75 * T.ap() end,
            TotalBaseHeal = function(T, v, c) return v("FlatHeal") + 0.6 * T.ap() end,
        },
        canCast = function(T, ctx) return EK.ghostAt(T) ~= nil end,
        fire = function(T, ctx)
            local player, sp, r, p = ctx.player, ctx.sp, ctx.rank, T.state().p
            local g = EK.ghostAt(T)
            local lost = math.max(0, g.hp - T.H.hp) / T.maxHp()
            local dest = g.pos
            p.rStasis = true
            T.play("sfx_Ekko_EkkoR_OnCast", 0.9)
            T.play("sfx_Ekko_EkkoR_buffactivate", 0.8)
            T.vfx("Ekko_R_Disappear", { pos = player.Position })
            T.vfx("Ekko_R_ChargeUp", { pos = dest, track = EK.R_STASIS + 0.2 })
            T.vfx("Ekko_R_ChargeIndicator", { pos = dest, track = EK.R_STASIS + 0.2 })
            T.channel({ key = "R", seconds = EK.R_STASIS, once = true, lock = true, onEnd = function()
                p.rStasis = nil
                player.Position = T.room():FindFreeTilePosition(dest, 0)
                player.Velocity = Vector(0, 0)
                T.playAction("punkgenius_spell4_end", 1, ctx.dir, true)
                T.play("sfx_Ekko_EkkoR_buffdeactivate", 0.9)
                T.vfx("Ekko_R_AOERing", { pos = dest })
                T.vfx("Ekko_R_Tar_Impact", { pos = dest })
                for _, e in ipairs(T.enemiesNear(dest, T.lu(sp.dv.AoERadius))) do
                    if EK.hit(T, player, e, T.calc(sp, "TotalDamage", r)) then T.vfx("Ekko_R_Tar", { follow = e, height = T.midHeight(e) }) end
                end
                T.heal(player, T.calc(sp, "TotalBaseHeal", r) * (1 + math.min(1, lost) * sp.dv.PercentHealAmpPerPercentMissingHealth))
                p.hist = {}
            end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { res = {}, lock = {}, q = {}, w = {}, hist = {}, eBuff = 0 } end,
        range = function(T, player, r) if T.state().p.eBuff > 0 then return r + D.E.dv.AttackRangeIncrease end end,
        attackAnim = function(T, n, player, t)
            local p = T.state().p
            if p.eBuff > 0 and not t.isGrid and T.validTarget(t) then
                -- Phase Dive's strike: he blinks beside the target
                p.eBuff, p.eStrike = 0, true
                T.vfxStop(p.eFx); p.eFx = nil
                T.vfx("Ekko_E_Vanish", { pos = player.Position })
                local d = T.dirTo(t.Position, player.Position)
                player.Position = T.room():FindFreeTilePosition(t.Position + d * (t.Size + player.Size + T.lu(EK.E_BLINK_GAP) * 0.5), 0)
                player.Velocity = Vector(0, 0)
                T.vfx("Ekko_E_Appear", { model = true })
                T.vfx("Ekko_E_Blur", { model = true })
                T.vo("vo_Ekko_EkkoEAttack_cast3D", 0.8)
                return "punkgenius_spell3_attack", "sfx_Ekko_EkkoEAttack"
            end
            p.eStrike = false
            local r = not t.isGrid and p.res[GetPtrHash(t)]
            if r and r.n == 2 then return "punkgenius_attack_p_3", "sfx_Ekko_EkkoBasicAttackP3" end
            local i = n % 3 + 1
            T.vo(({ "vo_Ekko_EkkoBasicAttack_cast3D", "vo_Ekko_EkkoBasicAttack2_cast3D", "vo_Ekko_EkkoBasicAttack3_cast3D" })[i], 0.1)
            return ({ "punkgenius_attack1", "punkgenius_attack2", "punkgenius_attack3" })[i],
                ({ "sfx_Ekko_EkkoBasicAttack", "sfx_Ekko_EkkoBasicAttack2", "sfx_Ekko_EkkoBasicAttack3" })[i]
        end,
        onAutoHit = function(T, player, t)
            local p = T.state().p
            if t.isGrid or not T.validTarget(t) then return end
            if p.eStrike then
                p.eStrike = false
                T.damage(player, t, T.calc(D.E, "TotalDamage", p.eRank or 1), "magic")
                T.vfx("Ekko_E_Tar", { follow = t, height = T.midHeight(t) })
            end
            -- Parallel Convergence's passive: missing health below 30%, at least 15, at most 150 off champions
            local rw = T.rank("W")
            if rw > 0 and T.validTarget(t) then
                local hp, mx = T.leagueHp(t)
                if hp < mx * D.W.dv.BelowHealthThreshold then
                    local amt = T.calc(D.W, "MissingHealthPercent", rw) * (mx - hp)
                    amt = math.max(D.W.dv.OnHitMinMinionDamage, amt)
                    if not T.isChampion(t) then amt = math.min(D.W.dv.OnHitMaxMinionDamage, amt) end
                    T.damage(player, t, amt, "magic")
                    T.vfx("Ekko_W_Crit_Tar", { follow = t, height = T.midHeight(t) })
                end
            end
            EK.resonate(T, player, t)
        end,
        ignoreHit = function(T) local K = T.state(); return K ~= nil and K.p.rStasis == true end,
        modelScale = function(T) if T.state().p.rStasis then return 0.02 end end,
        tick = function(T, player)
            local p = T.state().p
            for h, r in pairs(p.res) do
                r.left = r.left - 1
                if r.left <= 0 or not T.validTarget(r.e) then T.vfxStop(r.fx); p.res[h] = nil end
            end
            for i = #p.q, 1, -1 do
                if EK.qTick(T, player, p.q[i]) then table.remove(p.q, i) end
            end
            for i = #p.w, 1, -1 do
                local w = p.w[i]
                if not w.launched and w.wait <= T.frames(EK.W_FLIGHT) then   -- the afterimage bats the device over
                    w.launched = true
                    T.play("sfx_Ekko_EkkoWMis_OnMissileLaunch", 0.7)
                    T.vfx("Ekko_W_TimeDevice_Mis", { pos = w.from, targetPos = w.at, height = 60, track = EK.W_FLIGHT })
                end
                if EK.wTick(T, player, w) then table.remove(p.w, i) end
            end
            local ws = p.wSh
            if ws and ws.sh and ws.sh.left <= 0 then T.vfxStop(ws.fx); T.play("sfx_Ekko_EkkoWShield_OnBuffDeactivate", 0.5); p.wSh = nil end
            if p.eBuff > 0 then
                p.eBuff = p.eBuff - 1
                if p.eBuff <= 0 then T.vfxStop(p.eFx); p.eFx = nil end
            end
            -- Chronobreak's afterimage: where he was R_HISTORY s ago
            if not p.rStasis then
                p.hist[#p.hist + 1] = { pos = Vector(player.Position.X, player.Position.Y), hp = T.H.hp }
                while #p.hist > T.frames(EK.R_HISTORY) do table.remove(p.hist, 1) end
            end
            local g = EK.ghostAt(T)
            local show = g and T.rank("R") > 0 and T.state().s.R.cd <= 0 and not p.rStasis
            if show then
                if not p.ghost then p.ghost = T.vfx("Ekko_R_TrailEnd", { pos = g.pos, track = 999 }) end
                T.moveVfx(p.ghost, g.pos, Vector(1, 0))
            elseif p.ghost then
                T.vfxStop(p.ghost); p.ghost = nil
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            for _, r in pairs(p.res) do T.vfxStop(r.fx) end
            for _, q in ipairs(p.q) do T.vfxStop(q.field); T.vfxStop(q.mis) end
            for _, w in ipairs(p.w) do T.vfxStop(w.ind); T.vfxStop(w.sphere) end
            if p.ghost then T.vfxStop(p.ghost) end
            p.res, p.lock, p.q, p.w, p.hist, p.ghost, p.rStasis = {}, {}, {}, {}, {}, nil, nil
        end,
    },
}) D = kit.def
