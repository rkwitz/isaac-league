-- Vladimir. Numbers from ../reference/league/vladimir (scripts/champ_info.py vladimir), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local VL = {}
-- Crimson Pact: 1 AP per 30 bonus health and 1.6 bonus health per AP, neither counting what the other gave
function VL.pact()
    local p = T.state().p
    p.pactAp = math.max(0, (T.bonusHp() - p.pactHp)) / D.passive.dv.HPforAP
    local hp = D.passive.dv.APRatioBonusHP * math.max(0, T.ap() - p.pactAp)
    if math.abs(hp - p.pactHp) >= 1 then
        p.pactHp = hp
        T.buff("Pact", { hp = hp, seconds = 1e6 })   -- only his max health rises
    end
end
function VL.pooled() return T.state().p.pool ~= nil end
function VL.canAct() return not VL.pooled() end
-- Tides of Blood's release: a nova of bolts (4000 speed), one per enemy within 600, for damage between its minimum
-- and maximum by charge time (full after 1 s); a 1 s charge also slows them for 0.5 s
function VL.release(player, reason)
    local p = T.state().p
    local c = p.tides
    if not c then return end
    p.tides = nil
    T.state().s.E.recast = nil
    T.startCd("E")
    T.vfxStop(c.fx); T.vfxStop(c.fx2)
    if p.tSlow then T.recache() end
    p.tSlow = nil
    local sp, r = D.E, c.ctx.rank
    local f = math.min(1, c.t / T.frames(sp.dv.TimetoRampMaxDamage))
    local full = f >= 1
    local dmg = T.calc(sp, "MinDamageTooltip", r) + (T.calc(sp, "MaxDamageTooltip", r) - T.calc(sp, "MinDamageTooltip", r)) * f
    T.playAction("vladimir_spell3_cast", 1, nil, true)
    T.vfx("Vladimir_E_Blast", { model = true })
    T.play(full and "sfx_Vladimir_VladimirE_charged_onmissilelaunch" or "sfx_Vladimir_VladimirE_onmissilelaunch", 0.9)
    c.ctx.hits = {}
    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.range))) do
        if not e.isGrid then
            T.launch(c.ctx, { target = e, speed = sp.dv.BoltSpeed, vfx = "Vladimir_E_mis", height = 80, onArrive = function(T, cx, x)
                T.hit(cx, x, 1, { dmg = function() return dmg end, dmgType = "magic", vfx = { hit = "Vladimir_E_tar" },
                    snd = { hit = full and "sfx_Vladimir_VladimirE_charged_hit" or "sfx_Vladimir_VladimirE_hit" } })
                if full then T.slow(x, T.calc(sp, "SlowPercent", r) / 100, sp.dv.SlowTime) end
            end })
        end
    end
end

