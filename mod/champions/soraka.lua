-- Soraka. Numbers from ../reference/league/soraka (scripts/champ_info.py soraka), tooltips from
-- League's lol.stringtable. Started by scripts/champ_lua.py; the TODOs are what it couldn't tell from the bins.
local T = ...

local D

local SOR = {}
-- Rejuvenation: TotalHot over HotDuration and MoveSpeedHaste decaying over MoveSpeedDuration
function SOR.rejuvenate(qr)
    local p = T.state().p
    p.rejuv = T.frames(D.Q.dv.HotDuration)
    p.hot = T.calc(D.Q, "TotalHot", qr)
    p.haste = T.calc(D.Q, "MoveSpeedHaste", qr)
    T.vfxStop(p.rFx)
    p.rFx = T.vfx("Soraka_Q_speed", { model = true, track = D.Q.dv.HotDuration })
    T.vfx("Soraka_Q_Lifesteal_eff", { model = true })
    T.recache()
end

local kit = T.define("soraka", {
    base = { hp = 605, hpLvl = 88, regen = 2.5, regenLvl = 0.5, ad = 50, adLvl = 3, armor = 32, armorLvl = 5, mr = 30, mrLvl = 1.3, ms = 325, range = 550, as = 0.625, asLvl = 0.0214, windupOffset = -0.113 },
    mana = { 425, 40, 2.3, 0.08 },   -- base, per level, regen/s, regen/s per level
    anims = {
        idle = "soraka_idle1", run = "soraka_run", death = "soraka_death", runSpeed = 325,   -- the feet measurement (1262.7) is off for her hovering run: base MS
        len = {
            soraka_attack1 = 1.93, soraka_attack2 = 1.9, soraka_buffbones = 0.07, soraka_channel = 1.03,
            soraka_channel_windup = 1.03, soraka_dance1 = 5.4, soraka_death = 2.7, soraka_idle1 = 4.03,
            soraka_idle2 = 5.67, soraka_idle3 = 3.83, soraka_idle4 = 6.6, soraka_joke = 6.13,
            soraka_laugh = 3.8, soraka_recall = 8.67, soraka_run = 1.03, soraka_spell1 = 1.8,
            soraka_spell2 = 1.27, soraka_spell3 = 1.37, soraka_spell4 = 1.93, soraka_taunt = 3.4,
        },
        impact = { soraka_attack1 = 8, soraka_attack2 = 6.5 },   -- castFrame
    },
    attack = {
        anims = { "soraka_attack1", "soraka_attack2" }, crit = "soraka_attack2",
        snd = { "sfx_Soraka_SorakaBasicAttack", "sfx_Soraka_SorakaBasicAttack2" },
        missile = { vfx = "Soraka_BA_mis", speed = 1000 },
        hit = "Soraka_BA_tar", critHit = "Soraka_BA_crit_tar",
    },
    greet = "vo_Soraka_Move2DStandard",
    killVo = "vo_Soraka_Laugh3DGeneral",
    -- Salvation speeds her toward hurt allied champions; alone there are none, so it does nothing in Isaac
    passive = {
        name = "Salvation",
        dv = { MovementSpeed = 0.9, HealthThreshold = 0.4 },
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Starcall: a star (1750 speed) bursts in 230 at the point: damage and a 1.5 s slow; hitting a champion (boss /
    -- champion monster) gives her Rejuvenation, TotalHot over 2.5 s and decaying move speed
    Q = {
        name = "Starcall", spell = "SorakaQ",
        kind = "circle",
        cd = { 9, 8, 7, 6, 5, 4, 3 }, cost = { 45, 50, 55, 60, 65, 65 }, cast = 0.25, anim = "soraka_spell1", range = 800, radius = 230, speed = 1750,
        dv = { BaseDamage = { 50, 85, 120, 155, 190, 225, 260 }, BaseHoT = { 45, 60, 75, 90, 105, 120, 135 }, HotDuration = 2.5, MoveSpeedSlow = 0.3, SlowDuration = 1.5, MoveSpeedHaste = { 0.175, 0.2, 0.225, 0.25, 0.275, 0.3, 0.325 }, MoveSpeedDuration = 2.5, HealAPRatio = 0.3 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.35 * T.ap() end,
            TotalHot = function(T, v, c) return v("BaseHoT") + v("HealAPRatio") * T.ap() end,
        },
        snd = { cast = "sfx_Soraka_SorakaQ_OnCast", mis = "sfx_Soraka_SorakaQMissile_OnMissileLaunch", hit = false },
        fire = function(T, ctx)
            local sp, r, pt = ctx.sp, ctx.rank, ctx.point or ctx.player.Position
            local secs = math.max(0.1, ctx.player.Position:Distance(pt) / T.lu(1) / sp.speed)
            T.vfx("Soraka_q_indicator_green", { pos = pt, track = secs })
            T.vfx("Soraka_Q_Mis", { pos = pt, track = secs })
            T.zone(ctx, pt, { radius = sp.radius, delay = secs, spec = false,
                onLand = function(T, c, z)
                    c.hits = {}
                    local champ = false
                    T.vfx("Soraka_Q_Tar", { pos = z.pos })
                    T.play("sfx_Soraka_SorakaQMissile_OnHitLocation", 0.9)
                    for _, e in ipairs(T.enemiesNear(z.pos, T.lu(sp.radius))) do
                        T.hit(c, e, 1, { dmg = { calc = "TotalDamage", type = "magic" } })
                        if not e.isGrid then
                            T.slow(e, sp.dv.MoveSpeedSlow, sp.dv.SlowDuration)
                            if T.isChampion(e) then champ = true end
                        end
                    end
                    if champ then
                        T.vfx("Soraka_Q_Lifesteal_Mis", { pos = z.pos, target = c.player, track = 0.5 })
                        T.play("sfx_Soraka_SorakaQReturnMissile_OnMissileLaunch", 0.8)
                        SOR.rejuvenate(r)
                    end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Astral Infusion: with no other ally, she pays 10% of her max health (less the refund under Rejuvenation) to heal
    -- herself TotalHeal; not below 5% health
    W = {
        name = "Astral Infusion", spell = "SorakaW",
        kind = "self",
        cd = { 6, 6, 5, 4, 3, 2, 2 }, cost = { 40, 45, 50, 55, 60, 60 }, cast = 0.25, anim = "soraka_spell2",
        dv = { BaseHeal = { 70, 90, 110, 130, 150, 170, 190 }, PercentHealthCost = 0.1, MinimumPercentHealth = 0.05, PercentHealthCostRefund = { 0.75, 0.8, 0.85, 0.9, 0.95, 1, 1.05 } },
        calc = {
            TotalHeal = function(T, v, c) return v("BaseHeal") + 0.5 * T.ap() end,
            MinimumHealth = function(T, v, c) return v("MinimumPercentHealth") * T.maxHp() end,
        },
        snd = { cast = "sfx_Soraka_SorakaW_OnCast", mis = false, hit = false },
        canCast = function(T, ctx) return T.H.hp > T.calc(ctx.sp, "MinimumHealth", ctx.rank) end,
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local cost = sp.dv.PercentHealthCost * T.maxHp()
            local rejuv = (T.state().p.rejuv or 0) > 0
            if rejuv then cost = cost * math.max(0, 1 - T.calc(sp, "PercentHealthCostRefund", r)) end
            T.H.hp = math.max(T.calc(sp, "MinimumHealth", r), T.H.hp - cost)
            T.heal(ctx.player, T.calc(sp, "TotalHeal", r))
            T.vfx("Soraka_W_Buf", { model = true, track = 1 })
            if rejuv then SOR.rejuvenate(math.max(1, T.rank("Q"))) end
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Equinox: a 260 starfield for 1.5 s; champions in it take damage as it lands, everything inside is Silenced (its
    -- shots miss), and champions still in it when it ends are Rooted (frozen) and take the damage again
    E = {
        name = "Equinox", spell = "SorakaE",
        kind = "circle",
        cd = { 20, 20, 19, 18, 17, 16, 16 }, cost = { 70, 75, 80, 85, 90, 90 }, cast = 0.25, anim = "soraka_spell3", range = 875, radius = 260,
        dv = { BaseDamage = { 45, 70, 95, 120, 145, 170, 195 }, RootDuration = { 0.75, 1, 1.25, 1.5, 1.75, 2, 2.25 }, RootDelay = 1.5 },
        calc = {
            TotalDamage = function(T, v, c) return v("BaseDamage") + 0.4 * T.ap() end,
        },
        snd = { cast = "sfx_Soraka_SorakaE_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r, pt = ctx.sp, ctx.rank, ctx.point or ctx.player.Position
            local secs, rad = sp.dv.RootDelay, T.lu(sp.radius)
            local spec = { dmg = { calc = "TotalDamage", type = "magic" } }
            ctx.hits = {}
            for _, e in ipairs(T.enemiesNear(pt, rad)) do
                if not e.isGrid and T.isChampion(e) then T.hit(ctx, e, 1, spec) end
            end
            T.play("sfx_Soraka_SorakaE_buffactivate", 0.8)
            local p = T.state().p
            T.zone(ctx, pt, { radius = sp.radius, seconds = secs, every = 0.1, vfx = "Soraka_E_rune", spec = false,
                onTick = function(T, c, z)
                    for _, e in ipairs(T.enemiesNear(z.pos, rad)) do
                        if not e.isGrid then p.silenced[GetPtrHash(e)] = { e = e, left = T.frames(0.15) } end
                    end
                    if not c.ended and z.left <= T.frames(0.1) + 1 then
                        c.ended = true
                        c.hits = {}
                        T.vfx("Soraka_E_resolution", { pos = z.pos })
                        T.play("sfx_Soraka_SorakaE_buffdeactivate", 0.8)
                        for _, e in ipairs(T.enemiesNear(z.pos, rad)) do
                            if not e.isGrid and T.isChampion(e) then
                                T.hit(c, e, 1, spec)
                                T.root(e, T.calc(sp, "RootDuration", r))
                                T.vfx("Soraka_E_snare_tar", { follow = e, track = T.calc(sp, "RootDuration", r) })
                                T.play("sfx_Soraka_SorakaESnare_OnBuffActivate", 0.8)
                            end
                        end
                    end
                end })
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    -- Wish: heals her (half again below 40% health)
    R = {
        name = "Wish", spell = "SorakaR",
        kind = "self",
        cd = { 150, 150, 135, 120, 10, 10, 10 }, cost = { 100, 100, 100, 0, 0, 0 }, cast = 0.25, anim = "soraka_spell4",
        dv = { BaseHeal = { 50, 150, 250, 350, 450, 550, 650 }, HealingAmpForLowHealthAllies = 0.5, LowHealth = 0.4 },
        calc = {
            HealingCalc = function(T, v, c) return v("BaseHeal") + 0.5 * T.ap() end,
            AmpedHealing = function(T, v, c) return (c("HealingCalc")) * ((1 + v("HealingAmpForLowHealthAllies"))) end,
        },
        snd = { cast = "sfx_Soraka_SorakaR_OnCast", mis = false, hit = false },
        fire = function(T, ctx)
            local sp, r = ctx.sp, ctx.rank
            local low = T.H.hp < sp.dv.LowHealth * T.maxHp()
            T.heal(ctx.player, T.calc(sp, low and "AmpedHealing" or "HealingCalc", r))
            T.vfx("Soraka_R_tar", { model = true })
            T.play("sfx_Soraka_Wish_hit", 0.9)
        end,
        tip = "League's tooltip text (taken out of the history)",
    },
    hooks = {
        reset = function(T, K) K.p = { silenced = {}, rejuv = 0 } end,
        speedMult = function(T)
            local p = T.state().p
            if (p.rejuv or 0) <= 0 then return 1 end
            return 1 + p.haste * p.rejuv / T.frames(D.Q.dv.MoveSpeedDuration)
        end,
        -- a Silenced monster's shots miss
        ignoreHit = function(T, player, amount, flags, source)
            local src = source and source.Entity
            local sp = src and src.SpawnerEntity
            return sp ~= nil and T.state().p.silenced[GetPtrHash(sp)] ~= nil
        end,
        tick = function(T, player)
            local p = T.state().p
            if p.rejuv > 0 then
                p.rejuv = p.rejuv - 1
                T.heal(player, p.hot / T.frames(D.Q.dv.HotDuration))
                if p.rejuv % 5 == 0 then T.recache() end
                if p.rejuv <= 0 then T.vfxStop(p.rFx); p.rFx = nil end
            end
            for h, s in pairs(p.silenced) do
                s.left = s.left - 1
                if s.left <= 0 or not T.validTarget(s.e) then p.silenced[h] = nil end
            end
        end,
        newRoom = function(T)
            local p = T.state().p
            p.silenced, p.rFx = {}, nil
        end,
    },
})
D = kit.def
