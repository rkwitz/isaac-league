-- Brand. Numbers from ../reference/league/brand (scripts/champ_info.py brand), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D
-- Blaze stacks on an enemy (0 when it isn't burning)
local function Ablaze(T, e)
    local K = T.state()
    local b = K and K.p.blaze and K.p.blaze[GetPtrHash(e)]
    return b and b.stacks or 0
end
local kit = T.define("brand", {
    base = { hp = 570, hpLvl = 105, regen = 5.5, regenLvl = 0.55, ad = 57, adLvl = 3, armor = 24, armorLvl = 4.2, mr = 30, mrLvl = 1.3, ms = 340, range = 550, as = 0.681, asLvl = 0.02, windupOffset = -0.1125 },
    mana = { 469, 21, 2.2, 0.12 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "brand_idle1", run = "brand_run", death = "brand_death", runSpeed = 340,   -- TODO runSpeed: feet not found, base MS used
        len = {
            brand_attack1 = 1.03, brand_attack2 = 1.03, brand_channel = 1.03, brand_channel_windup = 1.03,
            brand_crit = 1.03, brand_dance = 9.33, brand_death = 1.07, brand_idle1 = 4.03,
            brand_idle2 = 4.87, brand_idle3 = 5.87, brand_joke = 5.63, brand_laugh = 4.1,
            brand_run = 8.03, brand_spell1 = 1.03, brand_spell2 = 1.03, brand_spell3 = 1.03,
            brand_spell4 = 1.3, brand_taunt = 5.2,
        },
        impact = { brand_attack1 = 9.5, brand_attack2 = 9, brand_crit = 9 },   -- castFrame
    },
    attack = {
        anims = { "brand_attack1", "brand_attack2" }, crit = "brand_crit",
        snd = { "sfx_Brand_BrandBasicAttack", "sfx_Brand_BrandBasicAttack2" },
        missile = { vfx = "Brand_BasicAttack_mis", speed = 2000 },
        hit = "Brand_BasicAttack_tar", critHit = "Brand_CritAttack_tar",
    },
    greet = "vo_Brand_Move2DStandard",
    killVo = "vo_Brand_Laugh3DGeneral",
    passive = {
        name = "Blaze",
        dv = { MonsterMod = 270, PercentHealthDamage = 2, EpicMonsterDPSCap = 80, JungleMonsterDPSCap = 50, ManaRestoration = { 20, 20, 25, 30, 35, 40, 40 }, BurnDuration = 4, MaxStacks = 3, DetonateDelay = 2, DetonateRadius = 600 },
        calc = {
            ManaRestore = function(T, v, c) return T.breakpoints(20, 0, { { 3, 0, 3.33 }, { 6, 0, 3.33 }, { 9, 0, 3.33 }, { 12, 0, 3.33 }, { 15, 0, 3.333 }, { 18, 0, 3.33 } }) end,
            ExplosionDamage = function(T, v, c) return (T.byLevel(6, 12) + 0.02 * T.ap()) * (0.01) end,
        },
        pct = { ExplosionDamage = true },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Sear: a fireball (1100, the first enemy hit); stuns 1.75 s if it was already ablaze
    Q = {
        name = "Sear", spell = "BrandQ", targeter = "BrandBlaze",
        kind = "line",
        cd = { 8.5, 8, 7.5, 7, 6.5, 6, 6 }, cost = 70, cast = 0.25, anim = "brand_spell1", range = 1100, width = 60, speed = 1600,
        vfx = { mis = "Brand_Q_Blaze_mis", hit = "Brand_Q_Blaze_tar" },
        dv = { StunDuration = 1.75, SpellBaseDamage = { 40, 70, 100, 130, 160, 190, 220 }, Effect1Amount = { 70, 70, 100, 130, 160, 190, 190 } },
        calc = {
            TotalDamage = function(T, v, c) return v("SpellBaseDamage") + 0.65 * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Brand_BrandQ_OnCast", mis = "sfx_Brand_BrandQMissile_OnMissileLaunch", hit = "sfx_Brand_BrandQMissile_hit" },
        vo = "vo_Brand_BrandQ_cast3D",
        onHit = function(T, ctx, e) if Ablaze(T, e) > 0 then T.stun(e, T.calc(ctx.sp, "StunDuration", ctx.rank)) end end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Pillar of Flame: a pillar at a point within 900 (radius 240) erupts after 0.625 s; ablaze enemies take 25% more
    W = {
        name = "Pillar of Flame", spell = "BrandW",
        kind = "circle",
        cd = { 10.5, 10, 9.5, 9, 8.5, 8, 8 }, cost = { 60, 70, 80, 90, 100, 110 }, cast = 0.25, anim = "brand_spell2", range = 900, radius = 240, delay = 0.625,
        vfx = { area = "Brand_W_POF_charge" },
        dv = { APRatio = 0.7, BaseDamage = { 30, 75, 120, 165, 210, 255, 300 }, PDamageBonus = 0.25, Effect2Amount = { 0, 20, 40, 60, 80, 100, 120 }, Effect3Amount = 0.25 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
            EmpoweredDamage = function(T, v, c) return (c("TotalDamage")) * (1.25) end,
        },
        dmg = function(T, rank, ctx, e) return T.calc(ctx.sp, Ablaze(T, e) > 0 and "EmpoweredDamage" or "TotalDamage", rank) end,
        snd = { cast = "sfx_Brand_BrandW_OnCast", mis = false, hit = "sfx_Brand_BrandW_hit" },
        vo = "vo_Brand_BrandW_cast3D",
        fire = function(T, ctx)
            local sp = ctx.sp
            T.zone(ctx, ctx.point, { radius = sp.radius, delay = sp.delay, vfx = "Brand_W_POF_charge",
                onLand = function(_, _, z) T.vfx("Brand_W_POF_tar", { pos = z.pos }); T.play("sfx_Brand_BrandW_buffactivate", 0.9) end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Conflagration: blasts an enemy within 675 and everyone within 375 of it (750 if it was ablaze)
    E = {
        name = "Conflagration", spell = "BrandE",
        kind = "target",
        cd = { 13, 13, 12, 11, 10, 9, 9 }, cost = { 70, 75, 80, 85, 90, 95 }, cast = 0.25, anim = "brand_spell3", range = 675,
        vfx = { hit = "Brand_E_Conflagration_tar" },
        dv = { BaseDamage = { 30, 55, 80, 105, 130, 155, 180 }, APRatio = 0.6, Effect2Amount = 375 },
        calc = {
            EDamageCalc = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "EDamageCalc", type = "magic" },
        snd = { cast = "sfx_Brand_BrandE_OnCast", mis = false, hit = "sfx_Brand_BrandE_hit" },
        vo = "vo_Brand_BrandE_cast3D",
        fire = function(T, ctx)
            local sp, r, e = ctx.sp, ctx.rank, ctx.target
            if not T.validTarget(e) then return end
            local spread = T.calc(sp, "Effect2Amount", r) * (Ablaze(T, e) > 0 and 2 or 1)
            T.vfx("Brand_E_Conflagration_cas", { model = true })
            ctx.hits = {}
            T.hit(ctx, e)
            for _, o in ipairs(T.enemiesNear(e.Position, T.lu(spread))) do
                if not o.isGrid and o ~= e then
                    T.vfx("Brand_E_Conflagration_mis", { pos = e.Position, dir = T.dirTo(e.Position, o.Position), track = 0.3 })
                    T.hit(ctx, o)
                end
            end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Pyroclasm: a fireball at an enemy within 750 that bounces 5 times among enemies within 600 (to the same one when
    -- it's alone), preferring those short of 3 stacks; ablaze enemies are slowed SlowAmount for 0.25 s
    R = {
        name = "Pyroclasm", spell = "BrandR",
        kind = "target",
        cd = { 100, 100, 90, 80, 80, 80, 80 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.25, anim = "brand_spell4", range = 750, speed = 1000,
        vfx = { mis = "Brand_R_Wildfire_mis", hit = "Brand_R_Wildfire_tar" },
        dv = { BaseDamage = { 25, 100, 175, 250, 325, 400, 475 }, SlowAmount = { 15, 30, 45, 60, 75, 90, 105 }, SlowDuration = 0.25, APRatio = 0.3, Bounces = 5, BounceRange = 600, BounceSpeed = 750 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + v("APRatio") * T.ap() end,
        },
        dmg = { calc = "TotalDamage", type = "magic" },
        snd = { cast = "sfx_Brand_BrandR_OnCast", mis = "sfx_Brand_BrandR_OnMissileLaunch", hit = "sfx_Brand_BrandR_hit" },
        vo = "vo_Brand_BrandR_cast3D", voChance = 1,
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local left = T.calc(sp, "Bounces", r)
            local function arrive(_, c, t)
                local wasAblaze = Ablaze(T, t) > 0
                c.hits = {}
                T.hit(c, t)
                if wasAblaze then T.slow(t, math.min(0.95, T.calc(sp, "SlowAmount", r) / 100), T.calc(sp, "SlowDuration", r)) end
                left = left - 1
                if left <= 0 then return end
                local best, bestScore = nil, math.huge
                for _, o in ipairs(T.enemiesNear(t.Position, T.lu(T.calc(sp, "BounceRange", r)))) do
                    if not o.isGrid and o ~= t then
                        local score = (Ablaze(T, o) >= 3 and 10000 or 0) + o.Position:Distance(t.Position)
                        if score < bestScore then best, bestScore = o, score end
                    end
                end
                best = best or t
                T.play("sfx_Brand_BrandRMissile" .. (left <= 4 and tostring(6 - left) or "") .. "_OnMissileLaunch", 0.8)
                T.launch(c, { from = t.Position, target = best, speed = T.calc(sp, "BounceSpeed", r), onArrive = arrive })
            end
            T.launch(ctx, { target = ctx.target, speed = sp.speed, onArrive = arrive })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { blaze = {} } end,
        -- every ability hit adds a stack of Blaze
        onSpellHit = function(T, ctx, e, dealt)
            if e.isGrid or not T.validTarget(e) then return end
            local p = T.state().p
            local pv = D.passive.dv
            local h = GetPtrHash(e)
            local b = p.blaze[h]
            if not b then
                b = { e = e, stacks = 0, tick = 0 }
                p.blaze[h] = b
                T.playKnown("sfx_Brand_BrandPassiveSound_OnBuffActivate", 0.6)
            end
            if b.boom then return end   -- detonating: no more stacks
            b.stacks = math.min(pv.MaxStacks, b.stacks + 1)
            b.left = T.frames(pv.BurnDuration)
            T.vfxStop(b.fx)
            b.fx = T.vfx(b.stacks >= 3 and "Brand_P_FireMark3" or (b.stacks == 2 and "Brand_P_FireMark2" or "Brand_P_FireMark"), { follow = e, height = T.midHeight(e) })
            if b.stacks >= pv.MaxStacks and T.isChampion(e) then
                b.boom = T.frames(pv.DetonateDelay)
                T.vfx("Brand_P_Timer", { follow = e, height = T.midHeight(e) })
            end
        end,
        onKill = function(T, player, npc)
            local p = T.state().p
            if p.blaze[GetPtrHash(npc)] then
                T.restoreMana(T.calc(D.passive, "ManaRestore", 1))
                p.blaze[GetPtrHash(npc)] = nil
            end
        end,
        tick = function(T, player)
            local p = T.state().p
            local pv = D.passive.dv
            local hpUnit = T.DMG_PER_LEAGUE * T.C.damageScale   -- Isaac HP per League HP
            local secFrames = T.frames(1)
            for h, b in pairs(p.blaze) do
                if not T.validTarget(b.e) then T.vfxStop(b.fx); p.blaze[h] = nil
                else
                    b.left = b.left - 1
                    b.tick = b.tick + 1
                    if b.tick >= T.frames(0.25) then   -- burn: each stack its share every quarter second
                        b.tick = 0
                        T.damage(player, b.e, b.stacks * pv.PercentHealthDamage / 100 / pv.BurnDuration * 0.25 * T.pctHp(b.e, b.e.MaxHitPoints) / hpUnit, "magic")
                    end
                    if b.boom then
                        b.boom = b.boom - 1
                        if b.boom <= 0 then
                            T.vfx("Brand_P_Apoc_Detonate_big", { pos = b.e.Position })
                            T.play("sfx_Brand_P_detonate" .. tostring(math.random(1, 4)), 0.9)
                            local frac = T.calc(D.passive, "ExplosionDamage", 1)
                            for _, o in ipairs(T.enemiesNear(b.e.Position, T.lu(pv.DetonateRadius))) do
                                if not o.isGrid then T.damage(player, o, frac * T.pctHp(o, o.MaxHitPoints) / hpUnit, "magic") end
                            end
                            T.vfxStop(b.fx); p.blaze[h] = nil
                        end
                    elseif b.left <= 0 then T.vfxStop(b.fx); p.blaze[h] = nil end
                end
            end
        end,
        newRoom = function(T) T.state().p.blaze = {} end,
    },
})
D = kit.def