local kit = T.define("vladimir", {
    base = { hp = 600, hpLvl = 110, regen = 7, regenLvl = 0.6, ad = 55, adLvl = 3, armor = 24, armorLvl = 4.5, mr = 30, mrLvl = 1.3, ms = 330, range = 450, as = 0.658, asLvl = 0.02, windupOffset = 0 },
    -- no mana: his abilities cost health
    anims = {
        idle = "vladimir_idle1", run = "vladimir_run", death = "vladimir_death", runSpeed = 509.8,   -- the run clip's own speed (feet) x skin scale (run_underground is Sanguine Pool's)
        spawn = "vladimir_spell2_up",   -- played in the recall arrival beam
        len = {
            recall = 10.03, vladimir_attack1 = 1.03, vladimir_attack2 = 1.03, vladimir_channel = 1.03,
            vladimir_channel_windup = 1.03, vladimir_dance = 4.77, vladimir_death = 4.7, vladimir_idle1 = 1.7,
            vladimir_idle1_underground = 1.7, vladimir_idle2 = 3.03, vladimir_idle3 = 4.03, vladimir_laugh = 5.2,
            vladimir_run = 1.63, vladimir_run_underground = 0.83, vladimir_spell1 = 1.37, vladimir_spell2 = 3.53,
            vladimir_spell2_down = 3.53, vladimir_spell2_up = 1.03, vladimir_spell3_cast = 1.5, vladimir_spell3_run_cast = 1.5,
            vladimir_spell3_run_windup = 3.37, vladimir_spell3_windup = 3.37, vladimir_spell4 = 1.03, vladimir_taunt = 4.87,
        },
        impact = { vladimir_attack1 = 9, vladimir_attack2 = 9 },   -- castFrame
    },
    attack = {
        anims = { "vladimir_attack1", "vladimir_attack2", "vladimir_attack1", "vladimir_attack2" }, crit = "vladimir_attack2",
        snd = { "sfx_Vladimir_VladimirBasicAttack", "sfx_Vladimir_VladimirBasicAttack2", "sfx_Vladimir_VladimirBasicAttack3", "sfx_Vladimir_VladimirBasicAttack4" },
        missile = { vfx = "Vladimir_BA_mis", speed = 1600 },
        hit = "Vladimir_BA_tar", critHit = "Vladimir_BA_tar_crit_01",
    },
    greet = "vo_Vladimir_Move2DStandard",
    killVo = "vo_Vladimir_Laugh3DGeneral",
    passive = {
        name = "Crimson Pact",
        dv = { HPforAP = 30, APRatioBonusHP = 1.6 },
        calc = {
            ApproximateAPBonusAvoidingRecursion = function(T, v, c) return T.state().p.pactAp or 0 end,
            ApproximateHPBonusAvoidingRecursion = function(T, v, c) return T.state().p.pactHp or 0 end,
        },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Transfusion: magic damage to an enemy within 600 and a heal. Every second cast builds Crimson Rush: for 2.5 s
    -- the next one deals 185% and heals more (+30 -> 220 by level, a straight line here: the bin's curve is a hashed
    -- calc, plus EmpoweredHealPercent of missing health), and he gains MovementSpeedOnQ2 speed fading over 0.5 s
    Q = {
        name = "Transfusion", spell = "VladimirQ",
        kind = "target",
        cd = { 10.1, 9, 7.9, 6.8, 5.7, 4.6, 3.5 }, cast = 0.25, anim = "vladimir_spell1", range = 600,
        vfx = { cast = "Vladimir_Q_cas" },
        dv = { HealAPRatio = 0.35, BaseDamage = { 60, 80, 100, 120, 140, 160, 180 }, BaseHeal = { 15, 20, 25, 30, 35, 40, 45 }, Empowered___HealPer100AP_0_1_ = 0.04, DamagePercentAmp = 85, FrenzyDuration = 2.5, MinionHealPercent = 35, Effect1Amount = { 60, 80, 100, 120, 140, 160, 180 }, Effect2Amount = { 15, 20, 25, 30, 35, 40, 45 }, Effect5Amount = 5, Effect6Amount = 0.04, Effect7Amount = 85, Effect8Amount = 2.5, Effect9Amount = 35, SurgeFade = 0.5 },
        calc = {
            BaseDamageTooltip = function(T, v, c) return v("BaseDamage") + 0.6 * T.ap() end,
            BaseHealTooltip = function(T, v, c) return v("BaseHeal") + v("HealAPRatio") * T.ap() end,
            EmpoweredDamageTooltip = function(T, v, c) return (c("BaseDamageTooltip")) * (1.85) end,
            EmpoweredHealPercentTooltip = function(T, v, c) return (c("EmpoweredHealPercent")) * (1) end,
            EmpoweredHealTooltip = function(T, v, c) return T.byLevel(30, 220) end,
            EmpoweredHealPercent = function(T, v, c) return (5 + 0.04 * T.ap()) * (0.01) end,
            MovementSpeedOnQ2 = function(T, v, c) return T.breakpoints(10, 0, { { 6, 0, 10 }, { 11, 0, 10 }, { 16, 0, 10 }, { 21, 0, 10 }, { 26, 0, 10 } }) end,
        },
        pct = { EmpoweredHealPercent = true },
        canCast = function() return VL.canAct() end,
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, t, player, p = ctx.sp, ctx.rank, ctx.target, ctx.player, T.state().p
            if not T.validTarget(t) then return end
            local surge = p.frenzy ~= nil
            T.vo("vo_Vladimir_VladimirQ_cast3D")
            T.hit(ctx, t, 1, { dmg = { calc = surge and "EmpoweredDamageTooltip" or "BaseDamageTooltip", type = "magic" },
                vfx = { hit = "Vladimir_Q_tar" }, snd = { hit = "sfx_Vladimir_VladimirQ_OnHit" } })
            if surge then T.vfx("Vladimir_Q_Strokes", { follow = t, height = T.midHeight(t) }) end
            local heal = T.calc(sp, "BaseHealTooltip", r)
            if surge then
                heal = heal + T.calc(sp, "EmpoweredHealTooltip", r) + T.calc(sp, "EmpoweredHealPercent", r) * math.max(0, T.maxHp(player) - T.H.hp)
                T.vfxStop(p.frenzy.fx)
                p.frenzy = nil
                T.play("sfx_Vladimir_VladimirQFrenzy_OnBuffDeactivate", 0.7)
            end
            T.play("sfx_Vladimir_VladimirTransfusionHeal_OnMissileLaunch", 0.7)
            T.heal(player, heal)
            T.vfx("Vladimir_Q_heal_tar", { model = true })
            p.rush = surge and 0 or p.rush + 1
            if p.rush >= 2 then
                p.rush = 0
                p.frenzy = { left = T.frames(sp.dv.FrenzyDuration), fx = T.vfx("Vladimir_Q_Buf", { model = true, track = sp.dv.FrenzyDuration }) }
                p.surge = { left = T.frames(sp.dv.SurgeFade), amt = T.calc(sp, "MovementSpeedOnQ2", r) / 100 }
                T.play("sfx_Vladimir_VladimirQFrenzy_start", 0.8)
                T.recache()
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Sanguine Pool (15% current health): 2 s in a pool of blood, untargetable (nothing hits him) and ghosted, no
    -- attacks or casts, 37.5% speed fading over 1 s. Enemies in the pool (350, the wiki's; the bin's castRadius is
    -- 500) are slowed 40% and take a quarter of TotalDamage every 0.5 s (from the start); he heals 30% of it.
    W = {
        name = "Sanguine Pool", spell = "VladimirSanguinePool",
        kind = "self",
        cd = { 31, 28, 25, 22, 19, 16, 16 }, anim = "vladimir_spell2_down", radius = 350,
        dv = { MinionHealingMod = 0.6, BaseDamage = { 25, 80, 135, 190, 245, 300, 355 }, HealthCost = 0.15, BonusHealthRatio = 0.15, MoveSpeedMod = -0.4, VampPercent = 0.3, HasteBoost = 0.375, HasteDuration = 1, Duration = 2, TickRate = 0.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("BonusHealthRatio") * T.bonusHp() end,
            TotalHeal = function(T, v, c) return (c("TotalDamage")) * (v("VampPercent")) end,
        },
        canCast = function() return VL.canAct() and not T.state().p.tides end,
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            T.H.hp = math.max(1, T.H.hp * (1 - sp.dv.HealthCost))
            T.play("sfx_Vladimir_VladimirSanguinePool_OnBuffActivate", 0.8)
            p.pool = { ctx = ctx, t = 0, ticks = 0, fx = T.vfx("Vladimir_W_buf", { model = true, track = sp.dv.Duration }) }
            T.S.attackTarget = nil
            T.recache()
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Tides of Blood: charges (up to 1.5 s, recast to let go early) for 8% of his max health, paid as it charges and
    -- not below 12%; after 1 s he's 20% slower. Release: VL.release.
    E = {
        name = "Tides of Blood", spell = "VladimirE",
        kind = "self", cdAfter = true,
        cd = { 15, 13, 11, 9, 7, 5, 5 }, range = 600, radius = 600,
        dv = { SlowPercent = { 35, 40, 45, 50, 55, 60, 65 }, MaxHealthCost = 8, BaseDamage = { 15, 30, 45, 60, 75, 90, 105 }, TotalMaxHPDamage = 6, MaxChannelTime = 1.5, TimetoRampMaxDamage = 1, BaseMaxDamage = { 30, 60, 90, 120, 150, 180, 210 }, Effect2Amount = 8, Effect3Amount = { 15, 30, 45, 60, 75, 90, 105 }, Effect4Amount = 6, Effect5Amount = 150, Effect7Amount = 1.5, Effect8Amount = 1, Effect9Amount = { 35, 40, 45, 50, 55, 60, 65 }, Effect10Amount = { 30, 60, 90, 120, 150, 180, 210 }, BoltSpeed = 4000, SlowTime = 0.5, SelfSlow = 0.2, CostFloor = 0.12 },
        calc = {
            MinDamageTooltip = function(T, v, c) return v("BaseDamage") + 0.015 * T.maxHp() + 0.35 * T.ap() end,
            MaxDamageTooltip = function(T, v, c) return v("BaseMaxDamage") + 0.06 * T.maxHp() + 0.8 * T.ap() end,
            ChargeHealthTooltip = function(T, v, c) return 0.08 * T.maxHp() end,
        },
        canCast = function() return VL.canAct() end,
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, p = ctx.sp, T.state().p
            T.vo("vo_Vladimir_VladimirE_cast3D")
            T.play("sfx_Vladimir_VladimirE_OnBuffActivate", 0.8)
            p.tides = { ctx = ctx, t = 0, fx = T.vfx("Vladimir_E_bloodball", { model = true, track = sp.dv.MaxChannelTime }),
                        fx2 = T.vfx("Vladimir_E_Indicator_Self", { model = true, track = sp.dv.MaxChannelTime }) }
            T.state().s.E.recast = { left = T.frames(sp.dv.MaxChannelTime) + 5 }
        end,
        recast = function(T, rc, player) VL.release(player, "recast"); return true end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Hemoplague: enemies within 375 of the point take 10% more damage for 4 s, then Damage magic. He heals Damage
    -- for the first champion it hits and 40% of it for each one after (League gives nothing for other monsters).
    R = {
        name = "Hemoplague", spell = "VladimirHemoplague",
        kind = "circle",
        cd = 120, cast = 0.3889, anim = "vladimir_spell4", range = 625, radius = 375,
        dv = { BaseDamage = { 150, 150, 250, 350, 0, 0, 0 }, DamageAmp = 10, VampPercentFirstChamp = 100, Duration = { 4, 4, 4, 4, 0, 0, 0 }, VampPercentAdditionalChamp = 40, Effect1Amount = { 150, 150, 250, 350, 0, 0, 0 }, Effect2Amount = 10, Effect3Amount = 100, Effect4Amount = { 4, 4, 4, 4, 0, 0, 0 }, Effect5Amount = 40 },
        calc = {
            Damage = function(T, v, c) return v("BaseDamage") + 0.7 * T.ap() end,
            SecondaryHealingTooltip = function(T, v, c) return (c("Damage")) * (0.4) end,
        },
        canCast = function() return VL.canAct() end,
        snd = { mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, p = ctx.sp, ctx.rank, T.state().p
            local pos = ctx.point
            local secs = T.calc(sp, "Duration", r)
            T.vo("vo_Vladimir_VladimirHemoplague_cast3D")
            T.vfx("Vladimir_VladHemoPlague_cas", { pos = pos })
            T.vfx("Vladimir_R_AoE_nova", { pos = pos })
            local list = {}
            for _, e in ipairs(T.enemiesNear(pos, T.lu(sp.radius))) do
                if not e.isGrid then
                    list[#list + 1] = e
                    p.plague[GetPtrHash(e)] = { e = e, left = T.frames(secs), fx = T.vfx("Vladimir_R_debuff", { follow = e, height = T.midHeight(e) * 2, track = secs }) }
                end
            end
            if #list > 0 then T.play("sfx_Vladimir_VladimirHemoplagueDebuff_OnBuffActivate", 0.8) end
            p.later[#p.later + 1] = { left = T.frames(secs), f = function()
                ctx.hits = {}
                local champs = 0
                for _, e in ipairs(list) do
                    local h = GetPtrHash(e)
                    p.plague[h] = nil
                    if T.validTarget(e) then
                        if T.isChampion(e) then champs = champs + 1 end
                        T.hit(ctx, e, 1, { dmg = { calc = "Damage", type = "magic" }, vfx = { hit = "Vladimir_R_damageproc" }, snd = { hit = "sfx_Vladimir_VladimirHemoplague_hit" } })
                    end
                end
                T.play("sfx_Vladimir_VladimirHemoplagueDebuff_buffdeactivate", 0.7)
                if champs > 0 then
                    local d = T.calc(sp, "Damage", r)
                    T.heal(ctx.player, d * (sp.dv.VampPercentFirstChamp + sp.dv.VampPercentAdditionalChamp * (champs - 1)) / 100)
                    T.vfx("Vladimir_R_heal_tar", { model = true })
                    T.play("sfx_Vladimir_VladimirHemoplague_heal", 0.8)
                end
            end }
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { pactAp = 0, pactHp = 0, rush = 0, plague = {}, later = {} } end,
        ap = function(T) local p = T.state() and T.state().p; return p and p.pactAp or 0 end,
        -- Hemoplague: the infected take 10% more (from him: Isaac's other damage isn't his to scale)
        dealing = function(T, e, dmg)
            if T.state().p.plague[GetPtrHash(e)] then return dmg * (1 + D.R.dv.DamageAmp / 100) end
            return dmg
        end,
        -- in the pool nothing touches him
        ignoreHit = function(T) return VL.pooled() end,
        ghost = function(T) return VL.pooled() end,
        noAttack = function() return VL.pooled() end,
        speedMult = function(T)
            local p, m = T.state().p, 1
            if p.pool then m = m * (1 + D.W.dv.HasteBoost * math.max(0, 1 - p.pool.t / T.frames(D.W.dv.HasteDuration))) end
            if p.surge then m = m * (1 + p.surge.amt * p.surge.left / T.frames(D.Q.dv.SurgeFade)) end
            if p.tSlow then m = m * (1 - D.E.dv.SelfSlow) end
            return m
        end,
        locomotion = function(T, moving)
            local p = T.state().p
            if p.pool then return moving and "vladimir_run_underground" or "vladimir_idle1_underground", 448.2 end
            if p.tides then return moving and "vladimir_spell3_run_windup" or "vladimir_spell3_windup", D.anims.runSpeed end
        end,
        tick = function(T, player)
            local p = T.state().p
            VL.pact()
            if p.frenzy then
                p.frenzy.left = p.frenzy.left - 1
                if p.frenzy.left <= 0 then T.vfxStop(p.frenzy.fx); p.frenzy = nil; T.play("sfx_Vladimir_VladimirQFrenzy_OnBuffDeactivate", 0.7) end
            end
            if p.surge then
                p.surge.left = p.surge.left - 1
                if p.surge.left <= 0 then p.surge = nil end
                T.recache()
            end
            local pool = p.pool
            if pool then
                local sp = D.W
                if pool.t % T.frames(sp.dv.TickRate) == 0 and pool.ticks < sp.dv.Duration / sp.dv.TickRate then
                    pool.ticks = pool.ticks + 1
                    local per = T.calc(sp, "TotalDamage", pool.ctx.rank) * sp.dv.TickRate / sp.dv.Duration
                    for _, e in ipairs(T.enemiesNear(player.Position, T.lu(sp.radius))) do
                        if not e.isGrid then
                            T.damage(player, e, per, "magic")
                            T.slow(e, -sp.dv.MoveSpeedMod, sp.dv.TickRate + 0.1)
                            T.heal(player, per * sp.dv.VampPercent)
                        end
                    end
                end
                pool.t = pool.t + 1
                if pool.t <= T.frames(sp.dv.HasteDuration) then T.recache() end
                if pool.t >= T.frames(sp.dv.Duration) then
                    T.vfxStop(pool.fx)
                    p.pool = nil
                    T.play("sfx_Vladimir_VladimirSanguinePool_OnBuffDeactivate", 0.8)
                    T.vfx("Vladimir_W_Deactivate_Sound", { model = true })
                    T.playAction("vladimir_spell2_up", 1, nil, true)
                    T.recache()
                end
            end
            local c = p.tides
            if c then
                local sp = D.E
                c.t = c.t + 1
                local mx = T.maxHp(player)
                if T.H.hp > sp.dv.CostFloor * mx then
                    T.H.hp = math.max(sp.dv.CostFloor * mx, T.H.hp - mx * sp.dv.MaxHealthCost / 100 / T.frames(sp.dv.MaxChannelTime))
                end
                if c.t == T.frames(sp.dv.TimetoRampMaxDamage) then
                    T.play("sfx_Vladimir_VladimirE_fullcharge", 0.8)
                    p.tSlow = true; T.recache()
                end
                if c.t >= T.frames(sp.dv.MaxChannelTime) then VL.release(player, "full") end
            end
            for h, s in pairs(p.plague) do
                s.left = s.left - 1
                if s.left < -1 or not T.validTarget(s.e) then p.plague[h] = nil end
            end
            for i = #p.later, 1, -1 do
                local l = p.later[i]
                l.left = l.left - 1
                if l.left <= 0 then table.remove(p.later, i); l.f() end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.plague, p.later = {}, {}
            if p.pool then p.pool.fx = nil end
            if p.tides then p.tides.fx, p.tides.fx2 = nil, nil end
            if p.frenzy then p.frenzy.fx = nil end
        end,
    },
}) D = kit.def
